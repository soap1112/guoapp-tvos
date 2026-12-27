#!/usr/bin/env python3
"""Build the fork-enhanced Android Duanju native library."""

import argparse
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from app_build import BuildVariant, add_variant_argument

ABIS = {
    'arm64-v8a': ('arm64', 'aarch64-linux-android24-clang'),
    'armeabi-v7a': ('arm', 'armv7a-linux-androideabi24-clang'),
    'x86_64': ('amd64', 'x86_64-linux-android24-clang'),
}
PREFERRED_NDK = '28.2.13676358'


def find_ndk():
    explicit = os.environ.get('ANDROID_NDK_HOME')
    if explicit:
        path = Path(explicit).expanduser()
        if (path / 'toolchains' / 'llvm' / 'prebuilt').is_dir():
            return path
        raise SystemExit(f'ANDROID_NDK_HOME 不是有效的 NDK 目录：{path}')

    ndk_root = Path.home() / 'Library' / 'Android' / 'sdk' / 'ndk'
    candidates = [p for p in ndk_root.iterdir() if p.is_dir()] if ndk_root.is_dir() else []
    candidates.sort(key=lambda p: (p.name == PREFERRED_NDK, p.name), reverse=True)
    for candidate in candidates:
        if (candidate / 'toolchains' / 'llvm' / 'prebuilt').is_dir():
            return candidate
    raise SystemExit(f'未找到 Android NDK；请安装 NDK 27/28 或设置 ANDROID_NDK_HOME：{ndk_root}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    add_variant_argument(parser)
    parser.add_argument('--abi', action='append', choices=ABIS,
                        help='目标 ABI（可重复；默认 arm64-v8a 和 armeabi-v7a）')
    options = parser.parse_args()
    variant = BuildVariant(options.all_sources)

    subprocess.run([sys.executable, str(ROOT / 'scripts' / 'apply_fork_overlay.py')],
                   cwd=ROOT, check=True)

    ndk = find_ndk()
    host_name = {'Darwin': 'darwin-x86_64', 'Linux': 'linux-x86_64',
                 'Windows': 'windows-x86_64'}.get(platform.system())
    if not host_name:
        raise SystemExit(f'不支持的构建主机：{platform.system()}')
    prebuilt = ndk / 'toolchains' / 'llvm' / 'prebuilt' / host_name
    compiler_dir = prebuilt / 'bin'
    go = shutil.which('go')
    if not go:
        raise SystemExit('请先安装 Go 1.24.1 或更新版本。')
    env = os.environ.copy()
    env.setdefault('GOPROXY', 'https://goproxy.cn,direct')
    env.setdefault('GOSUMDB', 'off')
    bootstrap_env = env.copy()
    bootstrap_env['GOSUMDB'] = os.environ.get('GOSUMDB', 'sum.golang.org')
    if bootstrap_env['GOSUMDB'] == 'off':
        bootstrap_env['GOSUMDB'] = 'sum.golang.org'
    goroot = subprocess.check_output([go, 'env', 'GOROOT'], cwd=ROOT / 'upstream' / 'native',
                                     env=bootstrap_env, text=True).strip()
    go = str(Path(goroot) / 'bin' / 'go')
    native = ROOT / 'upstream' / 'native'
    env['CGO_ENABLED'] = '1'
    output_root = ROOT / 'android-tv' / 'app' / 'src' / 'main' / 'jniLibs'

    for abi in options.abi or ['arm64-v8a', 'armeabi-v7a']:
        architecture, compiler_name = ABIS[abi]
        compiler = compiler_dir / compiler_name
        if not compiler.is_file():
            raise SystemExit(f'缺少 Android NDK 编译器：{compiler}')
        build_env = env.copy()
        build_env.update(GOOS='android', GOARCH=architecture, CC=str(compiler),
                         CGO_LDFLAGS='-Wl,-z,max-page-size=16384')
        if architecture == 'arm':
            build_env['GOARM'] = '7'
        destination = output_root / abi / 'libduanju_core.so'
        destination.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='duanju-android-') as temp_dir:
            temporary_so = Path(temp_dir) / 'libduanju_core.so'
            print(f'Building {destination.relative_to(ROOT)} with NDK {ndk.name}', flush=True)
            subprocess.run([go, 'build', '-trimpath', '-buildmode=c-shared',
                            '-ldflags=' + variant.linker_flags,
                            '-o', str(temporary_so), './bridge'],
                           cwd=native, env=build_env, check=True)
            shutil.copy2(temporary_so, destination)


if __name__ == '__main__':
    main()

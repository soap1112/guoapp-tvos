#!/usr/bin/env python3
"""Build and stage the Android TV debug APK."""

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from app_build import BuildVariant, add_variant_argument


def run(command, environment, cwd=ROOT):
    subprocess.run(command, cwd=cwd, env=environment, check=True)


def build(options):
    variant = BuildVariant(options.all_sources)
    if not options.skip_native:
        native_command = [sys.executable, str(ROOT / 'scripts' / 'build_android_native.py'), *variant.arguments]
        run(native_command, os.environ.copy())

    environment = os.environ.copy()
    environment['ANDROID_HOME'] = str(Path.home() / 'Library' / 'Android' / 'sdk')
    run(
        [str(ROOT / 'android-tv' / 'gradlew'), ':app:assembleDebug'],
        environment,
        cwd=ROOT / 'android-tv',
    )

    source = ROOT / 'android-tv' / 'app' / 'build' / 'outputs' / 'apk' / 'debug' / 'app-debug.apk'
    if not source.is_file():
        raise SystemExit(f'未生成 Android TV APK：{source}')
    destination = ROOT / 'dist' / 'android-tv' / 'guoapp-android-tv-debug.apk'
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)
    size_mib = destination.stat().st_size / (1024 * 1024)
    print(f'APK: {destination}')
    print(f'Size: {size_mib:.2f} MiB ({destination.stat().st_size:,} bytes)')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    add_variant_argument(parser)
    parser.add_argument('--skip-native', action='store_true', help='复用现有 jniLibs，不重新编译 Go 核心')
    build(parser.parse_args())


if __name__ == '__main__':
    main()

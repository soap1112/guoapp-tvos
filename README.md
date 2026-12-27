# 红果短剧 Apple TV / Android TV 版（真果鉴 / 火龙果短剧 增强版）

<details>
<summary><strong>项目简介</strong></summary>

基于 **SwiftUI（tvOS） / Jetpack Compose for TV（Android TV）** + 共享 **Go 核心** + **libmpv（MPVKit / mpv-android）** 的双端客厅大屏原生短剧客户端，支持红果短剧及全站源播放。

本仓库在 [`lukaschan/guoapp-tvos`](https://github.com/lukaschan/guoapp-tvos) 基础上做了面向客厅大屏与跨端追剧的深度增强，核心解决**「手机红果看了什么，回家打开 Apple TV 直接接着看」**的问题。

</details>

<details>
<summary><strong>上游项目与致谢</strong></summary>

本项目整体及上游衍生代码（含 `upstream/`）继续遵循 **GNU GPLv3** 协议开源，严格保留上游架构与署名；本仓库中由作者独立原创、非 GPLv3 衍生的文档、说明及其他独立资产采用 [`MITNC-1.0`](LICENSE-MITNC)（SPDX `LicenseRef-MITNC-1.0`，除 Anthropic, PBC 外按类 MIT 条款授权）：

- **tvOS 原生客户端上游**：[`lukaschan/guoapp-tvos`](https://github.com/lukaschan/guoapp-tvos) — 提供 SwiftUI 界面、MPVKit（libmpv）CENC 加密解密播放、`fork/` 覆盖层与 tvOS 构建脚本。
- **Go 核心上游（Submodule）**：[`Xanerix/guoapp`](https://github.com/Xanerix/guoapp)（`upstream/native/`）— 提供多站源解析与 `DuanjuRequest` JSON 协议核心。
- **红果云端协议参考**：[`jycao2/hongguoTV`](https://github.com/jycao2/hongguoTV) 与 [`jiabenguiyin/hongguo-watch`](https://github.com/jiabenguiyin/hongguo-watch) — 参考了红果 Web Passport 扫码登录与云端观看历史/进度接口设计。

</details>

<details>
<summary><strong>相比上游的重点改进</strong></summary>

### 1. 手机 ↔ 电视观看历史双向同步（未登录自动弹窗扫码）
- **启动自动扫码引导**：检测到红果未登录时，启动后自动弹出 `680×680` 超大高清二维码弹窗（按返回键可跳过且本次启动不重复打扰），3~5 米外沙发上直接扫码。
- **一次扫码长期在线**：登录 Cookie、`X-Tt-Token` 与独立绑定设备信息存入 tvOS **Keychain**（避开 Caches 被系统清理），重启或覆盖安装不掉线；设置页提供「立即同步」「切换账号」「退出登录」（退出保留本机记录）。
- **防串号与可靠合并**：引入会话代际号防切换/退出后旧请求污染；同时拉取 `read_progress/list/v1/` 与 `read_history/list/v1/` 合并去重，按真实观看时间戳合并防重看倒退；切集与退出播放时异步回传进度（单剧 60 秒限频 + `101144` 24 小时静默熔断）。

### 2. YouTube 风格无限推荐海报墙（多池接力 + 零预览直播）
- **整屏 5 列海报墙**：去掉右侧自动视频预览与底部单排小条，首屏直接展示大海报网格，点击任意海报直接全屏播放（自动从观看记录续播），长按可查看详情与追剧。
- **多池接力刷不完**：顶部提供「换一批」一键刷新；往下滚动自动续载，Go 核心层空批优雅降级，客户端按 `home_feed` → `find_drama` → `short_play` → `comic_series` → `ai_series` 无缝接力去重，并注入当前红果账号画像。

### 3. 全 App 真人语音朗读剧名（Edge TTS + LRU 循环缓存）
- **4 页全覆盖**：推荐、剧场、追剧、搜索 4 个页面移动焦点停留 0.35 秒自动朗读短剧标题；快速滑动即时打断、进入播放或切走页面自动静音。
- **多语音可选 + 自动清理**：内置微软 Edge TTS（普通话晓晓、普通话云希男声、粤语晓曼、台湾国语晓臻、英语 Jenny），断网自动回退系统语音；本地 MP3 缓存控制在 **10 MB / 300 条**以内按 LRU 自动循环清理。

### 4. 全 App 封面数据角标
- 所有页面海报封面底部自动叠加 **🔥 热度 / ▶ 播放量 / ★ 评分** 半透明渐变角标（自动格式化为万/亿），无需点进详情一眼可辨。

### 5. 追剧页大屏重构与集数筛选
- **大屏多列网格 + 按日期分组**：将原单排横滑改为铺满电视屏幕的多列 `LazyVGrid`，按最近观看日期（今天 / 昨天 / 具体日期）倒序分组。
- **集数筛选（默认「看过 2 集+」）**：顶部提供 `全部 / 看过 2 集+ / 看过 5 集+ / 看过 10 集+ / 看过 50 集+ / 看过 100 集+` 胶囊筛选，默认过滤掉只点开 1 集就划走的剧；若当前筛选无结果，空态提供一键「查看全部 N 部」按钮。

### 6. 播放与弹幕体验增强
- **弹幕显示行数可调**：设置页新增 `1 / 2 / 3 / 4 / 6` 行选项弹窗，渲染轨道严格限行不重叠。
- **新增 `1.10x` 播放倍速**：设置页与播放器内同步支持 `0.5x / 0.75x / 1.0x / 1.10x / 1.25x / 1.5x / 2.0x / 3.0x`。
- **快进/快退即时跟手**：按遥控器左右快进/快退 10 秒时立即乐观刷新进度条并闪现 `±10s` 轻提示。

### 7. Apple TV 盒子 CPU / 内存 / 硬盘减负
- **CPU / GPU**：保持 `hwdec=videotoolbox` 硬解优先。
- **内存**：Go 核心启动设置 `debug.SetMemoryLimit(48MiB)` + `GOGC=50`；mpv 限制 `demuxer-max-bytes=24MiB` / `demuxer-max-back-bytes=8MiB`；海报内存缓存收紧至 `48MB` 并监听系统内存警告自动清空。
- **硬盘**：启动后后台静默清理超过 24 小时的 `tmp/` 临时文件，封面磁盘缓存执行 **7 天 TTL + 150MB LRU 上限**，语音缓存执行 **10MB / 300 条 LRU 上限**（不动 Keychain 与观看进度）。

</details>

<details>
<summary><strong>本地构建与安装</strong></summary>

需要 macOS + Xcode（含 tvOS SDK）+ Go 环境。首次克隆必须带子模块：

```sh
git clone --recurse-submodules https://github.com/soap1112/guoapp-tvos.git
cd guoapp-tvos

# 构建全站源版（真果鉴，推荐）
python3 scripts/build_tvos.py --all-sources

# 或仅构建红果单源版（火龙果短剧）
python3 scripts/build_tvos.py
```

构建产物位于 `dist/tvos/`（未签名 IPA），可通过 [atvloadly](https://github.com/bitxeno/atvloadly) 或 Xcode 签名后安装到 Apple TV。

### Android TV（电视 / 电视盒子）

#### 方式一：直接下载安装包（推荐普通用户，无需编译）
在 GitHub **Releases** 页面下载对应架构的 APK，通过 U 盘或局域网传输工具直接安装到电视/盒子即可：
- `guoapp-android-tv-arm64-v8a-debug.apk`（~73 MB，推荐绝大多数 64 位 Android TV / 盒子）
- `guoapp-android-tv-armeabi-v7a-debug.apk`（~69 MB，老旧 32 位盒子备用）

#### 方式二：本地从源码构建（开发者）
需要 macOS / Linux + JDK 17 + Android SDK（含 NDK 28）+ Go 环境：

```sh
# 一键编译 Go 核心 (.so) 并打出 ARM64 / ARMv7 分包 APK
python3 scripts/build_android_tv.py --all-sources

# 如已编译过 .so，仅快速重打 APK
python3 scripts/build_android_tv.py --all-sources --skip-native
```

构建产物位于 `dist/android-tv/`，可通过 `adb install -r dist/android-tv/guoapp-android-tv-arm64-v8a-debug.apk` 直接安装到电视或 Android TV 模拟器。

</details>

<details>
<summary><strong>许可证</strong></summary>

与上游保持一致，采用 **GNU General Public License v3.0 (GPL-3.0)** 开源，详见 [LICENSE](LICENSE)。

</details>

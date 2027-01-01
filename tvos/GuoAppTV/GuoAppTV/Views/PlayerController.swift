import Libmpv
import QuartzCore
import SwiftUI
import UIKit
import os

// mpv 播放控制器（从 PlayerView.swift 原样拆出，另加 isPaused、halt()、停止后不再起播，
// 以及推荐页 hero 用的 pause() / resume() / videoSize）：
// 句柄生命周期、事件泵、进度、倍速、后台 / 前台处理。

// MARK: - 播放控制器

/// 持有 mpv 句柄，负责换集、进度上报、播完 / 失败通知、弹幕调度。
/// 原版应用用 mpv + decryption_key 解密 CENC 播放；AVPlayer 没有传原始密钥
/// 解密 CENC 的接口，所以这里直接用 MPVKit 的 libmpv，与原版一致。
/// 句柄在一次观看内复用：换集只更新逐集选项（demuxer-lavf-o 含解密密钥、
/// 请求头、起播点、倍速）再 loadfile——demuxer 在每次打开文件时按当前选项
/// 创建，密钥因此随集生效；只有首次起播、图层更换、出错停掉后才新建句柄。
/// （mpv 自带的 decryption-key 选项是另一条路，在此构建下不生效，见起播处注释。）
@MainActor
final class PlayerController: NSObject, ObservableObject {
    let progressModel = PlaybackProgressModel()
    var progress: PlaybackProgress { progressModel.progress }
    var lastValidProgress = PlaybackProgress(position: 0, duration: 0)
    /// 是否正在起播缓冲（duration <= 0）：仅在出画/重置时切换，不每秒触发重绘。
    @Published var isBuffering = true
    /// 临时诊断面板内容：播放状态、音视频编码、硬解、解密、播放地址。
    @Published var debugInfo = ""
    var showsDiagnostics = false
    /// 是否已暂停（播放控件显示暂停 / 播放图标、暂停时不自动隐藏控件）。
    @Published var isPaused = false
    /// 进度更新与播完 / 失败回调（供 PlaybackSession 直接处理，不经过 SwiftUI 视图树）。
    var onProgress: ((PlaybackProgress) -> Void)?
    var onEnded: (() -> Void)?
    var onFailed: (() -> Void)?
    /// 视频画面的像素尺寸（video-params/w、h）；推荐页 hero 按它选竖屏 / 横屏版式。
    /// 只在变化时发布，起播与停止时清空。
    @Published var videoSize: CGSize?
    /// 播放中是否不让屏保出现。全屏播放页保持默认 true；推荐页 hero 设为 false，
    /// 屏保按电视的设置出现（App 失去活跃时 enterBackground 会暂停，醒来再续播）。
    var keepsScreenAwake = true
    /// 起播时（含换集、出错重试、画面重建后的重启）先停在第一帧、不出声。推荐页 hero 用：用户暂停后
    /// 预览别的剧，或在加载途中按了暂停，加载完也停着。由调用方维护（hero 暂停 / 继续时一起改）；全屏播放不用。
    var startsPaused = false
    /// 按视频尺寸给出 mpv 的画面摆放选项（nil 尺寸 = 还不知道）。推荐页 hero 用：mpv 起播后不跟随图层尺寸变化，
    /// 所以 hero 的图层固定铺满画布、从不改尺寸，由这里给的边距把画面摆到面板上（HeroLayout.mpvMargins）。
    /// 起播前按 nil 设一次，mpv 报告视频参数（VIDEO_RECONFIG）后按实际尺寸再设。全屏播放不设。
    var framing: ((CGSize?) -> [String: String])?

    /// 事件队列：mpv 事件泵与所有客户端 API 调用都串行运行。
    nonisolated let eventQueue = DispatchQueue(label: "com.duanju.guoapp.tv.mpv-events")

    var mpv: OpaquePointer?
    /// 仅在 eventQueue 上读写，防止 destroyMpv 后晚到的 drainEvents 访问已释放句柄或旧集事件误触发回调。
    nonisolated(unsafe) var activeHandle: OpaquePointer?
    nonisolated(unsafe) var activeWakeupContext: UnsafeMutablePointer<MpvWakeupContext>?
    nonisolated(unsafe) var activePlaybackGeneration = 0
    nonisolated let latestPlaybackGeneration = OSAllocatedUnfairLock(initialState: 0)
    nonisolated let isAppActive = OSAllocatedUnfairLock(initialState: true)
    var playbackGeneration = 0
    nonisolated(unsafe) var wakeupContext: UnsafeMutablePointer<MpvWakeupContext>?
    nonisolated(unsafe) var surface: PlayerHostContainerView?
    var currentURL: URL?
    var hasDecryptionKey = false
    /// 最近一次 mpv END_FILE 错误原文（失败页展示用，便于定位起播失败原因）。
    var lastError = ""
    private var pendingPlay: (plan: PlaybackPlan, start: Double, danmakuEnabled: Bool, speed: Double, enhancement: Bool)?
    let overlay = DanmakuOverlayView()
    let danmaku = DanmakuEngine()
    nonisolated(unsafe) var progressTimer: Timer?
    nonisolated(unsafe) var backgroundObservers: [NSObjectProtocol] = []
    var backgroundObserversInstalled = false
    var wasPlayingBeforeBackground = false
    var inBackground = false
    /// stop()（退出播放页）之后不再起播：仍在解析中的异步加载晚回来时直接忽略，
    /// 避免已离开的页面在后台起一个没人管、也没人销毁的 mpv 句柄。
    private var stopped = false
    var isStopped: Bool { stopped }

    func reactivate() {
        stopped = false
        installBackgroundObservers()
    }

    override init() {
        super.init()
    }

    deinit {
        progressTimer?.invalidate()
        for observer in backgroundObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        let handle = activeHandle
        let contextPointer = activeWakeupContext ?? wakeupContext
        let safeHandle = handle.map(MpvHandle.init(raw:))
        let safeContext = contextPointer.map(MpvContextPointer.init(raw:))
        let surface = self.surface
        eventQueue.async {
            if let handle = safeHandle?.raw {
                mpv_set_wakeup_callback(handle, nil, nil)
                mpv_terminate_destroy(handle)
            }
            DispatchQueue.main.async { _ = surface }
            if let contextPointer = safeContext?.raw {
                contextPointer.deinitialize(count: 1)
                contextPointer.deallocate()
            }
        }
    }

    private nonisolated func terminateActiveHandle() {
        if let handle = activeHandle {
            activeHandle = nil
            mpv_set_wakeup_callback(handle, nil, nil)
            mpv_terminate_destroy(handle)
        }
    }

    /// SwiftUI 可以重建外层容器；同一个播放器始终使用同一个渲染视图和 Metal 层。
    func attach(to container: UIView) {
        let surface = self.surface ?? makeSurface()
        guard surface.superview !== container else { return }
        surface.removeFromSuperview()
        surface.frame = container.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(surface)
        installBackgroundObservers()
        if let pending = pendingPlay {
            pendingPlay = nil
            startPlayback(plan: pending.plan, start: pending.start, danmakuEnabled: pending.danmakuEnabled, speed: pending.speed, enhancement: pending.enhancement)
        }
    }

    private func makeSurface() -> PlayerHostContainerView {
        let surface = PlayerHostContainerView()
        overlay.frame = surface.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.addSubview(overlay)
        danmaku.attach(overlay)
        self.surface = surface
        return surface
    }

    func play(plan: PlaybackPlan, start: Double, danmakuEnabled: Bool, speed: Double = 1.0, enhancement: Bool = false) {
        guard !stopped else { return }
        lastValidProgress = PlaybackProgress(position: 0, duration: 0)
        guard surface != nil else {
            pendingPlay = (plan, start, danmakuEnabled, speed, enhancement)
            debugInfo = "正在加载…"
            return
        }
        startPlayback(plan: plan, start: start, danmakuEnabled: danmakuEnabled, speed: speed, enhancement: enhancement)
    }

    func stop() {
        stopped = true
        lastValidProgress = PlaybackProgress(position: 0, duration: 0)
        playbackGeneration += 1
        let generation = playbackGeneration
        latestPlaybackGeneration.withLock { $0 = generation }
        destroyMpv()
        pendingPlay = nil
        danmaku.reset()
        overlay.clear()
        for observer in backgroundObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        backgroundObservers.removeAll()
        backgroundObserversInstalled = false
    }

    func togglePause() {
        guard mpv != nil else { return }
        isPaused.toggle()
        setFlag("pause", isPaused)
        overlay.setPaused(isPaused)
        updateIdleTimer()
    }

    /// 明确暂停 / 继续（推荐页 hero 切走或回来时用；不像 togglePause 依赖当前状态）。
    func pause() {
        setPaused(true)
    }

    func resume() {
        setPaused(false)
    }

    private func setPaused(_ paused: Bool) {
        guard mpv != nil else { return }
        setFlag("pause", paused)
        isPaused = paused
        overlay.setPaused(paused)
        updateIdleTimer()
    }

    /// 播放中开关弹幕（全屏播放控件的「弹幕」按钮），同时更新尚未开始的播放；
    /// 换集与重试由 PlaybackSession 照设置里的同一开关（danmakuEnabled）传进 play()。
    func setDanmakuEnabled(_ enabled: Bool) {
        pendingPlay?.danmakuEnabled = enabled
        danmaku.setEnabled(enabled)
    }

    /// 视频参数出来了（出第一帧前）：按实际尺寸摆放画面（framing），并立刻更新画面尺寸（不等每秒的计时器）。
    func videoReconfigured() {
        guard let handle = mpv else { return }
        let safeHandle = MpvHandle(raw: handle)
        let generation = playbackGeneration
        eventQueue.async { [weak self] in
            guard let self, self.activeHandle == safeHandle.raw else { return }
            let width = Self.readInt64(safeHandle.raw, "video-params/w")
            let height = Self.readInt64(safeHandle.raw, "video-params/h")
            guard width > 0, height > 0 else { return }
            let size = CGSize(width: Double(width), height: Double(height))
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == generation else { return }
                for (name, value) in self.framing?(size) ?? [:] {
                    self.command(["set", name, value])
                }
                if size != self.videoSize { self.videoSize = size }
            }
        }
    }

    /// 手动选集时卸下当前文件但保留句柄：旧集立刻停（不再上报进度、不会触发播完），
    /// 新集解析好后 play() 复用句柄直接 loadfile，省掉销毁重建。
    /// 与 halt() 的区别：halt 连句柄一起销毁，用于播放出错。
    func unload() {
        playbackGeneration += 1
        let generation = playbackGeneration
        latestPlaybackGeneration.withLock { $0 = generation }
        eventQueue.async { [weak self] in
            guard let self else { return }
            self.activePlaybackGeneration = 0
            guard generation <= self.latestPlaybackGeneration.withLock({ $0 }), let handle = self.activeHandle else { return }
            Self.runCommand(handle, ["stop"])
            self.drainEvents(handle: handle)
        }
        pendingPlay = nil
        lastValidProgress = PlaybackProgress(position: 0, duration: 0)
        updateProgress(PlaybackProgress(position: 0, duration: 0), notify: false)
        progressModel.cacheSpeedBytesPerSec = 0
        isPaused = false
        videoSize = nil
        danmaku.reset()
        overlay.clear()
        updateIdleTimer()
    }

    /// 出错时停掉句柄：恢复屏保（避免错误页常亮），重试时照常 load() → play()。
    func halt() {
        playbackGeneration += 1
        let generation = playbackGeneration
        latestPlaybackGeneration.withLock { $0 = generation }
        destroyMpv()
        pendingPlay = nil
        lastValidProgress = PlaybackProgress(position: 0, duration: 0)
        updateProgress(PlaybackProgress(position: 0, duration: 0), notify: false)
        progressModel.cacheSpeedBytesPerSec = 0
        isPaused = false
        videoSize = nil
        danmaku.reset()
        overlay.clear()
    }

    /// 正在播放时禁止系统空闲计时器，避免 tvOS 屏保在看剧时弹出；
    /// 暂停 / 停止 / 切后台时恢复，屏保才能正常出现。
    /// 注意：mpv 不是 AVPlayer，系统不知道在播视频，必须手动关空闲计时器。
    func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = PlaybackRules.disablesIdleTimer(
            hasPlayer: mpv != nil, paused: isPaused, keepsScreenAwake: keepsScreenAwake
        )
    }

    func seek(by seconds: Double) {
        if progressModel.progress.duration > 0 {
            let next = PlaybackProgress(
                position: min(max(progressModel.progress.position + seconds, 0), progressModel.progress.duration),
                duration: progressModel.progress.duration
            )
            updateProgress(next, notify: false)
        }
        command(["seek", "\(seconds)", "relative"])
    }

    /// 播放中实时改倍速（mpv 的 speed 属性可热改，不用重建播放器）。
    ///
    /// 改完原地精确跳转一次，丢掉已排队的旧倍速音频：Apple TV 的 HDMI 输出上 mpv 的 audiounit
    /// 初始化失败（取声道布局报 -10879），回退到 avfoundation 音频输出，而它固定预读 2 秒
    /// （mpv ao_avfoundation.m：device_buffer = samplerate * 2）。只改 speed 时这 2 秒旧倍速音频
    /// 要先播完，画面停顿或音画不同步 2～4 秒；跳转会清空缓冲、重新对齐音画，新倍速立即生效。
    func setSpeed(_ speed: Double) {
        guard let handle = mpv else { return }
        let safeHandle = MpvHandle(raw: handle)
        eventQueue.async { [weak self] in
            guard let self, self.activeHandle == safeHandle.raw else { return }
            let handle = safeHandle.raw
            let previous = Self.readDouble(handle, "speed")
            var value = speed
            let status = mpv_set_property(handle, "speed", MPV_FORMAT_DOUBLE, &value)
            guard status >= 0, abs(previous - speed) > 0.001 else { return }
            Self.runCommand(handle, ["seek", "0", "relative+exact"])
        }
    }

    // MARK: - 播放启动

    private func startPlayback(plan: PlaybackPlan, start: Double, danmakuEnabled: Bool, speed: Double = 1.0, enhancement: Bool = false) {
        lastValidProgress = PlaybackProgress(position: 0, duration: 0)
        danmaku.configure(plan: plan, enabled: danmakuEnabled)
        playbackGeneration += 1
        let generation = playbackGeneration
        latestPlaybackGeneration.withLock { $0 = generation }
        guard let url = URL(string: plan.url) else {
            debugInfo = "播放地址无效"
            onFailed?()
            return
        }
        guard let layer = surface?.metalLayer else {
            pendingPlay = (plan, start, danmakuEnabled, speed, enhancement)
            debugInfo = "正在加载…"
            return
        }
        currentURL = url
        hasDecryptionKey = !plan.decryptionKey.isEmpty
        lastError = ""
        updateProgress(PlaybackProgress(position: 0, duration: 0), notify: false)
        progressModel.cacheSpeedBytesPerSec = 0
        videoSize = nil
        isPaused = startsPaused
        overlay.setPaused(startsPaused)
        debugInfo = "正在加载…"

        if let handle = mpv {
            let safeHandle = MpvHandle(raw: handle)
            let startsPaused = self.startsPaused
            eventQueue.async { [weak self] in
                let handle = safeHandle.raw
                guard let self, generation == self.latestPlaybackGeneration.withLock({ $0 }), handle == self.activeHandle else { return }
                self.activePlaybackGeneration = 0
                self.drainEvents(handle: handle)
                Self.applyPerFileOptions(handle, plan: plan, start: start, speed: speed, enhancement: enhancement, startsPaused: startsPaused)
                self.activePlaybackGeneration = generation
                Self.runCommand(handle, ["loadfile", url.absoluteString, "replace"])
                let paused = Self.readFlag(handle, "pause")
                Task { @MainActor [weak self] in
                    guard let self, self.playbackGeneration == generation else { return }
                    self.isPaused = paused
                    self.updateIdleTimer()
                }
            }
            startProgressTimer()
            updateIdleTimer()
            return
        }
        startNewPlayback(options: initialOptions(plan: plan, start: start, speed: speed, enhancement: enhancement),
                         generation: generation, url: url, layer: layer)
    }
}

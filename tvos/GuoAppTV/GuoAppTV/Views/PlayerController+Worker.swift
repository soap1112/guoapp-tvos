import Foundation
import Libmpv
import UIKit

// MARK: - mpv 事件
/// libmpv 句柄的 Sendable 包装，用于把句柄交给事件队列。
/// libmpv 客户端 API 自身线程安全（mpv client.h："the client API is generally
/// fully thread-safe"）；唯一要求单线程调用的 mpv_wait_event 只在串行的
/// eventQueue 上调用，因此这里的 @unchecked Sendable 有库的线程安全保证兜底。
struct MpvHandle: @unchecked Sendable {
    let raw: OpaquePointer
}

struct MpvContextPointer: @unchecked Sendable {
    let raw: UnsafeMutablePointer<MpvWakeupContext>
}

private struct MpvSnapshot: Sendable {
    let progress: PlaybackProgress
    let paused: Bool
    let cacheSpeed: Int64
    let pausedForCache: Bool
    let videoCodec: String
    let hwdec: String
    let audioCodec: String
}

/// wakeup 回调的上下文：弱持有控制器，随句柄一起释放。
/// 回调在任意线程触发，只能通过它拿到控制器与句柄，不能碰 @MainActor 状态。
final class MpvWakeupContext: @unchecked Sendable {
    weak var controller: PlayerController?
    let handle: MpvHandle
    let eventQueue: DispatchQueue

    init(controller: PlayerController, handle: MpvHandle, eventQueue: DispatchQueue) {
        self.controller = controller
        self.handle = handle
        self.eventQueue = eventQueue
    }
}

/// mpv 的 wakeup 回调。mpv 在自己的 core 线程上调用它，所以必须是非隔离的顶层函数：
/// 若写成 @MainActor 方法里的闭包，Swift 6 会把闭包推断为主线程隔离并在入口插入
/// 运行时检查，mpv 一调就崩（EXC_BREAKPOINT，dispatch_assert_queue 失败）。
/// 这里只把排空事件的工作转交给串行的 eventQueue，不碰任何 @MainActor 状态。
func mpvWakeup(_ rawContext: UnsafeMutableRawPointer?) {
    guard let rawContext else { return }
    let context = rawContext.assumingMemoryBound(to: MpvWakeupContext.self).pointee
    context.eventQueue.async { [context] in
        context.controller?.drainEvents(handle: context.handle.raw)
    }
}


extension PlayerController {
    // MARK: - mpv 事件泵（事件队列线程，不碰 @MainActor 状态）

    /// 排空挂起的 mpv 事件；只处理播完 / 失败，其余忽略。
    /// wait_event 超时 0 = 立即返回，不阻塞。
    nonisolated func drainEvents(handle: OpaquePointer) {
        guard handle == activeHandle else { return }
        let generation = activePlaybackGeneration
        while true {
            guard let event = mpv_wait_event(handle, 0) else { return }
            let eventId = event.pointee.event_id
            if eventId == MPV_EVENT_NONE || eventId == MPV_EVENT_SHUTDOWN { return }
            if eventId == MPV_EVENT_VIDEO_RECONFIG {
                guard generation != 0 else { continue }
                Task { @MainActor [weak self] in
                    guard let self, self.playbackGeneration == generation else { return }
                    self.videoReconfigured()
                }
            }
            if eventId == MPV_EVENT_PLAYBACK_RESTART {
                guard generation != 0 else { continue }
                Task { @MainActor [weak self] in
                    guard let self, self.playbackGeneration == generation else { return }
                    self.refreshProgress()
                }
            }
            if eventId == MPV_EVENT_END_FILE {
                handleEndFileEvent(data: event.pointee.data, generation: generation)
            }
        }
    }

    private nonisolated func handleEndFileEvent(
        data: UnsafeMutableRawPointer?,
        generation: Int
    ) {
        guard generation != 0, let data else { return }
        let endFile = data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
        if endFile.reason == MPV_END_FILE_REASON_EOF {
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == generation else { return }
                self.onEnded?()
            }
            return
        }
        guard endFile.reason == MPV_END_FILE_REASON_ERROR else { return }
        let message = String(cString: mpv_error_string(endFile.error))
        Task { @MainActor [weak self] in
            guard let self, self.playbackGeneration == generation else { return }
            self.lastError = message
            self.onFailed?()
        }
    }
}

extension PlayerController {
    // MARK: - 进度与诊断

    func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
    }

    private func tick() {
        guard let handle = mpv else { return }
        let safeHandle = MpvHandle(raw: handle)
        let generation = playbackGeneration
        let wantsDiagnostics = showsDiagnostics
        eventQueue.async { [weak self] in
            guard let self, self.activeHandle == safeHandle.raw else { return }
            let snapshot = Self.readSnapshot(safeHandle.raw, diagnostics: wantsDiagnostics)
            Task { @MainActor [weak self] in
                guard let self, self.playbackGeneration == generation else { return }
                self.applySnapshot(snapshot, generation: generation)
            }
        }
    }

    private func applySnapshot(_ snapshot: MpvSnapshot, generation: Int) {
        guard playbackGeneration == generation else { return }
        if snapshot.paused != isPaused { isPaused = snapshot.paused; updateIdleTimer() }
        if snapshot.paused && progress.duration > 0 && !showsDiagnostics { return }
        updateProgress(snapshot.progress, notify: true)
        danmaku.tick(
            positionMs: Int(progress.position * 1000),
            durationMs: Int(max(0, progress.duration) * 1000)
        )
        if snapshot.cacheSpeed != progressModel.cacheSpeedBytesPerSec {
            progressModel.cacheSpeedBytesPerSec = snapshot.cacheSpeed
        }
        if showsDiagnostics { updateDebugInfo(snapshot: snapshot) }
    }

    private func refreshProgress() { tick() }

    func updateProgress(_ snapshot: PlaybackProgress, notify: Bool) {
        let buffering = snapshot.duration <= 0
        if buffering != isBuffering { isBuffering = buffering }
        if snapshot.duration > 0 { lastValidProgress = snapshot }
        else if lastValidProgress.duration > 0 { return }
        guard snapshot != progressModel.progress else { return }
        progressModel.progress = snapshot
        if notify { onProgress?(snapshot) }
    }

    /// 每秒刷新诊断面板：状态、编码、硬解、解密、播放地址。
    private func updateDebugInfo(snapshot: MpvSnapshot) {
        var lines: [String] = []
        let state = snapshot.paused ? "已暂停" : (snapshot.pausedForCache ? "缓冲中" : "播放中")
        lines.append("状态: \(state)")
        lines.append("视频: \(snapshot.videoCodec.orDash) 硬解: \(snapshot.hwdec.orDash)")
        lines.append("音频: \(snapshot.audioCodec.orDash)")
        lines.append("进度: \(Int(progress.position)) / \(Int(progress.duration)) 秒")
        lines.append("解密: \(hasDecryptionKey ? "有" : "无")")
        if let url = currentURL {
            lines.append("地址: \(url.host ?? "-")\(url.path)")
        }
        if !lastError.isEmpty {
            lines.append("错误: \(lastError)")
        }
        let message = lines.joined(separator: "\n")
        if message != debugInfo { debugInfo = message }
    }

    // MARK: - 后台 / 前台

    func installBackgroundObservers() {
        guard !backgroundObserversInstalled else { return }
        backgroundObserversInstalled = true
        let center = NotificationCenter.default
        backgroundObservers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.enterBackground() }
        })
        backgroundObservers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.enterForeground() }
        })
    }

    /// 切后台时暂停并停掉视频输出；切回前台时恢复输出并续播（防回前台黑屏）。
    private func enterBackground() {
        isAppActive.withLock { $0 = false }; guard !inBackground else { return }
        inBackground = true
        guard mpv != nil else { return }
        wasPlayingBeforeBackground = !isPaused
        setFlag("pause", true); overlay.setPaused(true)
        UIApplication.shared.isIdleTimerDisabled = false
        command(["set", "vid", "no"])
    }

    private func enterForeground() {
        isAppActive.withLock { $0 = true }; guard inBackground else { return }
        inBackground = false
        guard mpv != nil else { return }
        command(["set", "vid", "auto"])
        if wasPlayingBeforeBackground {
            isPaused = false
            setFlag("pause", false)
        }
        overlay.setPaused(isPaused)
        updateIdleTimer()
    }

    // MARK: - mpv 属性读写

    func command(_ args: [String]) {
        guard let handle = mpv else { return }
        let safeHandle = MpvHandle(raw: handle)
        eventQueue.async { [weak self] in guard let self, self.activeHandle == safeHandle.raw else { return }; Self.runCommand(safeHandle.raw, args) }
    }

    nonisolated static func runCommand(_ handle: OpaquePointer, _ args: [String]) {
        // 逐个追加：strdup 返回可变指针，append 的参数类型触发单值隐式转换；
        // 用 map 时闭包返回值类型推断不到不可变指针，编译报错。
        var cArgs: [UnsafePointer<CChar>?] = []
        cArgs.reserveCapacity(args.count + 1)
        for arg in args {
            cArgs.append(strdup(arg))
        }
        cArgs.append(nil)
        cArgs.withUnsafeMutableBufferPointer { buffer in
            _ = mpv_command(handle, buffer.baseAddress)
        }
        for pointer in cArgs {
            if let pointer {
                free(UnsafeMutablePointer(mutating: pointer))
            }
        }
    }

    nonisolated static func readDouble(_ handle: OpaquePointer, _ name: String) -> Double {
        var value = Double(0)
        let status = mpv_get_property(handle, name, MPV_FORMAT_DOUBLE, &value)
        return status >= 0 ? value : 0
    }

    nonisolated static func readInt64(_ handle: OpaquePointer, _ name: String) -> Int64 {
        var value = Int64(0)
        let status = mpv_get_property(handle, name, MPV_FORMAT_INT64, &value)
        return status >= 0 ? value : 0
    }

    nonisolated static func readFlag(_ handle: OpaquePointer, _ name: String) -> Bool {
        var value: Int32 = 0
        let status = mpv_get_property(handle, name, MPV_FORMAT_FLAG, &value)
        return status >= 0 && value != 0
    }

    func setFlag(_ name: String, _ value: Bool) {
        guard let handle = mpv else { return }
        let safeHandle = MpvHandle(raw: handle)
        eventQueue.async { [weak self] in guard let self, self.activeHandle == safeHandle.raw else { return }; Self.writeFlag(safeHandle.raw, name, value) }
    }

    nonisolated static func writeFlag(_ handle: OpaquePointer, _ name: String, _ value: Bool) {
        var flag: Int32 = value ? 1 : 0
        _ = mpv_set_property(handle, name, MPV_FORMAT_FLAG, &flag)
    }

    private nonisolated static func readString(_ handle: OpaquePointer, _ name: String) -> String {
        guard let cString = mpv_get_property_string(handle, name) else { return "" }
        defer { mpv_free(cString) }
        return String(cString: cString)
    }

    private nonisolated static func readSnapshot(_ handle: OpaquePointer, diagnostics: Bool) -> MpvSnapshot {
        let position = readDouble(handle, "time-pos")
        let duration = readDouble(handle, "duration")
        return MpvSnapshot(
            progress: PlaybackProgress(
                position: position.isFinite ? position : 0,
                duration: duration.isFinite ? duration : 0
            ),
            paused: readFlag(handle, "pause"),
            cacheSpeed: duration <= 0 ? max(0, readInt64(handle, "cache-speed")) : 0,
            pausedForCache: diagnostics && readFlag(handle, "paused-for-cache"),
            videoCodec: diagnostics ? readString(handle, "video-codec") : "",
            hwdec: diagnostics ? readString(handle, "hwdec-current") : "",
            audioCodec: diagnostics ? readString(handle, "audio-codec") : ""
        )
    }
}

private extension String {
    var orDash: String { isEmpty ? "-" : self }
}

extension PlayerController {
    // MARK: - 播放初始化与句柄生命周期

    nonisolated static func lavfOptions(for plan: PlaybackPlan) -> [String] {
        var options = [
            "seg_max_retry=3",
            "strict=experimental",
            "allowed_extensions=ALL",
            plan.local
                ? "protocol_whitelist=[file,crypto,data]"
                : "protocol_whitelist=[http,https,tcp,tls,crypto,data,file]",
        ]
        if !plan.decryptionKey.isEmpty {
            options.append("decryption_key=\(plan.decryptionKey)")
        }
        return options
    }

    nonisolated static func applyPerFileOptions(_ handle: OpaquePointer, plan: PlaybackPlan, start: Double, speed: Double, enhancement: Bool, startsPaused: Bool) {
        _ = mpv_set_option_string(handle, "demuxer-lavf-o", lavfOptions(for: plan).joined(separator: ","))
        let fields = (!plan.local && !plan.headers.isEmpty)
            ? plan.headers.map { "\($0.key): \($0.value)" }.joined(separator: ",")
            : ""
        _ = mpv_set_option_string(handle, "http-header-fields", fields)
        _ = mpv_set_option_string(handle, "start", "\(start)")
        var speedValue = speed
        _ = mpv_set_property(handle, "speed", MPV_FORMAT_DOUBLE, &speedValue)
        writeFlag(handle, "pause", startsPaused)
        applyEnhancement(handle, enabled: enhancement, runtime: true)
    }

    nonisolated static func enhancementOptions(enabled: Bool) -> [String: String] {
        let path = enabled ? (Bundle.main.path(forResource: "FSRCNNX_x2_8-0-4-1", ofType: "glsl") ?? "") : ""
        let useShader = enabled && !path.isEmpty
        return [
            "glsl-shaders": path,
            "fbo-format": useShader ? "rgba16f" : "auto",
            "scale": useShader ? "spline36" : "bilinear",
            "dscale": useShader ? "mitchell" : "bilinear",
            "cscale": "bilinear",
            "dither-depth": useShader ? "auto" : "no"
        ]
    }

    nonisolated static func applyEnhancement(_ handle: OpaquePointer, enabled: Bool, runtime: Bool) {
        for (name, value) in enhancementOptions(enabled: enabled) {
            if runtime {
                _ = mpv_set_property_string(handle, name, value)
            } else {
                _ = mpv_set_option_string(handle, name, value)
            }
        }
    }

    func initialOptions(plan: PlaybackPlan, start: Double, speed: Double, enhancement: Bool) -> [String: String] {
        var options: [String: String] = [
            "vo": "gpu-next", "gpu-api": "vulkan", "gpu-context": "moltenvk",
            "hwdec": "videotoolbox", "demuxer-max-bytes": "24MiB",
            "demuxer-max-back-bytes": "8MiB", "subs-match-os-language": "yes",
            "subs-fallback": "yes", "video-rotate": "no",
            "demuxer-lavf-o": Self.lavfOptions(for: plan).joined(separator: ","), "network-timeout": "20"
        ]
        if start > 0 { options["start"] = "\(start)" }
        if speed != 1.0 { options["speed"] = "\(speed)" }
        if !plan.local, !plan.headers.isEmpty {
            options["http-header-fields"] = plan.headers.map { "\($0.key): \($0.value)" }.joined(separator: ",")
        }
        if startsPaused { options["pause"] = "yes" }
        options.merge(Self.enhancementOptions(enabled: enhancement), uniquingKeysWith: { _, new in new })
        options.merge(framing?(nil) ?? [:], uniquingKeysWith: { _, new in new })
        return options
    }

    func startNewPlayback(options: [String: String], generation: Int, url: URL, layer: CAMetalLayer) {
        let windowID = Int64(Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque()))
        eventQueue.async { [weak self] in
            guard let self, generation == self.latestPlaybackGeneration.withLock({ $0 }) else { return }
            Self.initializeMpv(controller: self, windowID: windowID, options: options, generation: generation, url: url)
        }
        updateIdleTimer()
    }

    private nonisolated static func initializeMpv(controller: PlayerController, windowID: Int64,
                                                  options: [String: String], generation: Int, url: URL) {
        controller.terminateStaleHandle()
        guard let handle = mpv_create() else {
            controller.reportInitializationFailure("创建播放器失败", generation: generation)
            return
        }
        var wid = windowID
        _ = mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &wid)
        for (name, value) in options { _ = mpv_set_option_string(handle, name, value) }
        _ = mpv_request_log_messages(handle, "no")
        let status = mpv_initialize(handle)
        guard status >= 0 else {
            let message = "初始化失败: \(String(cString: mpv_error_string(status)))"
            mpv_terminate_destroy(handle)
            controller.reportInitializationFailure(message, generation: generation)
            return
        }
        guard generation == controller.latestPlaybackGeneration.withLock({ $0 }), controller.isAppActive.withLock({ $0 }) else { mpv_terminate_destroy(handle); return }
        controller.installInitializedMpv(handle, generation: generation, url: url)
    }

    private nonisolated func installInitializedMpv(_ handle: OpaquePointer, generation: Int, url: URL) {
        let contextPointer = UnsafeMutablePointer<MpvWakeupContext>.allocate(capacity: 1)
        contextPointer.initialize(to: MpvWakeupContext(
            controller: self, handle: MpvHandle(raw: handle), eventQueue: eventQueue
        ))
        activeHandle = handle
        activeWakeupContext = contextPointer
        activePlaybackGeneration = generation
        mpv_set_wakeup_callback(handle, mpvWakeup, contextPointer)
        Self.runCommand(handle, ["loadfile", url.absoluteString, "replace"])
        let safeHandle = MpvHandle(raw: handle)
        let safeContext = MpvContextPointer(raw: contextPointer)
        Task { @MainActor [weak self] in
            guard let self, self.playbackGeneration == generation else {
                self?.discardInitializedMpv(safeHandle, context: safeContext, generation: generation)
                return
            }
            self.mpv = safeHandle.raw
            self.wakeupContext = safeContext.raw
            self.startProgressTimer()
            self.updateIdleTimer()
        }
    }

    private func discardInitializedMpv(_ handle: MpvHandle, context: MpvContextPointer, generation: Int) {
        eventQueue.async { [weak self] in
            guard let self,
                  self.activePlaybackGeneration == generation,
                  self.activeHandle == handle.raw,
                  self.activeWakeupContext == context.raw else { return }
            self.activeHandle = nil
            self.activeWakeupContext = nil
            self.activePlaybackGeneration = 0
            mpv_set_wakeup_callback(handle.raw, nil, nil)
            mpv_terminate_destroy(handle.raw)
            context.raw.deinitialize(count: 1)
            context.raw.deallocate()
        }
    }

    private nonisolated func terminateStaleHandle() {
        guard let handle = activeHandle else { return }
        activeHandle = nil
        activePlaybackGeneration = 0
        mpv_set_wakeup_callback(handle, nil, nil)
        mpv_terminate_destroy(handle)
        if let context = activeWakeupContext {
            activeWakeupContext = nil
            context.deinitialize(count: 1)
            context.deallocate()
        }
    }

    private nonisolated func reportInitializationFailure(_ message: String, generation: Int) {
        Task { @MainActor [weak self] in
            guard let self, self.playbackGeneration == generation else { return }
            self.debugInfo = message
            self.onFailed?()
        }
    }

    func destroyMpv() {
        progressTimer?.invalidate()
        progressTimer = nil
        UIApplication.shared.isIdleTimerDisabled = false
        guard let handle = mpv else { return }
        mpv = nil
        let surface = self.surface
        let contextPointer = wakeupContext
        let safeHandle = MpvHandle(raw: handle)
        let safeContext = contextPointer.map(MpvContextPointer.init(raw:))
        wakeupContext = nil
        eventQueue.async { [self, surface, safeContext] in
            let handle = safeHandle.raw
            guard activeHandle == handle, activeWakeupContext == safeContext?.raw else { return }
            activeHandle = nil
            activeWakeupContext = nil
            activePlaybackGeneration = 0
            mpv_set_wakeup_callback(handle, nil, nil)
            mpv_terminate_destroy(handle)
            DispatchQueue.main.async { _ = surface }
            if let contextPointer = safeContext?.raw {
                contextPointer.deinitialize(count: 1)
                contextPointer.deallocate()
            }
        }
    }
}


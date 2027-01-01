import Libmpv
import QuartzCore
import SwiftUI
import UIKit
final class DanmakuOverlayView: UIView {
    private static let font = UIFont.systemFont(ofSize: 30, weight: .semibold)
    private static let maxLabelWidth: CGFloat = 1200
    private static let laneHeight: CGFloat = 44
    private static let topInset: CGFloat = 20

    private static let defaultMaxLines = 6

    private static var configuredMaxLines: Int {
        let saved = UserDefaults.standard.object(forKey: "danmakuMaxLines") as? Int
        return max(1, saved ?? defaultMaxLines)
    }

    private let configuredMaxLines = DanmakuOverlayView.configuredMaxLines
    private var layout = DanmakuLayout(lanes: DanmakuOverlayView.configuredMaxLines)
    private var wakeTask: Task<Void, Never>?
    private var isPaused = false, pauseStartedAt: CFTimeInterval = 0, pausedDuration: CFTimeInterval = 0
    private var labelPool: [UILabel] = []

    func clear() {
        wakeTask?.cancel(); wakeTask = nil; layout.clear()
        subviews.compactMap { $0 as? UILabel }.forEach { recycle($0) }
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        wakeTask?.cancel(); wakeTask = nil
        if paused {
            pauseStartedAt = CACurrentMediaTime()
            layer.speed = 0; layer.timeOffset = layer.convertTime(pauseStartedAt, from: nil)
        } else {
            let pausedTime = layer.timeOffset
            layer.speed = 1; layer.timeOffset = 0; layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
            pausedDuration += CACurrentMediaTime() - pauseStartedAt
            scheduleWake()
        }
    }

    func emit(texts: [String]) {
        guard !isPaused, bounds.width > 0, !texts.isEmpty else { return }
        layout.setLanes(configuredMaxLines)
        layout.screenWidth = Double(bounds.width)
        let placements = layout.submit(texts, now: logicalTime, text: { $0 }) { text in
            let measured = ceil((text as NSString).size(withAttributes: [.font: Self.font]).width)
            return Double(min(measured, Self.maxLabelWidth))
        }
        show(placements)
    }

    private func show(_ placements: [DanmakuLayout.Placement]) {
        for placement in placements {
            let label = labelPool.popLast() ?? UILabel()
            label.text = placement.text
            label.font = Self.font
            label.textColor = .white
            label.shadowColor = .black
            label.shadowOffset = CGSize(width: 1, height: 1)
            label.lineBreakMode = .byTruncatingTail
            let width = CGFloat(placement.width)
            let y = CGFloat(placement.lane) * Self.laneHeight + Self.topInset
            label.frame = CGRect(x: bounds.width, y: y, width: width, height: 40)
            addSubview(label)
            let duration = layout.duration(width: placement.width)
            UIView.animate(withDuration: duration, delay: 0, options: .curveLinear) {
                label.frame.origin.x = -width
            } completion: { [weak self] finished in
                if finished { self?.recycle(label) }
            }
        }
        scheduleWake()
    }

    private func scheduleWake() {
        wakeTask?.cancel(); wakeTask = nil
        guard !isPaused, let wake = layout.nextWake else { return }
        let delay = max(0.05, wake - logicalTime)
        wakeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.show(self.layout.drain(now: self.logicalTime))
        }
    }

    private var logicalTime: CFTimeInterval { CACurrentMediaTime() - pausedDuration }

    private func recycle(_ label: UILabel) {
        label.layer.removeAllAnimations()
        label.removeFromSuperview()
        label.text = nil
        if labelPool.count < 32, !labelPool.contains(where: { $0 === label }) { labelPool.append(label) }
    }
}

@MainActor
final class DanmakuEngine {
    private weak var overlay: DanmakuOverlayView?
    private var plan: PlaybackPlan?
    private var scheduler = DanmakuScheduler(isEnabled: true)
    private var page: DanmakuPage?
    private var fetching = false
    private var fetchGeneration = 0

    func attach(_ overlay: DanmakuOverlayView) {
        self.overlay = overlay
    }

    func configure(plan: PlaybackPlan, enabled: Bool) {
        self.plan = plan
        scheduler = DanmakuScheduler(isEnabled: enabled)
        page = nil
        fetching = false
        fetchGeneration += 1
    }

    func setEnabled(_ enabled: Bool) {
        scheduler.setEnabled(enabled)
        if !enabled { overlay?.clear() }
    }

    func reset() {
        plan = nil
        page = nil
        scheduler.reset()
        fetching = false
        fetchGeneration += 1
    }

    func tick(positionMs: Int, durationMs: Int) {
        guard scheduler.isEnabled, let plan else { return }
        let endMs = durationMs > positionMs ? durationMs : positionMs + 60_000
        if scheduler.needsPage(positionMs: positionMs, page: page.map { ($0.startMs, $0.nextMs) }) {
            fetchPage(from: positionMs, end: endMs, plan: plan)
        }
        guard let page else { return }
        let due = scheduler.due(page.items, positionMs: positionMs, id: \.id, timeMs: \.timeMs)
        overlay?.emit(texts: due.map(\.text))
    }

    private func fetchPage(from positionMs: Int, end endMs: Int, plan: PlaybackPlan) {
        guard !fetching else { return }
        fetching = true
        let generation = fetchGeneration
        Task {
            defer { if generation == fetchGeneration { fetching = false } }
            if let result = try? await CoreClient.shared.danmaku(
                plan: plan, startMs: positionMs, durationMs: endMs
            ), generation == fetchGeneration {
                page = result
            }
        }
    }
}

struct PlayerView: View {
    @StateObject private var ownedSession: PlaybackSession
    private let externalSession: PlaybackSession?

    init(drama: Drama, episodes: [Episode], startIndex: Int, startPosition: Double, store: Store) {
        _ownedSession = StateObject(wrappedValue: PlaybackSession(
            drama: drama,
            episodes: episodes,
            startIndex: startIndex,
            startPosition: startPosition,
            store: store,
            controller: PlayerController()
        ))
        externalSession = nil
    }

    init(session: PlaybackSession) {
        _ownedSession = StateObject(wrappedValue: session)
        externalSession = session
    }

    var body: some View {
        let active = externalSession ?? ownedSession
        PlayerScreen(session: active, controller: active.controller, stopsOnDisappear: externalSession == nil)
    }
}

private struct PlayerScreen: View {
    @ObservedObject var session: PlaybackSession
    @ObservedObject var controller: PlayerController
    var stopsOnDisappear = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("playbackDiagnostics") private var diagnosticsEnabled = false
    @AppStorage("playbackSpeed") private var playbackSpeed = 1.0
    @AppStorage("danmakuEnabled") private var danmakuEnabled = true

    @StateObject private var controls = PlayerControlsState()
    @FocusState private var focus: PlayerFocus?
    @State private var activeSheet: PlayerSheet?
    @State private var seekHint: String?
    @State private var seekHintSeq = 0
    @State private var focusRecoveryAttempts = 0
    @State private var isForcingFocusRecovery = false
    @State private var focusRecoveryTask: Task<Void, Never>?
    @State private var focusRecoveryGeneration = 0

    private static let pinsControls = UserDefaults.standard.bool(forKey: "GUOAppShowControls")

    private static let speedOptions = [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 2.0, 3.0]

    private var drama: Drama { session.drama }
    private var episodes: [Episode] { session.episodes }

    var body: some View {
        ZStack {
            PlayerHostView(controller: controller)
                .ignoresSafeArea()
                .accessibilityIdentifier("player.surface")
                .focusable(!controls.visible && session.error == nil)
                .focused($focus, equals: .surface)
                .onAppear { focus = controls.visible ? .scrubber : .surface }
                .onMoveCommand { direction in
                    switch direction {
                    case .left: seek(by: -10)
                    case .right: seek(by: 10)
                    default: revealControls()
                    }
                }
                .onTapGesture { togglePause() }
            if session.plan == nil && session.error == nil {
                TVLoadingView("正在解析播放地址…")
                    .background(Color.black.opacity(0.58))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            if controller.isBuffering && session.error == nil && session.plan != nil {
                PlayerBufferingOverlay(progressModel: controller.progressModel)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            if controls.visible && session.error == nil {
                PlayerControlsOverlay(
                    title: drama.title,
                    subtitle: episodeSubtitle,
                    progressModel: controller.progressModel,
                    seekHint: seekHint,
                    isPaused: controller.isPaused,
                    speed: playbackSpeed,
                    danmakuOn: danmakuEnabled,
                    showsEpisodes: episodes.count > 1,
                    focus: $focus,
                    onSeek: seek(by:),
                    onTogglePause: togglePause,
                    onToggleDanmaku: toggleDanmaku,
                    onPreviousEpisode: session.currentIndex > 0 ? {
                        session.playEpisode(at: session.currentIndex - 1)
                    } : nil,
                    onNextEpisode: session.currentIndex + 1 < episodes.count ? {
                        session.playEpisode(at: session.currentIndex + 1)
                    } : nil,
                    onOpen: openSheet
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("player.controls")
                .transition(.opacity)
                .task(id: seekHintSeq) {
                    guard let seekHint else { return }
                    try? await Task.sleep(for: .seconds(0.9))
                    guard !Task.isCancelled, self.seekHint == seekHint else { return }
                    self.seekHint = nil
                }
            }
            if diagnosticsEnabled && !controller.debugInfo.isEmpty && session.plan != nil {
                    Text(controller.debugInfo)
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.leading)
                        .padding(16)
                        .background(Color.black.opacity(0.65))
                        .cornerRadius(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(48)
                        .allowsHitTesting(false)
            }
            if let error = session.error {
                VStack(spacing: 28) {
                    TVStatusView(
                        icon: "exclamationmark.triangle.fill",
                        title: "播放失败",
                        message: UserFacingError.message(for: error),
                        expands: false
                    )
                    HStack(spacing: 20) {
                        TVPrimaryButton(title: "重试", icon: "arrow.clockwise") {
                            session.retry()
                        }
                        TVSecondaryButton(title: "返回", icon: "chevron.left") {
                            dismiss()
                        }
                    }
                }
                .padding(60)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TVTheme.background.ignoresSafeArea())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: controls.visible)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: session.plan == nil)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: controller.isBuffering)
        .onPlayPauseCommand { togglePause() }
        .background(PlayerMenuCommandBridge(isEnabled: activeSheet == nil, onMenu: handleExitCommand))
        .sheet(item: $activeSheet, onDismiss: {
            revealControls()
            DispatchQueue.main.async { restoreFocus(forControlsVisible: true, force: true) }
        }) { sheet in
            playerSheet(sheet)
        }
        .task {
            controller.showsDiagnostics = diagnosticsEnabled
            session.onReachedEnd = { dismiss() }
            session.start()
            if Self.pinsControls { revealControls() }
            if let delay = Int(UserDefaults.standard.string(forKey: "GUOAppToggleDanmakuAfter") ?? "") {
                try? await Task.sleep(for: .seconds(delay))
                if !Task.isCancelled { toggleDanmaku() }
            }
        }
        .onChange(of: controls.visible) { visible in
            restoreFocus(forControlsVisible: visible, force: true)
        }
        .onChange(of: focus) { newFocus in
            if newFocus == nil {
                guard !isForcingFocusRecovery, focusRecoveryAttempts < 2 else { return }
                restoreFocus(forControlsVisible: controls.visible, force: false)
                return
            }
            if isFocusAligned(newFocus, controlsVisible: controls.visible) {
                focusRecoveryTask?.cancel()
                focusRecoveryTask = nil
                isForcingFocusRecovery = false
                focusRecoveryAttempts = 0
            }
            if controls.visible { revealControls() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .inactive || phase == .background {
                session.saveProgress(reportToCloud: true)
            }
            if phase == .active, !isFocusAligned(focus, controlsVisible: controls.visible) {
                restoreFocus(forControlsVisible: controls.visible, force: true)
            }
        }
        .onChange(of: controller.isPaused) { _ in
            if controls.visible { revealControls() }
        }
        .onChange(of: session.error) { value in
            if value != nil {
                controls.hide()
            } else {
                restoreFocus(forControlsVisible: controls.visible, force: true)
            }
        }
        .onChange(of: diagnosticsEnabled) { enabled in
            controller.showsDiagnostics = enabled
        }
        .onChange(of: playbackSpeed) { speed in
            controller.setSpeed(speed)
        }
        .onChange(of: danmakuEnabled) { enabled in
            controller.setDanmakuEnabled(session.allowsDanmaku && enabled)
        }
        .onDisappear {
            focusRecoveryTask?.cancel()
            focusRecoveryTask = nil
            isForcingFocusRecovery = false
            if ProcessInfo.processInfo.arguments.contains("-MeasureTV") {
                TVPlaybackMeasurement.exited = true
            }
            if stopsOnDisappear { session.stop() }
        }
    }

    private var episodeSubtitle: String {
        guard episodes.indices.contains(session.currentIndex) else { return "" }
        return "第 \(episodes[session.currentIndex].number) 集 · 共 \(episodes.count) 集"
    }

    private func revealControls() {
        guard session.error == nil else { return }
        controls.show(autoHide: !Self.pinsControls && !controller.isPaused && activeSheet == nil)
    }
    private func handleExitCommand() {
        guard activeSheet == nil else { return }
        if controls.visible && session.error == nil {
            controls.hide()
        } else {
            dismiss()
        }
    }
    private func isFocusAligned(_ current: PlayerFocus?, controlsVisible: Bool) -> Bool {
        guard let current else { return false }
        return controlsVisible ? current != .surface : current == .surface
    }

    private func restoreFocus(forControlsVisible visible: Bool, force: Bool) {
        guard scenePhase == .active, activeSheet == nil, session.error == nil, controls.visible == visible else { return }
        let target: PlayerFocus = visible ? .scrubber : .surface
        if force { focusRecoveryAttempts = 0 }
        isForcingFocusRecovery = force
        focusRecoveryGeneration += 1
        let generation = focusRecoveryGeneration
        focusRecoveryTask?.cancel()
        focusRecoveryTask = Task { @MainActor in
            defer {
                if generation == focusRecoveryGeneration {
                    isForcingFocusRecovery = false
                    focusRecoveryTask = nil
                }
            }
            if !force {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard !Task.isCancelled, scenePhase == .active, activeSheet == nil,
                  session.error == nil, controls.visible == visible else { return }
            if !isFocusAligned(focus, controlsVisible: visible) {
                if !force { focusRecoveryAttempts += 1 }
                focus = target
            }
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled, scenePhase == .active, activeSheet == nil,
                  session.error == nil, controls.visible == visible else { return }
            if isFocusAligned(focus, controlsVisible: visible) {
                focusRecoveryAttempts = 0
            } else if focusRecoveryAttempts < 2 {
                focusRecoveryAttempts += 1
                focus = target
                if force {
                    try? await Task.sleep(for: .milliseconds(480))
                    guard !Task.isCancelled, generation == focusRecoveryGeneration,
                          scenePhase == .active, activeSheet == nil,
                          session.error == nil, controls.visible == visible else { return }
                    if !isFocusAligned(focus, controlsVisible: visible), focusRecoveryAttempts < 2 {
                        focusRecoveryAttempts += 1
                        focus = target
                    }
                }
            }
        }
    }
    private func togglePause() {
        controller.togglePause()
        revealControls()
    }
    private func seek(by seconds: Double) {
        controller.seek(by: seconds)
        seekHint = seconds < 0 ? "−10s" : "+10s"
        seekHintSeq += 1
        revealControls()
    }
    private func toggleDanmaku() {
        danmakuEnabled.toggle()
        revealControls()
    }
    private func openSheet(_ sheet: PlayerSheet) {
        activeSheet = sheet
        controls.show(autoHide: false)
    }

    @ViewBuilder
    private func playerSheet(_ sheet: PlayerSheet) -> some View {
        switch sheet {
        case .speed:
            TVOptionSheet(
                title: "播放倍速",
                options: Self.speedOptions.map { TVOption(value: $0, label: String(format: "%.2fx", $0)) },
                selection: $playbackSpeed
            )
            .accessibilityIdentifier("player.speedSheet")
        case .episodes:
            PlayerEpisodeSheet(
                episodes: episodes,
                currentIndex: session.currentIndex,
                progress: episodeProgress,
                onSelect: session.playEpisode(at:)
            )
            .accessibilityIdentifier("player.episodesSheet")
        }
    }
    private func episodeProgress(_ episode: Episode) -> Double? {
        session.episodeProgress(episode)
    }
}

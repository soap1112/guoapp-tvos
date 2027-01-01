import SwiftUI

// 播放控件（Apple TV 系统播放器风格）：标题、按钮行（倍速 / 弹幕 / 选集）、进度条与时间。
// 「弹幕」按一下就开 / 关，与「我的」里的弹幕开关是同一个设置，下次播放沿用。
// 画面始终按 mpv 默认的等比适应显示（原「画面：适应 / 填充 / 拉伸」已按 owner 要求删除）。
// 只是画在 mpv 画面上的一层界面：播放、解析、预取、缓存逻辑都在 PlayerController / PlayerView，
// 这里不碰。遥控器：控件隐藏时点按 = 暂停 / 播放，← → = 快退 / 快进 10 秒，↑ ↓ = 调出控件；
// 控件显示时 ↑ 到按钮行、↓ 回进度条，Menu 先收起控件、再按退出播放。

// MARK: - 焦点与弹窗

struct PlaybackProgress: Equatable, Sendable {
    var position: Double
    var duration: Double
}

enum PlayerFocus: Hashable {
    case surface, scrubber, playPause, speed, danmaku, previousEpisode, nextEpisode, episodes
}

enum PlayerSheet: String, Identifiable {
    case speed, episodes

    var id: String { rawValue }
}

// MARK: - 显示 / 自动隐藏

/// 控件显示状态：有操作时显示并重新计时，播放中 5 秒无操作自动隐藏；暂停或开着弹窗时不隐藏。
@MainActor
final class PlayerControlsState: ObservableObject {
    @Published private(set) var visible = false

    private static let autoHideDelay: Duration = .seconds(5)
    private var hideTask: Task<Void, Never>?

    func show(autoHide: Bool) {
        if !visible { visible = true }
        hideTask?.cancel()
        hideTask = nil
        guard autoHide else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.autoHideDelay)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        if visible { visible = false }
    }
}

/// 高频进度与缓冲网速：拆出独立 ObservableObject，避免每秒更新触发整棵 PlayerView 重绘。
@MainActor
final class PlaybackProgressModel: ObservableObject {
    @Published var progress = PlaybackProgress(position: 0, duration: 0)
    @Published var cacheSpeedBytesPerSec: Int64 = 0
}

// MARK: - 控件浮层

struct PlayerControlsOverlay: View {
    let title: String
    let subtitle: String
    @ObservedObject var progressModel: PlaybackProgressModel
    let seekHint: String?
    let isPaused: Bool
    let speed: Double
    let danmakuOn: Bool
    let showsEpisodes: Bool
    let focus: FocusState<PlayerFocus?>.Binding
    let onSeek: (Double) -> Void
    let onTogglePause: () -> Void
    let onToggleDanmaku: () -> Void
    let onPreviousEpisode: (() -> Void)?
    let onNextEpisode: (() -> Void)?
    let onOpen: (PlayerSheet) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: PlaybackProgress { progressModel.progress }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer(minLength: 0)
            if let seekHint {
                Text(seekHint)
                    .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(.black.opacity(0.68), in: Capsule())
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            HStack(alignment: .bottom, spacing: 40) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.system(size: TVTheme.TextSize.headline, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: TVTheme.TextSize.body))
                        .foregroundColor(TVTheme.textSecondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 16) {
                    PlayerControlButton(
                        icon: isPaused ? "play.fill" : "pause.fill",
                        title: isPaused ? "继续" : "暂停",
                        isFocused: focus.wrappedValue == .playPause,
                        action: onTogglePause
                    )
                    .focused(focus, equals: .playPause)
                    .accessibilityIdentifier("player.playPause")
                    PlayerControlButton(
                        icon: "speedometer",
                        title: speedLabel,
                        isFocused: focus.wrappedValue == .speed
                    ) {
                        onOpen(.speed)
                    }
                    .focused(focus, equals: .speed)
                    .accessibilityIdentifier("player.speed")
                    PlayerControlButton(
                        icon: danmakuOn ? "text.bubble.fill" : "text.bubble",
                        title: danmakuOn ? "弹幕 开" : "弹幕 关",
                        dimmed: !danmakuOn,
                        isFocused: focus.wrappedValue == .danmaku,
                        action: onToggleDanmaku
                    )
                    .focused(focus, equals: .danmaku)
                    .accessibilityIdentifier("player.danmaku")
                    if let onPreviousEpisode {
                        PlayerControlButton(
                            icon: "backward.end.fill",
                            title: "上一集",
                            isFocused: focus.wrappedValue == .previousEpisode,
                            action: onPreviousEpisode
                        )
                        .focused(focus, equals: .previousEpisode)
                        .accessibilityIdentifier("player.prevEpisode")
                    }
                    if let onNextEpisode {
                        PlayerControlButton(
                            icon: "forward.end.fill",
                            title: "下一集",
                            isFocused: focus.wrappedValue == .nextEpisode,
                            action: onNextEpisode
                        )
                        .focused(focus, equals: .nextEpisode)
                        .accessibilityIdentifier("player.nextEpisode")
                    }
                    if showsEpisodes {
                        PlayerControlButton(
                            icon: "list.number",
                            title: "选集",
                            isFocused: focus.wrappedValue == .episodes
                        ) {
                            onOpen(.episodes)
                        }
                        .focused(focus, equals: .episodes)
                        .accessibilityIdentifier("player.episodes")
                    }
                }
                .focusSection()
                .layoutPriority(1)
            }
            PlayerScrubber(fraction: fraction, focused: focus.wrappedValue == .scrubber)
                .focusable()
                .focused(focus, equals: .scrubber)
                .onMoveCommand { direction in
                    switch direction {
                    case .left: onSeek(-10)
                    case .right: onSeek(10)
                    case .up: focus.wrappedValue = .speed
                    default: break
                    }
                }
                .onTapGesture { onTogglePause() }
            HStack(spacing: 14) {
                Image(systemName: isPaused ? "pause.fill" : "play.fill")
                Text(tvTimecode(progress.position))
                Spacer()
                Text("-" + tvTimecode(max(0, progress.duration - progress.position)))
            }
            .font(.system(size: TVTheme.TextSize.caption, weight: .medium).monospacedDigit())
            .foregroundColor(TVTheme.textSecondary)
        }
        // 安全区：左右 80、上下 60（tvOS HIG）
        .padding(.horizontal, 80)
        .padding(.bottom, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(alignment: .bottom) {
            LinearGradient(
                colors: [.black.opacity(0.82), .black.opacity(0.32), .clear],
                startPoint: .bottom,
                endPoint: .top
            )
            .frame(height: 360)
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: seekHint)
    }

    private var speedLabel: String {
        let rounded = (speed * 100).rounded() / 100
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded))x"
        }
        let text = String(format: "%.2f", rounded)
        return (text.hasSuffix("0") ? String(text.dropLast()) : text) + "x"
    }

    private var fraction: Double {
        progress.duration > 0 ? min(max(progress.position / progress.duration, 0), 1) : 0
    }
}

/// 进度条：获得焦点时变粗并显示拖动点（← → 每次跳 10 秒）。
private struct PlayerScrubber: View {
    let fraction: Double
    let focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let barHeight: CGFloat = focused ? 12 : 7
            let knob: CGFloat = 26
            ZStack(alignment: .leading) {
                Capsule().fill(TVTheme.textPrimary.opacity(0.28))
                Capsule()
                    .fill(TVTheme.textPrimary)
                    .frame(width: geometry.size.width * fraction)
                Circle()
                    .fill(TVTheme.textPrimary)
                    .frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.5), radius: 6)
                    .offset(x: geometry.size.width * fraction - knob / 2)
                    .opacity(focused ? 1 : 0)
            }
            .frame(height: barHeight)
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : TVTheme.focusAnimation, value: focused)
        }
        .frame(height: 30)
    }
}

/// 按钮行里的胶囊按钮：焦点态白底黑字（与应用内 TVChip 一致）。
/// 焦点态由外部 `PlayerFocus` 单一驱动，避免内外双重 `@FocusState` 不同步或引发瞬态 nil。
private struct PlayerControlButton: View {
    let icon: String
    let title: String
    var dimmed = false
    let isFocused: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: TVTheme.TextSize.body, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 26)
                .padding(.vertical, 14)
                .foregroundColor(isFocused ? TVTheme.ink : (dimmed ? TVTheme.textSecondary : TVTheme.textPrimary))
                .background(Capsule().fill(isFocused ? TVTheme.textPrimary : (dimmed ? TVTheme.surface : TVTheme.surfaceBright)))
        }
        .buttonStyle(TVPressButtonStyle())
        .scaleEffect(isFocused && !reduceMotion ? TVTheme.buttonScale : 1)
        .shadow(color: .black.opacity(isFocused ? 0.5 : 0), radius: isFocused ? 20 : 0, y: isFocused ? 16 : 0)
        .animation(reduceMotion ? nil : TVTheme.focusAnimation, value: isFocused)
    }
}

// MARK: - 选集弹窗

/// 播放中选集：与详情页同一套分段集数网格，默认停在正在看的那集所在分段并聚焦它；选中后由调用方换集。
struct PlayerEpisodeSheet: View {
    let episodes: [Episode]
    let currentIndex: Int
    let progress: (Episode) -> Double?
    let onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            EpisodeNumberGrid(
                episodes: episodes,
                currentEpisode: episodes.indices.contains(currentIndex) ? episodes[currentIndex].number : nil,
                progress: progress,
                columns: 10,
                trailing: "共 \(episodes.count) 集"
            ) { index in
                dismiss()
                onSelect(index)
            }
            // 给焦点放大留出空间
            .padding(24)
        }
        .padding(48)
        .frame(width: 1500, height: 820)
    }
}

struct PlayerBufferingOverlay: View {
    @ObservedObject var progressModel: PlaybackProgressModel

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
            if let speedText = Self.formatSpeed(progressModel.cacheSpeedBytesPerSec) {
                Text(speedText)
                    .font(.system(size: TVTheme.TextSize.caption, weight: .medium).monospacedDigit())
                    .foregroundColor(TVTheme.textSecondary)
            }
        }
    }

    private static func formatSpeed(_ bytesPerSec: Int64) -> String? {
        guard bytesPerSec > 0 else { return nil }
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", Double(bytesPerSec) / 1_048_576)
        }
        return "\(max(1, bytesPerSec / 1024)) KB/s"
    }
}

struct PlayerDiagnosticPanel: View {
    let info: String

    var body: some View {
        Text(info)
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
}

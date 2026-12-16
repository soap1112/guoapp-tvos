import AVFoundation
import SwiftUI

/// 推荐页（YouTube 风格海报墙）：整屏展示推荐短剧网格，零自动预览，
/// 选中任意一部直接全屏播放（按观看记录续播），长按可查看详情或追剧；
/// 顶部提供「换一批」，往下滚动自动多池无限续载。
struct FeedHeroView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("speakDramaTitle") private var speakDramaTitle = true
    @AppStorage("speakDramaLanguage") private var speakDramaLanguage = "zh-CN"

    @StateObject private var feed = FeedModel()
    @StateObject private var launcher = PlaybackLauncher()

    @State private var path: [Drama] = []
    @State private var loadedSource: String?
    @FocusState private var focusedID: String?
    @FocusState private var refreshFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 44), count: 5)

    var body: some View {
        NavigationStack(path: $path) {
            screen
                .navigationDestination(for: Drama.self) { drama in
                    DetailView(drama: drama)
                }
                .navigationDestination(for: ProducerRoute.self) { route in
                    ProducerView(drama: route.drama)
                }
        }
        .playbackLauncher(launcher)
    }

    private var screen: some View {
        ZStack {
            TVTheme.background.ignoresSafeArea()
            switch feed.state {
            case .loading:
                loadingView
            case .empty:
                VStack(spacing: 28) {
                    TVStatusView(icon: "sparkles", title: "暂时没有可播放的短剧", message: "稍后再来看看吧", expands: false)
                    TVPrimaryButton(title: "重试", icon: "arrow.clockwise") {
                        Task { await loadFeed(force: true) }
                    }
                }
            case .failed(let message):
                TVFailureView(message: message) {
                    Task { await loadFeed(force: true) }
                }
            case .loaded:
                gridContent
            }
        }
        .task(id: appState.selectedSource) {
            await loadFeed(force: false)
        }
        .onChange(of: feed.state) { state in
            if state == .loaded { FollowUpdateChecker.shared.checkIfDue(store: store) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .hongguoAccountChanged)) { _ in
            Task { await loadFeed(force: true) }
        }
        .onDisappear { stopSpeaking() }
        .onChange(of: speakDramaTitle) { enabled in
            if !enabled { stopSpeaking() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .tabSelectionChanged)) { note in
            if let index = note.object as? Int, index != KeepAliveTabBarController.feedTabIndex {
                stopSpeaking()
            }
        }
    }

    private var gridContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                header
                LazyVGrid(columns: columns, spacing: 48) {
                    ForEach(feed.dramas) { drama in
                        posterCard(drama)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.bottom, 80)
            }
            .padding(.top, 36)
        }
        .onChange(of: focusedID) { id in
            guard let id, let index = feed.dramas.firstIndex(where: { $0.id == id }) else {
                stopSpeaking()
                return
            }
            scheduleSpeak(feed.dramas[index].title)
            if feed.dramas.count - index <= 10 {
                feed.loadMoreIfNeeded(nearEnd: true)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("为你推荐")
                .font(.system(size: TVTheme.TextSize.title2, weight: .bold))
                .foregroundColor(TVTheme.textPrimary)
            Spacer()
            Button {
                feed.refreshFresh()
            } label: {
                HStack(spacing: 10) {
                    if feed.refreshing {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(feed.refreshing ? "加载中" : "换一批")
                }
                .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
                .foregroundColor(refreshFocused ? TVTheme.ink : TVTheme.textPrimary)
                .background(Capsule().fill(refreshFocused ? TVTheme.textPrimary : TVTheme.surfaceBright))
            }
            .buttonStyle(TVPressButtonStyle())
            .focused($refreshFocused)
            .opacity(feed.refreshing ? 0.6 : 1)
            .scaleEffect(refreshFocused && !reduceMotion ? TVTheme.buttonScale : 1)
            .animation(reduceMotion ? nil : TVTheme.focusAnimation, value: refreshFocused)
        }
        .padding(.horizontal, 80)
    }

    private func posterCard(_ drama: Drama) -> some View {
        let isFocused = focusedID == drama.id
        let isLoading = launcher.loadingDramaID == drama.id
        return Button {
            stopSpeaking()
            launcher.play(drama, store: store)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                TVPosterImage(drama: drama)
                    .overlay {
                        if isLoading {
                            ZStack {
                                Color.black.opacity(0.45)
                                ProgressView()
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
                    .tvFocusEffect(focused: isFocused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius, stroke: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text(drama.title)
                        .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                        .foregroundColor(isFocused ? TVTheme.textPrimary : TVTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let subtitle = subtitle(for: drama) {
                        Text(subtitle)
                            .font(.system(size: TVTheme.TextSize.caption2))
                            .foregroundColor(TVTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focusedID, equals: drama.id)
        .contextMenu {
            Button {
                path.append(drama)
            } label: {
                Label("查看详情与选集", systemImage: "list.bullet")
            }
            Button {
                store.toggleFollow(drama)
            } label: {
                let following = store.isFollowing(drama)
                Label(following ? "取消追剧" : "加入追剧", systemImage: following ? "heart.slash" : "heart")
            }
        }
        .zIndex(isFocused ? 1 : 0)
    }

    private func subtitle(for drama: Drama) -> String? {
        var parts: [String] = []
        if drama.episodes > 0 { parts.append("共 \(drama.episodes) 集") }
        if !drama.category.isEmpty { parts.append(drama.category) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var loadingView: some View {
        VStack(spacing: 20) {
            ProgressView()
            Text("正在加载推荐…")
                .font(.system(size: TVTheme.TextSize.callout))
                .foregroundColor(TVTheme.textSecondary)
        }
    }

    private func loadFeed(force: Bool) async {
        let source = appState.selectedSource
        guard force || loadedSource != source || feed.dramas.isEmpty else { return }
        await feed.load(source: source, force: force || loadedSource != source)
        loadedSource = source
    }

    private func scheduleSpeak(_ title: String) {
        TitleSpeaker.shared.schedule(title)
    }

    private func stopSpeaking() {
        TitleSpeaker.shared.stop()
    }
}

@MainActor
final class TitleSpeaker {
    static let shared = TitleSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private var speakTask: Task<Void, Never>?

    func schedule(_ text: String) {
        stop()
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "speakDramaTitle") as? Bool ?? true
        guard enabled, !text.isEmpty else { return }
        let language = defaults.string(forKey: "speakDramaLanguage") ?? "zh-CN"
        speakTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            speak(text, language: language)
        }
    }

    func speak(_ text: String, language: String) {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    func stop() {
        speakTask?.cancel()
        speakTask = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }
}

extension Notification.Name {
    /// 焦点在标签栏、选中推荐页时按了播放/暂停键。
    static let feedHeroTogglePlayback = Notification.Name("guoapp.feedHeroTogglePlayback")
    /// 标签切换了（object 为新选中的下标，见 KeepAliveTabBarController）。
    static let tabSelectionChanged = Notification.Name("guoapp.tabSelectionChanged")
    /// 要求切到某个标签（object 为下标，由 KeepAliveTabBarController 执行）。
    static let selectTab = Notification.Name("guoapp.selectTab")
    /// 红果账号登录、切换或退出：通知推荐页强制刷新推荐流。
    static let hongguoAccountChanged = Notification.Name("guoapp.hongguoAccountChanged")
}

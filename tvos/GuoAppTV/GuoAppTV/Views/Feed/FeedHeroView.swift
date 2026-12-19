import SwiftUI

/// 推荐页（YouTube 风格海报墙）：整屏展示推荐短剧网格，零自动预览，
/// 选中任意一部直接全屏播放（按观看记录续播），长按可查看详情或追剧；
/// 单批最多推荐 50 部，顶部与底部均提供「换一批」。
struct FeedHeroView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: Store

    @StateObject private var feed = FeedModel()
    @StateObject private var launcher = PlaybackLauncher()

    @State private var path = NavigationPath()
    @State private var speechOwner = UUID()
    @State private var loadedSource: String?
    private let focusTracker = FeedFocusTracker()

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
        .alert("换一批", isPresented: Binding(
            get: { feed.refreshMessage != nil },
            set: { if !$0 { feed.refreshMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(feed.refreshMessage ?? "")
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
        .onDisappear {
            feed.setRowFocused(false)
            stopSpeaking()
        }
        .onReceive(NotificationCenter.default.publisher(for: .tabSelectionChanged)) { note in
            if let index = note.object as? Int, index != KeepAliveTabBarController.feedTabIndex {
                stopSpeaking()
            }
        }
    }

    private var gridContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    FeedHeader(refreshing: feed.refreshing, refresh: feed.refreshFresh)
                        .id("feed-top")
                    LazyVGrid(columns: columns, spacing: 48) {
                        ForEach(feed.dramas) { drama in
                            FeedPosterCard(drama: drama, isLoading: launcher.loadingDramaID == drama.id, store: store, onFocusChange: { isFocused in
                                handleCardFocus(drama: drama, isFocused: isFocused)
                            }, onPlay: { stopSpeaking(); launcher.play(drama, store: store) }, onDetails: { path.append(drama) })
                        }
                    }
                    .padding(.horizontal, 80)
                    HStack {
                        Spacer()
                        FeedRefreshButton(refreshing: feed.refreshing) {
                            feed.refreshFresh()
                            withAnimation {
                                proxy.scrollTo("feed-top", anchor: .top)
                            }
                        }
                        Spacer()
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 80)
                }
                .padding(.top, 36)
            }
        }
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
        TitleSpeaker.shared.schedule(title, owner: speechOwner)
    }

    private func stopSpeaking() {
        TitleSpeaker.shared.stop(owner: speechOwner)
    }
    private func handleCardFocus(drama: Drama, isFocused: Bool) {
        if isFocused {
            focusTracker.currentID = drama.id
            feed.setRowFocused(true)
            scheduleSpeak(drama.title)
            if let index = feed.indexByID[drama.id], feed.dramas.count - index <= 10 {
                feed.loadMoreIfNeeded(nearEnd: true)
            }
        } else if focusTracker.currentID == drama.id {
            focusTracker.currentID = nil
            feed.setRowFocused(false)
            stopSpeaking()
        }
    }
}

private final class FeedFocusTracker {
    var currentID: String?
}

private struct FeedPosterCard: View {
    let drama: Drama
    let isLoading: Bool
    let store: Store
    let onFocusChange: (Bool) -> Void
    let onPlay: () -> Void
    let onDetails: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: onPlay) {
                TVPosterImage(drama: drama, maxPointSize: 340)
                    .overlay {
                        if isLoading { ZStack { Color.black.opacity(0.45); ProgressView() } }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
            }
            .buttonStyle(.card)
            .focused($isFocused)
            .accessibilityLabel(drama.title)
            .contextMenu {
                Button(action: onDetails) { Label("查看详情与选集", systemImage: "list.bullet") }
                Button { store.toggleFollow(drama) } label: {
                    let following = store.isFollowing(drama)
                    Label(following ? "取消追剧" : "加入追剧", systemImage: following ? "heart.slash" : "heart")
                }
            }
            FeedPosterMetadata(drama: drama, isFocused: isFocused)
        }
        .zIndex(isFocused ? 1 : 0)
        .onChange(of: isFocused) { onFocusChange($0) }
    }
}

private struct FeedHeader: View {
    let refreshing: Bool
    let refresh: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            Text("为你推荐")
                .font(.system(size: TVTheme.TextSize.title2, weight: .bold))
                .foregroundColor(TVTheme.textPrimary)
            Spacer()
            FeedRefreshButton(refreshing: refreshing, refresh: refresh)
        }
        .padding(.horizontal, 80)
    }
}

private struct FeedRefreshButton: View {
    let refreshing: Bool
    let refresh: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var refreshFocused: Bool

    var body: some View {
        Button {
            refresh()
        } label: {
            HStack(spacing: 10) {
                if refreshing {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
                Text(refreshing ? "加载中" : "换一批")
            }
            .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .foregroundColor(refreshFocused ? TVTheme.ink : TVTheme.textPrimary)
            .background(Capsule().fill(refreshFocused ? TVTheme.textPrimary : TVTheme.surfaceBright))
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($refreshFocused)
        .opacity(refreshing ? 0.6 : 1)
        .scaleEffect(refreshFocused && !reduceMotion ? TVTheme.buttonScale : 1)
        .animation(reduceMotion ? nil : TVTheme.focusAnimation, value: refreshFocused)
    }
}

private struct FeedPosterMetadata: View {
    let drama: Drama
    let isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(drama.title)
                .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                .foregroundColor(isFocused ? TVTheme.textPrimary : TVTheme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: TVTheme.TextSize.caption2))
                    .foregroundColor(TVTheme.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 4)
    }

    private var subtitle: String? {
        var parts: [String] = []
        if drama.episodes > 0 { parts.append("共 \(drama.episodes) 集") }
        if !drama.category.isEmpty { parts.append(drama.category) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var hongguoSync: HongguoSync
    @State private var hasPromptedStartupLogin = false
    @State private var showsStartupLogin = false

    var body: some View {
        ZStack {
            TVTheme.background.ignoresSafeArea()
            if !appState.initialized {
                launchScreen
            } else {
                // 用 UITabBarController 保持所有标签页存活：切标签不销毁视图，
                // @State（滚动位置、已加载页数、选中分类/榜单）都保留，切回来秒开。
                // SwiftUI 的 TabView 切走时会销毁视图，故改用本容器。
                KeepAliveTabView(appState: appState, store: store, hongguoSync: hongguoSync)
                    .ignoresSafeArea()
            }
        }
        .task {
            DiagnosticLog.record("launch")
            Task.detached(priority: .utility) { DiskCacheCleaner.clean() }
            await appState.bootstrap()
            // 核心起来后再查红果登录态：已登录就同步一轮（历史合并/收藏/预约/存量推送）。
            if appState.initialized {
                HongguoSync.current = hongguoSync
                await hongguoSync.refreshStatus()
                maybePromptStartupLogin()
            }
        }
        // 启动失败后点「重试」成功时，上面 .task 不会重跑，这里补挂同步。
        .onChange(of: appState.initialized) { initialized in
            guard initialized, HongguoSync.current == nil else { return }
            HongguoSync.current = hongguoSync
            Task {
                await hongguoSync.refreshStatus()
                maybePromptStartupLogin()
            }
        }
        .fullScreenCover(isPresented: $showsStartupLogin) {
            HongguoLoginView(isStartupPrompt: true)
                .environmentObject(hongguoSync)
        }
        // 「App 挂起后任何一集都播不了」：回到前台时恢复核心的本机播放服务，并记进诊断日志。
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            recordGateway("willResignActive")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            recordGateway("didEnterBackground")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            reviveGateway("willEnterForeground")
        }
        // App 回到前台（tvOS 常常把 App 挂起好几天而不是重新启动）：再检查一次追剧更新。
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            reviveGateway("didBecomeActive")
            if appState.initialized { FollowUpdateChecker.shared.checkIfDue(store: store) }
        }
    }

    private func maybePromptStartupLogin() {
        guard !hasPromptedStartupLogin,
              hongguoSync.statusLoaded,
              hongguoSync.lastError == nil,
              !hongguoSync.loggedIn
        else { return }
        hasPromptedStartupLogin = true
        showsStartupLogin = true
    }

    private func recordGateway(_ event: String) {
        Task {
            let report = await CoreClient.shared.gatewayReport()
            DiagnosticLog.record("\(event); gateway \(report)")
        }
    }

    /// 回到前台：App 挂起期间（切到后台几分钟、电视休眠）系统会回收核心的本机播放服务，
    /// 不恢复的话之后任何一集都「播放失败」，只能重开 App。
    private func reviveGateway(_ event: String) {
        Task {
            let before = await CoreClient.shared.gatewayReport()
            let revival = await CoreClient.shared.reviveGateway()
            DiagnosticLog.record("\(event); gateway \(before) -> \(revival.rawValue)")
        }
    }

    /// 启动页：品牌标识 + 核心启动状态；失败时给出重试入口。
    private var launchScreen: some View {
        VStack(spacing: 28) {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(TVTheme.accentGradient)
                    .frame(width: 104, height: 104)
                    .shadow(color: TVTheme.accent.opacity(0.35), radius: 30, y: 12)
                Image(systemName: "play.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundColor(TVTheme.textPrimary)
            }
            Text(tvAppDisplayName)
                .font(.system(size: 48, weight: .bold))
            Group {
                if let error = appState.initializeError {
                    VStack(spacing: 22) {
                        Text(error)
                            .font(.system(size: TVTheme.TextSize.body))
                            .foregroundColor(TVTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 640)
                        TVPrimaryButton(title: "重试", icon: "arrow.clockwise") {
                            Task { await appState.bootstrap() }
                        }
                    }
                } else {
                    ProgressView("正在启动本地核心…")
                }
            }
            .frame(height: 130)
        }
        .padding(48)
    }
}

/// 保持标签页存活的容器：UIKit 的 UITabBarController 切标签不销毁子页面，
/// 每个标签页包一层 UIHostingController，SwiftUI 视图的 @State 在切标签时保留。
struct KeepAliveTabView: UIViewControllerRepresentable {
    var appState: AppState
    var store: Store
    var hongguoSync: HongguoSync

    func makeUIViewController(context: Context) -> UITabBarController {
        let tabBarController = KeepAliveTabBarController()
        tabBarController.viewControllers = [
            hosting(ReservationsView(), title: "预约", image: "calendar.badge.clock", tag: 0),
            hosting(FavoritesView(), title: "收藏", image: "star.fill", tag: 1),
            hosting(MyListView(), title: "追剧", image: "play.circle", tag: KeepAliveTabBarController.followTabIndex),
            hosting(SearchView(), title: "搜索", image: "magnifyingglass", tag: 3),
            hosting(SettingsView(), title: "我的", image: "person.crop.circle", tag: 4),
        ]
        // 开发验证用：启动参数 -GUOAppInitialTab N 直接打开第 N 个标签（只对这次启动有效，平时没有这个参数）。
        if let tab = Int(UserDefaults.standard.string(forKey: "GUOAppInitialTab") ?? ""),
           tabBarController.viewControllers?.indices.contains(tab) == true {
            tabBarController.selectedIndex = tab
        }
        return tabBarController
    }

    func updateUIViewController(_ uiViewController: UITabBarController, context: Context) {
        // 子页面只在 makeUIViewController 创建一次，此处不重建，避免丢状态。
    }

    private func hosting<V: View>(_ content: V, title: String, image: String, tag: Int) -> UIViewController {
        // 每个标签页显式注入 AppState 与 Store：嵌套的 UIHostingController 在 tvOS 16 上不保证继承 SwiftUI 环境。
        let controller = UIHostingController(
            rootView: content.environmentObject(appState).environmentObject(store).environmentObject(hongguoSync)
        )
        controller.view.backgroundColor = UIColor(TVTheme.background)
        controller.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: image), tag: tag)
        return controller
    }
}

/// 标签栏容器。页面内的播放 / 暂停命令由对应 SwiftUI 页面处理。
final class KeepAliveTabBarController: UITabBarController, UITabBarControllerDelegate {
    static let followTabIndex = 2

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        // 页面里要求切到某个标签（如「我的」→ 在追 → 追剧页）：代码切换不走 didSelect，这里照样发切换通知。
        NotificationCenter.default.addObserver(forName: .selectTab, object: nil, queue: .main) { [weak self] note in
            guard let index = note.object as? Int else { return }
            MainActor.assumeIsolated {
                guard let self, self.viewControllers?.indices.contains(index) == true, self.selectedIndex != index else { return }
                self.selectedIndex = index
                NotificationCenter.default.post(name: .tabSelectionChanged, object: index)
            }
        }
    }

    /// 标签一切换就通知页面。
    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        NotificationCenter.default.post(name: .tabSelectionChanged, object: selectedIndex)
    }

}

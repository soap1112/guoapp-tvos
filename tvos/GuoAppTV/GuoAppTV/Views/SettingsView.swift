import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: Store
    @ObservedObject private var checker = FollowUpdateChecker.shared
    @State private var confirmClearHistory = false
    @State private var showsAboutSheet = false
    /// Caches 文件夹占用（后台算出）；nil 表示还在算。
    @State private var storageBytes: Int64?
    @AppStorage("danmakuEnabled") private var danmakuEnabled = true
    @AppStorage("danmakuMaxLines") private var danmakuMaxLines = 6
    @AppStorage("autoAdvance") private var autoAdvance = true
    @AppStorage("playbackDiagnostics") private var diagnosticsEnabled = false
    @AppStorage("preferredQuality") private var preferredQuality = 0
    @AppStorage("playbackSpeed") private var playbackSpeed = 1.0
    @AppStorage("speakDramaTitle") private var speakDramaTitle = true
    @AppStorage("speakDramaLanguage") private var speakDramaLanguage = "zh-CN"
    @AppStorage("videoEnhancement") private var videoEnhancement = false

    /// 清晰度选项：与 iOS 端一致，0 = 自动 · 优先高清。
    private static let qualityOptions = [0, 1080, 720, 480]
    /// 倍速选项：与 iOS 端 playbackSpeeds 一致。
    private static let speedOptions = [0.5, 0.75, 1.0, 1.1, 1.25, 1.5, 2.0, 3.0]
    /// 弹幕最大显示行数挡位。
    private static let danmakuLineOptions = [1, 2, 3, 4, 6]

    private static func qualityLabel(_ value: Int) -> String {
        value == 0 ? "自动 · 优先高清" : "\(value)P"
    }

    /// 统计卡片里能按的两张（在追、看过的剧），焦点放大用。
    private enum StatLink: Hashable { case following, watched }
    @FocusState private var focusedStat: StatLink?
    @State private var showsHistory = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .center, spacing: 40) {
                    header
                    Spacer()
                    statTiles
                        .frame(maxWidth: 960)
                }
                .padding(.horizontal, 80)
                .padding(.top, 24)
                HStack(alignment: .top, spacing: 36) {
                    Form {
                        playbackGroup
                    }
                    .focusSection()
                    Form {
                        HongguoAccountSection()
                        followGroup
                        if appState.allSources { sourceGroup }
                        systemGroup
                    }
                    .focusSection()
                }
                .padding(.horizontal, 40)
            }
            .sheet(isPresented: $showsAboutSheet) {
                aboutSheet
            }
            .confirmationDialog("清除全部观看记录？", isPresented: $confirmClearHistory, titleVisibility: .visible) {
                Button("清除", role: .destructive) { store.clearHistory() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("「继续观看」会被清空，追剧列表不受影响。")
            }
            .task {
                storageBytes = await Self.cachesSize()
            }
            .navigationDestination(isPresented: $showsHistory) {
                WatchHistoryView()
            }
            .onAppear {
                // 开发验证用：启动参数 -GUOAppShowHistory YES 直接打开观看记录（只对这次启动有效）。
                if UserDefaults.standard.bool(forKey: "GUOAppShowHistory") { showsHistory = true }
            }
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(TVTheme.accentGradient)
                .frame(width: 88, height: 88)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundColor(TVTheme.textPrimary)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(tvAppDisplayName)
                    .font(.system(size: TVTheme.TextSize.headline, weight: .heavy))
                    .foregroundColor(TVTheme.textPrimary)
                Text("v\(appVersion)")
                    .font(.system(size: TVTheme.TextSize.caption))
                    .foregroundColor(TVTheme.textTertiary)
            }
        }
    }

    // MARK: - 观看统计

    private var stats: ViewingStats {
        ViewingStats.make(
            follows: store.follows.count,
            entries: store.progress.map { (dramaID: $0.drama.id, position: $0.position, duration: $0.duration) }
        )
    }

    private var statTiles: some View {
        let stats = stats
        return HStack(spacing: 24) {
            // 在追 → 追剧页；看过的剧 → 观看记录（owner 2026-11-08）；另外两张只显示数字。
            statLink(.following, value: "\(stats.following)", label: "在追") {
                NotificationCenter.default.post(name: .selectTab, object: KeepAliveTabBarController.followTabIndex)
            }
            statLink(.watched, value: "\(stats.dramasWatched)", label: "看过的剧") {
                showsHistory = true
            }
            statTile(value: "\(stats.episodesFinished)", unit: nil, label: "看完的集")
            statTile(value: String(format: "%.1f", stats.hoursWatched), unit: "小时", label: "累计观看")
        }
        .focusSection()
    }

    /// 能按的统计卡片：标签后带「›」，获得焦点时与海报一样放大、描白边。
    private func statLink(_ link: StatLink, value: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            statTile(value: value, unit: nil, label: label, opens: true)
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focusedStat, equals: link)
        .tvFocusEffect(focused: focusedStat == link, scale: 1.04, cornerRadius: 20)
    }

    private func statTile(value: String, unit: String?, label: String, opens: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: TVTheme.TextSize.title2, weight: .heavy).monospacedDigit())
                    .foregroundColor(TVTheme.textPrimary)
                if let unit {
                    Text(unit)
                        .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                        .foregroundColor(TVTheme.textPrimary)
                }
            }
            Text(opens ? "\(label) ›" : label)
                .font(.system(size: TVTheme.TextSize.caption))
                .foregroundColor(TVTheme.textSecondary)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(TVTheme.surfaceDim))
    }

    // MARK: - 播放

    private var playbackGroup: some View {
        Section("播放") {
            Toggle("自动连播", isOn: $autoAdvance)
            Toggle("朗读短剧标题", isOn: $speakDramaTitle)
                .onChange(of: speakDramaTitle) { enabled in
                    if !enabled { TitleSpeaker.shared.stop() }
                }
            Picker("朗读语音", selection: $speakDramaLanguage) {
                ForEach(Self.speechLanguageOptions, id: \.code) { option in
                    Text(option.label).tag(option.code)
                }
            }
            Picker("清晰度", selection: $preferredQuality) {
                ForEach(Self.qualityOptions, id: \.self) { quality in
                    Text(Self.qualityLabel(quality)).tag(quality)
                }
            }
            Picker("播放倍速", selection: $playbackSpeed) {
                ForEach(Self.speedOptions, id: \.self) { speed in
                    Text(String(format: "%.2fx", speed)).tag(speed)
                }
            }
            Toggle("弹幕", isOn: $danmakuEnabled)
            Picker("弹幕行数", selection: $danmakuMaxLines) {
                ForEach(Self.danmakuLineOptions, id: \.self) { lines in
                    Text(Self.danmakuLineLabel(lines)).tag(lines)
                }
            }
            Toggle("画质增强", isOn: $videoEnhancement)
        }
        .pickerStyle(.navigationLink)
    }

    // MARK: - 追剧

    private var followGroup: some View {
        Section("追剧") {
            Button {
                checker.checkIfDue(store: store, force: true)
            } label: {
                LabeledContent("检查追剧更新", value: followCheckLabel)
            }
            Button {
                confirmClearHistory = true
            } label: {
                LabeledContent("清除观看记录", value: store.recentHistory.isEmpty ? "暂无记录" : "")
            }
        }
    }

    private var followCheckLabel: String {
        if checker.isChecking { return "正在检查…" }
        let updated = store.updatedFollowCount
        if updated > 0 { return FollowUpdate.summary(updatedCount: updated) }
        return checker.lastFinished == nil ? "" : "刚刚检查"
    }

    // MARK: - 站源（全部站源的版本才有多个可选）

    private var sourceGroup: some View {
        Section("站源") {
            ForEach(SourceSite.available(allSources: appState.allSources), id: \.id) { site in
                Button {
                    appState.selectedSource = site.id
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(site.name)
                                .font(.system(size: TVTheme.TextSize.body, weight: .medium))
                            Text(site.description)
                                .font(.system(size: TVTheme.TextSize.caption2))
                                .foregroundColor(TVTheme.textSecondary)
                        }
                        Spacer()
                        if site.id == appState.selectedSource {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: TVTheme.TextSize.body))
                                .foregroundColor(TVTheme.accent)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 系统与关于

    private var systemGroup: some View {
        Section("系统") {
            Button {
                showsAboutSheet = true
            } label: {
                LabeledContent("关于与高级", value: storageBytes.map { StorageSize.label(bytes: $0) } ?? "")
            }
        }
    }

    private var aboutSheet: some View {
        NavigationStack {
            Form {
                Section("高级") {
                    Toggle("播放诊断", isOn: $diagnosticsEnabled)
                }
                Section("信息") {
                    LabeledContent("缓存空间", value: storageBytes.map { StorageSize.label(bytes: $0) } ?? "计算中…")
                    LabeledContent("站源", value: SourceSite.available(allSources: appState.allSources)
                        .first { $0.id == appState.selectedSource }?.name ?? appState.selectedSource)
                    LabeledContent("版本", value: appVersion)
                    LabeledContent("核心", value: coreRevision)
                }
            }
            .navigationTitle("关于与高级")
        }
    }

    private static let speechLanguageOptions: [(code: String, label: String)] = [
        ("zh-CN", "普通话（晓晓）"),
        ("zh-CN-male", "普通话（云希男声）"),
        ("zh-HK", "粤语（晓曼）"),
        ("zh-TW", "台湾国语（晓臻）"),
        ("en-US", "英语（Jenny）")
    ]

    private static func danmakuLineLabel(_ value: Int) -> String {
        let descriptions = [1: "极简顶部", 2: "精简顶部", 3: "适中", 4: "常规", 6: "满屏热聊"]
        return "\(value) 行 · \(descriptions[value] ?? "")"
    }

    // MARK: - 版本信息

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return short.isEmpty ? build : "\(short) (\(build))"
    }

    /// 构建时写进 Info.plist 的 upstream 短哈希；没有（本地调试构建）时显示「—」。
    private var coreRevision: String {
        let revision = Bundle.main.object(forInfoDictionaryKey: "GUOAppCoreRevision") as? String ?? ""
        return revision.isEmpty ? "—" : revision
    }

    /// Caches 文件夹（核心数据、封面、观看记录都在这里）占用的空间，在后台线程里算。
    private static func cachesSize() async -> Int64 {
        await Task.detached(priority: .utility) { directorySize(of: cachesDirectory) }.value
    }

    private nonisolated static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    private nonisolated static func directorySize(of directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: Array(keys)) else {
            return 0
        }
        var total: Int64 = 0
        while let url = enumerator.nextObject() as? URL {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }
}

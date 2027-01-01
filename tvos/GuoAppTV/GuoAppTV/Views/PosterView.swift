import SwiftUI
import UIKit

// MARK: - 海报缓存

/// 海报内存缓存：封面文件由核心下载到本地，这里按显示尺寸缩小解码（ImageDownsampler），
/// 解码后的位图放进按像素占用计费的 NSCache（上限 96 MB，超出自动淘汰）；
/// 同一张图同一尺寸只解码一次，并发请求共用一次。
actor PosterCache {
    static let shared = PosterCache()
    private static let memoryLimit = 96 * 1024 * 1024

    private let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = PosterCache.memoryLimit
        return cache
    }()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    func image(for drama: Drama, maxPixelSize: Int) async -> UIImage? {
        let key = Self.key(drama, maxPixelSize)
        if let cached = memory.object(forKey: key as NSString) { return cached }
        if let task = inFlight[key] { return await task.value }
        let task = Task.detached { () -> UIImage? in
            guard let path = try? await CoreClient.shared.coverPath(for: drama),
                  let image = ImageDownsampler.downsample(fileURL: URL(fileURLWithPath: path), maxPixelSize: maxPixelSize)
            else { return nil }
            return UIImage(cgImage: image)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        if let result, let bitmap = result.cgImage {
            memory.setObject(result, forKey: key as NSString, cost: bitmap.bytesPerRow * bitmap.height)
        }
        return result
    }

    private static func key(_ drama: Drama, _ maxPixelSize: Int) -> String {
        "\(drama.id)\0\(drama.cover)\0\(maxPixelSize)"
    }
}

/// 裸海报：详情页左侧大图使用（卡片见 TVPosterCard）。
struct PosterView: View {
    let drama: Drama

    var body: some View {
        TVPosterImage(drama: drama)
    }
}

// MARK: - 焦点预取

/// 海报获得焦点时调用（网格据此预取后面的封面和这部剧的详情）。按 key 判等，
/// 内容不变时海报不会因为这个环境值重绘。
struct PosterFocusAction: Equatable, Sendable {
    let key: Int
    let perform: @MainActor @Sendable (Drama) -> Void

    static func == (lhs: PosterFocusAction, rhs: PosterFocusAction) -> Bool {
        lhs.key == rhs.key
    }
}

private struct PosterFocusActionKey: EnvironmentKey {
    static let defaultValue: PosterFocusAction? = nil
}

extension EnvironmentValues {
    var onPosterFocus: PosterFocusAction? {
        get { self[PosterFocusActionKey.self] }
        set { self[PosterFocusActionKey.self] = newValue }
    }
}

extension View {
    /// 里面的海报获得焦点时：预取它后面几张的封面，焦点停住后预取这部剧的详情（DetailPrefetch）。
    func prefetchesOnPosterFocus(_ items: [Drama]) -> some View {
        modifier(PosterFocusPrefetch(items: items))
    }
}

private struct PosterFocusPrefetch: ViewModifier {
    let items: [Drama]
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let items = items
        let scale = displayScale
        return content.environment(\.onPosterFocus, PosterFocusAction(key: items.map(\.id).hashValue) { drama in
            DetailPrefetch.shared.focused(
                drama,
                nearby: PosterPrefetchPlan.items(after: drama.id, in: items, id: \.id),
                scale: scale
            )
        })
    }
}

// MARK: - 海报卡片

/// 焦点海报卡：整卡可聚焦，进入详情页。
/// 卡面保持干净：海报 + 标题 + 可选副标题 / 进度条，无厚重容器与多余边框。
/// 焦点时只有轻微放大 + 柔和投影、无描边、无系统白框：
/// 自定义 ButtonStyle 压住 tvOS 系统默认焦点白框，tvFocusEffect 关掉描边。
struct TVPosterCard: View {
    let drama: Drama
    var title: String? = nil
    var subtitle: String? = nil
    var progress: Double? = nil
    var rank: Int? = nil
    /// 右上角角标（系列卡片的「共 N 部」）。
    var badge: String? = nil
    var badgeColor: Color = TVTheme.accent
    /// 点按进入哪部剧的详情；默认就是海报这部（系列卡片进入最近看的那一部）。
    var linkValue: Drama? = nil
    /// 按播放键后正在取详情：海报上叠加载圈。
    var isLoading = false
    /// 设置时点按调用它而不是导航链接：卡片放在独立的 UIHostingController 里（如搜索结果）时，
    /// 那里没有外层的 NavigationStack，导航链接点了没反应，由调用方自己推详情页。
    var onSelect: (() -> Void)? = nil

    @FocusState private var focused: Bool
    @Environment(\.onPosterFocus) private var onPosterFocus

    var body: some View {
        Group {
            if let onSelect {
                Button(action: onSelect) { card }
            } else {
                NavigationLink(value: linkValue ?? drama) { card }
            }
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .tvFocusEffect(focused: focused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius, stroke: false)
        .zIndex(focused ? 1 : 0)
        .onChange(of: focused) { isFocused in
            // 系列卡片预取的是点进去的那一部。
            if isFocused { onPosterFocus?.perform(linkValue ?? drama) }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            poster
            VStack(alignment: .leading, spacing: 4) {
                Text(title ?? drama.title)
                    .font(.system(size: TVTheme.TextSize.caption, weight: .bold))
                    .foregroundColor(TVTheme.textPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(TVTheme.textSecondary)
                        .lineLimit(1)
                }
                if let progress, progress > 0.005 {
                    TVProgressBar(fraction: progress)
                        .frame(height: 5)
                        .padding(.top, 2)
                } else if subtitle != nil {
                    Color.clear.frame(height: 7)
                }
            }
        }
    }

    private var poster: some View {
        TVPosterImage(drama: drama)
            .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
            .overlay(alignment: .topLeading) { rankBadge }
            .overlay(alignment: .topTrailing) { cornerBadge }
            .overlay {
                if isLoading {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
                }
            }
    }

    /// 右上角角标：系列卡片显示「共 N 部」等；没有别的角标时显示总集数「80集」（redfruit 样式）。
    @ViewBuilder
    private var cornerBadge: some View {
        if let badge {
            cornerLabel(badge, fill: badgeColor)
        } else if drama.episodes > 0 {
            cornerLabel("\(drama.episodes)集", fill: Color.black.opacity(0.62))
        }
    }

    private func cornerLabel(_ text: String, fill: Color) -> some View {
        Text(text)
            .font(.system(size: TVTheme.TextSize.caption2, weight: .bold))
            .foregroundColor(TVTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
            .padding(10)
    }

    /// 榜单排名角标：前三名用品牌强调色，其余低调呈现。
    @ViewBuilder
    private var rankBadge: some View {
        if let rank {
            Text(rank <= 3 ? "\(rank)" : String(format: "%02d", rank))
                .font(.system(size: rank <= 3 ? 30 : 22, weight: .heavy))
                .foregroundColor(rank <= 3 ? TVTheme.textPrimary : TVTheme.textSecondary)
                .frame(width: rank <= 3 ? 52 : 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(rank <= 3 ? AnyShapeStyle(TVTheme.accentGradient) : AnyShapeStyle(Color.black.opacity(0.62)))
                )
                .padding(10)
        }
    }
}

// MARK: - 瀑布封面流

/// 按原始顺序轮流把内容分配到各列。给封面留出边距，避免焦点放大时被相邻内容裁切。
struct TVWaterfallCoverGrid<Item, Content: View>: View {
    let items: [Item]
    let columns: Int
    let spacing: CGFloat
    let content: (Item, Int) -> Content

    init(
        items: [Item],
        columns: Int = 5,
        spacing: CGFloat = 32,
        @ViewBuilder content: @escaping (Item, Int) -> Content
    ) {
        self.items = items
        self.columns = max(columns, 1)
        self.spacing = spacing
        self.content = content
    }

    /// 交错的海报比例；调用方将其传给 TVWaterfallPosterCard(aspectRatio:)。
    static func aspectRatio(for index: Int) -> CGFloat {
        [0.64, 0.72, 0.68, 0.70, 0.66][index % 5]
    }

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(0..<columns, id: \.self) { column in
                LazyVStack(spacing: spacing) {
                    ForEach(Array(items.enumerated().filter { $0.offset % columns == column }), id: \.offset) { index, item in
                        content(item, index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .padding(28)
    }
}

private actor PosterFavoriteCountCache {
    static let shared = PosterFavoriteCountCache()
    private let limiter = AsyncLimiter(limit: 1)
    private var values: [String: String] = [:]
    private var inFlight: [String: Task<String?, Never>] = [:]

    func value(for drama: Drama) async -> String? {
        if let value = values[drama.id] { return value }
        if let task = inFlight[drama.id] { return await task.value }

        let task = Task { () -> String? in
            await limiter.acquire()
            defer { Task { await limiter.release() } }
            guard let completed = try? await CoreClient.shared.metadata(drama: drama) else { return nil }
            return Self.label(for: completed)
        }
        inFlight[drama.id] = task
        let value = await task.value
        inFlight[drama.id] = nil
        if let value { values[drama.id] = value }
        return value
    }

    private static func label(for drama: Drama) -> String? {
        if let heat = DramaMetadata.heatLabel(drama.heat) {
            return heat.replacingOccurrences(of: "热度", with: "收藏")
        }
        let views = drama.views.trimmingCharacters(in: .whitespacesAndNewlines)
        return views.isEmpty ? nil : "收藏 \(views)"
    }
}

/// 带收藏量信息的瀑布流海报卡片。
struct TVWaterfallPosterCard: View {
    let drama: Drama
    var subtitle: String? = nil
    var badge: String? = nil
    var progress: Double? = nil
    var isLoading: Bool = false
    var aspectRatio: CGFloat = 0.68
    var favoriteCountOverride: String? = nil
    var onSelect: (() -> Void)? = nil

    @FocusState private var focused: Bool
    @Environment(\.onPosterFocus) private var onPosterFocus
    @State private var fetchedFavoriteCount: String?

    var body: some View {
        Group {
            if let onSelect {
                Button(action: onSelect) {
                    cardContent
                }
            } else {
                NavigationLink(value: drama) {
                    cardContent
                }
            }
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .tvFocusEffect(focused: focused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius, stroke: false)
        .zIndex(focused ? 1 : 0)
        .onChange(of: focused) { isFocused in
            if isFocused { onPosterFocus?.perform(drama) }
        }
        .task(id: drama.id) {
            fetchedFavoriteCount = nil
            guard favoriteCountOverride == nil, localFavoriteCount == nil else { return }
            let value = await PosterFavoriteCountCache.shared.value(for: drama)
            guard !Task.isCancelled else { return }
            fetchedFavoriteCount = value
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            poster
                .aspectRatio(max(aspectRatio, 0.1), contentMode: .fit)
            Text(drama.title)
                .font(.system(size: TVTheme.TextSize.caption, weight: .bold))
                .foregroundColor(TVTheme.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: TVTheme.TextSize.caption2))
                    .foregroundColor(TVTheme.textSecondary)
                    .lineLimit(1)
            }
            if let progress, progress > 0.005 {
                TVProgressBar(fraction: progress).frame(height: 5)
            }
        }
        .contentShape(Rectangle())
    }

    private var localFavoriteCount: String? {
        if let heat = DramaMetadata.heatLabel(drama.heat) {
            return heat.replacingOccurrences(of: "热度", with: "收藏")
        }
        let views = drama.views.trimmingCharacters(in: .whitespacesAndNewlines)
        return views.isEmpty ? nil : "收藏 \(views)"
    }

    private var displayedFavoriteCount: String {
        favoriteCountOverride ?? localFavoriteCount ?? fetchedFavoriteCount ?? "收藏 --"
    }

    private var poster: some View {
        TVPosterImage(drama: drama)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
                    .frame(height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        Text(displayedFavoriteCount)
                            .font(.system(size: TVTheme.TextSize.caption2, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.48)))
                            .padding(10)
                    }
            }
            .overlay(alignment: .topTrailing) {
                if let badge {
                    Text(badge)
                        .font(.system(size: TVTheme.TextSize.caption2, weight: .bold))
                        .foregroundColor(TVTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(TVTheme.accent))
                        .padding(10)
                } else if drama.episodes > 0 {
                    Text("\(drama.episodes)集")
                        .font(.system(size: TVTheme.TextSize.caption2, weight: .bold))
                        .foregroundColor(TVTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.62)))
                        .padding(10)
                }
            }
            .overlay {
                if isLoading {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
                }
            }
    }
}

// MARK: - 海报网格

/// 海报网格：首页目录 / 搜索结果共用。
/// `showRank` 用于榜单模式（顺序即排名）；`subtitle` / `progress` 供列表注入
/// 进度信息；`onReachEnd` 供首页无限滚动：最后一个海报出现时回调，由调用方拉下一页。
struct TVPosterGrid: View {
    let items: [Drama]
    var showRank = false
    var subtitle: ((Drama) -> String?)? = nil
    var progress: ((Drama) -> Double?)? = nil
    var onReachEnd: (() -> Void)? = nil
    /// 海报上按播放键：直接播放（继续观看或从第 1 集开始）。
    var onPlay: ((Drama) -> Void)? = nil
    /// 正在取详情准备播放的剧（海报上显示加载圈）。
    var loadingID: String? = nil
    /// 第一张海报的名次（剧场把榜首放进「今日主推」后，网格从第 2 名排起）。
    var firstRank = 1

    var body: some View {
        LazyVGrid(columns: TVTheme.posterColumns(), spacing: 32) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, drama in
                TVPosterCard(
                    drama: drama,
                    subtitle: subtitle.map { $0(drama) } ?? nil,
                    progress: progress.map { $0(drama) } ?? nil,
                    rank: showRank ? index + firstRank : nil,
                    isLoading: drama.id == loadingID
                )
                .onAppear {
                    if drama.id == items.last?.id {
                        onReachEnd?()
                    }
                }
                .onPlayPauseCommand(perform: onPlay.map { play in { play(drama) } })
            }
        }
        .prefetchesOnPosterFocus(items)
    }
}

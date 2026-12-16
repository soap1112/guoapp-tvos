import Foundation

/// 推荐流的一批剧（hasMore：还能不能往后取；pool：红果多池接力进度）。
struct FeedBatch: Sendable {
    let dramas: [Drama]
    let hasMore: Bool
    let pool: FeedPaging.PoolProgress?

    init(dramas: [Drama], hasMore: Bool, pool: FeedPaging.PoolProgress? = nil) {
        self.dramas = dramas
        self.hasMore = hasMore
        self.pool = pool
    }
}

/// 推荐流的剧单（推荐页 hero 与搜索页「大家都在看」共用）：
/// 红果按池子接力（home_feed → find_drama → 热门分类），当前池子到底或连续空批自动切下一个池子；
/// 其它站源用其片库（第 1 页起，按页往后取）。按 id 去重、丢掉没有 id 的。
enum FeedLoader {
    static let hongguoSource = "hongguo"
    static var hongguoFeedKeys: [String] { FeedPaging.hongguoFeedKeys }
    static let feedKey = FeedPaging.hongguoFeedKeys[0]
    static let maximumRequests = 4
    static let initialPool = FeedPaging.PoolProgress(
        poolIndex: 0, poolHasMore: true, poolStarted: false, emptyBatches: 0, hasMore: true
    )

    /// 第一批。force：让核心丢掉上次存下的推荐、从头取一份新的；
    /// 刷新失败（如离线）时退回核心存着的那份。
    static func dramas(source: String, target: Int, force: Bool = false) async throws -> FeedBatch {
        guard source == hongguoSource else {
            let page = try await CoreClient.shared.catalog(source: source, force: force)
            return FeedBatch(dramas: unique(page.items), hasMore: page.hasMore)
        }
        return try await fetchHongguoInitial(target: target, force: force)
    }

    private static func fetchHongguoInitial(target: Int, force: Bool) async throws -> FeedBatch {
        var dramas: [Drama] = []
        var seen: Set<String> = []
        var progress = initialPool
        var lastError: Error?
        var receivedPage = false
        var requests = 0
        while dramas.count < target, progress.hasMore,
              requests < maximumRequests || !receivedPage && !progress.poolStarted {
            try Task.checkCancellation()
            requests += 1
            let key = hongguoFeedKeys[progress.poolIndex]
            do {
                let page = if progress.poolStarted {
                    try await CoreClient.shared.recommendations(feed: key, more: true)
                } else {
                    try await fetchInitialPoolPage(feed: key, force: force)
                }
                receivedPage = true
                let added = page.items.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
                dramas.append(contentsOf: added)
                progress = FeedPaging.afterPoolBatch(
                    poolIndex: progress.poolIndex, poolHasMore: page.hasMore,
                    grew: !added.isEmpty, emptyBatches: progress.emptyBatches
                )
            } catch {
                try Task.checkCancellation()
                if progress.poolStarted { break }
                lastError = error
                progress = FeedPaging.afterPoolBatch(
                    poolIndex: progress.poolIndex, poolHasMore: false, grew: false, emptyBatches: 0
                )
            }
        }
        if !receivedPage, let lastError { throw lastError }
        return FeedBatch(dramas: dramas, hasMore: progress.hasMore, pool: progress)
    }

    private static func fetchInitialPoolPage(feed: String, force: Bool) async throws -> CatalogPage {
        do {
            return try await CoreClient.shared.recommendations(feed: feed, force: force)
        } catch {
            guard force, !Task.isCancelled else { throw error }
            return try await CoreClient.shared.recommendations(feed: feed)
        }
    }

    /// 核心存着的推荐（不联网、立刻返回）：红果才有；取不到或其它站源时为空。
    static func cached(source: String) async -> [Drama] {
        guard source == hongguoSource,
              let page = try? await CoreClient.shared.cachedRecommendations(feed: feedKey)
        else { return [] }
        return unique(page.items)
    }

    /// 红果多池续载：网络错误直接抛出（保留重试能力），当前池子到底或连续空批时自动切到下一个池子。
    static func moreHongguo(from initial: FeedPaging.PoolProgress, existingIDs: Set<String>) async throws -> FeedBatch {
        let page = try await CoreClient.shared.recommendations(
            feed: hongguoFeedKeys[initial.poolIndex],
            more: initial.poolStarted,
            force: !initial.poolStarted
        )
        let dramas = unique(page.items).filter { !existingIDs.contains($0.id) }
        let progress = FeedPaging.afterPoolBatch(
            poolIndex: initial.poolIndex,
            poolHasMore: page.hasMore,
            grew: !dramas.isEmpty,
            emptyBatches: initial.emptyBatches
        )
        return FeedBatch(dramas: dramas, hasMore: progress.hasMore, pool: progress)
    }

    static func more(source: String, page: Int) async throws -> FeedBatch {
        let result = try await CoreClient.shared.catalog(source: source, page: page)
        return FeedBatch(dramas: unique(result.items), hasMore: result.hasMore)
    }

    private static func unique(_ items: [Drama]) -> [Drama] {
        var seen = Set<String>()
        return items.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }
}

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

    /// 第一批。force：让核心丢掉上次存下的推荐、从头取一份新的；
    /// 刷新失败（如离线）时退回核心存着的那份。
    static func dramas(source: String, target: Int, force: Bool = false) async throws -> FeedBatch {
        guard source == hongguoSource else {
            let page = try await CoreClient.shared.catalog(source: source)
            return FeedBatch(dramas: unique(page.items), hasMore: page.hasMore)
        }
        return try await fetchHongguoInitial(target: target, force: force)
    }

    private static func fetchHongguoInitial(target: Int, force: Bool) async throws -> FeedBatch {
        let firstPage = try await fetchInitialPoolPage(feed: hongguoFeedKeys[0], force: force)
        var dramas = unique(firstPage.items)
        var seen = Set(dramas.map(\.id))
        var progress = FeedPaging.afterPoolBatch(
            poolIndex: 0,
            poolHasMore: firstPage.hasMore,
            grew: !dramas.isEmpty,
            emptyBatches: 0
        )
        var requests = 1
        while dramas.count < target, progress.hasMore, requests < maximumRequests, !Task.isCancelled {
            requests += 1
            let key = hongguoFeedKeys[progress.poolIndex]
            let isMore = progress.poolStarted
            guard let next = try? await CoreClient.shared.recommendations(
                feed: key,
                more: isMore,
                force: !isMore && force
            ) else {
                if progress.poolIndex + 1 < hongguoFeedKeys.count {
                    progress = FeedPaging.PoolProgress(
                        poolIndex: progress.poolIndex + 1,
                        poolHasMore: true,
                        poolStarted: false,
                        emptyBatches: 0,
                        hasMore: true
                    )
                    continue
                }
                break
            }
            let added = appendUnique(next.items, into: &dramas, seen: &seen)
            progress = FeedPaging.afterPoolBatch(
                poolIndex: progress.poolIndex,
                poolHasMore: next.hasMore,
                grew: added > 0,
                emptyBatches: progress.emptyBatches
            )
        }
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
        var progress = initial
        var seen = existingIDs
        var collected: [Drama] = []
        while progress.hasMore, !Task.isCancelled {
            let previousPool = progress.poolIndex
            let key = hongguoFeedKeys[previousPool]
            let page = try await CoreClient.shared.recommendations(feed: key, more: progress.poolStarted)
            let added = appendUnique(page.items, into: &collected, seen: &seen)
            progress = FeedPaging.afterPoolBatch(
                poolIndex: previousPool,
                poolHasMore: page.hasMore,
                grew: added > 0,
                emptyBatches: progress.emptyBatches
            )
            if added > 0 || progress.poolIndex == previousPool {
                return FeedBatch(dramas: collected, hasMore: progress.hasMore, pool: progress)
            }
        }
        return FeedBatch(dramas: collected, hasMore: progress.hasMore, pool: progress)
    }

    /// 其它站源往后再取一批：取片库的第 page 页。
    static func more(source: String, page: Int) async throws -> FeedBatch {
        let result: CatalogPage
        if source == hongguoSource {
            result = try await CoreClient.shared.recommendations(feed: feedKey, more: true)
        } else {
            result = try await CoreClient.shared.catalog(source: source, page: page)
        }
        return FeedBatch(dramas: unique(result.items), hasMore: result.hasMore)
    }

    @discardableResult
    private static func appendUnique(_ items: [Drama], into target: inout [Drama], seen: inout Set<String>) -> Int {
        var added = 0
        for item in items where !item.id.isEmpty && seen.insert(item.id).inserted {
            target.append(item)
            added += 1
        }
        return added
    }

    private static func unique(_ items: [Drama]) -> [Drama] {
        var seen = Set<String>()
        return items.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }
}

import Foundation

/// 推荐页的剧单：红果用核心的推荐流（其它站源用其片库第一页），
/// 外加 hero 当前播哪一部、「接下来」是哪些。
@MainActor
final class FeedModel: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case loaded
        case empty
        case failed(String)
    }

    /// 首次加载至少凑够 hero 一部 + 接下来 10 部（加载规则见 FeedLoader）。
    static let targetCount = 11

    @Published private(set) var dramas: [Drama] = []
    @Published private(set) var currentIndex = 0
    @Published private(set) var state: LoadState = .loading
    @Published private(set) var refreshing = false

    /// 推荐流还能不能往后取（取完一批后由核心告知，或红果多池接力尚未耗尽）。
    private var hasMore = false
    private var loadingMore = false
    /// 连续几批没有新剧（见 FeedPaging.afterBatch）。
    private var emptyBatches = 0
    private var pool = FeedPaging.PoolProgress(
        poolIndex: 0,
        poolHasMore: true,
        poolStarted: false,
        emptyBatches: 0,
        hasMore: true
    )
    private var source = ""
    /// 显示缓存之后在后台取新推荐的任务（不随页面消失而取消，取回来接到 hero 后面）。
    private var refreshTask: Task<Void, Never>?
    /// 「接下来」有焦点时新推荐先存着（DeferredFresh），焦点离开再接上。
    private var deferred = DeferredFresh<Drama>()
    private var rowFocused = false
    /// 非红果站源往后取片库的下一页页码。
    private var nextCatalogPage = 2

    /// hero 正在播的这部。
    var current: Drama? {
        dramas.indices.contains(currentIndex) ? dramas[currentIndex] : nil
    }

    var upNext: [Drama] {
        UpNext.window(count: dramas.count, current: currentIndex, hasMore: hasMore).map { dramas[$0] }
    }

    /// 先显示核心存着的推荐（立刻有内容，hero 马上开始），再在后台取一份新的（默认 force: true），
    /// 取回来后接到 hero 后面（FeedSplice）：正在播的不打断，「接下来」换成新的。
    /// 没有缓存（第一次启动）时照旧等新推荐回来，期间显示骨架。
    func load(source: String, force: Bool = true) async {
        if self.source != source {
            refreshTask?.cancel()
            dramas = []
            currentIndex = 0
            resetPool()
        }
        self.source = source
        if dramas.isEmpty {
            let cached = await FeedLoader.cached(source: source)
            if !cached.isEmpty { apply(cached) }
        }
        if dramas.isEmpty {
            state = .loading
            await refresh(force: force)
        } else {
            refreshTask?.cancel()
            refreshTask = Task { await refresh(force: force) }
        }
    }

    /// 重置池子索引并用 force: true 重新拉取新推荐流，splice 到当前 hero 后面，不打断正在播放的 hero。
    func refreshFresh() {
        guard !refreshing, !source.isEmpty else { return }
        refreshTask?.cancel()
        resetPool()
        refreshing = true
        refreshTask = Task {
            defer { refreshing = false }
            await refresh(force: true, bypassFreeze: true)
        }
    }

    private func resetPool() {
        pool = FeedPaging.PoolProgress(
            poolIndex: 0,
            poolHasMore: true,
            poolStarted: false,
            emptyBatches: 0,
            hasMore: true
        )
        emptyBatches = 0
        hasMore = true
    }

    private func refresh(force: Bool, bypassFreeze: Bool = false) async {
        let source = source
        do {
            let batch = try await FeedLoader.dramas(source: source, target: Self.targetCount, force: force)
            guard !Task.isCancelled, source == self.source else { return }
            if dramas.isEmpty {
                apply(batch.dramas)
            } else if bypassFreeze {
                deferred = DeferredFresh<Drama>()
                splice(batch.dramas)
            } else if let fresh = deferred.offer(batch.dramas, rowFocused: rowFocused) {
                splice(fresh)
            }
            hasMore = batch.hasMore
            if let batchPool = batch.pool {
                pool = batchPool
                emptyBatches = batchPool.emptyBatches
            } else {
                emptyBatches = 0
            }
            nextCatalogPage = 2
            loadMoreIfNeeded()
        } catch is CancellationError {
            // 被取消（换站源或被更新的请求取代）：不是失败，不改状态。
            return
        } catch {
            guard !Task.isCancelled else { return }
            // 已有剧单（缓存或之前的）时保留，不打断正在看的；否则显示错误与重试。
            if dramas.isEmpty { state = .failed(UserFacingError.message(for: error)) }
        }
    }

    /// 「接下来」这一行有没有焦点（FeedHeroView 告知）：焦点离开时把存着的新推荐接上。
    func setRowFocused(_ focused: Bool) {
        rowFocused = focused
        guard !focused, let fresh = deferred.rowFocusEnded() else { return }
        splice(fresh)
    }

    /// 新推荐接到 hero 后面（hero 和它之前的不动）。
    private func splice(_ fresh: [Drama]) {
        dramas = FeedSplice.splice(existing: dramas, currentIndex: currentIndex, fresh: fresh, id: \.id)
        state = dramas.isEmpty ? .empty : .loaded
    }

    /// 当前这部的最后一集播完：换到下一部，到底后回到第一部。
    func advance() {
        guard !dramas.isEmpty else { return }
        currentIndex = (currentIndex + 1) % dramas.count
        loadMoreIfNeeded()
    }

    /// 在「接下来」里选定一部，让它成为 hero。
    func select(_ drama: Drama) {
        guard let index = dramas.firstIndex(where: { $0.id == drama.id }) else { return }
        currentIndex = index
        loadMoreIfNeeded()
    }

    /// hero 之后剩下的不够填满「接下来」或横向焦点接近末尾时往后取一批，接在剧单后面（FeedPaging）。
    /// 网络错误时不把 hasMore 锁死为 false，保留下次焦点移动/切剧时的重试能力。
    func loadMoreIfNeeded(nearEnd: Bool = false) {
        if nearEnd {
            guard hasMore, !loadingMore else { return }
        } else {
            guard FeedPaging.shouldLoadMore(currentIndex: currentIndex, count: dramas.count, hasMore: hasMore, loading: loadingMore)
            else { return }
        }
        loadingMore = true
        let source = source
        let page = nextCatalogPage
        let currentPool = pool
        let existingIDs = Set(dramas.map(\.id))
        Task {
            defer { loadingMore = false }
            do {
                if source == FeedLoader.hongguoSource {
                    let batch = try await FeedLoader.moreHongguo(from: currentPool, existingIDs: existingIDs)
                    guard source == self.source else { return }
                    if !batch.dramas.isEmpty {
                        dramas = FeedPaging.merge(existing: dramas, incoming: batch.dramas, id: \.id)
                    }
                    if let nextPool = batch.pool {
                        pool = nextPool
                        emptyBatches = nextPool.emptyBatches
                        hasMore = nextPool.hasMore
                    }
                } else {
                    let batch = try await FeedLoader.more(source: source, page: page)
                    guard source == self.source else { return }
                    let merged = FeedPaging.merge(existing: dramas, incoming: batch.dramas, id: \.id)
                    let progress = FeedPaging.afterBatch(hasMore: batch.hasMore, grew: merged.count > dramas.count, emptyBatches: emptyBatches)
                    dramas = merged
                    hasMore = progress.hasMore
                    emptyBatches = progress.emptyBatches
                    nextCatalogPage = page + 1
                }
            } catch {
                // 网络失败保留 hasMore，下次焦点移动或切剧时可重试。
                return
            }
        }
    }

    /// 换上新剧单（FeedLoader 已去重）；重新加载时若正在播的那部还在，hero 不跳。
    private func apply(_ unique: [Drama]) {
        let currentID = current?.id
        dramas = unique
        currentIndex = currentID.flatMap { id in unique.firstIndex { $0.id == id } } ?? 0
        state = unique.isEmpty ? .empty : .loaded
    }
}

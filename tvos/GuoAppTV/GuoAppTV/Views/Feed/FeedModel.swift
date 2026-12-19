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
    /// 推荐页单批上限（50 部），达到后停止自动续载。
    static let maxCount = FeedPaging.maxRecommendations

    @Published private(set) var dramas: [Drama] = [] {
        didSet {
            indexByID = Dictionary(uniqueKeysWithValues: dramas.enumerated().map { ($0.element.id, $0.offset) })
        }
    }
    private(set) var indexByID: [Drama.ID: Int] = [:]
    @Published private(set) var currentIndex = 0
    @Published private(set) var state: LoadState = .loading
    @Published private(set) var refreshing = false

    /// 推荐流还能不能往后取（取完一批后由核心告知，或红果多池接力尚未耗尽）。
    @Published private var hasMore = false
    private var paginationTask: Task<Void, Never>?
    private var pendingNearEnd = false
    /// 连续几批没有新剧（见 FeedPaging.afterBatch）。
    private var emptyBatches = 0
    private var pool = FeedLoader.initialPool
    private var awaitingNextDrama = false
    private var source = ""
    /// 显示缓存之后在后台取新推荐的任务（不随页面消失而取消，取回来接到 hero 后面）。
    private var refreshTask: Task<Void, Never>?
    /// 「接下来」有焦点时新推荐先存着（DeferredFresh），焦点离开再接上。
    private var deferred: FeedBatch?
    private var rowFocused = false
    /// 非红果站源往后取片库的下一页页码。
    private var nextCatalogPage = 2
    private var shownIDs: Set<String> = []
    @Published var refreshMessage: String?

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
        refreshTask?.cancel()
        refreshTask = nil
        refreshing = false
        paginationTask?.cancel()
        if self.source != source {
            pendingNearEnd = false
            deferred = nil
            awaitingNextDrama = false
            state = .loading
            dramas = []
            currentIndex = 0
            resetPool()
            shownIDs.removeAll()
        }
        self.source = source
        if dramas.isEmpty {
            let cached = await FeedLoader.cached(source: source)
            guard !Task.isCancelled, source == self.source else { return }
            if !cached.isEmpty { apply(cached) }
        }
        if dramas.isEmpty { state = .loading }
        let task = startRefresh(force: force, manual: false)
        if dramas.isEmpty { await task.value }
    }

    func refreshFresh() {
        guard !refreshing, !source.isEmpty else { return }
        startRefresh(force: true, manual: true)
    }

    @discardableResult
    private func startRefresh(force: Bool, manual: Bool) -> Task<Void, Never> {
        let previousRefresh = refreshTask
        let previousPage = paginationTask
        previousRefresh?.cancel()
        previousPage?.cancel()
        deferred = nil
        refreshing = manual
        let task = Task {
            await previousRefresh?.value
            await previousPage?.value
            guard !Task.isCancelled else { return }
            if manual {
                await replaceBatch()
            } else {
                await refresh(force: force)
            }
            guard !Task.isCancelled else { return }
            refreshTask = nil
            refreshing = false
            if case .failed = state { return }
            loadMoreIfNeeded()
        }
        refreshTask = task
        return task
    }

    private func resetPool() {
        pool = FeedLoader.initialPool
        emptyBatches = 0
        hasMore = true
    }

    private func replaceBatch() async {
        let currentIDs = Set(dramas.map(\.id))
        if source == FeedLoader.hongguoSource, !pool.hasMore {
            // 红果推荐池耗尽后允许重启一轮，但保留当前列表 ID 直到取到真正不同的剧。
            pool = FeedLoader.initialPool
            emptyBatches = 0
            shownIDs = currentIDs
        } else {
            shownIDs.formUnion(currentIDs)
        }
        do {
            for _ in 0..<FeedLoader.maximumRequests {
                guard source != FeedLoader.hongguoSource || pool.hasMore else { break }
                let batch = try await fetchNextBatch()
                try Task.checkCancellation()
                if let nextPool = batch.pool {
                    pool = nextPool
                } else if batch.hasMore {
                    nextCatalogPage += 1
                }
                let fresh = batch.dramas.filter { !shownIDs.contains($0.id) }
                if !fresh.isEmpty {
                    apply(fresh)
                    hasMore = dramas.count < Self.maxCount && batch.hasMore
                    emptyBatches = 0
                    return
                }
                if !batch.hasMore { break }
            }
            refreshMessage = "暂时没有新的推荐"
        } catch {
            guard !Task.isCancelled else { return }
            refreshMessage = UserFacingError.message(for: error)
        }
    }

    private func refresh(force: Bool) async {
        let source = source
        do {
            let batch = try await FeedLoader.dramas(source: source, target: Self.targetCount, force: force)
            guard !Task.isCancelled, source == self.source else { return }
            if rowFocused, !dramas.isEmpty {
                deferred = batch
            } else {
                applyFresh(batch)
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), source == self.source else { return }
            if dramas.isEmpty { state = .failed(UserFacingError.message(for: error)) }
        }
    }

    func setRowFocused(_ focused: Bool) {
        rowFocused = focused
        guard !focused, let batch = deferred else { return }
        deferred = nil
        applyFresh(batch)
        loadMoreIfNeeded()
    }

    private func applyFresh(_ batch: FeedBatch, keepVisibleDramas: Bool = false) {
        if dramas.isEmpty {
            apply(batch.dramas)
        } else if keepVisibleDramas {
            dramas = FeedPaging.cap(FeedPaging.merge(existing: dramas, incoming: batch.dramas, id: \.id), limit: Self.maxCount)
        } else {
            splice(batch.dramas)
        }
        hasMore = dramas.count < Self.maxCount && batch.hasMore
        if let batchPool = batch.pool { pool = batchPool }
        emptyBatches = 0
        nextCatalogPage = 2
        completePendingAdvance()
    }

    /// 新推荐接到 hero 后面（hero 和它之前的不动）。
    private func splice(_ fresh: [Drama]) {
        dramas = FeedPaging.cap(
            FeedSplice.splice(existing: dramas, currentIndex: currentIndex, fresh: fresh, id: \.id),
            limit: Self.maxCount
        )
        state = dramas.isEmpty ? .empty : .loaded
    }

    /// 当前这部的最后一集播完：换到下一部，到底后回到第一部。
    func advance() {
        guard !dramas.isEmpty else { return }
        awaitingNextDrama = true
        completePendingAdvance()
        loadMoreIfNeeded(nearEnd: awaitingNextDrama)
    }

    private func completePendingAdvance() {
        guard awaitingNextDrama, !dramas.isEmpty else { return }
        guard currentIndex + 1 < dramas.count || !hasMore else { return }
        awaitingNextDrama = false
        currentIndex = (currentIndex + 1) % dramas.count
    }

    /// 在「接下来」里选定一部，让它成为 hero。
    func select(_ drama: Drama) {
        guard let index = dramas.firstIndex(where: { $0.id == drama.id }) else { return }
        awaitingNextDrama = false
        currentIndex = index
        loadMoreIfNeeded()
    }

    /// hero 之后剩下的不够填满「接下来」或横向焦点接近末尾时往后取一批，接在剧单后面（FeedPaging）。
    /// 网络错误时不把 hasMore 锁死为 false，保留下次焦点移动/切剧时的重试能力。
    func loadMoreIfNeeded(nearEnd: Bool = false) {
        pendingNearEnd = pendingNearEnd || nearEnd
        guard paginationTask == nil, refreshTask == nil else { return }
        let nearEnd = pendingNearEnd
        pendingNearEnd = false
        if nearEnd, let batch = deferred {
            deferred = nil
            applyFresh(batch, keepVisibleDramas: true)
        }
        guard dramas.count < Self.maxCount else {
            hasMore = false
            return
        }
        guard hasMore, deferred == nil else { return }
        guard nearEnd || FeedPaging.shouldLoadMore(
            currentIndex: currentIndex, count: dramas.count, hasMore: hasMore, loading: false
        ) else { return }

        paginationTask = Task {
            let oldCount = dramas.count
            do {
                let batch = try await fetchNextBatch()
                guard !Task.isCancelled else {
                    paginationTask = nil
                    return
                }
                appendPage(batch)
            } catch {
                paginationTask = nil
                return
            }
            paginationTask = nil
            loadMoreIfNeeded(nearEnd: nearEnd && dramas.count == oldCount)
        }
    }

    private func fetchNextBatch() async throws -> FeedBatch {
        if source == FeedLoader.hongguoSource {
            return try await FeedLoader.moreHongguo(from: pool, existingIDs: shownIDs.union(dramas.map(\.id)))
        }
        return try await FeedLoader.more(source: source, page: nextCatalogPage)
    }

    private func appendPage(_ batch: FeedBatch) {
        let merged = FeedPaging.cap(
            FeedPaging.merge(existing: dramas, incoming: batch.dramas.filter { !shownIDs.contains($0.id) }, id: \.id),
            limit: Self.maxCount
        )
        let reachedLimit = merged.count >= Self.maxCount
        if let nextPool = batch.pool {
            pool = nextPool
            hasMore = !reachedLimit && nextPool.hasMore
        } else {
            let progress = FeedPaging.afterBatch(
                hasMore: batch.hasMore, grew: merged.count > dramas.count, emptyBatches: emptyBatches
            )
            hasMore = !reachedLimit && progress.hasMore
            emptyBatches = progress.emptyBatches
            nextCatalogPage += 1
        }
        if merged.count > dramas.count {
            dramas = merged
            state = .loaded
        }
        completePendingAdvance()
    }

    /// 换上新剧单（FeedLoader 已去重）；重新加载时若正在播的那部还在，hero 不跳。
    private func apply(_ unique: [Drama]) {
        let capped = FeedPaging.cap(unique, limit: Self.maxCount)
        let currentID = current?.id
        dramas = capped
        currentIndex = currentID.flatMap { id in capped.firstIndex { $0.id == id } } ?? 0
        state = capped.isEmpty ? .empty : .loaded
    }
}

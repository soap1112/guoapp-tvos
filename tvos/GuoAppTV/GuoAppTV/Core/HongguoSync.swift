import Foundation
import SwiftUI

/// 红果账号同步：登录状态、云端收藏/预约缓存、历史合并、收藏与进度写回。
/// 语义照 guoapp2 lib/hongguo_sync.dart（已真机验证）：所有写回失败都静默
/// （只记 lastError 显示在追剧页账号行），不回滚本地、不阻塞界面。
@MainActor
final class HongguoSync: ObservableObject {
    /// 播放页上报进度时取当前实例（与 guoapp2 HongguoSync.current 同理）；
    /// 由 ContentView 在核心初始化后挂上。
    static var current: HongguoSync?

    @Published private(set) var account = HongguoAccount()
    @Published private(set) var cloudFavorites: [HongguoCloudFavorite] = []
    @Published private(set) var cloudReservations: [HongguoCloudReservation] = []
    @Published private(set) var loading = false
    @Published private(set) var statusLoaded = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastSyncNote: String?

    private let store: Store
    private var syncTask: Task<Void, Never>?
    private var accountGeneration = 0
    private var lastReportKey = ""
    private var lastReportAt = Date.distantPast

    var loggedIn: Bool { account.loggedIn }

    init(store: Store) {
        self.store = store
        store.onFollowChanged = { [weak self] drama, added in
            self?.followChanged(drama, added: added)
        }
    }

    /// App 启动（核心初始化后）调用：先按需从 Keychain 恢复会话，再查登录态并同步一轮。
    func refreshStatus() async {
        AccountKeychain.restoreSessionFileIfMissing()
        let generation = accountGeneration
        do {
            let status = try await CoreClient.shared.hongguoAccountStatus()
            guard generation == accountGeneration else { return }
            account = status
            lastError = nil
            if status.loggedIn {
                AccountKeychain.backupSessionFile()
            } else {
                AccountKeychain.clearSessionData()
            }
        } catch {
            guard generation == accountGeneration else { return }
            lastError = error.localizedDescription
        }
        statusLoaded = true
        if account.loggedIn { syncAll() }
    }

    private func refreshStatusOnly() async {
        let generation = accountGeneration
        if let status = try? await CoreClient.shared.hongguoAccountStatus() {
            guard generation == accountGeneration else { return }
            account = status
            if status.loggedIn {
                AccountKeychain.backupSessionFile()
            } else {
                AccountKeychain.clearSessionData()
            }
        }
        statusLoaded = true
    }

    /// 拉云端历史合并、刷新收藏/预约，并把本地存量红果追剧与领先的进度推上云端收敛。
    /// 已有同步在跑时直接等它，不并发第二轮。
    func syncAll() {
        guard syncTask == nil else { return }
        let generation = accountGeneration
        syncTask = Task { [weak self] in
            await self?.performSync(generation: generation)
            if self?.accountGeneration == generation {
                self?.syncTask = nil
            }
        }
    }

    private func performSync(generation: Int) async {
        if !account.loggedIn {
            await refreshStatusOnly()
            guard isCurrent(generation), account.loggedIn else { return }
        }
        loading = true
        defer { if isCurrent(generation) { loading = false } }
        do {
            let localHistory = store.localHistorySnapshot
            let hidden = store.hongguoHiddenHistory
            let history = try await CoreClient.shared.hongguoCloudHistory()
            guard isCurrent(generation) else { return }
            let merged = store.mergeCloudHistory(history)
            let favorites = try await CoreClient.shared.hongguoCloudFavorites()
            guard isCurrent(generation) else { return }
            cloudFavorites = favorites
            let reservationError = await fetchReservations(generation: generation)
            let pushed = await pushLocalFavorites(generation: generation)
            let backfilled = await backfillProgress(
                HongguoSyncLogic.backfillCandidates(local: localHistory, cloud: history, hidden: hidden),
                generation: generation
            )
            guard isCurrent(generation) else { return }
            applySyncSummary(merged: merged, pushed: pushed, backfilled: backfilled, reservationError: reservationError)
            if pushed.done > 0, let latest = try? await CoreClient.shared.hongguoCloudFavorites(), isCurrent(generation) {
                cloudFavorites = latest
            }
            guard isCurrent(generation) else { return }
            AccountKeychain.backupSessionFile()
        } catch {
            guard isCurrent(generation) else { return }
            lastError = error.localizedDescription
            await refreshStatusOnly()
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        generation == accountGeneration
    }

    private func fetchReservations(generation: Int) async -> String? {
        do {
            let reservations = try await CoreClient.shared.hongguoCloudReservations()
            if isCurrent(generation) { cloudReservations = reservations }
            return nil
        } catch {
            return "预约同步失败：\(error.localizedDescription)"
        }
    }

    private func applySyncSummary(
        merged: Int,
        pushed: (done: Int, failed: Int),
        backfilled: (done: Int, failed: Int),
        reservationError: String?
    ) {
        var errors: [String] = []
        if let reservationError { errors.append(reservationError) }
        if backfilled.failed > 0 { errors.append("\(backfilled.failed) 条播放进度补报失败") }
        lastError = errors.isEmpty ? nil : errors.joined(separator: "；")

        var notes: [String] = []
        if merged > 0 { notes.append("合并 \(merged) 条观看记录") }
        if pushed.done > 0 { notes.append("推送 \(pushed.done) 部追剧到红果") }
        if pushed.failed > 0 { notes.append("\(pushed.failed) 部推送失败") }
        if backfilled.done > 0 { notes.append("补报 \(backfilled.done) 条播放进度") }
        lastSyncNote = notes.isEmpty ? nil : notes.joined(separator: "，")
    }

    /// 本地追剧里红果源、云端收藏没有的，串行限速推上去；失败跳过计数。
    private func pushLocalFavorites(generation: Int) async -> (done: Int, failed: Int) {
        let missing = HongguoSyncLogic.favoritesToPush(
            localFollows: store.follows.map { ($0.drama.id, $0.drama.source) },
            cloud: cloudFavorites
        )
        var done = 0
        var failed = 0
        for seriesId in missing {
            guard generation == accountGeneration, !Task.isCancelled else { break }
            do {
                if try await CoreClient.shared.hongguoSetFavorite(seriesId: seriesId, add: true) {
                    done += 1
                } else {
                    failed += 1
                }
            } catch {
                failed += 1
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        return (done, failed)
    }

    /// 存量进度补报：本地历史没存 vid，episodeId 传空由核心按
    /// seriesId+index 查详情解析。串行限速，失败跳过计数、不中断同步。
    private func backfillProgress(_ candidates: [HongguoLocalHistory], generation: Int) async -> (done: Int, failed: Int) {
        var done = 0
        var failed = 0
        for entry in candidates {
            guard generation == accountGeneration, !Task.isCancelled else { break }
            guard let seriesId = HongguoSyncLogic.seriesID(dramaID: entry.dramaID, source: entry.source)
            else { continue }
            do {
                try await CoreClient.shared.hongguoReportProgress(
                    seriesId: seriesId, episodeId: "", index: entry.episode - 1,
                    positionMs: Int((entry.position * 1000).rounded())
                )
                done += 1
            } catch {
                failed += 1
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        return (done, failed)
    }

    /// 追剧开关变更（所有入口都走 Store.toggleFollow，这一处回调全覆盖）：
    /// 写回云端收藏，失败只记 lastError、不回滚本地。
    private func followChanged(_ drama: Drama, added: Bool) {
        guard account.loggedIn,
              let seriesId = HongguoSyncLogic.seriesID(dramaID: drama.id, source: drama.source)
        else { return }
        let generation = accountGeneration
        Task { [weak self] in
            guard let self else { return }
            do {
                let confirmed = try await CoreClient.shared.hongguoSetFavorite(seriesId: seriesId, add: added)
                guard self.isCurrent(generation) else { return }
                if !confirmed {
                    lastError = added ? "追剧写回未获红果确认，稍后刷新重试" : "取消追剧写回未获红果确认"
                }
                if let latest = try? await CoreClient.shared.hongguoCloudFavorites(), self.isCurrent(generation) {
                    cloudFavorites = latest
                }
            } catch {
                guard self.isCurrent(generation) else { return }
                lastError = "追剧同步失败：\(error.localizedDescription)"
            }
        }
    }

    /// 云端独有收藏的取消：只取消云端收藏，本地没追这部，不动本地。
    /// 返回核心回读确认结果。
    func removeCloudFavorite(_ item: HongguoCloudFavorite) async -> Bool {
        let generation = accountGeneration
        do {
            let confirmed = try await CoreClient.shared.hongguoSetFavorite(seriesId: item.seriesId, add: false)
            guard isCurrent(generation) else { return false }
            if let latest = try? await CoreClient.shared.hongguoCloudFavorites(), isCurrent(generation) {
                cloudFavorites = latest
            }
            return confirmed
        } catch {
            if isCurrent(generation) {
                lastError = "取消收藏失败：\(error.localizedDescription)"
            }
            return false
        }
    }

    /// 播放进度上报：同一集 30 秒内只报一次，换集立刻报，flush 补报最终位置。
    /// Episode.id 是复合 ID「hongguo:<seriesID>:<vid>」，剥出 vid 再上报。
    func reportProgress(drama: Drama, episode: Episode, positionSeconds: Double, flush: Bool = false) {
        guard account.loggedIn,
              let seriesId = HongguoSyncLogic.seriesID(dramaID: drama.id, source: drama.source),
              let vid = HongguoSyncLogic.vid(fromEpisodeID: episode.id)
        else { return }
        let key = "\(seriesId):\(vid)"
        let now = Date()
        guard HongguoSyncLogic.shouldReportProgress(
            key: key, lastKey: lastReportKey,
            secondsSinceLast: now.timeIntervalSince(lastReportAt), flush: flush
        ) else { return }
        lastReportKey = key
        lastReportAt = now
        let index = episode.number - 1
        let positionMs = Int((positionSeconds * 1000).rounded())
        let generation = accountGeneration
        Task { [weak self] in
            do {
                try await CoreClient.shared.hongguoReportProgress(
                    seriesId: seriesId, episodeId: vid, index: index, positionMs: positionMs
                )
            } catch {
                guard let self, self.isCurrent(generation) else { return }
                // 服务端拒绝（带 code）与网络失败都显示在账号行，不打扰播放。
                self.lastError = "播放记录写回失败：\(error.localizedDescription)"
            }
        }
    }

    func onSignedIn(_ signedIn: HongguoAccount) {
        accountGeneration += 1
        syncTask?.cancel()
        syncTask = nil
        account = signedIn
        statusLoaded = true
        lastError = nil
        AccountKeychain.backupSessionFile()
        syncAll()
    }

    func logout() {
        accountGeneration += 1
        syncTask?.cancel()
        syncTask = nil
        loading = false
        let generation = accountGeneration
        Task { [weak self] in
            guard let self else { return }
            do {
                let updated = try await CoreClient.shared.hongguoLogout()
                guard generation == self.accountGeneration else { return }
                AccountKeychain.clearSessionData()
                self.account = updated
                self.cloudFavorites = []
                self.cloudReservations = []
                self.lastSyncNote = nil
                self.lastError = nil
            } catch {
                guard generation == self.accountGeneration else { return }
                self.lastError = "退出登录失败：\(error.localizedDescription)"
            }
        }
    }
}

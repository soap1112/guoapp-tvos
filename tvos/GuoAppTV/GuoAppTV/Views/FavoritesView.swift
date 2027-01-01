import SwiftUI

struct FavoritesView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sync: HongguoSync
    @State private var path = NavigationPath()
    @State private var notice: Notice?

    private struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        var confirmTitle: String?
        var onConfirm: (() -> Void)?
    }

    private struct FavoriteEntry: Identifiable {
        let id: String
        let drama: Drama
        let cloudFavorite: HongguoCloudFavorite?
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationDestination(for: Drama.self) { drama in
                    DetailView(drama: drama)
                }
                .navigationDestination(for: ProducerRoute.self) { route in
                    ProducerView(drama: route.drama)
                }
                .navigationDestination(for: HongguoLoginRoute.self) { _ in
                    HongguoLoginView()
                }
        }
        .alert(item: $notice) { notice in
            if let confirmTitle = notice.confirmTitle {
                Alert(
                    title: Text(notice.title),
                    message: Text(notice.message),
                    primaryButton: .destructive(Text(confirmTitle)) { notice.onConfirm?() },
                    secondaryButton: .cancel(Text("取消"))
                )
            } else {
                Alert(
                    title: Text(notice.title),
                    message: Text(notice.message),
                    dismissButton: .default(Text("知道了"))
                )
            }
        }
    }

    private var content: some View {
        let entries = favoriteEntries
        return ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                accountRow
                if entries.isEmpty {
                    TVStatusView(
                        icon: "heart.text.square",
                        title: "还没有收藏",
                        message: "在详情页追剧，或登录红果同步云端收藏，这些短剧会显示在这里。",
                        expands: false
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, TVTheme.pageInset)
                    .padding(.top, 48)
                } else {
                    TVWaterfallCoverGrid(items: entries, columns: 5, spacing: 32) { entry, index in
                        TVWaterfallPosterCard(
                            drama: entry.drama,
                            subtitle: subtitle(for: entry),
                            badge: entry.cloudFavorite == nil ? store.updateBadge(for: entry.drama.id) : "收藏",
                            progress: progress(for: entry.drama),
                            isLoading: false,
                            aspectRatio: [0.66, 0.74, 0.62, 0.70, 0.68][index % 5],
                            favoriteCountOverride: nil
                        )
                        .contextMenu {
                            if let favorite = entry.cloudFavorite {
                                Button(role: .destructive) {
                                    requestCloudRemoval(favorite)
                                } label: {
                                    Label("取消收藏", systemImage: "bookmark.slash")
                                }
                            } else {
                                Button(role: .destructive) {
                                    store.toggleFollow(entry.drama)
                                } label: {
                                    Label("取消追剧", systemImage: "bookmark.slash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 80)
                }
            }
            .padding(.vertical, 40)
        }
    }

    @ViewBuilder
    private var accountRow: some View {
        HStack(alignment: .center, spacing: 24) {
            if sync.loggedIn {
                accountAvatar
                VStack(alignment: .leading, spacing: 4) {
                    Text(sync.account.name.isEmpty ? "红果账号" : sync.account.name)
                        .font(.system(size: TVTheme.TextSize.body, weight: .semibold))
                        .foregroundColor(TVTheme.textPrimary)
                    Text(syncStatusText)
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(sync.lastError == nil ? TVTheme.textTertiary : TVTheme.accent)
                        .lineLimit(2)
                }
                Spacer()
                TVSecondaryButton(title: sync.loading ? "同步中…" : "刷新同步", icon: "arrow.clockwise") {
                    sync.syncAll()
                }
                .disabled(sync.loading)
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 44))
                    .foregroundColor(TVTheme.textSecondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(sync.account.expired ? "红果登录已失效" : "未登录红果账号")
                        .font(.system(size: TVTheme.TextSize.body, weight: .semibold))
                        .foregroundColor(TVTheme.textPrimary)
                    Text("登录后可同步红果云端收藏")
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(TVTheme.textTertiary)
                }
                Spacer()
                TVSecondaryLink(title: "登录红果", icon: "qrcode", value: HongguoLoginRoute())
            }
        }
        .padding(.horizontal, 80)
    }

    @ViewBuilder
    private var accountAvatar: some View {
        if let url = URL(string: sync.account.avatar), !sync.account.avatar.isEmpty {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(TVTheme.textSecondary)
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 44))
                .foregroundColor(TVTheme.textSecondary)
        }
    }

    private var syncStatusText: String {
        if sync.loading { return "正在同步红果…" }
        if let error = sync.lastError { return error }
        if let note = sync.lastSyncNote { return note }
        return "已与红果同步 · 收藏 \(sync.cloudFavorites.count) 部"
    }

    private var favoriteEntries: [FavoriteEntry] {
        let localIDs = Set(store.follows.map(\.drama.id))
        let cloudOnly = HongguoSyncLogic.cloudOnlyFavorites(
            cloud: sync.cloudFavorites,
            localDramaIDs: localIDs
        )
        let local = store.follows.map {
            FavoriteEntry(id: $0.drama.id, drama: $0.drama, cloudFavorite: nil)
        }
        let cloud = cloudOnly.map { item in
            FavoriteEntry(
                id: item.dramaID,
                drama: Drama(cloudSeriesId: item.seriesId, title: item.title, cover: item.cover, episodes: item.episodes),
                cloudFavorite: item
            )
        }
        return local + cloud
    }

    private func subtitle(for entry: FavoriteEntry) -> String? {
        if let favorite = entry.cloudFavorite {
            return favorite.episodes > 0 ? "红果收藏 · 共 \(favorite.episodes) 集" : "红果收藏"
        }
        let drama = entry.drama
        let latest = store.latestProgress(for: drama.id)
        let total = max(drama.episodes, latest?.drama.episodes ?? 0)
        return WatchStatus(
            latestEpisode: latest?.episode,
            position: latest?.position ?? 0,
            duration: latest?.duration ?? 0,
            totalEpisodes: total
        ).posterCaption
    }

    private func progress(for drama: Drama) -> Double? {
        guard let latest = store.latestProgress(for: drama.id) else { return nil }
        let total = max(drama.episodes, latest.drama.episodes)
        let status = WatchStatus(
            latestEpisode: latest.episode,
            position: latest.position,
            duration: latest.duration,
            totalEpisodes: total
        )
        return status.seriesFraction > 0 ? status.seriesFraction : nil
    }

    private func requestCloudRemoval(_ item: HongguoCloudFavorite) {
        notice = Notice(
            title: "取消收藏",
            message: "「\(item.title)」会从红果收藏里移除。",
            confirmTitle: "取消收藏",
            onConfirm: {
                Task {
                    let confirmed = await sync.removeCloudFavorite(item)
                    if !confirmed {
                        notice = Notice(
                            title: "取消收藏",
                            message: "取消收藏未能同步到红果，请刷新后重试"
                        )
                    }
                }
            }
        )
    }
}

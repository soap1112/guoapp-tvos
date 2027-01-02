import SwiftUI

struct MyListView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var sync: HongguoSync
    @StateObject private var launcher = PlaybackLauncher()
    @State private var path = NavigationPath()
    @State private var selectedThreshold = ContinueWatchingThreshold.two
    @FocusState private var focusedThreshold: ContinueWatchingThreshold?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    accountRow
                    thresholdPicker
                    continueWatching
                }
                .padding(.vertical, 36)
            }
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
        .playbackLauncher(launcher)
    }

    @ViewBuilder
    private var accountRow: some View {
        HStack(alignment: .center, spacing: 24) {
            if sync.loggedIn {
                avatar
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
                TVSecondaryButton(title: "退出登录", icon: "person.crop.circle.badge.xmark") {
                    sync.logout()
                }
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 44))
                    .foregroundColor(TVTheme.textSecondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(sync.account.expired ? "红果登录已失效" : "未登录红果账号")
                        .font(.system(size: TVTheme.TextSize.body, weight: .semibold))
                        .foregroundColor(TVTheme.textPrimary)
                    Text("登录后观看历史与红果 App 同步")
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(TVTheme.textTertiary)
                }
                Spacer()
                TVSecondaryLink(title: "登录红果", icon: "qrcode", value: HongguoLoginRoute())
            }
        }
        .padding(.horizontal, 80)
    }

    private var syncStatusText: String {
        if sync.loading { return "正在同步红果…" }
        if let error = sync.lastError { return error }
        if let note = sync.lastSyncNote { return note }
        return "已与红果同步"
    }

    @ViewBuilder
    private var avatar: some View {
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

    private var thresholdPicker: some View {
        HStack(spacing: 16) {
            Text("观看进度")
                .font(.system(size: TVTheme.TextSize.caption, weight: .semibold))
                .foregroundColor(TVTheme.textSecondary)
            ForEach(ContinueWatchingThreshold.allCases) { threshold in
                let isFocused = focusedThreshold == threshold
                Button {
                    selectedThreshold = threshold
                } label: {
                    Text(threshold.title)
                        .font(.system(size: TVTheme.TextSize.caption2, weight: .semibold))
                        .foregroundColor(selectedThreshold == threshold ? TVTheme.ink : TVTheme.textPrimary)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .background(
                            Capsule().fill(selectedThreshold == threshold ? TVTheme.textPrimary : TVTheme.surface)
                        )
                }
                .buttonStyle(TVPressButtonStyle())
                .focused($focusedThreshold, equals: threshold)
                .tvFocusEffect(focused: isFocused, scale: 1.06, cornerRadius: 24, stroke: true)
            }
        }
        .padding(.horizontal, 80)
    }

    private var continueWatching: some View {
        let history = SeriesGrouping.newestPartPerSeries(
            store.recentHistory, title: \.drama.title, source: \.drama.source
        ).filter { collapsed in
            WatchStatus.matches(watchedEpisode: collapsed.item.episode, threshold: selectedThreshold)
        }

        return VStack(alignment: .leading, spacing: 8) {
            Text("继续观看")
                .font(.system(size: TVTheme.TextSize.headline, weight: .bold))
                .foregroundColor(TVTheme.textPrimary)
                .padding(.horizontal, 80)

            if history.isEmpty {
                TVStatusView(
                    icon: "clock.arrow.circlepath",
                    title: selectedThreshold.emptyTitle,
                    message: selectedThreshold.emptyMessage,
                    expands: false
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            } else {
                TVWaterfallCoverGrid(items: history, columns: 5, spacing: 32) { collapsed, index in
                    let entry = collapsed.item
                    let status = WatchStatus(
                        latestEpisode: entry.episode,
                        position: entry.position,
                        duration: entry.duration,
                        totalEpisodes: entry.drama.episodes
                    )
                    TVWaterfallPosterCard(
                        drama: entry.drama,
                        subtitle: [collapsed.partLabel, status.cardCaption]
                            .compactMap { $0 }
                            .filter { !$0.isEmpty }
                            .joined(separator: " · "),
                        badge: store.updateBadge(for: entry.drama.id),
                        progress: status.seriesFraction,
                        isLoading: launcher.loadingDramaID == entry.drama.id,
                        aspectRatio: [0.66, 0.74, 0.62, 0.70, 0.68][index % 5],
                        favoriteCountOverride: nil,
                        onSelect: { launcher.play(entry.drama, store: store) }
                    )
                    .accessibilityLabel("续播\(entry.drama.title)")
                    .onPlayPauseCommand { launcher.play(entry.drama, store: store) }
                    .contextMenu {
                        Button {
                            path.append(entry.drama)
                        } label: {
                            Label("查看详情", systemImage: "info.circle")
                        }
                        Button(role: .destructive) {
                            store.deleteHistory(for: entry.drama)
                        } label: {
                            Label("从观看记录中移除", systemImage: "trash")
                        }
                    }
                }
                .padding(.horizontal, 80)
            }
        }
    }

}

import SwiftUI

struct ReservationsView: View {
    @EnvironmentObject private var sync: HongguoSync
    @State private var path = NavigationPath()
    @State private var notice: Notice?

    private struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    accountRow
                    reservationsContent
                }
                .padding(.vertical, 40)
            }
            .navigationDestination(for: Drama.self) { drama in
                if let item = sync.cloudReservations.first(where: { $0.dramaID == drama.id }), item.upcoming {
                    Color.clear.task {
                        if !path.isEmpty { path.removeLast() }
                        notice = Notice(title: item.title, message: item.heat.isEmpty ? "待上线，上线后可观看。" : "\(item.heat)，上线后可观看。")
                    }
                } else {
                    DetailView(drama: drama)
                }
            }
            .navigationDestination(for: ProducerRoute.self) { route in
                ProducerView(drama: route.drama)
            }
            .navigationDestination(for: HongguoLoginRoute.self) { _ in
                HongguoLoginView()
            }
        }
        .alert(item: $notice) { notice in
            Alert(
                title: Text(notice.title),
                message: Text(notice.message),
                dismissButton: .default(Text("知道了"))
            )
        }
    }

    @ViewBuilder
    private var accountRow: some View {
        HStack(spacing: 24) {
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
                    Text("登录后查看红果 App 里预约的短剧")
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

    @ViewBuilder
    private var reservationsContent: some View {
        if !sync.loggedIn {
            TVStatusView(
                icon: "calendar.badge.clock",
                title: "登录后查看预约",
                message: "登录红果账号后，这里会显示你在红果 App 里预约的短剧。",
                expands: false
            )
            .frame(maxWidth: .infinity)
            .padding(.horizontal, TVTheme.pageInset)
            .padding(.vertical, 36)
        } else if sync.cloudReservations.isEmpty {
            TVStatusView(
                icon: "calendar.badge.clock",
                title: sync.loading ? "正在同步预约" : "还没有预约的短剧",
                message: sync.loading ? "正在从红果获取预约列表。" : "在红果 App 里预约短剧后，点上方「刷新同步」即可查看。",
                expands: false
            )
            .frame(maxWidth: .infinity)
            .padding(.horizontal, TVTheme.pageInset)
            .padding(.vertical, 36)
        } else {
            TVWaterfallCoverGrid(items: sync.cloudReservations, columns: 5, spacing: 32) { item, index in
                let drama = Drama(
                    cloudSeriesId: item.seriesId,
                    title: item.title,
                    cover: item.cover,
                    episodes: item.episodes
                )
                TVWaterfallPosterCard(
                    drama: drama,
                    subtitle: item.caption,
                    badge: item.upcoming ? "待上线" : nil,
                    progress: nil,
                    isLoading: false,
                    aspectRatio: [0.66, 0.74, 0.62, 0.70, 0.68][index % 5],
                    favoriteCountOverride: nil
                )
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 24)
        }
    }

    private var syncStatusText: String {
        if sync.loading { return "正在同步红果…" }
        if let error = sync.lastError { return error }
        if let note = sync.lastSyncNote { return note }
        return "已与红果同步"
    }
}

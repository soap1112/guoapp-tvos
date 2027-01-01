import SwiftUI

/// 设置页右侧的红果账号区块，与追剧页共享同一份官方 `HongguoSync` 状态源。
struct HongguoAccountSection: View {
    @EnvironmentObject private var sync: HongguoSync
    @State private var showLogin = false
    @State private var confirmLogout = false

    var body: some View {
        Section {
            if sync.loggedIn {
                loggedInContent
            } else {
                loggedOutContent
            }
        } header: {
            Text("红果账号")
        } footer: {
            if sync.loggedIn {
                Text("观看历史、追剧、收藏与播放进度会自动与红果 App 双向同步。")
            } else {
                Text("登录红果账号后可跨设备同步观看历史、追剧、收藏与预约。")
            }
        }
        .fullScreenCover(isPresented: $showLogin) {
            HongguoLoginView()
                .environmentObject(sync)
        }
        .alert("退出红果账号？", isPresented: $confirmLogout) {
            Button("退出登录", role: .destructive) { sync.logout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将退出当前红果账号，本机已保存的观看记录与追剧会保留。")
        }
    }

    @ViewBuilder
    private var loggedOutContent: some View {
        Button {
            showLogin = true
        } label: {
            HStack(spacing: 16) {
                Image(systemName: sync.account.expired ? "exclamationmark.triangle.fill" : "qrcode")
                    .foregroundColor(sync.account.expired ? TVTheme.accent : TVTheme.textPrimary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(sync.account.expired ? "登录已失效，重新登录红果" : "登录红果账号")
                    Text(sync.lastError ?? "支持扫码或手机号登录")
                        .font(.caption)
                        .foregroundColor(sync.lastError == nil ? .secondary : TVTheme.accent)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private var loggedInContent: some View {
        HStack(spacing: 16) {
            avatarView
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(sync.account.name.isEmpty ? "红果账号" : sync.account.name)
                        .font(.headline)
                    if sync.account.vip {
                        Text("VIP")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(TVTheme.accent.opacity(0.25))
                            .cornerRadius(6)
                    }
                }
                Text(syncStatusLabel)
                    .font(.caption)
                    .foregroundColor(sync.lastError == nil ? .secondary : TVTheme.accent)
                    .lineLimit(2)
            }
            Spacer()
        }

        Button {
            sync.syncAll()
        } label: {
            HStack {
                Text(sync.loading ? "正在同步…" : "立即同步")
                Spacer()
                if sync.loading {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(.secondary)
                }
            }
        }
        .disabled(sync.loading)

        Button("切换账号") {
            showLogin = true
        }

        Button(role: .destructive) {
            confirmLogout = true
        } label: {
            Text("退出登录")
        }
    }

    @ViewBuilder
    private var avatarView: some View {
        if let url = URL(string: sync.account.avatar), !sync.account.avatar.isEmpty {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundColor(.secondary)
            }
            .frame(width: 48, height: 48)
            .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .frame(width: 48, height: 48)
                .foregroundColor(.secondary)
        }
    }

    private var syncStatusLabel: String {
        if sync.loading { return "正在同步红果数据…" }
        if let error = sync.lastError { return error }
        if let note = sync.lastSyncNote { return note }
        return "已登录，收藏 \(sync.cloudFavorites.count) · 预约 \(sync.cloudReservations.count)"
    }
}

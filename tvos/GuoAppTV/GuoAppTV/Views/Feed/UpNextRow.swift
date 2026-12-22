import SwiftUI

/// 推荐页底部「接下来」：之后的 10 部，160×240 海报，间距 32，裁在 1192 宽的一行里。
/// 焦点停留 1 秒预览（hero 先放它），按下才切换；焦点变化交给上层（PreviewSelection）。
struct UpNextRow: View {
    static let refreshTileID = "__upnext_refresh__"
    private static let edgeTapWindow: TimeInterval = 2.0

    let dramas: [Drama]
    var isRefreshing = false
    let onFocus: (String?) -> Void
    let onCommit: (Drama) -> Void
    let onRefreshTail: () -> Void

    @FocusState private var focusedID: String?
    @State private var rightEdgeTapCount = 0
    @State private var lastRightEdgeTapAt: Date = .distantPast
    @State private var idsBeforeLoad: Set<String>?

    static var posterSize: CGSize { CGSize(width: 160, height: 240) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("接下来")
                    .font(.system(size: TVTheme.TextSize.callout, weight: .bold))
                    .foregroundColor(TVTheme.textPrimary)
                Text(" · 停留预览，按下全屏观看，滑到最右连按两下向右加载")
                    .font(.system(size: TVTheme.TextSize.caption))
                    .foregroundColor(TVTheme.textTertiary)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 32) {
                        ForEach(dramas) { drama in
                            poster(drama)
                                .id(drama.id)
                        }
                        refreshTile
                            .id(Self.refreshTileID)
                    }
                    // 给焦点放大留出空间，不被裁掉。
                    .padding(.vertical, 20)
                    .padding(.horizontal, 12)
                }
                .frame(width: 1192, alignment: .leading)
                .clipped()
                .onChange(of: focusedID) { id in
                    rightEdgeTapCount = 0
                    onFocus(id)
                    if let id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
                .onChange(of: dramas.map(\.id)) { newIDs in
                    guard let before = idsBeforeLoad,
                          let firstNewID = newIDs.first(where: { !before.contains($0) }) else { return }
                    idsBeforeLoad = nil
                    // 等新插入的海报视图完成挂载后再切焦点并滚过去，避免被 tvOS 留在最右侧。
                    DispatchQueue.main.async {
                        focusedID = firstNewID
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(firstNewID, anchor: .center)
                        }
                    }
                }
                .onChange(of: isRefreshing) { refreshing in
                    if !refreshing, let before = idsBeforeLoad,
                       !dramas.contains(where: { !before.contains($0.id) }) {
                        idsBeforeLoad = nil
                    }
                }
                .onMoveCommand { direction in
                    handleMove(direction)
                }
            }
        }
        .focusSection()
    }

    private func handleMove(_ direction: MoveCommandDirection) {
        guard direction == .right, !isRefreshing else {
            rightEdgeTapCount = 0
            return
        }
        let isAtTail = focusedID == Self.refreshTileID || focusedID == dramas.last?.id
        guard isAtTail else {
            rightEdgeTapCount = 0
            return
        }
        let now = Date()
        if now.timeIntervalSince(lastRightEdgeTapAt) <= Self.edgeTapWindow {
            rightEdgeTapCount += 1
        } else {
            rightEdgeTapCount = 1
        }
        lastRightEdgeTapAt = now
        if rightEdgeTapCount >= 2 {
            rightEdgeTapCount = 0
            triggerTailLoad()
        }
    }

    private func triggerTailLoad() {
        idsBeforeLoad = Set(dramas.map(\.id))
        onRefreshTail()
    }

    private var refreshTile: some View {
        let isFocused = focusedID == Self.refreshTileID
        return Button {
            triggerTailLoad()
        } label: {
            VStack(spacing: 14) {
                if isRefreshing {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 34, weight: .semibold))
                }
                Text(isRefreshing ? "加载中…" : "加载")
                    .font(.system(size: TVTheme.TextSize.caption, weight: .semibold))
            }
            .foregroundColor(isFocused ? TVTheme.ink : TVTheme.textPrimary)
            .frame(width: Self.posterSize.width, height: Self.posterSize.height)
            .background(
                RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous)
                    .fill(isFocused ? TVTheme.textPrimary : TVTheme.surfaceBright)
            )
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focusedID, equals: Self.refreshTileID)
        .tvFocusEffect(focused: isFocused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius)
        .zIndex(isFocused ? 1 : 0)
    }

    private func poster(_ drama: Drama) -> some View {
        let isFocused = focusedID == drama.id
        return Button {
            onCommit(drama)
        } label: {
            TVPosterImage(drama: drama)
                .frame(width: Self.posterSize.width, height: Self.posterSize.height)
                .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focusedID, equals: drama.id)
        .tvFocusEffect(focused: isFocused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius)
        .zIndex(isFocused ? 1 : 0)
    }
}

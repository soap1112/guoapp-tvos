import SwiftUI

/// 推荐页底部「接下来」：当前剧之后的所有已加载剧集，160×240 海报，间距 32，裁在 1192 宽的一行里。
/// 焦点停留 1 秒预览（hero 先放它），按下才切换；焦点移到末尾前 3 张时回调续载。
struct UpNextRow: View {
    let dramas: [Drama]
    var currentID: String?
    var refreshing = false
    let onFocus: (String?) -> Void
    let onCommit: (Drama) -> Void
    var onNearEnd: () -> Void = {}
    var onRefresh: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedID: String?
    @FocusState private var refreshFocused: Bool

    static var posterSize: CGSize { CGSize(width: 160, height: 240) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 32) {
                    ForEach(dramas) { drama in
                        poster(drama)
                    }
                }
                // 给焦点放大留出空间，不被裁掉。
                .padding(.vertical, 20)
                .padding(.horizontal, 12)
            }
            .frame(width: 1192, height: dramas.isEmpty ? 0 : nil, alignment: .leading)
            .clipped()
        }
        .focusSection()
        .onChange(of: focusedID) { id in
            onFocus(id)
            if let id, let index = dramas.firstIndex(where: { $0.id == id }),
               dramas.count - index <= 3 {
                onNearEnd()
            }
        }
    }

    private var header: some View {
        HStack {
            Text("接下来")
                .font(.system(size: TVTheme.TextSize.callout, weight: .bold))
                .foregroundColor(TVTheme.textPrimary)
            Spacer()
            Button(action: onRefresh) {
                HStack(spacing: 8) {
                    if refreshing {
                        ProgressView()
                            .scaleEffect(0.75)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(refreshing ? "加载中" : "换一批")
                }
                .font(.system(size: TVTheme.TextSize.caption, weight: .medium))
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .foregroundColor(refreshFocused ? TVTheme.ink : TVTheme.textPrimary)
                .background(Capsule().fill(refreshFocused ? TVTheme.textPrimary : TVTheme.surfaceBright))
            }
            .buttonStyle(TVPressButtonStyle())
            .focused($refreshFocused)
            .opacity(refreshing ? 0.6 : 1)
            .scaleEffect(refreshFocused && !reduceMotion ? TVTheme.buttonScale : 1)
            .animation(reduceMotion ? nil : TVTheme.focusAnimation, value: refreshFocused)
        }
        .frame(width: 1192)
    }

    private func poster(_ drama: Drama) -> some View {
        let isFocused = focusedID == drama.id
        let isCurrent = drama.id == currentID
        return Button {
            onCommit(drama)
        } label: {
            TVPosterImage(drama: drama)
                .frame(width: Self.posterSize.width, height: Self.posterSize.height)
                .overlay(alignment: .topTrailing) {
                    if isCurrent {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(TVTheme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(TVTheme.textPrimary))
                            .padding(10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous))
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focusedID, equals: drama.id)
        .tvFocusEffect(focused: isFocused, scale: TVTheme.focusScale, cornerRadius: TVTheme.posterRadius, stroke: false)
        .zIndex(isFocused ? 1 : 0)
    }
}

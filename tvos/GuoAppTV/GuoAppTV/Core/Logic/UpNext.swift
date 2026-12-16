import Foundation

/// 推荐页「接下来」：优先返回 current 之后的所有已加载剧集（不硬截断为 10 部）；
/// 还有更多时不回绕到开头；只有彻底无更多且后续不足 limit 时，才从头按需补齐。
enum UpNext {
    static let defaultLimit = 10

    static func window(
        count: Int,
        current: Int,
        hasMore: Bool = false,
        limit: Int = UpNext.defaultLimit
    ) -> [Int] {
        guard count > 1, current >= 0, current < count, limit > 0 else { return [] }
        let after = Array((current + 1)..<count)
        guard !hasMore, after.count < limit else { return after }
        let wrapCount = min(current, limit - after.count)
        return after + Array(0..<wrapCount)
    }
}

/// 「接下来」一行有焦点时冻结内容：hero 变了（预览、播完换下一部）这一行也不跟着跳，
/// 焦点不会被挤走；只有按下切换时主动刷新成新 hero 之后的那一组（refresh），
/// 自动预览由 PreviewSelection 的静默期挡住。焦点离开这一行再按当前这部刷新。
struct UpNextFreeze: Equatable, Sendable {
    private(set) var frozenIDs: [String]?

    init() {}

    mutating func rowFocusChanged(isFocused: Bool, currentIDs: [String]) {
        if !isFocused {
            frozenIDs = nil
        } else if frozenIDs == nil {
            frozenIDs = currentIDs
        }
    }

    func visibleIDs(current: [String]) -> [String] {
        frozenIDs ?? current
    }

    /// 按下切换后：行有焦点时换成新 hero 之后的那一组（像以前一样刷新），之后照旧保持到焦点离开。
    mutating func refresh(currentIDs: [String]) {
        if frozenIDs != nil { frozenIDs = currentIDs }
    }

    /// 分页加载出新剧时追加到冻结列表末尾，不打断当前行内焦点。
    mutating func appendMissing(from currentIDs: [String]) {
        guard let frozen = frozenIDs else { return }
        let seen = Set(frozen)
        let extra = currentIDs.filter { !seen.contains($0) }
        if !extra.isEmpty { frozenIDs = frozen + extra }
    }
}

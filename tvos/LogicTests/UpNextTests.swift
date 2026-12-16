import Testing
@testable import GuoAppLogic

struct UpNextTests {
    @Test func allLoadedAfterCurrentWithoutTruncatingToTen() {
        #expect(UpNext.window(count: 15, current: 0) == Array(1...14))
        #expect(UpNext.window(count: 15, current: 0, hasMore: true) == Array(1...14))
    }

    @Test func doesNotWrapWhileMoreAvailable() {
        #expect(UpNext.window(count: 5, current: 3, hasMore: true) == [4])
        #expect(UpNext.window(count: 15, current: 12, hasMore: true, limit: 4) == [13, 14])
    }

    @Test func wrapsAroundOnlyWhenShortAndExhausted() {
        #expect(UpNext.window(count: 5, current: 3, hasMore: false) == [4, 0, 1, 2])
        #expect(UpNext.window(count: 15, current: 12, hasMore: false, limit: 4) == [13, 14, 0, 1])
    }

    @Test func singleDramaHasNoUpNext() {
        #expect(UpNext.window(count: 1, current: 0) == [])
    }

    @Test func emptyFeed() {
        #expect(UpNext.window(count: 0, current: 0) == [])
    }
}

/// 「接下来」行有焦点时冻结内容：按下切换后被选中的海报不被挤走，焦点不会落到别的海报上自己开始预览。
struct UpNextFreezeTests {
    @Test func showsCurrentWhenRowNotFocused() {
        let freeze = UpNextFreeze()
        #expect(freeze.visibleIDs(current: ["b", "c"]) == ["b", "c"])
    }

    @Test func committedPosterStaysWhileRowFocused() {
        var freeze = UpNextFreeze()
        freeze.rowFocusChanged(isFocused: true, currentIDs: ["b", "c", "d"])
        // 按下 b：b 成为 hero，推荐流的「接下来」变成 c、d、a——行里仍是进入时的 b、c、d。
        #expect(freeze.visibleIDs(current: ["c", "d", "a"]) == ["b", "c", "d"])
    }

    @Test func movingWithinRowKeepsFrozenList() {
        var freeze = UpNextFreeze()
        freeze.rowFocusChanged(isFocused: true, currentIDs: ["b", "c", "d"])
        freeze.rowFocusChanged(isFocused: true, currentIDs: ["c", "d", "a"])
        #expect(freeze.visibleIDs(current: ["c", "d", "a"]) == ["b", "c", "d"])
    }

    @Test func refreshesAfterLeavingRow() {
        var freeze = UpNextFreeze()
        freeze.rowFocusChanged(isFocused: true, currentIDs: ["b", "c", "d"])
        freeze.rowFocusChanged(isFocused: false, currentIDs: ["c", "d", "a"])
        #expect(freeze.visibleIDs(current: ["c", "d", "a"]) == ["c", "d", "a"])
    }

    /// 按下切换后，行里换成新 hero 之后的那一组（像以前一样刷新），焦点仍在行内时保持这一组。
    @Test func commitRefreshesFrozenRow() {
        var freeze = UpNextFreeze()
        freeze.rowFocusChanged(isFocused: true, currentIDs: ["b", "c", "d"])
        freeze.refresh(currentIDs: ["c", "d", "a"])
        #expect(freeze.visibleIDs(current: ["c", "d", "a"]) == ["c", "d", "a"])
        #expect(freeze.visibleIDs(current: ["d", "a", "b"]) == ["c", "d", "a"])
    }

    @Test func refreshWhenRowNotFocusedFollowsCurrent() {
        var freeze = UpNextFreeze()
        freeze.refresh(currentIDs: ["c", "d"])
        #expect(freeze.visibleIDs(current: ["x", "y"]) == ["x", "y"])
    }

    @Test func appendMissingExtendsTailWhileFocused() {
        var freeze = UpNextFreeze()
        freeze.rowFocusChanged(isFocused: true, currentIDs: ["b", "c"])
        freeze.appendMissing(from: ["b", "c", "d", "e"])
        #expect(freeze.visibleIDs(current: ["b", "c", "d", "e"]) == ["b", "c", "d", "e"])
    }
}

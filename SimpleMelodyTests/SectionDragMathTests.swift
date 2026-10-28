import Foundation
import CoreGraphics
import AppKit
import CoreText

@main
enum SectionDragMathTests {
    static func main() {
        var failed = 0
        var passed = 0

        func expect(_ condition: Bool, _ message: String) {
            if condition {
                passed += 1
                print("PASS  \(message)")
            } else {
                failed += 1
                print("FAIL  \(message)")
            }
        }

        func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
            expect(actual == expected, "\(message)  actual=\(actual) expected=\(expected)")
        }

        // 重排用例共用这些编号。
        let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
        let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
        let c = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!
        let d = UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!
        let e = UUID(uuidString: "00000000-0000-0000-0000-00000000000E")!
        let ordered = [a, b, c, d, e]
        let mid: CGFloat = 40

        // 中线以上插到目标之前，中线及以下插到后面。

        expect(SectionDragMath.insertsBefore(dropY: 10, targetMidY: mid), "drop above midpoint inserts before")
        expect(!SectionDragMath.insertsBefore(dropY: 50, targetMidY: mid), "drop below midpoint inserts after")
        expect(!SectionDragMath.insertsBefore(dropY: mid, targetMidY: mid), "drop on midpoint inserts after")

        expectEqual(
            SectionDragMath.insertIndex(targetIndex: 1, dropY: 10, targetMidY: mid, filteredCount: 4),
            1,
            "above midpoint → insert at targetIndex (before)"
        )
        expectEqual(
            SectionDragMath.insertIndex(targetIndex: 1, dropY: 50, targetMidY: mid, filteredCount: 4),
            2,
            "below midpoint → insert at targetIndex+1 (after)"
        )
        expectEqual(
            SectionDragMath.insertIndex(targetIndex: 0, dropY: 0, targetMidY: mid, filteredCount: 4),
            0,
            "before first section → index 0"
        )
        expectEqual(
            SectionDragMath.insertIndex(targetIndex: 3, dropY: 80, targetMidY: mid, filteredCount: 4),
            4,
            "after last filtered section → count"
        )
        expect(
            SectionDragMath.insertIndex(targetIndex: -1, dropY: 10, targetMidY: mid, filteredCount: 4) == nil,
            "negative targetIndex is nil"
        )
        expect(
            SectionDragMath.insertIndex(targetIndex: 4, dropY: 10, targetMidY: mid, filteredCount: 4) == nil,
            "targetIndex == count is nil"
        )

        // 中线以上插到目标之前。旧实现总是用目标下标加一。

        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [c], targetID: b,
                dropY: 10, targetMidY: mid
            ),
            [a, c, b, d, e],
            "drag C onto B above midpoint → A C B D E"
        )
        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [c], targetID: b,
                dropY: 50, targetMidY: mid
            ),
            [a, b, c, d, e],
            "drag C onto B below midpoint → A B C D E"
        )
        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [c], targetID: d,
                dropY: 10, targetMidY: mid
            ),
            [a, b, c, d, e],
            "drag C onto D above midpoint → stays A B C D E"
        )
        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [c], targetID: d,
                dropY: 50, targetMidY: mid
            ),
            [a, b, d, c, e],
            "drag C onto D below midpoint → A B D C E"
        )
        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [a], targetID: e,
                dropY: 50, targetMidY: mid
            ),
            [b, c, d, e, a],
            "drag A onto E below midpoint → B C D E A"
        )
        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [e], targetID: a,
                dropY: 5, targetMidY: mid
            ),
            [e, a, b, c, d],
            "drag E onto A above midpoint → E A B C D"
        )

        // 空拖动和拖到自己身上都不改顺序。

        expect(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [], targetID: b,
                dropY: 10, targetMidY: mid
            ) == nil,
            "empty draggedIDs is a no-op"
        )
        expect(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [b], targetID: b,
                dropY: 10, targetMidY: mid
            ) == nil,
            "self-drop is a no-op"
        )
        expect(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [b, b], targetID: b,
                dropY: 50, targetMidY: mid
            ) == nil,
            "self-drop with duplicate target id is a no-op"
        )
        let missing = UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!
        expect(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [c], targetID: missing,
                dropY: 10, targetMidY: mid
            ) == nil,
            "missing target is a no-op"
        )

        // 开关开启后的插入，以及横条归段落列表还是曲目库。都调用已发布的判定。

        expect(
            SectionDragMath.insertsBefore(dropY: 10, targetMidY: mid)
                && SectionDragMath.reorderedIDs(
                    orderedIDs: ordered, draggedIDs: [c], targetID: b,
                    dropY: 10, targetMidY: mid
                ) == [a, c, b, d, e],
            "上半在前"
        )
        expect(
            !SectionDragMath.insertsBefore(dropY: mid, targetMidY: mid)
                && SectionDragMath.reorderedIDs(
                    orderedIDs: ordered, draggedIDs: [c], targetID: b,
                    dropY: mid, targetMidY: mid
                ) == [a, b, c, d, e],
            "中线在后"
        )
        expect(
            !SectionDragMath.insertsBefore(dropY: mid + 1, targetMidY: mid)
                && SectionDragMath.reorderedIDs(
                    orderedIDs: ordered, draggedIDs: [c], targetID: b,
                    dropY: mid + 1, targetMidY: mid
                ) == [a, b, c, d, e],
            "下半在后"
        )
        expect(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [b], targetID: b,
                dropY: 10, targetMidY: mid
            ) == nil,
            "只拖到自己身上顺序不变"
        )

        let sectionSides = SectionDragMath.reorderLineSides(for: .section)
        expect(!sectionSides.songLibrary, "拖的是段落时曲目库不拥有横条")
        expect(sectionSides.sectionList, "拖的是段落时段落列表拥有横条")
        let songSides = SectionDragMath.reorderLineSides(for: .song)
        expect(songSides.songLibrary, "拖的是歌曲时曲目库拥有横条")
        expect(!songSides.sectionList, "拖的是歌曲时段落列表不拥有横条")
        let idleSides = SectionDragMath.reorderLineSides(for: .none)
        expect(!idleSides.songLibrary && !idleSides.sectionList, "没有在拖段落或歌曲时两侧都不拥有横条")

        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: true,
                pasteboardTypeIDs: [SectionDragMath.sectionIDTypeIdentifier],
                pasteboardStrings: [],
                pasteboardChangeIsFresh: true
            ),
            .section,
            "新的段落类型优先于歌曲行"
        )
        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: false,
                pasteboardTypeIDs: ["public.utf8-plain-text"],
                pasteboardStrings: ["{\"id\":\"\(a.uuidString)\"}"],
                pasteboardChangeIsFresh: true
            ),
            .section,
            "新的段落 JSON 是段落拖动"
        )
        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: true,
                pasteboardTypeIDs: [],
                pasteboardStrings: [],
                pasteboardChangeIsFresh: false
            ),
            .song,
            "按下点在歌曲行里是歌曲拖动"
        )
        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: false,
                pasteboardTypeIDs: ["public.utf8-plain-text"],
                pasteboardStrings: [a.uuidString],
                pasteboardChangeIsFresh: true
            ),
            .none,
            "按下点不在歌曲行时，歌曲编号剪贴板也不让曲目库认领横条"
        )
        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: false,
                pasteboardTypeIDs: ["public.utf8-plain-text"],
                pasteboardStrings: [a.uuidString],
                pasteboardChangeIsFresh: false
            ),
            .none,
            "过期的拖放剪贴板不当成新的歌曲拖动"
        )
        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: false,
                pasteboardTypeIDs: ["public.utf8-plain-text"],
                pasteboardStrings: ["verse lyrics"],
                pasteboardChangeIsFresh: true
            ),
            .none,
            "歌词选区拖动不是歌曲重排"
        )
        expectEqual(
            SectionDragMath.reorderDragSubject(
                pointerBeganInsideSongRow: true,
                pasteboardTypeIDs: [SectionDragMath.sectionIDTypeIdentifier],
                pasteboardStrings: [],
                pasteboardChangeIsFresh: false
            ),
            .song,
            "过期的段落类型不盖过歌曲行"
        )

        // 多选拖动保持原来的相对顺序。
        expectEqual(
            SectionDragMath.reorderedIDs(
                orderedIDs: ordered, draggedIDs: [a, c], targetID: d,
                dropY: 50, targetMidY: mid
            ),
            [b, d, a, c, e],
            "multi-drag A+C onto D after → B D A C E"
        )

        // 曲目库同一组歌曲。hidden 代表搜索框没显示出来、但仍在这组里的歌。
        let hidden = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
        let library = [a, hidden, b, c, d]
        let rowMid: CGFloat = 36

        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [c], targetID: b,
                dropY: 10, targetMidY: rowMid
            ),
            [a, hidden, c, b, d],
            "song upper-half drop inserts immediately before the target"
        )
        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [d], targetID: b,
                dropY: rowMid, targetMidY: rowMid
            ),
            [a, hidden, b, d, c],
            "song midline drop inserts immediately after the target"
        )
        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [c], targetID: b,
                dropY: 40, targetMidY: rowMid
            ),
            [a, hidden, b, c, d],
            "song lower-half drop inserts immediately after the target"
        )
        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [a], targetID: d,
                dropY: 80, targetMidY: rowMid
            ),
            [hidden, b, c, d, a],
            "song drop on the last sibling's lower half places it after the last"
        )
        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [d], targetID: a,
                dropY: 1, targetMidY: rowMid
            ),
            [d, a, hidden, b, c],
            "song drop on the first sibling's upper half places it before the first"
        )
        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [b], targetID: b,
                dropY: 10, targetMidY: rowMid
            ),
            library,
            "song payload that is only the target returns the original order"
        )
        expectEqual(
            SectionDragMath.reorderedSiblingIDs(
                orderedIDs: library, draggedIDs: [a, c], targetID: d,
                dropY: 80, targetMidY: rowMid
            ),
            [hidden, b, d, a, c],
            "two dragged songs keep their prior relative order and songs not dragged, including search-hidden, keep theirs"
        )

        expectEqual(
            SectionDragMath.sectionIDs(after: .up, orderedIDs: ordered, movingID: c),
            [a, c, b, d, e],
            "move section up swaps with the previous sibling"
        )
        expectEqual(
            SectionDragMath.sectionIDs(after: .down, orderedIDs: ordered, movingID: c),
            [a, b, d, c, e],
            "move section down swaps with the next sibling"
        )
        expectEqual(
            SectionDragMath.sectionIDs(after: .top, orderedIDs: ordered, movingID: d),
            [d, a, b, c, e],
            "move section to top places it first and keeps the others"
        )
        expectEqual(
            SectionDragMath.sectionIDs(after: .bottom, orderedIDs: ordered, movingID: b),
            [a, c, d, e, b],
            "move section to bottom places it last and keeps the others"
        )
        expect(
            SectionDragMath.sectionIDs(after: .up, orderedIDs: ordered, movingID: a) == nil,
            "move up at the first section does not change order"
        )
        expect(
            SectionDragMath.sectionIDs(after: .down, orderedIDs: ordered, movingID: e) == nil,
            "move down at the last section does not change order"
        )
        expect(
            SectionDragMath.sectionIDs(after: .top, orderedIDs: ordered, movingID: a) == nil,
            "move to top when already first does not change order"
        )
        expect(
            SectionDragMath.sectionIDs(after: .bottom, orderedIDs: ordered, movingID: e) == nil,
            "move to bottom when already last does not change order"
        )
        expect(
            SectionDragMath.sectionIDs(after: .up, orderedIDs: ordered, movingID: UUID()) == nil,
            "moving a section that is not in the song does nothing"
        )

        // 同一栏两首之间只留上一首的下沿。顶头、垫底的落点更宽。
        func lineWinner(_ id: UUID, _ before: Bool) -> SectionDragMath.SongReorderLineWinner? {
            SectionDragMath.SongReorderLineWinner(id: id, insertsBefore: before)
        }
        let column = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!
        let otherColumn = UUID(uuidString: "00000000-0000-0000-0000-0000000000F2")!
        func songSpan(
            _ id: UUID,
            minY: CGFloat,
            height: CGFloat,
            top: Bool = false,
            bottom: Bool = false,
            groupID: UUID = column
        ) -> SectionDragMath.SongReorderLineSpan {
            SectionDragMath.SongReorderLineSpan(
                id: id,
                minY: minY,
                height: height,
                groupID: groupID,
                isGroupTop: top,
                isGroupBottom: bottom
            )
        }
        let upperSpan = songSpan(a, minY: 0, height: 40, top: true)
        let lowerSpan = songSpan(b, minY: 40, height: 40, bottom: true)
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 40, rows: [upperSpan, lowerSpan]),
            lineWinner(a, false),
            "shared edge draws only the upper row's bottom, not also the lower row's top"
        )
        let gapUpper = songSpan(a, minY: 0, height: 40, top: true)
        let gapLower = songSpan(b, minY: 48, height: 40, bottom: true)
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 44, rows: [gapUpper, gapLower]),
            lineWinner(a, false),
            "a gap equally close to both songs draws one line on the upper row's bottom"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 46, rows: [gapUpper, gapLower]),
            lineWinner(a, false),
            "a gap nearer the lower song still uses the upper row's bottom, not the lower row's top"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(
                pointerY: 40,
                rows: [
                    songSpan(a, minY: 0, height: 50, top: true),
                    songSpan(b, minY: 30, height: 50, bottom: true)
                ]
            ),
            lineWinner(a, false),
            "overlapping song rows still produce one line"
        )
        expect(
            SectionDragMath.exclusiveReorderClaim(pointerY: 200, rows: [upperSpan, lowerSpan]) == nil,
            "a pointer far from both songs draws no line"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 10, rows: [upperSpan, lowerSpan]),
            lineWinner(a, true),
            "upper part of the top song draws only that song's top"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 24, rows: [upperSpan, lowerSpan]),
            lineWinner(a, true),
            "top song keeps the before-zone past the midpoint"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 28, rows: [upperSpan, lowerSpan]),
            lineWinner(a, false),
            "top song's lower third is the single gap line under it"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 44, rows: [upperSpan, lowerSpan]),
            lineWinner(a, false),
            "bottom song's upper third uses the previous song's bottom, not its own top"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 60, rows: [upperSpan, lowerSpan]),
            lineWinner(b, false),
            "bottom song's after-zone starts above the midpoint"
        )
        let middleTop = songSpan(a, minY: 0, height: 40, top: true)
        let middle = songSpan(b, minY: 48, height: 40)
        let middleBottom = songSpan(c, minY: 96, height: 40, bottom: true)
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 55, rows: [middleTop, middle, middleBottom]),
            lineWinner(a, false),
            "a middle song's upper half does not draw its own top line"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 80, rows: [middleTop, middle, middleBottom]),
            lineWinner(b, false),
            "a middle song's lower half draws only its bottom line"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: -28, rows: [upperSpan, lowerSpan]),
            lineWinner(a, true),
            "slack above the top song still counts as insert before it"
        )
        expect(
            SectionDragMath.exclusiveReorderClaim(pointerY: -29, rows: [upperSpan, lowerSpan]) == nil,
            "past the top slack draws no line"
        )
        expectEqual(
            SectionDragMath.exclusiveReorderClaim(pointerY: 108, rows: [upperSpan, lowerSpan]),
            lineWinner(b, false),
            "slack below the bottom song still counts as insert after it"
        )
        let otherTop = songSpan(b, minY: 120, height: 40, top: true, groupID: otherColumn)
        let columnBottom = songSpan(a, minY: 0, height: 40, bottom: true)
        expect(
            SectionDragMath.exclusiveReorderClaim(pointerY: 80, rows: [columnBottom, otherTop]) == nil,
            "the gap between two columns is not a second line between songs"
        )
        let topSplit = SectionDragMath.reorderSplitY(rowHeight: 90, isGroupTop: true, isGroupBottom: false)
        let bottomSplit = SectionDragMath.reorderSplitY(rowHeight: 90, isGroupTop: false, isGroupBottom: true)
        let middleSplit = SectionDragMath.reorderSplitY(rowHeight: 90, isGroupTop: false, isGroupBottom: false)
        let onlySplit = SectionDragMath.reorderSplitY(rowHeight: 90, isGroupTop: true, isGroupBottom: true)
        expect(topSplit > 45 && abs(topSplit - 60) < 0.001, "top song split is two thirds, wider than half")
        expect(bottomSplit < 45 && abs(bottomSplit - 30) < 0.001, "bottom song split is one third, so the after-zone is wider")
        expect(abs(middleSplit - 45) < 0.001, "a middle song still splits at the midpoint")
        expect(abs(onlySplit - 45) < 0.001, "a column with one song still splits at the midpoint")

        // 自动滚动边缘用窗口坐标，原点在左下。

        let scroll = CGRect(x: 100, y: 200, width: 300, height: 400)
        expect(
            SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 250, y: 590),
                scrollViewInWindow: scroll,
                threshold: 50
            ),
            "mouse 10pt from top, inside x → auto-scroll"
        )
        expect(
            SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 250, y: 600),
                scrollViewInWindow: scroll,
                threshold: 50
            ),
            "mouse exactly on top edge → auto-scroll"
        )
        expect(
            !SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 250, y: 550),
                scrollViewInWindow: scroll,
                threshold: 50
            ),
            "mouse 50pt from top is outside the half-open threshold"
        )
        expect(
            !SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 250, y: 300),
                scrollViewInWindow: scroll,
                threshold: 50
            ),
            "mouse in the middle of the scroll view → no auto-scroll"
        )
        expect(
            !SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 50, y: 590),
                scrollViewInWindow: scroll,
                threshold: 50
            ),
            "mouse left of scroll view → no auto-scroll"
        )
        expect(
            !SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 250, y: 150),
                scrollViewInWindow: scroll,
                threshold: 50
            ),
            "mouse below scroll view → no auto-scroll"
        )
        expect(
            !SectionDragMath.isInTopAutoScrollEdge(
                mouseInWindow: CGPoint(x: 250, y: 590),
                scrollViewInWindow: .zero,
                threshold: 50
            ),
            "zero scroll frame → no auto-scroll"
        )

        expectEqual(
            SectionDragMath.nextScrollOriginY(
                currentY: 80, isFlipped: true, delta: 32,
                documentHeight: 1000, clipHeight: 400
            ),
            48,
            "flipped clip view scrolls up by decreasing y"
        )
        expectEqual(
            SectionDragMath.nextScrollOriginY(
                currentY: 10, isFlipped: true, delta: 32,
                documentHeight: 1000, clipHeight: 400
            ),
            0,
            "flipped clip view clamps at 0"
        )
        expectEqual(
            SectionDragMath.nextScrollOriginY(
                currentY: 100, isFlipped: false, delta: 32,
                documentHeight: 1000, clipHeight: 400
            ),
            132,
            "unflipped clip view scrolls up by increasing y"
        )
        expectEqual(
            SectionDragMath.nextScrollOriginY(
                currentY: 580, isFlipped: false, delta: 32,
                documentHeight: 1000, clipHeight: 400
            ),
            600,
            "unflipped clip view clamps at documentHeight-clipHeight"
        )

        expectEqual(SectionDragMath.previousSectionIndex(currentIndex: 3), 2, "previous index from 3")
        expect(SectionDragMath.previousSectionIndex(currentIndex: 0) == nil, "previous index at 0 is nil")
        expect(SectionDragMath.previousSectionIndex(currentIndex: -1) == nil, "previous index negative is nil")

        // 在拖动事件当帧滚动，不能只靠定时器。

        expectEqual(
            SectionDragMath.commandForDragEvent(kind: .leftMouseDragged, inTopEdge: true),
            .scrollNowAndEnsureTimer,
            "dragged in top edge → scroll immediately and keep timer"
        )
        expectEqual(
            SectionDragMath.commandForDragEvent(kind: .leftMouseDragged, inTopEdge: false),
            .stopTimer,
            "dragged outside top edge → stop timer"
        )
        expectEqual(
            SectionDragMath.commandForDragEvent(kind: .leftMouseUp, inTopEdge: true),
            .stopTimer,
            "mouse up stops auto-scroll even if still in the top edge"
        )
        expectEqual(
            SectionDragMath.commandForDragEvent(kind: .leftMouseUp, inTopEdge: false),
            .stopTimer,
            "mouse up stops auto-scroll"
        )
        expectEqual(
            SectionDragMath.commandForDragEvent(kind: .other, inTopEdge: true),
            .ignore,
            "non-drag events are ignored"
        )

        let modes = SectionDragMath.autoScrollTimerRunLoopModes
        expect(modes.contains(.common), "auto-scroll timer is added for RunLoop.common")
        expect(
            modes.contains(SectionDragMath.eventTrackingRunLoopMode),
            "auto-scroll timer is added for NSEventTrackingRunLoopMode"
        )
        expectEqual(
            SectionDragMath.eventTrackingRunLoopMode.rawValue,
            "NSEventTrackingRunLoopMode",
            "event-tracking mode is the AppKit dragging run-loop mode"
        )

        // 只登记默认模式的定时器在这里不会触发，必须走统一登记的自动滚动定时器。
        var trackingFires = 0
        let trackingTimer = SectionDragMath.scheduleAutoScrollTimer(
            interval: 0.02,
            on: .current
        ) {
            trackingFires += 1
        }
        let trackingMode = CFRunLoopMode(SectionDragMath.eventTrackingRunLoopMode.rawValue as CFString)
        let trackingDeadline = CFAbsoluteTimeGetCurrent() + 0.8
        while trackingFires == 0 && CFAbsoluteTimeGetCurrent() < trackingDeadline {
            _ = CFRunLoopRunInMode(trackingMode, 0.05, true)
        }
        trackingTimer.invalidate()
        expect(trackingFires >= 1, "shipped auto-scroll timer fires in NSEventTrackingRunLoopMode (fires=\(trackingFires))")

        // common 是一组模式；在默认模式里跑，才能证明登记进这组之后会触发。
        var defaultFires = 0
        let defaultTimer = SectionDragMath.scheduleAutoScrollTimer(
            interval: 0.02,
            on: .current
        ) {
            defaultFires += 1
        }
        let defaultMode = CFRunLoopMode(RunLoop.Mode.default.rawValue as CFString)
        let defaultDeadline = CFAbsoluteTimeGetCurrent() + 0.8
        while defaultFires == 0 && CFAbsoluteTimeGetCurrent() < defaultDeadline {
            _ = CFRunLoopRunInMode(defaultMode, 0.05, true)
        }
        defaultTimer.invalidate()
        expect(defaultFires >= 1, "shipped auto-scroll timer (added to .common) fires in default mode (fires=\(defaultFires))")

        // 歌词框拒绝段落拖放。

        let uuid = "A1B2C3D4-E5F6-7890-ABCD-EF1234567890"
        expect(SectionDragMath.isSectionIDPayload(uuid), "UUID string is a section-id payload")
        expect(SectionDragMath.isSectionIDPayload("  \(uuid)  "), "padded UUID string is a section-id payload")
        expect(!SectionDragMath.isSectionIDPayload("verse lyrics"), "plain lyrics are not a section-id")
        expect(!SectionDragMath.isSectionIDPayload(""), "empty string is not a section-id")
        expect(!SectionDragMath.shouldAcceptLyricsStringDrop(uuid), "lyrics editor rejects UUID string drop")
        expect(SectionDragMath.shouldAcceptLyricsStringDrop("hello"), "lyrics editor accepts real text drop")
        expect(
            SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: [uuid],
                pasteboardTypeIDs: ["public.utf8-plain-text"]
            ),
            "reject when pasteboard string is a section UUID"
        )
        expect(
            SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: ["hello"],
                pasteboardTypeIDs: [SectionDragMath.sectionIDTypeIdentifier]
            ),
            "reject custom section-id UTType even if a string is also present"
        )
        expect(
            !SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: ["hello chorus"],
                pasteboardTypeIDs: ["public.utf8-plain-text"]
            ),
            "accept ordinary text drops"
        )
        expectEqual(
            SectionDragMath.sectionIDTypeIdentifier,
            "com.simplemelody.section-id",
            "shipped UTType identifier is the dedicated section-id type"
        )
        expect(
            SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: [],
                pasteboardTypeIDs: [SectionDragMath.sectionIDTypeIdentifier]
            ),
            "dedicated section drag type is rejected"
        )
        expect(
            SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: [uuid],
                pasteboardTypeIDs: ["public.utf8-plain-text"]
            ),
            "plain-text section id is rejected"
        )
        expect(
            SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: [" \n\(uuid)\t "],
                pasteboardTypeIDs: ["public.utf8-plain-text"]
            ),
            "section id surrounded by whitespace is rejected"
        )
        expect(
            !SectionDragMath.shouldAcceptLyricsStringDrop(" \n\(uuid)\t "),
            "section id surrounded by whitespace is not accepted as lyrics"
        )
        let sectionJSON = "{\"id\":\"\(uuid)\"}"
        expect(SectionDragMath.isSectionIDPayload(sectionJSON), "codable section payload json is a section id")
        expect(
            SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: [sectionJSON],
                pasteboardTypeIDs: ["public.utf8-plain-text"]
            ),
            "json section id payload is rejected"
        )
        expect(
            !SectionDragMath.shouldRejectLyricsDrop(
                pasteboardStrings: ["夜に浮かぶ歌詞"],
                pasteboardTypeIDs: ["public.utf8-plain-text"]
            ),
            "ordinary lyrics string is not rejected"
        )
        expect(
            SectionDragMath.shouldAcceptLyricsStringDrop("夜に浮かぶ歌詞"),
            "ordinary lyrics string is accepted"
        )

        // 译文和笔记互斥。

        expectEqual(
            SectionSidePanel.toggling(.none, targeting: .translation),
            .translation,
            "closed → 译文 opens"
        )
        expectEqual(
            SectionSidePanel.toggling(.translation, targeting: .translation),
            .none,
            "open 译文 tapped again → collapse"
        )
        expectEqual(
            SectionSidePanel.toggling(.notes, targeting: .translation),
            .translation,
            "笔记 → 译文 switches (cannot both be open)"
        )
        expectEqual(
            SectionSidePanel.toggling(.translation, targeting: .notes),
            .notes,
            "译文 → 笔记 switches"
        )
        expectEqual(
            SectionSidePanel.toggling(.notes, targeting: .notes),
            .none,
            "open 笔记 tapped again → collapse"
        )

        // 已发布的导出与导入（笔记和译文）。

        expect(
            SectionLyricCodec.indentedBlock(label: "Translation", content: "").isEmpty,
            "empty translation omitted from export"
        )
        expect(
            SectionLyricCodec.indentedBlock(label: "Translation", content: "  \n").isEmpty,
            "whitespace-only translation omitted from export"
        )

        let notesOnly = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "",
            notes: "a note",
            notesLabel: "段落笔记"
        )
        let notesOnlyText = notesOnly.joined(separator: "\n")
        expect(!notesOnlyText.contains("Translation"), "notes-only encode has no Translation block")
        expect(notesOnlyText.contains("段落笔记"), "notes-only encode has notes block")
        let notesOnlyParsed = SectionLyricCodec.parseLyrics(notesOnly)
        expectEqual(notesOnlyParsed.count, 1, "notes-only parse count")
        expectEqual(notesOnlyParsed.first?.body ?? "", "sung line", "notes-only body")
        expectEqual(notesOnlyParsed.first?.notes ?? "", "a note", "notes-only notes")
        expectEqual(notesOnlyParsed.first?.translation ?? "", "", "notes-only translation empty")

        let transOnly = SectionLyricCodec.encode(
            marker: "[Chorus]",
            body: "we walk",
            translation: "我们走",
            notes: "",
            notesLabel: "段落笔记"
        )
        let transOnlyText = transOnly.joined(separator: "\n")
        expect(transOnlyText.contains("  Translation:"), "translation-only encode has Translation block")
        expect(!transOnlyText.contains("段落笔记"), "translation-only encode omits empty notes")
        let transOnlyParsed = SectionLyricCodec.parseLyrics(transOnly)
        expectEqual(transOnlyParsed.first?.body ?? "", "we walk", "translation-only body")
        expectEqual(transOnlyParsed.first?.translation ?? "", "我们走", "translation-only translation")
        expectEqual(transOnlyParsed.first?.notes ?? "", "", "translation-only notes empty")

        let both = SectionLyricCodec.encode(
            marker: "[Bridge]",
            body: "line A\nline B",
            translation: "行甲\n行乙",
            notes: "mood: warm",
            notesLabel: "段落笔记"
        )
        let bothParsed = SectionLyricCodec.parseLyrics(both)
        expectEqual(bothParsed.first?.marker ?? "", "[Bridge]", "both marker")
        expectEqual(bothParsed.first?.body ?? "", "line A\nline B", "both body")
        expectEqual(bothParsed.first?.translation ?? "", "行甲\n行乙", "both translation")
        expectEqual(bothParsed.first?.notes ?? "", "mood: warm", "both notes")

        let mixedLines = """
        [Verse]
        hello chorus
          Translation:
            你好副歌
          段落笔记:
            keep this as notes
        """.components(separatedBy: "\n")
        let mixed = SectionLyricCodec.parseLyrics(mixedLines)
        expectEqual(mixed.first?.body ?? "", "hello chorus", "import does not put translation into body")
        expectEqual(mixed.first?.translation ?? "", "你好副歌", "import translation")
        expectEqual(mixed.first?.notes ?? "", "keep this as notes", "import notes")
        expect(!(mixed.first?.body ?? "").contains("你好"), "body must not contain translation text")
        expect(!(mixed.first?.body ?? "").contains("keep this"), "body must not contain notes text")

        let zhMarker = SectionLyricCodec.parseLyrics("""
        [Outro]
        fade
          译文:
            渐弱
        """.components(separatedBy: "\n"))
        expectEqual(zhMarker.first?.translation ?? "", "渐弱", "译文: alias is a translation marker")
        expectEqual(zhMarker.first?.body ?? "", "fade", "译文: not mixed into body")

        let enNotes = SectionLyricCodec.parseLyrics("""
        [Intro]
        hum
          Notes:
            piano
        """.components(separatedBy: "\n"))
        expectEqual(enNotes.first?.notes ?? "", "piano", "Notes: alias is a notes marker")
        expectEqual(enNotes.first?.body ?? "", "hum", "Notes: not mixed into body")

        expectEqual(SectionLyricCodec.rubyExportLabel, "Ruby", "ruby export label is Ruby")
        let rubyPairsText = SectionLyricCodec.rubyExportText([("東京", "とうきょう"), ("負", "ま")])
        expectEqual(rubyPairsText, "東京｜とうきょう\n負｜ま", "ruby export text is 汉字｜读音 lines")
        expect(SectionLyricCodec.rubyExportText([("  ", "あ")]).isEmpty, "empty original is omitted from ruby export")
        let encodedRuby = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "東京は負けず劣らず",
            translation: "东京也不服输",
            notes: "gikun ok",
            notesLabel: "段落笔记",
            ruby: "東京｜とうきょう\n負｜ま\n劣｜おと"
        )
        let encodedRubyText = encodedRuby.joined(separator: "\n")
        expect(encodedRubyText.contains("  Ruby:"), "encode writes a Ruby block")
        expect(encodedRubyText.contains("    東京｜とうきょう"), "encode writes 汉字｜读音 under Ruby")
        expect(encodedRubyText.contains("  Translation:"), "ruby file still has Translation")
        let parsedRuby = SectionLyricCodec.parseLyrics(encodedRuby)
        expectEqual(parsedRuby.first?.body ?? "", "東京は負けず劣らず", "ruby block is not mixed into lyrics")
        expectEqual(parsedRuby.first?.ruby ?? "", "東京｜とうきょう\n負｜ま\n劣｜おと", "parse keeps the ruby field")
        expectEqual(parsedRuby.first?.translation ?? "", "东京也不服输", "ruby file keeps translation")
        expectEqual(parsedRuby.first?.notes ?? "", "gikun ok", "ruby file keeps notes")
        expect(!(parsedRuby.first?.body ?? "").contains("とうきょう"), "body must not contain readings")
        let zhRuby = SectionLyricCodec.parseLyrics("""
        [Chorus]
        東京
          注音:
            東京｜とうきょう
        """.components(separatedBy: "\n"))
        expectEqual(zhRuby.first?.ruby ?? "", "東京｜とうきょう", "注音: alias is a ruby marker")
        expectEqual(zhRuby.first?.body ?? "", "東京", "注音: not mixed into body")
        let furiAlias = SectionLyricCodec.parseLyrics("""
        [Verse]
        人
          Furigana:
            人|ひと
        """.components(separatedBy: "\n"))
        expectEqual(furiAlias.first?.ruby ?? "", "人|ひと", "Furigana: alias is a ruby marker")
        let oldFile = SectionLyricCodec.parseLyrics("""
        [Verse]
        hello chorus
          Translation:
            你好副歌
          段落笔记:
            keep this as notes
        """.components(separatedBy: "\n"))
        expectEqual(oldFile.first?.ruby ?? "", "", "old files without Ruby still import")
        expectEqual(oldFile.first?.body ?? "", "hello chorus", "old files keep lyrics")
        let lyricsOnly = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "译文",
            notes: "a note",
            notesLabel: "段落笔记",
            ruby: "字｜よ",
            options: SongExportOptions(lyrics: true, translation: false, ruby: false, notes: false, ideas: false)
        ).joined(separator: "\n")
        expect(lyricsOnly.contains("sung line"), "lyrics-only export keeps the body")
        expect(!lyricsOnly.contains("Translation"), "lyrics-only export omits translation")
        expect(!lyricsOnly.contains("Ruby"), "lyrics-only export omits ruby")
        expect(!lyricsOnly.contains("段落笔记"), "lyrics-only export omits notes")
        let rubyOnly = SongExportOptions(lyrics: false, translation: false, ruby: true, notes: false, ideas: false)
        expect(rubyOnly.writesLyricBody, "exporting ruby also writes the lyric body so it can import")
        expect(rubyOnly.includesLyricsSection, "ruby-only still writes the Lyrics section")
        let none = SongExportOptions(lyrics: false, translation: false, ruby: false, notes: false, ideas: false, beats: false)
        expect(!none.includesAnything, "no boxes checked is empty")
        let beatsOnly = SongExportOptions(lyrics: false, translation: false, ruby: false, notes: false, ideas: false, beats: true)
        expect(beatsOnly.includesAnything, "checking only the beat box is enough to export")
        let withBeats = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "译文",
            notes: "a note",
            notesLabel: "段落笔记",
            beatCount: 8,
            meter: "4/4",
            options: SongExportOptions(lyrics: true, translation: false, ruby: false, notes: false, ideas: false, beats: true)
        ).joined(separator: "\n")
        expect(withBeats.contains("  Beats:"), "beats included writes the Beats line")
        expect(withBeats.contains("sung line"), "beats included keeps the lyric body")
        let withoutBeats = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "译文",
            notes: "a note",
            notesLabel: "段落笔记",
            beatCount: 8,
            meter: "4/4",
            options: SongExportOptions(lyrics: true, translation: false, ruby: false, notes: false, ideas: false, beats: false)
        ).joined(separator: "\n")
        expect(withoutBeats.contains("sung line"), "beats excluded keeps the lyric body")
        expect(!withoutBeats.contains("Beats:"), "beats excluded omits Beats")
        let fullBeats = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "译文",
            notes: "a note",
            notesLabel: "段落笔记",
            beatCount: 8,
            meter: "4/4",
            options: .all
        ).joined(separator: "\n")
        expect(fullBeats.contains("  Beats:"), "full export still writes Beats")
        let meterLine = SectionLyricCodec.songMeterLine("4/4")
        let songFile = meterLine + "\n" + withoutBeats
        expect(songFile.contains("Beat: 4/4"), "song export without section beats still has the meter")
        expect(!meterLine.contains("Beats:"), "the meter line is Beat, not Beats")
        expect(!songFile.contains("Beats:"), "excluding section beats does not leave a Beats line")
        let beatsOnlyText = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "",
            notes: "",
            notesLabel: "段落笔记",
            beatCount: 8,
            meter: "4/4",
            options: beatsOnly
        ).joined(separator: "\n")
        expect(beatsOnlyText.contains("  Beats:"), "beats-only export writes Beats")
        let importedWithout = SectionLyricCodec.parseLyrics(withoutBeats.components(separatedBy: "\n"))
        expectEqual(importedWithout.first?.body ?? "", "sung line", "file without Beats still imports the lyric")
        expectEqual(
            SectionLyricCodec.storedBeatCount(parsed: importedWithout.first?.beatCount ?? -1, meter: "4/4"),
            0,
            "importing a file without Beats leaves the stored count unset"
        )
        expect(SongExportOptions.all.includesAnything, "default export includes everything")
        let placedFromFile = ImagineWorkflow.placeRuby(
            lyrics: "東京は負けず劣らず",
            pairs: ImagineWorkflow.rubyPairs(from: parsedRuby.first?.ruby ?? "")
        )
        expectEqual(placedFromFile.count, 3, "file ruby places onto the lyrics")
        expectEqual(placedFromFile[0].phonetic, "とうきょう", "file ruby 東京 reading round-trips")
        let selectedTranslation = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "sung line",
            translation: "东京也不服输",
            notes: "a note",
            notesLabel: "段落笔记",
            ruby: "字｜よ",
            options: SongExportOptions(lyrics: false, translation: true, ruby: false, notes: false, ideas: false)
        ).joined(separator: "\n")
        expect(!selectedTranslation.contains("sung line"), "checked-translation export omits the lyric body")
        expect(selectedTranslation.contains("Translation"), "checked-translation export keeps translation")
        expect(!selectedTranslation.contains("Ruby"), "checked-translation export omits ruby")
        let selectedTranslationParsed = SectionLyricCodec.parseLyrics(selectedTranslation.components(separatedBy: "\n"))
        expectEqual(selectedTranslationParsed.first?.body ?? "", "", "checked-translation import has empty lyrics")
        expectEqual(selectedTranslationParsed.first?.translation ?? "", "东京也不服输", "checked-translation import keeps translation")
        let selectedNotes = SectionLyricCodec.encode(
            marker: "[Chorus]",
            body: "sung line",
            translation: "译文",
            notes: "keep this as notes",
            notesLabel: "段落笔记",
            ruby: "字｜よ",
            options: SongExportOptions(lyrics: false, translation: false, ruby: false, notes: true, ideas: false)
        )
        let selectedNotesParsed = SectionLyricCodec.parseLyrics(selectedNotes)
        expectEqual(selectedNotesParsed.first?.notes ?? "", "keep this as notes", "checked-notes export round-trips notes")
        expectEqual(selectedNotesParsed.first?.body ?? "", "", "checked-notes export omits the lyric body")
        expectEqual(selectedNotesParsed.first?.ruby ?? "", "", "checked-notes export omits ruby")

        // 段落拍数对齐，以及连续打拍落在哪一段。调用的是发行代码。
        expectEqual(SectionDragMath.sectionBeatsPerBar(meter: "4/4"), 4, "4/4 has 4 beats per bar")
        expectEqual(SectionDragMath.sectionBeatsPerBar(meter: "3/4"), 3, "3/4 steps by 3")
        expectEqual(SectionDragMath.sectionBeatsPerBar(meter: "6/8"), 6, "6/8 steps by 6")
        expectEqual(SectionDragMath.sectionBeatsPerBar(meter: ""), 4, "empty meter uses 4")
        expectEqual(SectionDragMath.sectionBeatsPerBar(meter: "nope"), 4, "unparsable meter uses 4")
        expectEqual(SectionDragMath.alignedSectionBeatCount(stored: 4, meter: "4/4"), 4, "4 stays a usable count on 4/4")
        expectEqual(SectionDragMath.alignedSectionBeatCount(stored: 8, meter: "4/4"), 8, "8 stays a usable count on 4/4")
        let snappedFive = SectionDragMath.alignedSectionBeatCount(stored: 5, meter: "4/4")
        expect(snappedFive > 0 && snappedFive % 4 == 0 && snappedFive != 5, "5 snaps onto a positive multiple of 4")
        let snappedSix = SectionDragMath.alignedSectionBeatCount(stored: 6, meter: "4/4")
        expect(snappedSix > 0 && snappedSix % 4 == 0 && snappedSix != 6, "6 snaps onto a positive multiple of 4")
        expectEqual(SectionDragMath.alignedSectionBeatCount(stored: 0, meter: "4/4"), 4, "unset section count is one bar")
        expectEqual(SectionDragMath.alignedSectionBeatCount(stored: -2, meter: "3/4"), 3, "a negative count is still one bar")
        expectEqual(SectionDragMath.steppedSectionBeatCount(stored: 4, meter: "4/4", barDelta: 1), 8, "one bar up from 4 is 8")
        expectEqual(SectionDragMath.steppedSectionBeatCount(stored: 4, meter: "4/4", barDelta: -1), 4, "cannot step below one bar")
        expectEqual(SectionDragMath.steppedSectionBeatCount(stored: 0, meter: "6/8", barDelta: 0), 6, "unset 6/8 stays one bar of 6")
        let sectionCounts = [4, 8]
        expectEqual(SectionDragMath.sectionIndex(atBeat: 0, counts: sectionCounts), 0, "beat 0 belongs to the first section")
        expectEqual(SectionDragMath.sectionIndex(atBeat: 3, counts: sectionCounts), 0, "beat 3 belongs to the first section")
        expectEqual(SectionDragMath.sectionIndex(atBeat: 4, counts: sectionCounts), 1, "beat 4 belongs to the second section")
        expectEqual(SectionDragMath.sectionIndex(atBeat: 11, counts: sectionCounts), 1, "beat 11 belongs to the second section")
        expect(SectionDragMath.sectionIndex(atBeat: 12, counts: sectionCounts) == nil, "beat 12 is past the end")
        expectEqual(
            (SectionDragMath.sectionIndex(atBeat: 4, counts: sectionCounts) ?? -1) - (SectionDragMath.sectionIndex(atBeat: 3, counts: sectionCounts) ?? -1),
            1,
            "no extra index between beat 3 and beat 4"
        )
        expect(SectionDragMath.beatStartsSection(beatIndex: 0, counts: sectionCounts), "beat 0 starts a section")
        expect(!SectionDragMath.beatStartsSection(beatIndex: 3, counts: sectionCounts), "beat 3 does not start a section")
        expect(SectionDragMath.beatStartsSection(beatIndex: 4, counts: sectionCounts), "beat 4 starts the next section")
        expect(!SectionDragMath.beatStartsSection(beatIndex: 5, counts: sectionCounts), "beat 5 does not start a section")
        expectEqual(SectionDragMath.sungUnits("走过老街"), 4, "four hanzi are four sung units")
        expectEqual(SectionDragMath.sungUnits("走过，老街"), 4, "punctuation is not a sung unit")
        expectEqual(SectionDragMath.sungUnits("かな"), 2, "kana each count as one")
        expectEqual(SectionDragMath.sungUnits("hello"), 2, "hello is two vowel groups")
        expectEqual(SectionDragMath.sungUnits("we walk"), 2, "two english words")
        expectEqual(SectionDragMath.sungUnits("  "), 0, "blank lyrics have no sung units")
        expectEqual(SectionDragMath.lyricBeatTarget(stored: 8, meter: "4/4", lyrics: "走过老街"), 8, "a set beat count stays the writing target")
        expectEqual(SectionDragMath.lyricBeatTarget(stored: 0, meter: "4/4", lyrics: ""), 4, "empty unset section targets one bar")
        expectEqual(SectionDragMath.lyricBeatTarget(stored: 0, meter: "4/4", lyrics: "走过老街啊"), 8, "five sung units round up to two bars")
        expectEqual(SectionDragMath.lyricBeatTarget(stored: 0, meter: "3/4", lyrics: "走过老街"), 6, "four units on 3/4 round up to two bars")

        let beatFile = SectionLyricCodec.encode(
            marker: "[Verse]",
            body: "走过老街",
            translation: "old street",
            notes: "four beats",
            notesLabel: "段落笔记",
            beatCount: 8,
            meter: "4/4"
        )
        let beatFileText = beatFile.joined(separator: "\n")
        expect(beatFileText.contains("  Beats: 8"), "export writes the section beat count")
        expect(!beatFileText.contains("走过老街\n  Beats"), "beat count is not appended after the lyric line")
        let beatParsed = SectionLyricCodec.parseLyrics(beatFile)
        expectEqual(beatParsed.first?.beatCount ?? -1, 8, "import reads Beats")
        expectEqual(beatParsed.first?.body ?? "", "走过老街", "Beats is not sung lyrics")
        expectEqual(beatParsed.first?.translation ?? "", "old street", "Beats does not swallow translation")
        expectEqual(beatParsed.first?.notes ?? "", "four beats", "Beats does not swallow notes")
        let beatAlias = SectionLyricCodec.parseLyrics("""
        [Chorus]
        副歌
          拍数: 12
        """.components(separatedBy: "\n"))
        expectEqual(beatAlias.first?.beatCount ?? -1, 12, "拍数 is a beat-count alias")
        expectEqual(beatAlias.first?.body ?? "", "副歌", "拍数 is not mixed into the body")
        let oldWithoutBeats = SectionLyricCodec.parseLyrics("""
        [Verse]
        hello chorus
        """.components(separatedBy: "\n"))
        expectEqual(oldWithoutBeats.first?.beatCount ?? -1, 0, "old files without Beats stay unset")
        expectEqual(SectionLyricCodec.storedBeatCount(parsed: 0, meter: "4/4"), 0, "missing Beats is not stored as one bar")
        expectEqual(SectionLyricCodec.storedBeatCount(parsed: 8, meter: "4/4"), 8, "a multiple is stored as itself")
        let storedFive = SectionLyricCodec.storedBeatCount(parsed: 5, meter: "4/4")
        expect(storedFive > 0 && storedFive % 4 == 0 && storedFive != 5, "a non-multiple Beats value is stored aligned")
        expect(SectionLyricCodec.sectionBeatCount(in: "Beat: 4/4") == nil, "song meter Beat is not a section beat count")

        // 版本比较和远端版本载荷（测试注入，不联网）。

        expectEqual(AppReleaseMath.displayVersion, "v1.8.5", "display version is v1.8.5")
        expectEqual(AppReleaseMath.marketingVersion, "1.8.5", "marketing version is 1.8.5")
        expectEqual(AppReleaseMath.compare(local: "v1.8.0", remote: "v1.7.10"), 1, "1.8.0 is newer than GitHub 1.7.10")
        expectEqual(AppReleaseMath.compare(local: "v1.7.9", remote: "v1.7.10"), -1, "1.7.9 is older than 1.7.10")
        expectEqual(AppReleaseMath.compare(local: "v1.7.10 Extra", remote: "v1.7.10"), 0, "letter suffix does not change numeric compare")
        expectEqual(
            AppReleaseMath.decision(local: "v1.8.0", remoteTag: "v1.7.10"),
            .upToDate,
            "launch with local 1.8.0 vs GitHub 1.7.10 → no popup"
        )
        expectEqual(
            AppReleaseMath.decision(local: "v1.7.9", remoteTag: "v1.7.10"),
            .updateAvailable,
            "older local vs newer remote → update dialog"
        )
        expectEqual(
            AppReleaseMath.decision(local: "v1.7.10 Extra", remoteTag: "v1.7.10"),
            .upToDate,
            "equal numeric tags → no popup"
        )
        expectEqual(
            AppReleaseMath.decision(local: "v1.8.0", remoteTag: nil),
            .invalid,
            "missing remote tag → invalid (silent on launch)"
        )
        let ghJSON = """
        {"tag_name":"v1.7.10","body":"## Notes\\n- item","html_url":"https://github.com/VlanTech/Simple-Melody/releases/tag/v1.7.10"}
        """.data(using: .utf8)!
        let parsed = AppReleaseMath.parseGitHubRelease(jsonData: ghJSON)
        expectEqual(parsed?.tagName ?? "", "v1.7.10", "parse GitHub tag_name")
        expect((parsed?.body ?? "").contains("Notes"), "parse GitHub body")
        expectEqual(
            parsed?.htmlURL ?? "",
            "https://github.com/VlanTech/Simple-Melody/releases/tag/v1.7.10",
            "parse GitHub html_url"
        )
        expect(AppReleaseMath.parseGitHubRelease(jsonData: Data("{}".utf8)) == nil, "JSON without tag_name is nil")
        let req = AppReleaseMath.makeLatestRequest()
        expect(req.url?.absoluteString == AppReleaseMath.githubLatestURL, "request hits releases/latest")
        expect(req.value(forHTTPHeaderField: "User-Agent")?.contains("SimpleMelody") == true, "GitHub User-Agent set")

        // 更新日志的字母后缀折叠。

        expectEqual(ChangelogFold.numericStem("v1.7.10 Extra"), "v1.7.10", "Extra folds to numeric stem")
        expectEqual(ChangelogFold.numericStem("v1.7.9 GT5"), "v1.7.9", "GT5 folds to numeric stem")
        expectEqual(ChangelogFold.numericStem("v1.7.9 BugStable"), "v1.7.9", "BugStable folds to numeric stem")
        expectEqual(ChangelogFold.numericStem("v1.7.9 Test"), "v1.7.9", "Test folds to numeric stem")
        expectEqual(ChangelogFold.numericStem("v1.7 Beta"), "v1.7", "Beta after minor folds to v1.7")
        expectEqual(ChangelogFold.numericStem("v1.7.1"), "v1.7.1", "plain numeric stays")
        expectEqual(ChangelogFold.numericStem("v1.8.0"), "v1.8.0", "v1.8.0 stem unchanged")

        let folded = ChangelogFold.fold([
            ChangelogRow(version: "v1.8.0", date: "2026-09-19", isLatest: true, bodyMarkdown: "eight", bodyMarkdownZHT: "八", bodyMarkdownEN: "eight-en", bodyMarkdownJA: "八日"),
            ChangelogRow(version: "v1.7.10 Extra", date: "2026-09-17", isLatest: false, bodyMarkdown: "extra-body", bodyMarkdownZHT: "e-zht", bodyMarkdownEN: "e-en", bodyMarkdownJA: "e-ja"),
            ChangelogRow(version: "v1.7.10", date: "2026-06-26", isLatest: false, bodyMarkdown: "minecraft", bodyMarkdownZHT: "m-zht", bodyMarkdownEN: "m-en", bodyMarkdownJA: "m-ja"),
            ChangelogRow(version: "v1.7.9 GT5", date: "2026-06-25", isLatest: false, bodyMarkdown: "gt5", bodyMarkdownZHT: "", bodyMarkdownEN: "", bodyMarkdownJA: ""),
            ChangelogRow(version: "v1.7.9 Test", date: "2026-06-24", isLatest: false, bodyMarkdown: "test", bodyMarkdownZHT: "", bodyMarkdownEN: "", bodyMarkdownJA: ""),
            ChangelogRow(version: "v1.7 Beta", date: "2026-01-01", isLatest: false, bodyMarkdown: "beta", bodyMarkdownZHT: "", bodyMarkdownEN: "", bodyMarkdownJA: ""),
        ])
        expectEqual(folded.map(\.version), ["v1.8.0", "v1.7.10", "v1.7.9", "v1.7"], "stems only, letter tags gone")
        expect(folded[0].isLatest, "v1.8.0 remains the only latest")
        expect(!folded.dropFirst().contains(where: \.isLatest), "folded older stems are not latest")
        expect(!(folded.map(\.version).joined()).contains("Extra"), "no Extra heading")
        expect(!(folded.map(\.version).joined()).contains("GT"), "no GT heading")
        expect(!(folded.map(\.version).joined()).contains("Beta"), "no Beta heading")
        expectEqual(folded.first { $0.version == "v1.7.10" }?.date ?? "", "2026-06-26", "folded v1.7.10 keeps the numeric stem date")
        expect((folded.first { $0.version == "v1.7.10" }?.bodyMarkdown ?? "").contains("extra-body"), "1.7.10 keeps Extra body")
        expect((folded.first { $0.version == "v1.7.10" }?.bodyMarkdown ?? "").contains("minecraft"), "1.7.10 keeps memorial body")
        expect((folded.first { $0.version == "v1.7.9" }?.bodyMarkdown ?? "").contains("gt5"), "1.7.9 concatenates GT5")
        expect((folded.first { $0.version == "v1.7.9" }?.bodyMarkdown ?? "").contains("test"), "1.7.9 concatenates Test")

        // 预览说明和删除时的译文计数。

        expectEqual(
            LyricsPreviewCaption.text(notes: "a note", translation: "trans", source: .notes),
            "a note",
            "caption source notes → notes"
        )
        expect(
            LyricsPreviewCaption.text(notes: "  ", translation: "trans", source: .notes) == nil,
            "empty chosen notes stays hidden even if translation exists"
        )
        expectEqual(
            LyricsPreviewCaption.text(notes: "a note", translation: "trans", source: .translation),
            "trans",
            "caption source translation → translation"
        )
        expect(
            LyricsPreviewCaption.text(notes: "a note", translation: "", source: .translation) == nil,
            "empty chosen translation stays hidden"
        )
        let paired = LyricsPreviewCaption.translationRows(
            body: "line1\nline2\nline3",
            translation: "t1\nt2\nt3"
        )
        expectEqual(paired.map(\.lyric), ["line1", "line2", "line3"], "translation rows keep lyric lines")
        expectEqual(paired.map(\.translation), ["t1", "t2", "t3"], "each lyric line has the translation line below it")
        let gapped = LyricsPreviewCaption.translationRows(body: "a\nb\nc", translation: "A\n\nC")
        expectEqual(gapped.map(\.translation), ["A", nil, "C"], "a blank translation line does not shift later lines")
        let extra = LyricsPreviewCaption.translationRows(body: "a\nb", translation: "A\nB\nC")
        expectEqual(extra.map(\.lyric), ["a", "b", ""], "extra translation lines are kept")
        expectEqual(extra.map(\.translation), ["A", "B", "C"], "extra translation stays on its own row")
        expect(
            LyricsPreviewCaption.translationRows(body: "  ", translation: " \n ").isEmpty,
            "blank lyrics and blank translation produce no rows"
        )
        expectEqual(PreviewCaptionSource.ruby.rawValue, "ruby", "ruby caption raw value")
        expectEqual(PreviewCaptionSource(rawValue: "ruby"), .ruby, "stored ruby reloads as 注音")
        expectEqual(PreviewCaptionSource(rawValue: "notes"), .notes, "stored notes still reload as notes")
        expectEqual(PreviewCaptionSource(rawValue: "translation"), .translation, "stored translation still reloads as translation")
        expect(PreviewCaptionSource(rawValue: "no-such") == nil, "unknown caption source stays unknown")
        expectEqual(
            PreviewCaptionSource.allCases,
            [.notes, .translation, .ruby],
            "caption choices stay notes, translation, then 注音"
        )
        expect(
            LyricsPreviewCaption.text(notes: "a note", translation: "trans", source: .ruby) == nil,
            "注音 is not the notes or translation block"
        )

        func romaji(_ body: String, _ readings: [LyricReadingSpan] = []) -> [String?] {
            LyricsPreviewCaption.romajiRows(body: body, readings: readings).map(\.romaji)
        }
        func lines(_ values: String?...) -> [String?] { values }
        func rubyOnKanji(_ phonetic: String) -> [String?] {
            let base = "字" as NSString
            return romaji("字", [LyricReadingSpan(start: 0, length: base.length, phonetic: phonetic)])
        }
        let youon: [(String, String)] = [
            ("ちゃ", "cha"),
            ("ちょ", "cho"),
            ("チャ", "cha"),
            ("しゃしゅじょ", "sha shu jo"),
            ("きゃきゅきょ", "kya kyu kyo"),
            ("ちゃちゅちょ", "cha chu cho"),
            ("しゃしゅしょ", "sha shu sho"),
            ("じゃじゅじょ", "ja ju jo"),
            ("ぎゃぎゅぎょ", "gya gyu gyo"),
            ("にゃにゅにょ", "nya nyu nyo"),
            ("ひゃひゅひょ", "hya hyu hyo"),
            ("みゃみゅみょ", "mya myu myo"),
            ("りゃりゅりょ", "rya ryu ryo"),
            ("びゃびゅびょ", "bya byu byo"),
            ("ぴゃぴゅぴょ", "pya pyu pyo"),
            ("チャチュチョ", "cha chu cho"),
            ("キャキュキョ", "kya kyu kyo"),
            ("しちつふじをん", "shi chi tsu fu ji o n"),
            ("カータ", "kah ta"),
            ("ショー", "shoh"),
            ("しょう", "sho u"),
            ("ぢ", "di"),
            ("ヂ", "di"),
            ("ディ", "Di"),
            ("ぢディ", "di Di"),
            ("でぃ", "di"),
        ]
        for (kana, expected) in youon {
            let rows = LyricsPreviewCaption.romajiRows(body: kana, readings: [])
            expectEqual(rows.map(\.lyric), [kana], "\(kana) stays on its lyric line")
            expectEqual(rows.map(\.romaji), lines(expected), "\(kana) → \(expected)")
            expect(
                rows.first?.romaji?.unicodeScalars.allSatisfy(\.isASCII) == true,
                "\(kana) caption is romaji, not kana"
            )
        }
        expectEqual(rubyOnKanji("ちゃ"), romaji("ちゃ"), "ruby ちゃ uses the same converter as body kana")
        expectEqual(rubyOnKanji("カータ"), lines("kah ta"), "ruby カータ → kah ta")
        expectEqual(rubyOnKanji("ショー"), lines("shoh"), "ruby ショー → shoh")
        expectEqual(rubyOnKanji("しょう"), lines("sho u"), "ruby しょう → sho u")
        expectEqual(rubyOnKanji("ぢ"), lines("di"), "ruby ぢ → di")
        expectEqual(rubyOnKanji("ヂ"), lines("di"), "ruby ヂ → di")
        expectEqual(rubyOnKanji("ディ"), lines("Di"), "ruby ディ → Di")
        expectEqual(rubyOnKanji("ぢディ"), lines("di Di"), "ruby ぢディ → di Di")
        expectEqual(rubyOnKanji("   "), lines(nil), "empty ruby phonetic does not guess the kanji")
        let tea = "お茶カータ" as NSString
        let teaSpan = tea.range(of: "茶")
        expectEqual(
            romaji(tea as String, [LyricReadingSpan(start: teaSpan.location, length: teaSpan.length, phonetic: "ちゃ")]),
            lines("o cha kah ta"),
            "お茶カータ with 茶｜ちゃ → o cha kah ta"
        )
        expectEqual(romaji("お茶カータ"), lines("o kah ta"), "kanji without ruby adds no token")
        expectEqual(romaji("漢字"), lines(nil), "漢字 without ruby has no caption")
        expect(LyricsPreviewCaption.romajiRows(body: "", readings: []).isEmpty, "empty body has no romaji rows")
        expect(LyricsPreviewCaption.romajiRows(body: "  \n  ", readings: []).isEmpty, "blank body has no romaji rows")
        let twoLines = LyricsPreviewCaption.romajiRows(body: "ちゃ\nカータ", readings: [])
        expectEqual(twoLines.map(\.lyric), ["ちゃ", "カータ"], "two lyric lines stay split")
        expectEqual(twoLines.map(\.romaji), lines("cha", "kah ta"), "ちゃ / カータ do not bleed across the line")
        let lined = "漢字\nかな" as NSString
        let linedKanji = lined.range(of: "漢字")
        expectEqual(
            romaji(lined as String, [LyricReadingSpan(start: linedKanji.location, length: linedKanji.length, phonetic: "ちゃ")]),
            lines("cha", "ka na"),
            "a ruby span stays on its own line"
        )
        let second = "かな\nカータ" as NSString
        let secondSpan = second.range(of: "カータ")
        expectEqual(
            romaji(second as String, [LyricReadingSpan(start: secondSpan.location, length: secondSpan.length, phonetic: "ちゃ")]),
            lines("ka na", "cha"),
            "a ruby on the second line does not replace the first"
        )
        let overlapped = "漢字" as NSString
        expectEqual(
            romaji("漢字", [
                LyricReadingSpan(start: 0, length: overlapped.length, phonetic: "ちょ"),
                LyricReadingSpan(start: 0, length: 1, phonetic: "ちゃ"),
            ]),
            lines("cho"),
            "the longer span at the same start wins"
        )
        expect(
            romaji("ちゃ").compactMap { $0 }.joined(separator: " ").unicodeScalars.allSatisfy(\.isASCII),
            "caption examples contain no kana"
        )
        expectEqual(
            SongDeleteSummary.translationCount(["hello", "", "  ", "world"]),
            2,
            "non-empty translations counted"
        )
        let trashLine = SongDeleteSummary.formatCountsLine(
            sectionCount: 3,
            ideaCount: 2,
            translationCount: 1,
            includeLabel: "包含",
            sectionsLabel: "个段落",
            ideasLabel: "条灵感与设定",
            translationsLabel: "条译文"
        )
        expect(trashLine.contains("3"), "delete line has section count")
        expect(trashLine.contains("2"), "delete line has idea count")
        expect(trashLine.contains("1"), "delete line has translation count")
        expect(trashLine.contains("条译文"), "delete line includes 译文 label")

        // 按住 Command 时，笔记、译文和折叠作用于全曲。
        let batchStates: [SectionPanelState] = [
            SectionPanelState(panel: .none, collapsed: false),
            SectionPanelState(panel: .notes, collapsed: false),
            SectionPanelState(panel: .translation, collapsed: true),
            SectionPanelState(panel: .none, collapsed: true),
        ]
        let openNotes = SectionBatchAction.apply(states: batchStates, clickedIndex: 0, control: .notes, commandHeld: true)
        expectEqual(openNotes.map(\.panel), [SectionSidePanel.notes, .notes, .notes, .notes], "Command+笔记 on a closed section opens notes everywhere")
        expectEqual(openNotes[1], batchStates[1], "section already on notes is unchanged")
        expectEqual(openNotes[2].collapsed, true, "opening notes does not touch collapse")
        let closeNotes = SectionBatchAction.apply(states: openNotes, clickedIndex: 1, control: .notes, commandHeld: true)
        let closedPanels: [SectionSidePanel] = [.none, .none, .none, .none]
        expectEqual(closeNotes.map(\.panel), closedPanels, "Command+笔记 on an open section closes notes everywhere")
        let withTranslation = [
            SectionPanelState(panel: .notes, collapsed: false),
            SectionPanelState(panel: .translation, collapsed: false),
            SectionPanelState(panel: .none, collapsed: false),
        ]
        let closed = SectionBatchAction.apply(states: withTranslation, clickedIndex: 0, control: .notes, commandHeld: true)
        expectEqual(closed[1].panel, .translation, "sections showing 译文 stay when notes are closed")
        expectEqual(closed[2].panel, .none, "already-closed notes stay closed")
        expectEqual(closed[0].panel, .none, "open notes become closed")
        let openTrans = SectionBatchAction.apply(states: batchStates, clickedIndex: 0, control: .translation, commandHeld: true)
        let openedTranslation: [SectionSidePanel] = [.translation, .translation, .translation, .translation]
        expectEqual(openTrans.map(\.panel), openedTranslation, "Command+译文 opens translation everywhere")
        expectEqual(openTrans[2], batchStates[2], "section already on translation is unchanged")
        let closeTrans = SectionBatchAction.apply(states: openTrans, clickedIndex: 2, control: .translation, commandHeld: true)
        expect(closeTrans.allSatisfy { $0.panel != .translation }, "Command+译文 on an open section closes translation")
        expectEqual(closeTrans[1].panel, .none, "notes section changes to none only because it was not already closed-without-translation wait")
        // 关掉译文时，本来就是笔记的段落保持笔记。
        let notesAndTrans = [
            SectionPanelState(panel: .translation, collapsed: false),
            SectionPanelState(panel: .notes, collapsed: false),
        ]
        let transClosed = SectionBatchAction.apply(states: notesAndTrans, clickedIndex: 0, control: .translation, commandHeld: true)
        expectEqual(transClosed[0].panel, .none, "clicked translation closes")
        expectEqual(transClosed[1].panel, .notes, "notes section unchanged when closing translation")
        let folds = SectionBatchAction.apply(states: batchStates, clickedIndex: 0, control: .collapse, commandHeld: true)
        let allCollapsed = [true, true, true, true]
        expectEqual(folds.map(\.collapsed), allCollapsed, "Command+折叠 on an expanded section collapses all")
        expectEqual(folds[2], SectionPanelState(panel: .translation, collapsed: true), "already collapsed section keeps its panel")
        expectEqual(folds[3], batchStates[3], "already collapsed section is unchanged")
        let unfolds = SectionBatchAction.apply(states: folds, clickedIndex: 2, control: .collapse, commandHeld: true)
        let allExpanded = [false, false, false, false]
        expectEqual(unfolds.map(\.collapsed), allExpanded, "Command+折叠 on a collapsed section expands all")
        let single = SectionBatchAction.apply(states: batchStates, clickedIndex: 0, control: .notes, commandHeld: false)
        expectEqual(single[0].panel, .notes, "plain click opens only the clicked section")
        expectEqual(single[1], batchStates[1], "plain click leaves other sections")
        expectEqual(single[2], batchStates[2], "plain click leaves other sections 2")
        expectEqual(single[3], batchStates[3], "plain click leaves other sections 3")
        let exclusivity = SectionBatchAction.apply(
            states: [SectionPanelState(panel: .notes, collapsed: false)],
            clickedIndex: 0,
            control: .translation,
            commandHeld: false
        )
        expectEqual(exclusivity[0].panel, .translation, "opening translation on one section clears notes")

        // 更新日志界面显示的不是 Markdown。
        let rendered = ChangelogDisplayText.fromMarkdown("""
        ## 新增
        - first **bold** item
        ## 修复
        - uses `code` and more
        """)
        expect(rendered.contains("【新增】"), "heading ## becomes 【】")
        expect(!rendered.contains("## "), "no leftover markdown heading")
        expect(rendered.contains("• first bold item"), "list dash becomes bullet; ** stripped")
        expect(!rendered.contains("- first"), "markdown dash list is not shown raw")
        expect(rendered.contains("• uses code and more"), "backticks stripped")
        expect(!rendered.contains("`code`"), "inline code fences not shown")
        let alreadyPlain = ChangelogDisplayText.fromMarkdown("【新增】\n• already converted")
        expect(alreadyPlain.contains("【新增】"), "plain 【】 passthrough")
        expect(alreadyPlain.contains("• already converted"), "plain bullet passthrough")

        // 界面语言。
        expectEqual(AppLanguage.detect(from: "ko"), .korean, "ko → 韩语")
        expectEqual(AppLanguage.detect(from: "ko-KR"), .korean, "ko-KR → 韩语")
        expectEqual(AppLanguage.detect(from: "es"), .spanish, "es → 西班牙语")
        expectEqual(AppLanguage.detect(from: "es-ES"), .spanish, "es-ES → 西班牙语")
        expectEqual(AppLanguage.detect(from: "zh-Hans"), .simplifiedChinese, "zh-Hans unchanged")
        expectEqual(AppLanguage.detect(from: "zh-CN"), .simplifiedChinese, "zh-CN unchanged")
        expectEqual(AppLanguage.detect(from: "zh-Hant"), .traditionalChinese, "zh-Hant unchanged")
        expectEqual(AppLanguage.detect(from: "zh-TW"), .traditionalChinese, "zh-TW unchanged")
        expectEqual(AppLanguage.detect(from: "ja"), .japanese, "ja unchanged")
        expectEqual(AppLanguage.detect(from: "ja-JP"), .japanese, "ja-JP unchanged")
        expectEqual(AppLanguage.detect(from: "en"), .english, "en unchanged")
        expectEqual(AppLanguage.detect(from: "en-US"), .english, "en-US unchanged")
        expectEqual(AppLanguage.korean.displayName, "한국어", "picker name 한국어")
        expectEqual(AppLanguage.spanish.displayName, "Español", "picker name Español")

        let system = LanguagePreference.followSystemToken
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "ko"), .korean, "follow system ko → 韩语")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "ko-KR"), .korean, "follow system ko-KR → 韩语")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "es"), .spanish, "follow system es → 西班牙语")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "es-ES"), .spanish, "follow system es-ES → 西班牙语")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "zh-Hans"), .simplifiedChinese, "follow system zh-Hans unchanged")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "zh-Hant"), .traditionalChinese, "follow system zh-Hant unchanged")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "zh-TW"), .traditionalChinese, "follow system zh-TW unchanged")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "ja"), .japanese, "follow system ja unchanged")
        expectEqual(LanguagePreference.resolve(stored: system, preferred: "en"), .english, "follow system en unchanged")
        expectEqual(LanguagePreference.resolve(stored: "ja", preferred: "ko-KR"), .japanese, "fixed language ignores the preferred tag")
        expectEqual(LanguagePreference.resolve(stored: "zh-Hans", preferred: "es-ES"), .simplifiedChinese, "stored zh-Hans stays 简体")
        expectEqual(LanguagePreference.resolve(stored: "zh-Hant", preferred: "en"), .traditionalChinese, "stored zh-Hant stays 繁体")
        expectEqual(LanguagePreference.resolve(stored: "ko", preferred: "en-US"), .korean, "stored ko stays 韩语")
        expectEqual(LanguagePreference.resolve(stored: "es", preferred: "ja-JP"), .spanish, "stored es stays 西班牙语")
        let tables = LocalizationManager.translationTable
        let langs: [AppLanguage] = [.simplifiedChinese, .traditionalChinese, .english, .japanese, .korean, .spanish]
        let keySets = langs.map { Set(tables[$0]?.keys.map { $0 } ?? []) }
        expect(keySets.allSatisfy { $0 == keySets[0] }, "six language tables share one key set")
        var empty = 0
        var koCopies = 0
        var esCopies = 0
        for key in keySets[0] {
            for lang in langs {
                let value = tables[lang]?[key] ?? ""
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { empty += 1 }
            }
            let zh = tables[.simplifiedChinese]?[key] ?? ""
            let ko = tables[.korean]?[key] ?? ""
            let es = tables[.spanish]?[key] ?? ""
            func asciiOnly(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.value < 128 } }
            if ko == zh && !asciiOnly(ko) { koCopies += 1 }
            if es == zh && !asciiOnly(es) { esCopies += 1 }
        }
        expectEqual(empty, 0, "every localization value is non-empty")
        expectEqual(koCopies, 0, "Korean is not a copy of 简体 except ASCII tokens")
        expectEqual(esCopies, 0, "Spanish is not a copy of 简体 except ASCII tokens")
        let followLabels: [(AppLanguage, String)] = [
            (.simplifiedChinese, "跟随系统"),
            (.traditionalChinese, "跟隨系統"),
            (.english, "Follow System"),
            (.japanese, "システムに合わせる"),
            (.korean, "시스템을 따름"),
            (.spanish, "Seguir el sistema"),
        ]
        for (lang, label) in followLabels {
            expectEqual(tables[lang]?["跟随系统"] ?? "", label, "\(lang.rawValue) 跟随系统 label")
        }
        let fontSizeLabels: [(AppLanguage, String, String, String)] = [
            (.simplifiedChinese, "字体大小", "较小", "较大"),
            (.traditionalChinese, "字體大小", "較小", "較大"),
            (.english, "Font size", "Smaller", "Larger"),
            (.japanese, "フォントサイズ", "小さく", "大きく"),
            (.korean, "글자 크기", "작게", "크게"),
            (.spanish, "Tamaño de letra", "Más pequeño", "Más grande"),
        ]
        for (lang, size, smaller, larger) in fontSizeLabels {
            expectEqual(tables[lang]?["字体大小"] ?? "", size, "\(lang.rawValue) 字体大小 label")
            expectEqual(tables[lang]?["较小"] ?? "", smaller, "\(lang.rawValue) 较小 label")
            expectEqual(tables[lang]?["较大"] ?? "", larger, "\(lang.rawValue) 较大 label")
        }
        let sectionImagineNames: [(AppLanguage, String)] = [
            (.simplifiedChinese, "段落Imagine"),
            (.traditionalChinese, "段落Imagine"),
            (.english, "Section Imagine"),
            (.japanese, "段落 Imagine"),
            (.korean, "단락 Imagine"),
            (.spanish, "Imagine de sección"),
        ]
        for (lang, expected) in sectionImagineNames {
            expectEqual(tables[lang]?["段落Imagine"] ?? "", expected, "\(lang.rawValue) 段落Imagine name")
        }
        for lang in langs {
            expect(!(tables[lang]?["注音可以撤回"] ?? "").isEmpty, "\(lang.rawValue) has furigana warning title")
            expect(!(tables[lang]?["注音会改动读音，可以用 Command+Z 撤回。模型仍可能写错。确定要继续吗？"] ?? "").isEmpty, "\(lang.rawValue) has furigana warning body")
            expect(!(tables[lang]?["创意可以撤回"] ?? "").isEmpty, "\(lang.rawValue) has creative warning title")
            expect((tables[lang]?["注音可能无法撤销或改错"] ?? "").isEmpty, "\(lang.rawValue) dropped the old furigana warning title")
            expect(!(tables[lang]?["没有歌词的段落不会注音"] ?? "").isEmpty, "\(lang.rawValue) has empty-lyrics furigana message")
            expect(!(tables[lang]?["请先选中要注音的汉字"] ?? "").isEmpty, "\(lang.rawValue) has select-kanji-first alert")
        }
        expectEqual(tables[.english]?["注音"] ?? "", "Furigana", "English 注音 label")
        expectEqual(tables[.japanese]?["注音"] ?? "", "ふりがな", "Japanese 注音 label")
        expectEqual(tables[.simplifiedChinese]?["注音"] ?? "", "注音", "简体 注音 label stays")
        expectEqual(tables[.traditionalChinese]?["注音"] ?? "", "注音", "繁体 注音 label stays")
        expectEqual(tables[.korean]?["注音"] ?? "", "후리가나", "Korean 注音 label stays")
        expectEqual(tables[.spanish]?["注音"] ?? "", "Furigana", "Spanish 注音 label stays")
        let captionBlurbs: [(AppLanguage, String)] = [
            (.simplifiedChinese, "歌词预览里每段正文下方的说明文字，可在笔记、译文与注音之间切换。注音显示罗马音而不是假名；空内容不显示。"),
            (.traditionalChinese, "歌詞預覽裡每段正文下方的說明文字，可在筆記、譯文與注音之間切換。注音顯示羅馬音而不是假名；空內容不顯示。"),
            (.english, "The small type under each preview section: notes, translation, or furigana. The furigana choice shows romaji, not kana. Empty stays hidden."),
            (.japanese, "プレビュー各セクション下の小字をメモ / 訳文 / ふりがなで切り替え。ふりがなは仮名ではなくローマ字です。空なら表示しません。"),
            (.korean, "가사 미리보기에서 각 섹션 본문 아래의 작은 글입니다. 메모, 번역, 후리가나 중 고를 수 있으며, 후리가나는 가나가 아니라 로마자이고, 비어 있으면 숨깁니다."),
            (.spanish, "El texto pequeño bajo cada sección de la vista previa: notas, traducción o furigana. Furigana muestra romaji, no kana. Si está vacío, no se muestra."),
        ]
        for (lang, blurb) in captionBlurbs {
            expectEqual(tables[lang]?["预览段落小字说明"] ?? "", blurb, "\(lang.rawValue) preview caption blurb")
        }
        let exportByContent: [(AppLanguage, String, String, String)] = [
            (.simplifiedChinese, "按内容导出", "导出选中内容", "歌词正文"),
            (.traditionalChinese, "按內容匯出", "匯出選中內容", "歌詞正文"),
            (.english, "Export by content", "Export selected content", "Lyrics"),
            (.japanese, "内容を選んでエクスポート", "選択した内容をエクスポート", "歌詞本文"),
            (.korean, "내용 골라 내보내기", "선택한 내용 내보내기", "가사 본문"),
            (.spanish, "Exportar por contenido", "Exportar lo seleccionado", "Letra"),
        ]
        for (lang, byContent, selected, body) in exportByContent {
            expectEqual(tables[lang]?["按内容导出"] ?? "", byContent, "\(lang.rawValue) 按内容导出")
            expectEqual(tables[lang]?["导出选中内容"] ?? "", selected, "\(lang.rawValue) 导出选中内容")
            expectEqual(tables[lang]?["歌词正文"] ?? "", body, "\(lang.rawValue) 歌词正文")
        }
        let largeModelHint = "建议选用参数量更大的模型，以便翻译、注音和创作更准确"
        for lang in langs {
            let hint = tables[lang]?[largeModelHint] ?? ""
            expect(!hint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(lang.rawValue) large-parameter model hint")
        }

        let retiredHints = [
            "Skill 需要移交给拥有 Agent 能力的智能体",
            "Skill 需要移交給擁有 Agent 能力的智能體",
            "Skills must be handed off to an Agent-capable AI",
            "Skill は Agent 能力を持つ AI に引き渡す必要があります",
            "Skill은 에이전트 능력이 있는 AI에게 넘겨야 합니다",
            "La habilidad debe pasarse a una IA con capacidad de agente",
        ]
        let hintKey = "Skill需要移交给有文件处理能力的LLM"
        for lang in langs {
            let bag = Set((tables[lang] ?? [:]).keys).union(tables[lang]?.values.map { $0 } ?? [])
            for retired in retiredHints {
                expect(!bag.contains(retired), "\(lang.rawValue) no longer has the Agent-capable hint")
            }
            expect(tables[lang]?[hintKey] != nil, "\(lang.rawValue) has the file-capable LLM hint key")
        }
        expectEqual(tables[.simplifiedChinese]?[hintKey] ?? "", hintKey, "simplified hint is the new sentence")
        let hintTranslations: [(AppLanguage, String)] = [
            (.traditionalChinese, "Skill需要移交給有檔案處理能力的LLM"),
            (.english, "The Skill must be handed to an LLM that can handle files"),
            (.japanese, "Skill はファイルを扱える LLM に引き渡す必要があります"),
            (.korean, "Skill은 파일을 처리할 수 있는 LLM에게 넘겨야 합니다"),
            (.spanish, "La habilidad debe pasarse a un LLM que sí pueda manejar archivos"),
        ]
        for (lang, expected) in hintTranslations {
            let value = tables[lang]?[hintKey] ?? ""
            expectEqual(value, expected, "\(lang.rawValue) hint translates the file-capable LLM sentence")
            expect(value != hintKey, "\(lang.rawValue) hint is not a copy of 简体")
            expect(!value.isEmpty, "\(lang.rawValue) hint is non-empty")
        }
        expect(
            tables[.simplifiedChinese]?["把 .smelody.txt 歌词文件发给 AI Agent"] != nil,
            "other Agent wording on the skill page stays"
        )

        // 歌词注音与原文对应。
        let lyrics = "東京は"
        let tokyo = LyricsRubySpan(rangeStart: 0, rangeLength: 2, original: "東京", phonetic: "とうきょう")
        let rubyFont = NSFont.systemFont(ofSize: 16)
        let withRuby = LyricsRubyMath.attributedString(lyrics: lyrics, annotations: [tokyo], font: rubyFont)
        let withoutRuby = LyricsRubyMath.attributedString(lyrics: lyrics, annotations: [], font: rubyFont)
        expectEqual(withRuby.string, lyrics, "storage string stays 東京は")
        expectEqual(withoutRuby.string, lyrics, "unannotated storage string stays 東京は")
        expectEqual(LyricsRubyMath.rubyText(at: 0, in: withRuby) ?? "", "とうきょう", "東京 has ruby とうきょう")
        expectEqual(LyricsRubyMath.rubyText(at: 1, in: withRuby) ?? "", "とうきょう", "京 shares the 東京 ruby run")
        expect(LyricsRubyMath.rubyText(at: 2, in: withRuby) == nil, "は has no ruby")
        var tokyoRange = NSRange(location: 0, length: 0)
        let tokyoAttrs = withRuby.attributes(at: 0, effectiveRange: &tokyoRange)
        expectEqual(tokyoRange, NSRange(location: 0, length: 2), "ruby run covers 東京")
        let factor = LyricsRubyMath.rubySizeFactor(in: tokyoAttrs) ?? 1
        expect(factor < 1, "ruby size factor is smaller than the base glyphs")
        expectEqual(factor, LyricsRubyMath.rubySizeFactor, "ruby size factor is the shipped 0.5")
        let afterText = (tokyoAttrs[LyricsRubyMath.rubyAttributeName] as! CTRubyAnnotation)
        expect(CTRubyAnnotationGetTextForPosition(afterText, .after) == nil || (CTRubyAnnotationGetTextForPosition(afterText, .after) as String?)?.isEmpty == true, "ruby position is before (above), not after")
        expect(LyricsRubyMath.rubyText(at: 0, in: withoutRuby) == nil, "no annotations yields no ruby")
        expect(!LyricsRubyMath.containsRuby(withoutRuby), "empty annotation list has no ruby attributes")
        let rubyHeight = LyricsRubyMath.usedHeight(withRuby, width: 240)
        let plainHeight = LyricsRubyMath.usedHeight(withoutRuby, width: 240)
        expect(rubyHeight > plainHeight, "framesetter height with ruby is greater than without")

        let extraRuby = LyricsRubyMath.extraLineHeight(fontSize: 16)
        expect(extraRuby > 0, "ruby band has height")
        let baseCaret = LyricsRubyMath.baseLineHeight(font: rubyFont)
        expect(baseCaret > 0, "kanji line height is positive")
        let tallCaret = CGRect(x: 4, y: 0, width: 1, height: extraRuby + baseCaret)
        let trimmedCaret = LyricsRubyMath.caretRect(
            from: tallCaret,
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: true
        )
        expectEqual(trimmedCaret.height, baseCaret, "caret height covers the kanji, not the ruby")
        expectEqual(trimmedCaret.origin.y, extraRuby, "caret starts below the ruby band")
        let doubleExtraCaret = CGRect(x: 4, y: 0, width: 1, height: extraRuby * 2 + baseCaret)
        let pinnedCaret = LyricsRubyMath.caretRect(
            from: doubleExtraCaret,
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: true
        )
        expectEqual(pinnedCaret.height, baseCaret, "double-extra fragment still pins the caret to the kanji")
        expectEqual(pinnedCaret.origin.y, extraRuby * 2, "pinned caret sits on the kanji at the bottom of the fragment")
        let shortOnRuby = LyricsRubyMath.caretRect(
            from: CGRect(x: 4, y: 0, width: 1, height: baseCaret),
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: true
        )
        expectEqual(shortOnRuby.origin.y, extraRuby, "font-height caret on a ruby line moves down onto the kanji")
        expectEqual(shortOnRuby.height, baseCaret, "shifted caret keeps the kanji height")
        let plainCaret = LyricsRubyMath.caretRect(
            from: CGRect(x: 4, y: 0, width: 1, height: 20),
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: false
        )
        expectEqual(plainCaret.height, CGFloat(20), "caret on a line without ruby stays the base height")
        expectEqual(plainCaret.origin.y, CGFloat(0), "caret on a line without ruby is not shifted")
        expectEqual(LyricsRubyMath.systemCaretWidth, CGFloat(2), "search-field caret is the system 2pt bar")
        expectEqual(LyricsRubyMath.caretWidth(fontSize: 13), LyricsRubyMath.systemCaretWidth, "small type keeps the system caret width")
        expectEqual(LyricsRubyMath.caretWidth(fontSize: 16), LyricsRubyMath.systemCaretWidth, "default 16pt caret matches the song-search field")
        expectEqual(LyricsRubyMath.caretWidth(fontSize: 22), LyricsRubyMath.systemCaretWidth, "larger type still uses the system caret width")
        expectEqual(LyricsRubyMath.caretColor, NSColor.textInsertionPointColor, "caret uses the system insertion color, not body text")
        expectEqual(LyricsRubyMath.caretMoveDuration, TimeInterval(0.1), "caret move duration is a short linear slide")
        expect(
            LyricsRubyMath.shouldAnimateCaretMove(
                from: CGRect(x: 4, y: 10, width: 2, height: 16),
                to: CGRect(x: 20, y: 10, width: 2, height: 16)
            ),
            "moving to another glyph animates"
        )
        expect(
            !LyricsRubyMath.shouldAnimateCaretMove(
                from: CGRect(x: 4, y: 10, width: 2, height: 16),
                to: CGRect(x: 4.2, y: 10, width: 2, height: 16)
            ),
            "sub-pixel jitter does not animate"
        )
        expect(
            !LyricsRubyMath.shouldAnimateCaretMove(from: .null, to: CGRect(x: 4, y: 10, width: 2, height: 16)),
            "first placement does not animate"
        )

        // 选区范围不变。底色碰到换行时停在最后一个字，不把行尾空白涂上。
        let textEnd = LyricsRubyMath.selectionTextEndX(
            lineMinX: 0,
            glyphLocations: [(0x6D88, 5), (10, 192.79)]
        )
        expectEqual(textEnd ?? -1, CGFloat(192.79), "text end is where the line break glyph starts")
        expect(
            LyricsRubyMath.selectionTextEndX(lineMinX: 0, glyphLocations: [(10, 5)]) == nil,
            "an empty line does not clip its selection bar"
        )
        expect(
            LyricsRubyMath.selectionTextEndX(lineMinX: 0, glyphLocations: [(0x3042, 5)]) == nil,
            "a line without a break keeps AppKit's rect"
        )
        let ink = textEnd ?? 0
        let glyphsOnly = CGRect(x: 5, y: 0, width: 187.79, height: 18)
        expectEqual(
            LyricsRubyMath.selectionHighlightRect(proposed: glyphsOnly, textEndX: ink),
            Optional(glyphsOnly),
            "a selection that already ends on the last glyph is unchanged"
        )
        let throughBreak = CGRect(x: 5, y: 0, width: 470, height: 18)
        expectEqual(
            LyricsRubyMath.selectionHighlightRect(proposed: throughBreak, textEndX: ink),
            Optional(CGRect(x: 5, y: 0, width: ink - 5, height: 18)),
            "a selection that includes the line break stops at the last glyph"
        )
        expect(
            LyricsRubyMath.selectionHighlightRect(
                proposed: CGRect(x: ink, y: 0, width: 282.21, height: 18),
                textEndX: ink
            ) == nil,
            "the trailing blank after the last glyph is not painted"
        )
        let inside = CGRect(x: 66.43, y: 0, width: 40, height: 18)
        expectEqual(
            LyricsRubyMath.selectionHighlightRect(proposed: inside, textEndX: ink),
            Optional(inside),
            "a selection in the middle of the line stays"
        )
        let emptyLine = CGRect(x: 5, y: 18, width: 470, height: 18)
        expectEqual(
            LyricsRubyMath.selectionHighlightRect(proposed: emptyLine, textEndX: nil),
            Optional(emptyLine),
            "a selected empty line still shows its bar"
        )
        let bands = [
            LyricsRubyMath.SelectionLineBand(minY: 0, maxY: 28, textEndX: 163),
            LyricsRubyMath.SelectionLineBand(minY: 28, maxY: 56, textEndX: 225),
            LyricsRubyMath.SelectionLineBand(minY: 56, maxY: 84, textEndX: 177),
            LyricsRubyMath.SelectionLineBand(minY: 84, maxY: 112, textEndX: 192),
        ]
        let block = CGRect(x: 5, y: 28, width: 510, height: 84)
        let blockSlices = LyricsRubyMath.selectionHighlightRects(proposed: block, lines: bands) ?? []
        expectEqual(blockSlices.count, 3, "a block covering later lines is split per line")
        expectEqual(
            blockSlices.first ?? .zero,
            CGRect(x: 5, y: 28, width: 220, height: 28),
            "the longer middle line is not clipped to the line above"
        )
        expectEqual(
            blockSlices.dropFirst().first ?? .zero,
            CGRect(x: 5, y: 56, width: 172, height: 28),
            "the next line stops at its own last glyph"
        )
        let partialLine = CGRect(x: 102, y: 0, width: 413, height: 28)
        let partialSlices = LyricsRubyMath.selectionHighlightRects(proposed: partialLine, lines: bands) ?? []
        expectEqual(partialSlices.count, 1, "the first partial line stays one slice")
        expectEqual(
            partialSlices.first ?? .zero,
            CGRect(x: 102, y: 0, width: 61, height: 28),
            "a partial line stops at its own last glyph"
        )
        let tailOnly = CGRect(x: 225, y: 28, width: 290, height: 28)
        expectEqual(
            LyricsRubyMath.selectionHighlightRects(proposed: tailOnly, lines: bands) ?? [CGRect(x: 1, y: 1, width: 1, height: 1)],
            [],
            "a trailing blank slice is not painted"
        )
        expect(
            LyricsRubyMath.selectionHighlightRects(
                proposed: CGRect(x: 5, y: 200, width: 40, height: 10),
                lines: bands
            ) == nil,
            "a rect on no line is left unchanged"
        )
        let lineBreakHit = "かな\n" as NSString
        expectEqual(
            LyricsRubyMath.proposedWordHit(in: lineBreakHit, proposed: NSRange(location: 2, length: 1)),
            NSRange(location: 1, length: 1),
            "double-click on the line break targets the last character"
        )
        expectEqual(
            LyricsRubyMath.proposedWordHit(in: lineBreakHit, proposed: NSRange(location: 2, length: 0)),
            NSRange(location: 1, length: 1),
            "a caret on the line break targets the last character"
        )
        expectEqual(
            LyricsRubyMath.proposedWordHit(in: lineBreakHit, proposed: NSRange(location: 1, length: 1)),
            NSRange(location: 1, length: 1),
            "double-click on a character stays on that character"
        )
        let blankLine = "abc\n\ndef" as NSString
        expectEqual(
            LyricsRubyMath.proposedWordHit(in: blankLine, proposed: NSRange(location: 3, length: 1)),
            NSRange(location: 2, length: 1),
            "double-click past the line targets its last character"
        )
        expectEqual(
            LyricsRubyMath.proposedWordHit(in: blankLine, proposed: NSRange(location: 4, length: 1)),
            NSRange(location: 4, length: 1),
            "double-click on an empty line does not jump upward"
        )
        let inserted = LyricsRubyMath.insertionRect(
            fragment: tallCaret,
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: true,
            fontSize: 16
        )
        expectEqual(inserted.height, baseCaret, "insertion height covers the kanji, not the ruby")
        expectEqual(inserted.origin.y, extraRuby, "insertion starts below the ruby band")
        expectEqual(inserted.origin.x, tallCaret.origin.x, "insertion keeps the glyph x")
        expectEqual(inserted.width, LyricsRubyMath.systemCaretWidth, "placeholder width becomes the system caret width")
        let proposedInserted = LyricsRubyMath.insertionRect(
            fragment: CGRect(x: 4, y: 0, width: 2, height: extraRuby + baseCaret),
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: true,
            fontSize: 16
        )
        expectEqual(proposedInserted.width, CGFloat(2), "AppKit's 2pt insertion width is kept")
        let shortInserted = LyricsRubyMath.insertionRect(
            fragment: CGRect(x: 4, y: 0, width: 1, height: baseCaret),
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: true,
            fontSize: 16
        )
        expectEqual(shortInserted.origin.y, extraRuby, "font-height insertion on a ruby line moves down onto the kanji")
        expectEqual(shortInserted.height, baseCaret, "shifted insertion keeps the kanji height")
        let plainInserted = LyricsRubyMath.insertionRect(
            fragment: CGRect(x: 4, y: 0, width: 1, height: 20),
            extraRubyHeight: extraRuby,
            baseLineHeight: baseCaret,
            lineHasRuby: false,
            fontSize: 22
        )
        expectEqual(plainInserted.height, CGFloat(20), "plain-line insertion stays the base height")
        expectEqual(plainInserted.origin.y, CGFloat(0), "plain-line insertion is not shifted")
        expectEqual(plainInserted.width, LyricsRubyMath.systemCaretWidth, "plain-line insertion uses the system caret width")
        // 指针：编辑框内一律 I 形，只有可点按的注音那一块给箭头
        expectEqual(LyricsRubyMath.pointerKind(overTappableRuby: true), .arrow, "the pointer is an arrow over a reading that can be clicked")
        expectEqual(LyricsRubyMath.pointerKind(overTappableRuby: false), .iBeam, "everywhere else in the lyrics box stays an I-beam")
        let tapRect = LyricsRubyMath.rubyHitRect(
            baseBox: CGRect(x: 10, y: 0, width: 32, height: 20),
            rubyWidth: 14,
            lineMinY: 4,
            extraRubyHeight: extraRuby
        )
        expectEqual(tapRect, CGRect(x: 10, y: 4, width: 32, height: extraRuby), "a reading shorter than its kanji keeps the kanji width")
        expect(tapRect.contains(CGPoint(x: 26, y: 4 + extraRuby / 2)), "the middle of the ruby band is clickable")
        expect(!tapRect.contains(CGPoint(x: 26, y: 4 + extraRuby + 1)), "the kanji just under the band is not clickable")
        expect(!tapRect.contains(CGPoint(x: 60, y: 4 + extraRuby / 2)), "the empty space beside the reading is not clickable")
        let wideTapRect = LyricsRubyMath.rubyHitRect(
            baseBox: CGRect(x: 10, y: 0, width: 32, height: 20),
            rubyWidth: 48,
            lineMinY: 4,
            extraRubyHeight: extraRuby
        )
        expect(wideTapRect.width > tapRect.width, "a reading wider than its kanji widens the clickable box")
        expectEqual(wideTapRect.midX, tapRect.midX, "the widened box stays centered on the kanji")
        let hit = LyricsRubyMath.rubyHitXRange(baseMinX: 10, baseWidth: 16, rubyWidth: 40)
        expect(hit.maxX - hit.minX >= 40, "ruby hit box covers a reading wider than the kanji")

        // 段首长注音不得画出栏的左右边。左边顶住时向右错开。
        let rubyColumn = LyricsRubyMath.rubyColumnLimit(
            lineMinX: 8, lineMaxX: 208,
            viewMinX: 0, viewMaxX: 220
        )
        expectEqual(rubyColumn.minX, CGFloat(8), "栏左边取行与视图中更靠内的一边")
        expectEqual(rubyColumn.maxX, CGFloat(208), "栏右边取行与视图中更靠内的一边")
        let unready = LyricsRubyMath.rubyColumnLimit(
            lineMinX: 0, lineMaxX: 180,
            viewMinX: 0, viewMaxX: 0
        )
        expectEqual(unready.minX, CGFloat(0), "视图还没宽度时沿用行的左边")
        expectEqual(unready.maxX, CGFloat(180), "视图还没宽度时沿用行的右边")
        let centeredRuby = LyricsRubyMath.rubyDrawX(
            baseMinX: 40, baseWidth: 32, rubyWidth: 20,
            limitMinX: 0, limitMaxX: 200
        )
        expectEqual(centeredRuby, CGFloat(46), "放得下的注音仍居中在汉字上")
        let leftNatural = CGFloat(0) + (16 - 40) / 2
        let leftPinned = LyricsRubyMath.rubyDrawX(
            baseMinX: 0, baseWidth: 16, rubyWidth: 40,
            limitMinX: 0, limitMaxX: 200
        )
        expect(leftPinned > leftNatural, "段首长注音向右错开")
        expectEqual(leftPinned, CGFloat(0), "段首长注音贴住左边，不画出栏外")
        expect(leftPinned + 40 <= 200, "向右错开后仍不超过右边")
        let rightPinned = LyricsRubyMath.rubyDrawX(
            baseMinX: 180, baseWidth: 16, rubyWidth: 40,
            limitMinX: 0, limitMaxX: 200
        )
        expectEqual(rightPinned, CGFloat(160), "行末长注音向左收，贴住右边")
        expect(rightPinned + 40 <= 200, "行末注音不超过右边")
        expect(rightPinned >= 0, "行末注音也不越过左边")
        let tooWide = LyricsRubyMath.rubyDrawX(
            baseMinX: 10, baseWidth: 16, rubyWidth: 300,
            limitMinX: 0, limitMaxX: 200
        )
        expectEqual(tooWide, CGFloat(0), "比整栏还宽的注音贴住左边")
        let shiftedHit = LyricsRubyMath.rubyHitRect(
            baseBox: CGRect(x: 0, y: 0, width: 16, height: 20),
            rubyWidth: 40,
            lineMinY: 4,
            extraRubyHeight: extraRuby,
            limitMinX: 0,
            limitMaxX: 200
        )
        expectEqual(shiftedHit.minX, CGFloat(0), "段首点击区跟着错开，不伸出左边")
        expectEqual(shiftedHit.maxX, CGFloat(40), "段首点击区盖住向右错开的整段读音")
        expect(shiftedHit.maxX <= 200, "段首点击区不超过右边")
        let rightHit = LyricsRubyMath.rubyHitXRange(
            baseMinX: 180, baseWidth: 16, rubyWidth: 40,
            limitMinX: 0, limitMaxX: 200
        )
        expectEqual(rightHit.minX, CGFloat(160), "行末点击区跟着向左错开")
        expectEqual(rightHit.maxX, CGFloat(200), "行末点击区贴住右边")
        let fittedHit = LyricsRubyMath.rubyHitXRange(
            baseMinX: 40, baseWidth: 32, rubyWidth: 20,
            limitMinX: 0, limitMaxX: 200
        )
        expectEqual(fittedHit.minX, CGFloat(40), "不越界的短注音点击区仍是汉字宽度")
        expectEqual(fittedHit.maxX, CGFloat(72), "短注音点击区右端仍在汉字右端")

        // MARK: 歌词改动后注音跟着挪（假名必须压在自己的汉字上）
        let before = "君と東京の街" as NSString   // 東京 在 [2,2)
        let insertedHead = "あ君と東京の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 0, length: 0), replacement: "あ", updatedText: insertedHead
            ),
            .keep(rangeStart: 3, rangeLength: 2),
            "在注音前面插入：注音整体右移"
        )
        let deletedHead = "と東京の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 0, length: 1), replacement: "", updatedText: deletedHead
            ),
            .keep(rangeStart: 1, rangeLength: 2),
            "在注音前面删除：注音整体左移"
        )
        let appended = "君と東京の街を歩いた" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 6, length: 0), replacement: "を歩いた", updatedText: appended
            ),
            .keep(rangeStart: 2, rangeLength: 2),
            "在注音后面改动：注音范围不动"
        )
        let replacedInside = "君と東坂の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 3, length: 1), replacement: "坂", updatedText: replacedInside
            ),
            .drop,
            "注音里的字被改掉：读音作废"
        )
        let retypedSame = "君と東京の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 2, length: 2), replacement: "東京", updatedText: retypedSame
            ),
            .keep(rangeStart: 2, rangeLength: 2),
            "原位重打同样的字：保留读音"
        )
        let deletedTail = "君と東の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 3, length: 1), replacement: "", updatedText: deletedTail
            ),
            .drop,
            "注音里删掉一个字：读音作废"
        )
        let widened = "君と東京都の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 4, length: 0), replacement: "都", updatedText: widened
            ),
            .keep(rangeStart: 2, rangeLength: 2),
            "紧跟注音后面插入：注音范围不受影响"
        )
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 999, length: 1), replacement: "x", updatedText: before
            ),
            .keep(rangeStart: 2, rangeLength: 2),
            "越界的编辑位置不影响它前面的注音"
        )
        let staleSpan = LyricsRubySpan(rangeStart: 999, rangeLength: 2, original: "東京", phonetic: "とうきょう")
        let staleRendered = LyricsRubyMath.attributedString(
            lyrics: "君と東京の街", annotations: [staleSpan], font: .systemFont(ofSize: 16)
        )
        expect(!LyricsRubyMath.containsRuby(staleRendered), "过期的注音范围被渲染层跳过，不抛异常")
        expectEqual(
            LyricsRubyMath.kernAdjustments(lyrics: "君と東京の街", annotations: [staleSpan], font: .systemFont(ofSize: 16)),
            [:],
            "kernAdjustments 跳过越界注音"
        )
        let stepOneText = "あ君と東京の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 2, rangeLength: 2, original: "東京",
                edit: NSRange(location: 0, length: 0), replacement: "あ", updatedText: stepOneText
            ),
            .keep(rangeStart: 3, rangeLength: 2),
            "两步重放·第一步：句首插入后右移"
        )
        let stepTwoText = "あと東京の街" as NSString
        expectEqual(
            LyricsRubyMath.remapAnnotation(
                rangeStart: 3, rangeLength: 2, original: "東京",
                edit: NSRange(location: 1, length: 1), replacement: "", updatedText: stepTwoText
            ),
            .keep(rangeStart: 2, rangeLength: 2),
            "两步重放·第二步：删掉插入的字后左移回来"
        )
        let lightFill = LyricsRubyMath.editingHighlightColor(dark: false)
        let darkFill = LyricsRubyMath.editingHighlightColor(dark: true)
        expect(lightFill != darkFill, "editing highlight differs in light and dark mode")
        var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
        var dr: CGFloat = 0, dg: CGFloat = 0, db: CGFloat = 0, da: CGFloat = 0
        lightFill.usingColorSpace(.sRGB)?.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        darkFill.usingColorSpace(.sRGB)?.getRed(&dr, green: &dg, blue: &db, alpha: &da)
        expect(lr + lg + lb > dr + dg + db, "light-mode highlight is lighter than dark-mode")
        expect((lr + lg + lb) / 3 > 0.93, "light-mode highlight stays pale enough to read")
        let phrase = "当然です"
        let mixedSel = NSRange(location: 1, length: 2)
        expectEqual((phrase as NSString).substring(with: mixedSel), "然で", "fixture selects 然で inside 当然です")
        let expanded = LyricsRubyMath.selectedKanjiRun(in: phrase, selection: mixedSel)
        expect(expanded?.location == 0 && expanded?.length == 2, "然で expands to the full 当然 run")
        expectEqual((phrase as NSString).substring(with: expanded ?? NSRange()), "当然", "expanded run is 当然")
        let caretRun = LyricsRubyMath.selectedKanjiRun(in: phrase, selection: NSRange(location: 1, length: 0))
        expect(caretRun?.location == 0 && caretRun?.length == 2, "caret on 然 still expands to 当然")
        expect(LyricsRubyMath.selectedKanjiRun(in: phrase, selection: NSRange(location: 2, length: 2)) == nil, "です with no kanji does not start a reading")
        expect(LyricsRubyMath.selectedKanjiRun(in: "", selection: NSRange(location: 0, length: 0)) == nil, "empty lyrics have no kanji run")
        let highlighted = LyricsRubyMath.attributedString(
            lyrics: lyrics,
            annotations: [tokyo],
            font: rubyFont,
            editingRange: NSRange(location: 0, length: 2),
            darkAppearance: false
        )
        expect(highlighted.attribute(.backgroundColor, at: 0, effectiveRange: nil) != nil, "editing wraps 東京 in a background")
        expect(highlighted.attribute(.backgroundColor, at: 2, effectiveRange: nil) == nil, "は is not wrapped while 東京 is edited")

        let blocked = LyricsRubyMath.kernAdjustments(
            lyrics: "人字人",
            annotations: [LyricsRubySpan(rangeStart: 1, rangeLength: 1, original: "字", phonetic: "あいうえおかきくけこ")],
            font: rubyFont
        )
        expect(blocked.values.reduce(0, +) > 0, "long ruby between ideographs expands the kanji")
        let openKana = LyricsRubyMath.kernAdjustments(
            lyrics: "の字の",
            annotations: [LyricsRubySpan(rangeStart: 1, rangeLength: 1, original: "字", phonetic: "あいうえおかきくけこ")],
            font: rubyFont
        )
        expect(openKana.values.reduce(0, +) == 0, "long ruby beside unannotated kana does not expand the kanji")
        let tokyoKern = LyricsRubyMath.kernAdjustments(lyrics: lyrics, annotations: [tokyo], font: rubyFont)
        expect(tokyoKern.values.reduce(0, +) == 0, "とうきょう over 東京は hangs into は, no extra kanji spacing")
        let splitKern = LyricsRubyMath.kernAdjustments(
            lyrics: "負けず劣らず",
            annotations: [
                LyricsRubySpan(rangeStart: 0, rangeLength: 1, original: "負", phonetic: "ああああああああ"),
                LyricsRubySpan(rangeStart: 3, rangeLength: 1, original: "劣", phonetic: "ああああああああ"),
            ],
            font: rubyFont
        )
        expect((splitKern[1] ?? 0) + (splitKern[2] ?? 0) > 0, "けず keeps a buffer when the two readings would meet")
        let groupKern = LyricsRubyMath.kernAdjustments(
            lyrics: "人東京人",
            annotations: [LyricsRubySpan(rangeStart: 1, rangeLength: 2, original: "東京", phonetic: "あいうえおかきくけこ")],
            font: rubyFont
        )
        expect((groupKern[1] ?? 0) > 0, "group ruby longer than consecutive kanji adds space between the kanji")
        let withKern = LyricsRubyMath.attributedString(
            lyrics: "人字人",
            annotations: [LyricsRubySpan(rangeStart: 1, rangeLength: 1, original: "字", phonetic: "あいうえおかきくけこ")],
            font: rubyFont
        )
        expect(LyricsRubyMath.kern(at: 0, in: withKern) + LyricsRubyMath.kern(at: 1, in: withKern) > 0, "attributed string applies the extra kern")

        expectEqual(AppReleaseMath.displayVersion, "v1.8.5", "shipped display version")
        expectEqual(AppReleaseMath.marketingVersion, "1.8.5", "shipped marketing version")
        let shown = ChangelogContent.displayedEntries
        let latest = shown.filter(\.isLatest)
        expectEqual(latest.map(\.version), ["v1.8.5"], "only latest changelog row is v1.8.5")
        expectEqual(latest.first?.date ?? "", "2026-10-13", "v1.8.5 date is October 13")
        expect(!shown.contains(where: { $0.version == "v1.8.4" && $0.isLatest }), "v1.8.4 is not latest")
        expect(!shown.contains(where: { $0.version == "v1.8.3" && $0.isLatest }), "v1.8.3 is not latest")
        expect(!shown.contains(where: { $0.version == "v1.8.2" && $0.isLatest }), "v1.8.2 is not latest")
        expect(!shown.contains(where: { $0.version == "v1.8.1" && $0.isLatest }), "v1.8.1 is not latest")
        expectEqual(shown.first { $0.version == "v1.7.10" }?.date ?? "", "2026-06-26", "displayed v1.7.10 date is June 26")
        expect(!shown.contains(where: { $0.version.contains("Extra") }), "Extra heading is folded into v1.7.10")
        let bodies = [
            latest[0].bodyMarkdown,
            latest[0].bodyMarkdownZHT ?? "",
            latest[0].bodyMarkdownEN ?? "",
            latest[0].bodyMarkdownJA ?? "",
            latest[0].bodyMarkdownKO ?? "",
            latest[0].bodyMarkdownES ?? "",
        ]
        expectEqual(bodies.filter { !$0.isEmpty }.count, 6, "v1.8.5 has six language bodies")
        let beatNotes = [
            ["拍数", "拍數", "beat count", "拍数", "박자 수", "pulsos"],
            ["导入导出", "匯入匯出", "imported and exported", "読み込みと書き出し", "가져오고 내보낼", "importar y exportar"],
            ["Command+Z", "Command+Z", "Command+Z", "Command+Z", "Command+Z", "Command+Z"],
            ["UI", "UI", "interface", "画面", "화면", "interfaz"],
            ["修复了一些Bug", "修正了一些 Bug", "Fixed some bugs", "いくつかの不具合を直しました", "몇 가지 버그를 고쳤습니다", "Se corrigieron algunos errores"],
        ]
        let romajiNotes = [
            "歌词预览的小字可以显示罗马音注音",
            "歌詞預覽的小字可以顯示羅馬音注音",
            "Preview small text can show romaji readings",
            "プレビューの小字にローマ字の読みを表示できます",
            "미리보기 작은 글에 로마자 독음을 표시할 수 있습니다",
            "El texto pequeño de la vista previa puede mostrar lecturas en romaji",
        ]
        for (index, body) in bodies.enumerated() {
            for phrases in beatNotes {
                expect(body.contains(phrases[index]), "v1.8.5 body \(index) mentions \(phrases[index])")
            }
            expect(body.contains(romajiNotes[index]), "v1.8.5 body \(index) mentions romaji preview")
        }
        let removedFollow = [
            "滚到下一段", "滾到下一段", "scrolls to the next", "次へスクロール", "다음으로 스크롤", "desplaza a la siguiente",
            "不停顿", "不停頓", "without pausing", "切れ目なく", "쉬지 않고", "sin pausa",
        ]
        for phrase in removedFollow {
            expect(!bodies.contains(where: { $0.contains(phrase) }), "latest row no longer says \(phrase)")
        }
        expectEqual(shown.first { $0.version == "v1.8.4" }?.date ?? "", "2026-10-11", "v1.8.4 date is October 11")
        let fixNotes = [
            ["【修复】", "【修復】", "【Fixed】", "【修正】", "【수정】", "【Corrección】"],
            ["注音文字显示位置", "注音文字顯示位置", "furigana text", "ふりがなの文字", "후리가나 글자", "texto de furigana"],
            ["拖动交互", "拖動互動", "drag interactions", "ドラッグ操作", "드래그 조작", "interacciones de arrastre"],
        ]
        let v184Row = shown.first { $0.version == "v1.8.4" }
        let v184Bodies = [
            v184Row?.bodyMarkdown ?? "",
            v184Row?.bodyMarkdownZHT ?? "",
            v184Row?.bodyMarkdownEN ?? "",
            v184Row?.bodyMarkdownJA ?? "",
            v184Row?.bodyMarkdownKO ?? "",
            v184Row?.bodyMarkdownES ?? "",
        ]
        for (index, body) in v184Bodies.enumerated() {
            for phrases in fixNotes {
                expect(body.contains(phrases[index]), "v1.8.4 body \(index) mentions \(phrases[index])")
            }
        }
        let v183 = shown.first { $0.version == "v1.8.3" }
        let v183Bodies = [
            v183?.bodyMarkdown ?? "",
            v183?.bodyMarkdownZHT ?? "",
            v183?.bodyMarkdownEN ?? "",
            v183?.bodyMarkdownJA ?? "",
            v183?.bodyMarkdownKO ?? "",
            v183?.bodyMarkdownES ?? "",
        ]
        // 简体正文是手写范本，其他语言照它翻译
        let rubyNotes = [
            ["Imagine", "Imagine", "Imagine", "Imagine", "Imagine", "Imagine"],
            ["注音", "注音", "furigana", "ふりがな", "후리가나", "furigana"],
            ["日语", "日語", "Japanese", "日本語", "일본어", "japonés"],
            ["歌词", "歌詞", "Lyric", "歌詞", "가사", "letra"],
            ["光标", "游標", "cursor", "カーソル", "커서", "cursor"],
            ["导出", "匯出", "export", "書き出", "내보낼", "exportar"],
            ["创意", "創意", "Creative", "創作", "창작", "Creativo"],
            ["弃用", "棄用", "retired", "廃止", "폐지", "retirado"],
        ]
        for (index, body) in v183Bodies.enumerated() {
            for phrases in rubyNotes {
                expect(body.contains(phrases[index]), "v1.8.3 body \(index) mentions \(phrases[index])")
            }
        }
        let v182 = shown.first { $0.version == "v1.8.2" }
        let v182Bodies = [
            v182?.bodyMarkdown ?? "",
            v182?.bodyMarkdownZHT ?? "",
            v182?.bodyMarkdownEN ?? "",
            v182?.bodyMarkdownJA ?? "",
            v182?.bodyMarkdownKO ?? "",
            v182?.bodyMarkdownES ?? "",
        ]
        let imagineNotes = [
            ["Imagine", "Imagine", "Imagine", "Imagine", "Imagine", "Imagine"],
            ["右上方", "右上方", "top right", "右上", "오른쪽 위", "arriba a la derecha"],
            ["右滑", "右滑", "swiping", "滑らせ", "밀면", "deslizar"],
            ["LLM", "LLM", "LLM", "LLM", "LLM", "LLM"],
            ["歌词", "歌詞", "lyrics", "歌詞", "가사", "letra"],
            ["字体大小", "字體大小", "Font size", "フォントサイズ", "글자 크기", "tamaño de letra"],
            ["设置", "設定", "Settings", "設定", "설정", "Ajustes"],
            ["修复", "修復", "Fixed", "修正", "수정", "Corrección"],
        ]
        for (index, body) in v182Bodies.enumerated() {
            for phrases in imagineNotes {
                expect(body.contains(phrases[index]), "v1.8.2 body \(index) mentions \(phrases[index])")
            }
        }
        let previous = shown.first { $0.version == "v1.8.1" }
        let previousBodies = [
            previous?.bodyMarkdown ?? "",
            previous?.bodyMarkdownZHT ?? "",
            previous?.bodyMarkdownEN ?? "",
            previous?.bodyMarkdownJA ?? "",
            previous?.bodyMarkdownKO ?? "",
            previous?.bodyMarkdownES ?? "",
        ]
        for body in bodies {
            let shownBody = ChangelogDisplayText.fromMarkdown(body)
            expect(shownBody.contains("【"), "changelog uses 【】")
            expect(shownBody.contains("•"), "changelog uses •")
            expect(!shownBody.contains("##"), "no markdown heading")
            expect(!shownBody.contains("**"), "no markdown bold")
            expect(!shownBody.contains("`"), "no backticks")
        }
        let joined = previousBodies.joined(separator: "\n")
        expect(joined.contains("Command") || joined.contains("整首歌"), "mentions whole-song Command")
        expect(joined.contains("韩语") || joined.contains("한국어") || joined.contains("coreano") || joined.contains("韓国語"), "mentions Korean")
        expect(joined.contains("西班牙语") || joined.contains("español") || joined.contains("Español") || joined.contains("スペイン語"), "mentions Spanish")
        expect(joined.contains("导出") || joined.contains("export") || joined.contains("書き出し") || joined.contains("내보내기") || joined.contains("exportar"), "mentions export button")
        let commandNotes = [
            ["Command", "Command", "Command", "Command", "Command", "Command"],
            ["全文段落", "全文段落", "every section", "曲全体", "곡 전체", "todas las secciones"],
            ["韩语", "韓語", "Korean", "韓国語", "한국어", "coreano"],
            ["西班牙语", "西班牙語", "Spanish", "スペイン語", "스페인어", "español"],
            ["导出按钮", "匯出按鈕", "export button", "書き出しボタン", "내보내기 버튼", "botón de exportar"],
            ["设置页", "設定頁", "settings page", "設定ページ", "설정 페이지", "página de ajustes"],
            ["API Key", "API Key", "API Key", "API Key", "API Key", "API Key"],
        ]
        for (index, body) in previousBodies.enumerated() {
            for phrases in commandNotes {
                expect(body.contains(phrases[index]), "v1.8.1 body \(index) mentions \(phrases[index])")
            }
            expect(!body.contains("##"), "v1.8.1 source body \(index) has no markdown heading")
            expect(!body.contains("**"), "v1.8.1 source body \(index) has no markdown bold")
            expect(!body.contains("`"), "v1.8.1 source body \(index) has no backticks")
        }
        // 带标版本（GT5 / Beta / Gamma / Extra …）已按数字版本合并，日志分段合并、取最新日期
        expect(
            ChangelogContent.entries.allSatisfy { ChangelogFold.numericStem($0.version) == $0.version },
            "no letter-tagged versions are left in the source data"
        )
        let tagged = [
            "Extra", "Beta", "Gamma", "Delta", "GT", "GT2", "GT3", "GT4", "GT5",
            "Test", "BugStable", "Alpha", "RC",
        ]
        for entry in ChangelogContent.entries {
            for token in tagged {
                expect(!entry.version.contains(token), "\(entry.version) heading carries no \(token) tag")
            }
        }
        let v179 = ChangelogContent.entries.first { $0.version == "v1.7.9" }
        expectEqual(v179?.date, "2026-06-25", "merged v1.7.9 takes the latest date of its builds")
        expectEqual(ChangelogContent.entries.first { $0.version == "v1.7.10" }?.date, "2026-06-26", "merged v1.7.10 takes the latest date of its builds")
        let v179Bodies = [
            v179?.bodyMarkdown ?? "",
            v179?.markdown(for: .english) ?? "",
            v179?.markdown(for: .korean) ?? "",
        ]
        for (index, body) in v179Bodies.enumerated() {
            let headings = body.components(separatedBy: "【").count - 1
            expectEqual(headings, 3, "merged v1.7.9 body \(index) has one heading per section, not one per build")
            expectEqual(body.filter { $0 == "•" }.count, 22, "merged v1.7.9 body \(index) keeps all 22 bullets")
        }
        // 手写的简体范本同样覆盖更早的条目
        let templateRows: [(String, [[String]])] = [
            ("v1.8.0", [
                ["下载", "下載", "Download", "ダウンロード", "다운로드", "descarga"],
                ["歌词预览", "歌詞預覽", "lyrics preview", "歌詞プレビュー", "가사 미리보기", "vista previa"],
                ["笔记", "筆記", "notes", "メモ", "메모", "notas"],
                ["译文", "譯文", "translation", "訳文", "번역", "traducción"],
            ]),
            ("v1.7.10", [
                ["译文", "譯文", "translation", "訳文", "번역", "traducción"],
                ["笔记", "筆記", "notes", "メモ", "메모", "notas"],
                ["歌词文件", "歌詞檔", "lyric file", "歌詞ファイル", "가사 파일", "archivo de letra"],
                ["拖动段落", "拖動段落", "sections are dragged", "セクションのドラッグ", "섹션을 끄는", "arrastrar secciones"],
                ["纪念", "紀念", "In memory", "記念", "기념", "En memoria"],
                ["十二周年", "十二週年", "twelfth anniversary", "十二周年", "12주년", "duodécimo aniversario"],
            ]),
        ]
        for (version, phrasesList) in templateRows {
            guard let row = ChangelogContent.entries.first(where: { $0.version == version }) else {
                expect(false, "\(version) entry exists")
                continue
            }
            let rowBodies = [
                row.bodyMarkdown,
                row.markdown(for: .traditionalChinese),
                row.markdown(for: .english),
                row.markdown(for: .japanese),
                row.markdown(for: .korean),
                row.markdown(for: .spanish),
            ]
            for (index, body) in rowBodies.enumerated() {
                for phrases in phrasesList {
                    expect(body.contains(phrases[index]), "\(version) body \(index) mentions \(phrases[index])")
                }
            }
        }
        let forbidden = ["##", "**", "`", "swipeActions", "List(selection:)"]
        for row in shown {
            let rowBodies = [
                row.bodyMarkdown,
                row.markdown(for: .traditionalChinese),
                row.markdown(for: .english),
                row.markdown(for: .japanese),
                row.markdown(for: .korean),
                row.markdown(for: .spanish),
            ]
            for body in rowBodies {
                let shownBody = ChangelogDisplayText.fromMarkdown(body)
                expect(shownBody.contains("【") && shownBody.contains("•"), "\(row.version) changelog is plain 【】 and •")
                for token in forbidden {
                    expect(!shownBody.contains(token), "\(row.version) changelog hides \(token)")
                }
            }
        }

        let suiteName = "SimpleMelodyTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let keyStore = LLMAPIKeyStore(defaults: defaults)
        expectEqual(keyStore.current(), .empty, "api connection store starts empty")
        let typed = LLMConnection(
            baseURL: "https://provider.example/v1",
            modelName: "model-\(UUID().uuidString)",
            apiKey: "key-\(UUID().uuidString)"
        )
        keyStore.save(typed)
        expectEqual(keyStore.current(), typed, "saved provider URL, model name, and api key read back from the same store")
        keyStore.clear()
        expectEqual(keyStore.current(), .empty, "cleared api connection is empty")
        defaults.removePersistentDomain(forName: suiteName)

        // 创意的范围、提示词、回复和请求。
        let imagineDoc = ImagineDocument(
            title: "夜航",
            artist: "A",
            languages: "ja",
            bpm: 90,
            musicalKey: "C",
            beat: "4/4",
            ideas: "雨夜",
            sections: [
                ImagineSection(id: "s1", marker: "[Verse]", body: "alpha line", translation: "", notes: ""),
                ImagineSection(id: "s2", marker: "[Chorus]", body: "beta line", translation: "old chorus", notes: "keep"),
            ]
        )
        let sectionTranslate = ImagineWorkflow.compose(
            action: .translate,
            scope: .section("s1"),
            document: imagineDoc,
            targetLanguage: "英语",
            userPrompt: ""
        )!
        expect(sectionTranslate.system.contains("信达雅"), "translation reference asks for 信达雅")
        expect(sectionTranslate.system.contains("用户提示词优先于信达雅"), "translation reference ranks the user prompt above 信达雅")
        expect(sectionTranslate.system.contains("不要自行加戏"), "translation reference names the rule the prompt outranks")
        expect(sectionTranslate.system.contains("Notes 不是歌词"), "translation reference forbids treating notes as lyrics")
        expect(sectionTranslate.system.contains("Ruby / 注音不是歌词"), "translation reference does not treat ruby as lyrics")
        expect(!sectionTranslate.system.contains("格律"), "translation reference is not the creative one")
        expect(sectionTranslate.user.contains("alpha line"), "section request includes that section")
        expect(!sectionTranslate.user.contains("beta line"), "section request does not include another section")
        expect(!sectionTranslate.user.contains("用户提示词:"), "empty user prompt is omitted")
        expect(!sectionTranslate.user.contains("请自由发挥"), "empty user prompt is not replaced")
        expect(sectionTranslate.user.contains("目标语言: 英语"), "translation carries the target language")
        let sectionCreate = ImagineWorkflow.compose(
            action: .create,
            scope: .section("s1"),
            document: imagineDoc,
            targetLanguage: "",
            userPrompt: "更口语一点"
        )!
        expect(sectionCreate.system.contains("格律"), "creative reference mentions meter")
        expect(sectionCreate.system.contains("用户提示词优先"), "creative reference ranks the user prompt first")
        expect(!sectionCreate.system.contains("信达雅"), "creative reference is not the translation one")
        expect(sectionCreate.user.contains("更口语一点"), "user prompt is included when present")
        expect(sectionCreate.user.contains("Title: 夜航"), "section creative includes the song title")
        expect(sectionCreate.user.contains("Language: ja"), "section creative includes the song language")
        expect(sectionCreate.user.contains("BPM: 90"), "section creative includes BPM")
        expect(sectionCreate.user.contains("Key: C"), "section creative includes 调式")
        expect(sectionCreate.user.contains("Beat: 4/4"), "section creative includes 节拍")
        expect(sectionCreate.user.contains("雨夜"), "section creative includes ideas")
        expect(sectionCreate.user.contains("beta line"), "section creative sends other sections for 文风")
        expect(sectionCreate.user.contains("只输出这一个 Section: s1"), "section creative asks to return only the target")
        expect(sectionCreate.user.contains("Target section: s1"), "section creative marks the target")
        expect(sectionCreate.system.contains("文风参考"), "creative reference says 段落任务 sends the whole song for 文风")
        let whole = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: imagineDoc,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(whole.user.contains("beta line") && whole.user.contains("alpha line"), "whole-song request includes every section")
        expect(whole.user.contains("BPM: 90"), "whole-song request carries BPM")
        expect(whole.user.contains("Key: C"), "whole-song request carries 调式")
        expect(whole.user.contains("Beat: 4/4"), "whole-song request carries 节拍")
        expect(whole.user.contains("Language: ja"), "whole-song request carries language")
        expect(!whole.user.contains("用户提示词:"), "whole-song empty prompt is omitted")
        expect(ImagineWorkflow.compose(action: .translate, scope: .section("missing"), document: imagineDoc, targetLanguage: "英语", userPrompt: "") == nil, "missing section is not sent")

        let translated = ImagineWorkflow.apply(
            reply: "Section: s1\nTranslation:\n一行译文\nSection: s2\nLyrics:\n不应写入",
            action: .translate,
            scope: .section("s1"),
            document: imagineDoc
        )
        expectEqual(translated.sections[0].translation, "一行译文", "translation writes the matching section")
        expectEqual(translated.sections[1].body, "beta line", "section translation does not rewrite another section")
        expectEqual(translated.bpm, 90, "section translation leaves BPM unchanged")
        let ignoredMeta = ImagineWorkflow.apply(
            reply: "BPM: 200\nKey: Am\nLanguage: en\nBeat: 7/8\nSection: s1\nTranslation:\n只要译文",
            action: .translate,
            scope: .section("s1"),
            document: imagineDoc
        )
        expectEqual(ignoredMeta.bpm, 90, "section reply does not change BPM")
        expectEqual(ignoredMeta.musicalKey, "C", "section reply does not change 调式")
        expectEqual(ignoredMeta.beat, "4/4", "section reply does not change 节拍")
        expectEqual(ignoredMeta.languages, "ja", "section reply does not change language")
        let mismatched = ImagineWorkflow.apply(
            reply: "当然可以，这是一段没有字段的回复",
            action: .translate,
            scope: .section("s1"),
            document: imagineDoc
        )
        expectEqual(mismatched, imagineDoc, "mismatched reply writes nothing")
        let created = ImagineWorkflow.apply(
            reply: "Language: en\nBPM: 128\nKey: Am\nBeat: 6/8\nSection: s1\nLyrics:\nnew alpha\nNotes:\nsoft",
            action: .create,
            scope: .song,
            document: imagineDoc,
            allowSongBasics: true
        )
        expectEqual(created.languages, "en", "whole-song creative can set language")
        expectEqual(created.bpm, 128, "whole-song creative can set BPM")
        expectEqual(created.musicalKey, "Am", "whole-song creative can set 调式")
        expectEqual(created.beat, "6/8", "whole-song creative can set 节拍")
        expectEqual(created.sections[0].body, "new alpha", "creative writes lyrics")
        expectEqual(created.sections[0].notes, "soft", "creative writes notes")
        expectEqual(created.sections[1].body, "beta line", "unmentioned section stays")
        expect(created.sections[0].beatCount > 0 && created.sections[0].beatCount % 6 == 0, "new lyrics without Beats still land on a 6/8 bar")
        expectEqual(created.sections[1].beatCount, 0, "a section the reply skips keeps an unset beat count")
        let lockedDoc = ImagineDocument(
            title: "夜航",
            artist: "A",
            languages: "zh",
            bpm: 90,
            musicalKey: "C",
            beat: "4/4",
            ideas: "",
            sections: [
                ImagineSection(id: "s1", marker: "[Verse]", body: "旧词", translation: "", notes: "", beatCount: 8),
            ]
        )
        let lockedCreate = ImagineWorkflow.compose(
            action: .create,
            scope: .section("s1"),
            document: lockedDoc,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(lockedCreate.system.contains("音节数必须正好等于"), "create tells the model to match beats")
        expect(lockedCreate.user.contains("演唱音节数必须等于该段 Beats"), "create request repeats the beat alignment")
        expect(lockedCreate.user.contains("Beats: 8"), "create request sends the section beat count")
        expect(lockedCreate.user.contains("BeatsLocked: yes"), "a stored beat count is locked")
        let writtenBeats = ImagineWorkflow.apply(
            reply: "Section: s1\nBeats: 16\nLyrics:\n走过老街的青石板路",
            action: .create,
            scope: .section("s1"),
            document: lockedDoc
        )
        expectEqual(writtenBeats.sections[0].beatCount, 16, "an explicit Beats field is stored")
        expectEqual(writtenBeats.sections[0].body, "走过老街的青石板路", "lyrics are kept with the beat count")
        let keptBeats = ImagineWorkflow.apply(
            reply: "Section: s1\nLyrics:\n新的一句",
            action: .create,
            scope: .section("s1"),
            document: lockedDoc
        )
        expectEqual(keptBeats.sections[0].beatCount, 8, "omitting Beats keeps the stored count")
        let opened = ImagineWorkflow.apply(
            reply: "Section: s1\nLyrics:\n走过老街啊",
            action: .create,
            scope: .song,
            document: ImagineDocument(
                title: "夜航",
                artist: "A",
                languages: "zh",
                bpm: 90,
                musicalKey: "C",
                beat: "4/4",
                ideas: "",
                sections: [
                    ImagineSection(id: "s1", marker: "[Verse]", body: "", translation: "", notes: ""),
                ]
            )
        )
        expectEqual(opened.sections[0].beatCount, 8, "unset section fits new lyrics up to a whole bar")
        let presentBasics = ImagineWorkflow.apply(
            reply: "Language: en\nBPM: 128\nKey: Am\nBeat: 6/8\nSection: s1\nLyrics:\nnew alpha",
            action: .create,
            scope: .song,
            document: imagineDoc
        )
        expectEqual(presentBasics.languages, "en", "present language field is written")
        expectEqual(presentBasics.bpm, 128, "present BPM field is written")
        expectEqual(presentBasics.musicalKey, "Am", "present 调式 field is written")
        expectEqual(presentBasics.beat, "6/8", "present 节拍 field is written")
        let omittedBasics = ImagineWorkflow.apply(
            reply: "Section: s1\nLyrics:\nnew alpha",
            action: .create,
            scope: .song,
            document: imagineDoc
        )
        expectEqual(omittedBasics.languages, "ja", "omitted language field is left unchanged")
        expectEqual(omittedBasics.bpm, 90, "omitted BPM field is left unchanged")
        expectEqual(omittedBasics.musicalKey, "C", "omitted 调式 field is left unchanged")
        expectEqual(omittedBasics.beat, "4/4", "omitted 节拍 field is left unchanged")
        expectEqual(omittedBasics.sections[0].body, "new alpha", "lyrics still write when song basics are omitted")
        let titled = ImagineWorkflow.apply(
            reply: "Title: 新夜航\nSection: s1\nLyrics:\nnew alpha",
            action: .create,
            scope: .song,
            document: imagineDoc
        )
        expectEqual(titled.title, "新夜航", "Title field writes the song title")
        expectEqual(titled.sections[0].body, "new alpha", "lyrics still write with Title")
        let zhTitle = ImagineWorkflow.apply(
            reply: "歌名: 港口\nSection: s1\nLyrics:\nnew alpha",
            action: .create,
            scope: .song,
            document: imagineDoc
        )
        expectEqual(zhTitle.title, "港口", "歌名 alias writes Title")
        var blankSong = imagineDoc
        blankSong.title = ""
        blankSong.bpm = nil
        blankSong.musicalKey = nil
        blankSong.sections = [
            ImagineSection(id: "s1", marker: "[Verse]", body: "", translation: "", notes: ""),
        ]
        let blankCompose = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: blankSong,
            targetLanguage: "",
            userPrompt: "你自己想歌名"
        )!
        expect(blankCompose.user.contains("从空白歌曲创建"), "blank song asks the model to fill basics")
        expect(blankCompose.user.contains("歌名必须写在 Title"), "blank song tells the model to put 歌名 in Title")
        expect(blankCompose.user.contains("必须输出 Title、Language、BPM、Key、Beat"), "blank song requires Title and song basics")
        expect(ImagineWorkflow.reference(for: .create).contains("Title:"), "creative format includes Title")
        expect(ImagineWorkflow.reference(for: .create).contains("禁止把歌名写进 Idea"), "creative reference keeps 歌名 out of Idea")
        var missingBPM = imagineDoc
        missingBPM.bpm = nil
        let missingCompose = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: missingBPM,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(missingCompose.user.contains("当前空白必须补上并遵循格式: BPM"), "filled song still fills blank BPM")
        expect(missingCompose.user.contains("没有修改必要"), "unchanged filled fields may be omitted")
        expect(ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: imagineDoc,
            targetLanguage: "",
            userPrompt: ""
        )!.user.contains("默认输出 Idea 块"), "whole-song creative asks for ideas by default")
        expect(ImagineWorkflow.reference(for: .create).contains("Idea:"), "creative format includes Idea blocks")
        var withIdeas = imagineDoc
        withIdeas.ideaItems = [
            ImagineIdea(id: "i1", ideaType: "Inspiration", content: "雨夜"),
        ]
        let ideaReply = ImagineWorkflow.apply(
            reply: """
            Section: s1
            Lyrics:
            new alpha
            Idea: 1
            Type: Setting
            Content:
            雨中的港口
            """,
            action: .create,
            scope: .song,
            document: withIdeas,
            keepCurrentFormat: true
        )
        expectEqual(ideaReply.ideaItems.count, 1, "ideas keep slot count when format is kept")
        expectEqual(ideaReply.ideaItems[0].content, "雨中的港口", "Idea Content writes 灵感设定")
        expectEqual(ideaReply.ideaItems[0].ideaType, "Setting", "Idea Type is kept")
        expectEqual(ideaReply.ideaItems[0].id, "i1", "existing idea id is kept")
        let ideaOverreach = ImagineWorkflow.applyResult(
            reply: """
            Section: s1
            Lyrics:
            hack
            Idea: 1
            Type: Inspiration
            Content:
            should not write
            """,
            action: .create,
            scope: .section("s1"),
            document: imagineDoc
        )
        expect(ideaOverreach.overreach, "段落Imagine writing 灵感设定 is overreach")
        expectEqual(ideaOverreach.document.ideaItems, [], "段落Imagine does not write ideas")
        var noted = imagineDoc
        noted.sections[0].notes = "原来的笔记"
        let notesDump = ImagineWorkflow.apply(
            reply: "Section: s1\nNotes:\n一行译文",
            action: .translate,
            scope: .section("s1"),
            document: noted
        )
        expectEqual(notesDump.sections[0].translation, "一行译文", "mislabeled Notes still land in translation")
        expectEqual(notesDump.sections[0].notes, "原来的笔记", "translation does not overwrite notes")
        let bothFields = ImagineWorkflow.apply(
            reply: "Section: s1\nTranslation:\n正经译文\nNotes:\n正经译文",
            action: .translate,
            scope: .section("s1"),
            document: noted
        )
        expectEqual(bothFields.sections[0].translation, "正经译文", "Translation field wins")
        expectEqual(bothFields.sections[0].notes, "原来的笔记", "duplicate Notes on translate are ignored")
        let zhLabel = ImagineWorkflow.apply(
            reply: "段落: s1\n译文:\n中文标签译文",
            action: .translate,
            scope: .section("s1"),
            document: imagineDoc
        )
        expectEqual(zhLabel.sections[0].translation, "中文标签译文", "Chinese Translation label is recognized")
        expectEqual(zhLabel.sections[0].notes, "", "Chinese translation does not land in notes")
        let splitReply = "Section: 1\nLyrics:\none verse\nSection: 2\nLyrics:\ntwo chorus"
        let splitDoc = ImagineDocument(
            title: "夜航",
            artist: "A",
            languages: "ja",
            bpm: 90,
            musicalKey: "C",
            beat: "4/4",
            ideas: "",
            sections: [
                ImagineSection(id: "s1", marker: "[Verse]", body: "", translation: "", notes: ""),
                ImagineSection(id: "s2", marker: "[Chorus]", body: "", translation: "", notes: ""),
            ]
        )
        let split = ImagineWorkflow.apply(
            reply: splitReply,
            action: .create,
            scope: .song,
            document: splitDoc,
            keepCurrentFormat: true
        )
        expectEqual(split.sections.count, 2, "依照当前格式 keeps the section count")
        expectEqual(split.sections[0].body, "one verse", "labeled sections fill lyric boxes in order")
        expectEqual(split.sections[1].body, "two chorus", "second labeled section does not dump into the first")
        expectEqual(split.sections[0].id, "s1", "依照当前格式 keeps reserved slot ids")
        var mixedFormat = imagineDoc
        mixedFormat.sections[0].body = ""
        mixedFormat.sections[0].notes = ""
        mixedFormat.sections[0].translation = ""
        mixedFormat.sections[1].body = "keep me"
        let offCompose = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: mixedFormat,
            targetLanguage: "",
            userPrompt: "",
            keepCurrentFormat: false
        )!
        expect(!offCompose.user.contains("keep me"), "依照当前格式 off does not send current lyrics as the template")
        expect(!offCompose.user.contains("alpha line"), "依照当前格式 off does not send other current lyrics")
        expect(offCompose.user.contains("BPM: 90"), "依照当前格式 off still sends song basics")
        let offPlaced = ImagineWorkflow.apply(
            reply: "Section: 1\nLyrics:\nnew front",
            action: .create,
            scope: .song,
            document: mixedFormat,
            keepCurrentFormat: false
        )
        expectEqual(offPlaced.sections.count, 2, "filled sections stay after AI slots")
        expectEqual(offPlaced.sections[0].body, "new front", "blank slots are replaced by the reply")
        expectEqual(offPlaced.sections[1].body, "keep me", "filled sections move to the end")
        expectEqual(offPlaced.sections[1].id, "s2", "moved filled section keeps its id")
        let overreach = ImagineWorkflow.applyResult(
            reply: "BPM: 200\nSection: s1\nLyrics:\nhack\nSection: s2\nLyrics:\nno",
            action: .create,
            scope: .section("s1"),
            document: imagineDoc
        )
        expect(overreach.overreach, "段落Imagine overreach is flagged")
        expectEqual(overreach.document, imagineDoc, "段落Imagine overreach does not write")
        let overreachMeta = ImagineWorkflow.applyResult(
            reply: "Language: en\nSection: s1\nLyrics:\nhack",
            action: .create,
            scope: .section("s1"),
            document: imagineDoc
        )
        expect(overreachMeta.overreach, "段落Imagine song-level work is overreach")
        expectEqual(overreachMeta.document.sections[0].body, "alpha line", "段落Imagine song-level work does not write lyrics")
        let titleOverreach = ImagineWorkflow.applyResult(
            reply: "Title: 不该写\nSection: s1\nLyrics:\nhack",
            action: .create,
            scope: .section("s1"),
            document: imagineDoc
        )
        expect(titleOverreach.overreach, "段落Imagine Title is overreach")
        expectEqual(titleOverreach.document.title, "夜航", "段落Imagine Title does not write")
        expectEqual(titleOverreach.document.sections[0].body, "alpha line", "段落Imagine Title overreach does not write lyrics")
        let dump = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\nalpha line\nbeta line",
            action: .create,
            scope: .section("s1"),
            document: imagineDoc
        )
        expect(dump.overreach, "dumping another section's lyrics is overreach")
        expectEqual(dump.document.sections[0].body, "alpha line", "dump does not write the target section")
        let sectionOnly = ImagineWorkflow.applyResult(
            reply: "Section: s1\nLyrics:\nnew alpha",
            action: .create,
            scope: .section("s1"),
            document: imagineDoc
        )
        expect(!sectionOnly.overreach, "returning only the target section is not overreach")
        expectEqual(sectionOnly.document.sections[0].body, "new alpha", "target section still writes")
        expectEqual(sectionOnly.document.sections[1].body, "beta line", "other section stays")
        let verseID = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        let chorusID = "BBBBBBBB-CCCC-DDDD-EEEE-FFFFFFFFFFFF"
        let uuidDoc = ImagineDocument(
            title: "夜航",
            artist: "A",
            languages: "ja",
            bpm: 90,
            musicalKey: "C",
            beat: "4/4",
            ideas: "雨夜",
            sections: [
                ImagineSection(id: verseID, marker: "[Verse]", body: "alpha line", translation: "", notes: ""),
                ImagineSection(id: chorusID, marker: "[Chorus]", body: "beta line", translation: "old chorus", notes: "keep"),
            ]
        )
        let echoed = ImagineWorkflow.apply(
            reply: "Section: \(verseID.lowercased())\nTranslation:\n一行译文",
            action: .translate,
            scope: .section(verseID),
            document: uuidDoc
        )
        expectEqual(echoed.sections[0].translation, "一行译文", "lowercase UUID echo still writes the translation")
        expectEqual(echoed.sections[1].body, "beta line", "lowercase echo does not touch another section")
        expectEqual(echoed.bpm, 90, "lowercase section echo leaves BPM unchanged")
        let echoedLyrics = ImagineWorkflow.apply(
            reply: "Section: \(verseID.lowercased())\nLyrics:\nnew alpha",
            action: .create,
            scope: .section(verseID),
            document: uuidDoc
        )
        expectEqual(echoedLyrics.sections[0].body, "new alpha", "lowercase UUID echo still writes lyrics")
        expectEqual(echoedLyrics.sections[1].translation, "old chorus", "lowercase lyric echo leaves the other section")
        var blankLyricsDoc = imagineDoc
        blankLyricsDoc.sections[1].body = "   "
        blankLyricsDoc.sections[1].notes = "只在笔记里"
        let skipped = ImagineWorkflow.compose(
            action: .translate,
            scope: .section("s2"),
            document: blankLyricsDoc,
            targetLanguage: "英语",
            userPrompt: ""
        )
        expect(skipped == nil, "empty lyrics with notes are not sent for translation")
        let wholeSkipNotes = ImagineWorkflow.compose(
            action: .translate,
            scope: .song,
            document: blankLyricsDoc,
            targetLanguage: "英语",
            userPrompt: ""
        )!
        expect(wholeSkipNotes.user.contains("alpha line"), "whole-song translation still sends sections that have lyrics")
        expect(!wholeSkipNotes.user.contains("只在笔记里"), "whole-song translation does not send notes from an empty section")
        let untouched = ImagineWorkflow.apply(
            reply: "Section: s2\nTranslation:\n不该出现的译文",
            action: .translate,
            scope: .song,
            document: blankLyricsDoc
        )
        expectEqual(untouched.sections[1].translation, "old chorus", "empty lyrics are not given a translation")
        expectEqual(untouched.sections[1].notes, "只在笔记里", "notes stay notes")

        // 创意注音。
        expectEqual(ImagineWorkflow.phoneticOnly("し/よん"), "し", "candidate readings keep only the first kana")
        expectEqual(ImagineWorkflow.phoneticOnly("トウキョウ"), "トウキョウ", "katakana is kept for gikun")
        expectEqual(ImagineWorkflow.phoneticOnly("デジャヴ"), "デジャヴ", "vu katakana is kept")
        expectEqual(ImagineWorkflow.phoneticOnly("ゴールデンウィーク"), "ゴールデンウィーク", "long-vowel katakana is kept")
        expectEqual(ImagineWorkflow.phoneticOnly("とうkyo"), "とう", "latin is stripped")
        expectEqual(ImagineWorkflow.phoneticOnly("とうきょう"), "とうきょう", "plain hiragana is kept")
        var furiganaDoc = imagineDoc
        furiganaDoc.sections[0].body = "東京は負けず劣らず"
        furiganaDoc.sections[0].notes = "即視感按デジャヴ来读"
        furiganaDoc.sections[1].body = "人"
        let sectionFuri = ImagineWorkflow.compose(
            action: .furigana,
            scope: .section("s1"),
            document: furiganaDoc,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(sectionFuri.system.contains("平假名"), "furigana reference requires hiragana by default")
        expect(sectionFuri.system.contains("义训"), "furigana reference allows gikun")
        expect(sectionFuri.system.contains("熟字训"), "furigana reference allows jukujikun")
        expect(sectionFuri.system.contains("デジャヴ"), "furigana reference names 即視感 as katakana")
        expect(sectionFuri.system.contains("禁止候选"), "furigana reference forbids candidates")
        expect(sectionFuri.system.contains("｜"), "furigana reference uses ｜ pairs")
        expect(!sectionFuri.system.contains("信达雅"), "furigana reference is not the translation one")
        expect(sectionFuri.user.contains("東京は負けず劣らず"), "section furigana sends that section")
        expect(sectionFuri.user.contains("即視感按デジャヴ来读"), "section furigana sends that section's notes")
        expect(sectionFuri.user.contains("雨夜"), "section furigana sends ideas as context")
        expect(!sectionFuri.user.contains("Section: s2"), "section furigana does not send the other section")
        expect(!sectionFuri.user.contains("beta line"), "section furigana does not send the other section lyrics")
        expect(!sectionFuri.user.contains("keep"), "section furigana does not send the other section's notes")
        let wholeFuri = ImagineWorkflow.compose(
            action: .furigana,
            scope: .song,
            document: furiganaDoc,
            targetLanguage: "",
            userPrompt: "用词的常见读音"
        )!
        expect(wholeFuri.user.contains("東京は負けず劣らず") && wholeFuri.user.contains("人"), "whole-song furigana sends every lyrics section")
        expect(wholeFuri.user.contains("即視感按デジャヴ来读") && wholeFuri.user.contains("keep"), "whole-song furigana sends notes")
        expect(wholeFuri.user.contains("雨夜"), "whole-song furigana sends ideas")
        expect(wholeFuri.user.contains("用词的常见读音"), "furigana user prompt is included")
        expect(ImagineWorkflow.compose(action: .furigana, scope: .section("s2"), document: blankLyricsDoc, targetLanguage: "", userPrompt: "") == nil, "empty lyrics are not sent for furigana")
        let placedFuri = ImagineWorkflow.apply(
            reply: """
            Section: s1
            Ruby:
            東京｜とうきょう
            負｜ま
            劣｜おと
            Section: s2
            Ruby:
            人｜ひと
            """,
            action: .furigana,
            scope: .section("s1"),
            document: furiganaDoc
        )
        expectEqual(placedFuri.sections[0].annotations.count, 3, "section furigana writes three readings")
        expectEqual(placedFuri.sections[0].annotations[0].original, "東京", "first reading is 東京")
        expectEqual(placedFuri.sections[0].annotations[0].phonetic, "とうきょう", "東京 reading is hiragana")
        expectEqual(placedFuri.sections[0].annotations[0].rangeStart, 0, "東京 starts at 0")
        expectEqual(placedFuri.sections[0].annotations[0].rangeLength, 2, "東京 length is 2")
        expectEqual(placedFuri.sections[0].annotations[1].original, "負", "second reading is 負")
        expectEqual(placedFuri.sections[0].annotations[1].rangeStart, 3, "負 follows 東京は")
        expectEqual(placedFuri.sections[0].annotations[2].original, "劣", "third reading is 劣")
        expectEqual(placedFuri.sections[0].body, "東京は負けず劣らず", "furigana does not rewrite lyrics")
        expectEqual(placedFuri.sections[1].annotations.count, 0, "section furigana does not write the other section")
        let candidateFuri = ImagineWorkflow.apply(
            reply: "Section: s2\nRuby:\n人｜ひと/にん\n四｜し/よん",
            action: .furigana,
            scope: .section("s2"),
            document: furiganaDoc
        )
        expectEqual(candidateFuri.sections[1].annotations.first?.phonetic ?? "", "ひと", "candidate slash keeps the first hiragana")
        let skippedLatin = ImagineWorkflow.apply(
            reply: "Section: s1\nRuby:\n東京｜Tokyo",
            action: .furigana,
            scope: .section("s1"),
            document: furiganaDoc
        )
        expectEqual(skippedLatin.sections[0].annotations.count, 0, "latin-only readings are not written")
        var gikunDoc = furiganaDoc
        gikunDoc.sections[0].body = "即視感と黃金週"
        let gikunFuri = ImagineWorkflow.apply(
            reply: "Section: s1\nRuby:\n即視感｜デジャヴ\n黃金週｜ゴールデンウィーク",
            action: .furigana,
            scope: .section("s1"),
            document: gikunDoc
        )
        expectEqual(gikunFuri.sections[0].annotations.count, 2, "gikun katakana readings are written")
        expectEqual(gikunFuri.sections[0].annotations[0].phonetic, "デジャヴ", "即視感 reading is デジャヴ")
        expectEqual(gikunFuri.sections[0].annotations[1].phonetic, "ゴールデンウィーク", "黃金週 reading is ゴールデンウィーク")
        let okuri = ImagineWorkflow.placeRuby(
            lyrics: "負けず劣らず",
            pairs: [("負", "まけず"), ("劣", "おとらず")]
        )
        expectEqual(okuri.count, 2, "okurigana pairs are placed")
        expectEqual(okuri[0].phonetic, "ま", "負 does not repeat けず")
        expectEqual(okuri[0].original, "負", "負けず shrinks to 負")
        expectEqual(okuri[1].phonetic, "おと", "劣 does not repeat らず")
        let duplicate = ImagineWorkflow.placeRuby(
            lyrics: "即視感デジャヴ",
            pairs: [("即視感", "デジャヴ")]
        )
        expectEqual(duplicate.count, 0, "a reading that already sits beside the kanji is dropped")
        let shrunk = ImagineWorkflow.placeRuby(
            lyrics: "負けず劣らず",
            pairs: [("負けず", "まけず")]
        )
        expectEqual(shrunk.count, 1, "負けず as original still places")
        expectEqual(shrunk[0].original, "負", "leading kana is not part of the ruby base")
        expectEqual(shrunk[0].phonetic, "ま", "reading drops the okurigana copied from the lyrics")
        let songFuri = ImagineWorkflow.apply(
            reply: "Section: s1\nRuby:\n東京｜とうきょう\nSection: s2\nRuby:\n人｜ひと",
            action: .furigana,
            scope: .song,
            document: furiganaDoc
        )
        expectEqual(songFuri.sections[0].annotations.first?.phonetic ?? "", "とうきょう", "whole-song furigana writes s1")
        expectEqual(songFuri.sections[1].annotations.first?.phonetic ?? "", "ひと", "whole-song furigana writes s2")
        expect(wholeFuri.user.contains("不要只做第一段"), "whole-song furigana tells the model not to stop at the first section")
        expect(wholeFuri.user.contains("Index: 1") && wholeFuri.user.contains("Index: 2"), "whole-song furigana numbers every lyrics section")
        expect(sectionFuri.system.contains("不得漏段"), "furigana reference forbids skipping later sections")
        expect(offCompose.user.contains("不要写成 [custom]"), "create without current format forbids [custom] markers")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: ""), "Verse", "blank marker is the default verse")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "[Chorus]"), "Chorus", "[Chorus] is Chorus")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "[Chorus 2]"), "Chorus", "[Chorus 2] stays Chorus")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "[Bridge]"), "Bridge", "[Bridge] is Bridge")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "主歌"), "Verse", "主歌 maps to Verse")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "副歌"), "Chorus", "副歌 maps to Chorus")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "[custom]"), "Custom", "[custom] stays Custom only when named that")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: "[Rap]"), "Custom", "unknown tags are Custom")
        var numberedFuriDoc = uuidDoc
        numberedFuriDoc.sections[0].body = "東京は空"
        numberedFuriDoc.sections[1].body = "人"
        let numberedFuri = ImagineWorkflow.apply(
            reply: """
            Section: 1
            Ruby:
            東京｜とうきょう
            Section: 2
            Ruby:
            人｜ひと
            """,
            action: .furigana,
            scope: .song,
            document: numberedFuriDoc
        )
        expectEqual(numberedFuri.sections[0].annotations.first?.phonetic ?? "", "とうきょう", "Section: 1 furigana writes the first UUID section")
        expectEqual(numberedFuri.sections[1].annotations.first?.phonetic ?? "", "ひと", "Section: 2 furigana writes the second UUID section")
        let markerPlaced = ImagineWorkflow.apply(
            reply: """
            Section: 1
            Marker: [Chorus]
            Lyrics:
            new front
            Section: 2
            Marker: [Bridge]
            Lyrics:
            new back
            """,
            action: .create,
            scope: .song,
            document: mixedFormat,
            keepCurrentFormat: false
        )
        expectEqual(markerPlaced.sections[0].marker, "[Chorus]", "create copies Chorus Marker onto a new slot")
        expectEqual(markerPlaced.sections[1].marker, "[Bridge]", "create copies Bridge Marker onto the next slot")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: markerPlaced.sections[0].marker), "Chorus", "Chorus Marker is not Custom")
        expectEqual(ImagineWorkflow.sectionTypeName(fromMarker: markerPlaced.sections[1].marker), "Bridge", "Bridge Marker is not Custom")
        expect(sectionCreate.system.contains("Ruby:"), "create reference includes a Ruby field")
        expect(sectionCreate.system.contains("汉字｜读音"), "create reference uses 汉字｜读音")
        expect(sectionCreate.system.contains("日语歌默认注音"), "create reference defaults Japanese songs to furigana")
        expect(sectionCreate.system.contains("不注音"), "create reference lets the user skip furigana")
        expect(sectionCreate.user.contains("这是日语歌"), "Japanese create asks for Ruby on every kanji section")
        expect(sectionCreate.user.contains("都必须输出 Ruby"), "Japanese create does not treat Ruby as optional")
        expect(ImagineWorkflow.isJapaneseLanguage("ja"), "ja is Japanese")
        expect(ImagineWorkflow.isJapaneseLanguage("ja-JP"), "ja-JP is Japanese")
        expect(ImagineWorkflow.isJapaneseLanguage("zh,ja"), "ja among languages is Japanese")
        expect(ImagineWorkflow.isJapaneseLanguage("日本語"), "日本語 is Japanese")
        expect(!ImagineWorkflow.isJapaneseLanguage("en"), "en is not Japanese")
        expect(!ImagineWorkflow.isJapaneseLanguage(""), "empty language is not Japanese")
        expect(ImagineWorkflow.asksToSkipFurigana("不注音"), "不注音 skips furigana")
        expect(ImagineWorkflow.asksToSkipFurigana("不要ふりがな"), "不要ふりがな skips furigana")
        expect(ImagineWorkflow.asksToSkipFurigana("no furigana please"), "no furigana skips furigana")
        expect(!ImagineWorkflow.asksToSkipFurigana("更口语一点"), "an ordinary prompt does not skip furigana")
        expect(!ImagineWorkflow.asksToSkipFurigana(""), "empty prompt does not skip furigana")
        let skipFuri = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: imagineDoc,
            targetLanguage: "",
            userPrompt: "不注音"
        )!
        expect(skipFuri.user.contains("禁止输出 Ruby"), "user saying 不注音 forbids Ruby")
        expect(!skipFuri.user.contains("都必须输出 Ruby"), "skipping furigana does not demand Ruby")
        var englishDoc = imagineDoc
        englishDoc.languages = "en"
        let englishCreate = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: englishDoc,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(englishCreate.user.contains("不是日语则不要输出 Ruby"), "non-Japanese create does not require Ruby")
        expect(!englishCreate.user.contains("这是日语歌"), "English songs are not treated as Japanese")
        var blankLang = imagineDoc
        blankLang.languages = ""
        let blankLangCreate = ImagineWorkflow.compose(
            action: .create,
            scope: .song,
            document: blankLang,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(blankLangCreate.user.contains("若写成日语"), "blank language still notes the Japanese default")
        var annotatedDoc = furiganaDoc
        annotatedDoc.sections[0].annotations = [
            ImagineRuby(rangeStart: 0, rangeLength: 2, original: "東京", phonetic: "とうきょう")
        ]
        let createSeesRuby = ImagineWorkflow.compose(
            action: .create,
            scope: .section("s1"),
            document: annotatedDoc,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(createSeesRuby.user.contains("東京｜とうきょう"), "create compose sends existing readings")
        let furiSeesRuby = ImagineWorkflow.compose(
            action: .furigana,
            scope: .section("s1"),
            document: annotatedDoc,
            targetLanguage: "",
            userPrompt: ""
        )!
        expect(furiSeesRuby.user.contains("東京｜とうきょう"), "furigana compose sends existing readings")
        let droppedRuby = ImagineWorkflow.apply(
            reply: "Section: s1\nLyrics:\n新しい歌詞",
            action: .create,
            scope: .section("s1"),
            document: annotatedDoc
        )
        expectEqual(droppedRuby.sections[0].body, "新しい歌詞", "create can rewrite lyrics")
        expectEqual(droppedRuby.sections[0].annotations.count, 0, "create that rewrites lyrics drops old readings")
        let createdRuby = ImagineWorkflow.apply(
            reply: "Section: s1\nLyrics:\n東京は空\nRuby:\n東京｜とうきょう",
            action: .create,
            scope: .section("s1"),
            document: annotatedDoc
        )
        expectEqual(createdRuby.sections[0].body, "東京は空", "create with Ruby keeps the new lyrics")
        expectEqual(createdRuby.sections[0].annotations.count, 1, "create with Ruby writes the reading")
        expectEqual(createdRuby.sections[0].annotations[0].phonetic, "とうきょう", "create Ruby uses 汉字｜读音")
        let songCreatedRuby = ImagineWorkflow.apply(
            reply: "Section: s1\nLyrics:\n東京\nRuby:\n東京｜とうきょう\nSection: s2\nLyrics:\n人",
            action: .create,
            scope: .song,
            document: annotatedDoc
        )
        expectEqual(songCreatedRuby.sections[0].annotations.first?.phonetic ?? "", "とうきょう", "whole-song create writes Ruby")
        expectEqual(songCreatedRuby.sections[1].annotations.count, 0, "whole-song create drops readings when lyrics change without Ruby")

        let savedConnection = LLMConnection(baseURL: "https://api.deepseek.com", modelName: "", apiKey: "sk-test")
        let noModel = ImagineAPI.chatRequest(connection: savedConnection, system: sectionTranslate.system, user: sectionTranslate.user)!
        expect(noModel.authorization == "Bearer sk-test", "request uses bearer auth")
        expect(noModel.url.absoluteString == "https://api.deepseek.com/v1/chat/completions", "base URL gains chat completions")
        let noModelJSON = (try? JSONSerialization.jsonObject(with: Data(noModel.body.utf8))) as? [String: Any] ?? [:]
        expect(noModelJSON["model"] == nil, "empty model name is omitted")
        expect(!noModel.body.contains("deepseek-chat") && !noModel.body.contains("gpt-"), "empty model name is not invented")
        let named = ImagineAPI.chatRequest(
            connection: LLMConnection(baseURL: "https://api.openai.com/v1", modelName: "demo-model", apiKey: "sk-test"),
            system: "s",
            user: "u"
        )!
        let namedJSON = (try? JSONSerialization.jsonObject(with: Data(named.body.utf8))) as? [String: Any] ?? [:]
        expectEqual(namedJSON["model"] as? String, "demo-model", "filled model name is sent")
        expect(named.url.absoluteString == "https://api.openai.com/v1/chat/completions", "v1 base URL is not doubled")
        expect(ImagineAPI.chatRequest(connection: LLMConnection(baseURL: "", modelName: "", apiKey: "sk-test"), system: "s", user: "u") == nil, "missing URL does not build a request")
        expect(ImagineAPI.chatRequest(connection: LLMConnection(baseURL: "https://api.deepseek.com", modelName: "should-not-send", apiKey: ""), system: "s", user: "u") == nil, "missing key does not build a request")

        let okTrace = ImagineAPI.check(connection: savedConnection) { _ in
            ImagineHTTPResult(status: 200, body: "{\"choices\":[{\"message\":{\"content\":\"ok\"}}]}")
        }
        expectEqual(okTrace.outcome, .success, "accepted configuration reports success")
        expect(okTrace.request?.body.contains("\"model\"") == false, "success check does not invent a model")
        let rejected = ImagineAPI.check(connection: savedConnection) { _ in
            ImagineHTTPResult(status: 401, body: "{\"error\":{\"message\":\"no\"}}")
        }
        expectEqual(rejected.outcome, .failure, "rejected configuration reports failure")
        let missingConnection = ImagineAPI.check(connection: LLMConnection(baseURL: "", modelName: "", apiKey: "")) { _ in
            ImagineHTTPResult(status: 200, body: "{\"model\":\"gpt-4\"}")
        }
        expectEqual(missingConnection.outcome, ImagineCheckOutcome.failure, "missing key and URL report failure")
        expect(missingConnection.request == nil, "missing configuration does not substitute a model")

        // 右栏宽度和进入边缘。
        let settingsColumn = RightColumnMetrics.layout(for: .settings)
        expectEqual(settingsColumn.minWidth, CGFloat(480), "settings locks minimum width to the settings page")
        expectEqual(settingsColumn.idealWidth, CGFloat(480), "settings locks ideal width to the settings page")
        expectEqual(settingsColumn.maxWidth, CGFloat(480), "settings locks maximum width to the settings page")
        expectEqual(settingsColumn.enterEdge, .bottom, "settings enters from the bottom")
        expectEqual(settingsColumn.leaveEdge, .bottom, "settings leaves toward the bottom")
        let ideaColumn = RightColumnMetrics.layout(for: .idea)
        expectEqual(ideaColumn.minWidth, CGFloat(320), "idea keeps minimum 320")
        expectEqual(ideaColumn.idealWidth, CGFloat(320), "idea default width is the narrowest")
        expectEqual(ideaColumn.maxWidth, CGFloat(320), "idea stays at the narrowest, not the settings width")
        expect(ideaColumn.idealWidth != settingsColumn.idealWidth, "idea default is not the settings width")
        expectEqual(ideaColumn.enterEdge, .leading, "灵感设定 enters from the leading edge")
        let previewColumn = RightColumnMetrics.layout(for: .preview)
        expectEqual(previewColumn.minWidth, CGFloat(320), "preview keeps minimum 320")
        expectEqual(previewColumn.idealWidth, CGFloat(320), "preview default width is the narrowest")
        expectEqual(previewColumn.maxWidth, CGFloat(320), "preview stays at the narrowest, not the settings width")
        expectEqual(previewColumn.enterEdge, .trailing, "歌词预览 enters from the trailing edge")
        let offColumn = RightColumnMetrics.layout(for: .off)
        expectEqual(offColumn.minWidth, CGFloat(0), "off width minimum is 0")
        expectEqual(offColumn.idealWidth, CGFloat(0), "off width ideal is 0")
        expectEqual(offColumn.maxWidth, CGFloat(0), "off width maximum is 0")
        expectEqual(offColumn.enterEdge, .none, "off has no enter edge")

        // 字号比例只改文字。
        expectEqual(AppFontMetrics.clamp(0.5), AppFontMetrics.minScale, "clamp below min")
        expectEqual(AppFontMetrics.clamp(2), AppFontMetrics.maxScale, "clamp above max")
        expectEqual(AppFontMetrics.clamp(1), AppFontMetrics.defaultScale, "clamp default")
        expectEqual(AppFontMetrics.size(13, scale: 1), CGFloat(13), "body size at default")
        expectEqual(AppFontMetrics.size(9, scale: 0.85), CGFloat(9), "does not go below 9pt")
        expect(AppFontMetrics.size(13, scale: 1.35) > 13, "large type increases point size")
        expectEqual(AppFontMetrics.changelogFrame.minWidth, CGFloat(560), "changelog window min width is fixed")
        expectEqual(AppFontMetrics.usageGuideFrame.minWidth, CGFloat(560), "usage guide window min width is fixed")
        expectEqual(AppFontMetrics.skillExportFrame.minWidth, CGFloat(720), "skill window min width is fixed")
        expectEqual(RightColumnMetrics.layout(for: .settings).minWidth, CGFloat(480), "settings column stays 480")
        expectEqual(RightColumnMetrics.layout(for: .idea).minWidth, CGFloat(320), "idea column stays 320")
        expectEqual(AppFontMetrics.dialogWidth, CGFloat(420), "dialog width is fixed")
        expectEqual(AppFontMetrics.mainMinWidth, CGFloat(1280), "main min width is fixed")
        expectEqual(AppFontMetrics.mainMinHeight, CGFloat(680), "main min height is fixed")
        let screen = CGRect(x: 0, y: 25, width: 1728, height: 1070)
        expectEqual(MainWindowLaunch.frame(fitting: screen), screen, "launch frame fills the visible screen")
        let fallback = MainWindowLaunch.frame(fitting: .zero)
        expectEqual(fallback.width, AppFontMetrics.mainMinWidth, "missing screen falls back to min width")
        expectEqual(fallback.height, AppFontMetrics.mainMinHeight, "missing screen falls back to min height")

        func hasHangul(_ s: String) -> Bool {
            s.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
        }
        let uiLangs: [AppLanguage] = [.simplifiedChinese, .traditionalChinese, .english, .japanese, .korean, .spanish]
        for entry in ChangelogContent.entries {
            let zh = entry.markdown(for: .simplifiedChinese)
            let ko = entry.markdown(for: .korean)
            let es = entry.markdown(for: .spanish)
            expect(ko != zh, "\(entry.version) Korean changelog is not the 简体 fallback")
            expect(es != zh, "\(entry.version) Spanish changelog is not the 简体 fallback")
            expect(hasHangul(ko), "\(entry.version) Korean changelog is Korean")
            for lang in uiLangs {
                let body = entry.markdown(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                expect(!body.isEmpty, "\(entry.version) \(lang.rawValue) changelog is non-empty")
            }
        }
        for row in ChangelogContent.displayedEntries {
            let zh = row.markdown(for: .simplifiedChinese)
            let ko = row.markdown(for: .korean)
            let es = row.markdown(for: .spanish)
            expect(ko != zh, "displayed \(row.version) Korean changelog is translated")
            expect(es != zh, "displayed \(row.version) Spanish changelog is translated")
            expect(hasHangul(ko), "displayed \(row.version) Korean changelog stays Korean after folding")
            for lang in uiLangs {
                let body = row.markdown(for: lang).trimmingCharacters(in: .whitespacesAndNewlines)
                expect(!body.isEmpty, "displayed \(row.version) \(lang.rawValue) changelog is non-empty")
            }
        }

        // 左键拖动只重排。右键拖动才滑出 Imagine / 删除。触控板双指拖动若被系统报成右键，走同一份。
        let primary = SectionDragMath.sectionPointerButton(rightButton: false)
        let secondary = SectionDragMath.sectionPointerButton(rightButton: true)
        expectEqual(primary, .primary, "left button is the reorder pointer")
        expectEqual(secondary, .secondary, "right button, including a trackpad two-finger drag reported as that button, is the reveal pointer")
        expect(primary != secondary, "left and right buttons are not the same gesture")

        func intent(
            _ button: SectionDragMath.SectionPointerButton,
            _ x: CGFloat,
            _ y: CGFloat,
            ended: Bool = false,
            alreadyRevealing: Bool = false
        ) -> SectionDragMath.SectionGestureIntent {
            SectionDragMath.sectionGestureIntent(
                button: button,
                translationX: x,
                translationY: y,
                ended: ended,
                alreadyRevealing: alreadyRevealing
            )
        }

        expectEqual(intent(primary, 0, 0), .pending, "primary press without movement is not a reorder yet")
        expectEqual(intent(primary, 3, 0, ended: true), .pending, "primary movement under the slop stays a click")
        expectEqual(intent(primary, 4, 0), .reorder, "primary drag past the slop reorders")
        expectEqual(intent(primary, 0, 4), .reorder, "primary vertical drag still reorders")
        expect(
            !SectionDragMath.mapsPressToSectionReorder(inTextBox: true),
            "a press inside a text box does not start section reorder"
        )
        expect(
            SectionDragMath.mapsPressToSectionReorder(inTextBox: false),
            "a press outside a text box can still start section reorder"
        )
        let staleBand = SectionDragMath.SectionRowBand(id: a, rect: CGRect(x: 0, y: 100, width: 180, height: 320))
        let collapsedBand = SectionDragMath.SectionRowBand(id: b, rect: CGRect(x: 0, y: 370, width: 180, height: 50))
        let belowBand = SectionDragMath.SectionRowBand(id: c, rect: CGRect(x: 0, y: 300, width: 180, height: 60))
        let collapsedRows = [staleBand, collapsedBand, belowBand]
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 40, y: 400), rows: collapsedRows),
            b,
            "a press on a collapsed card ignores the stale tall frame"
        )
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 40, y: 330), rows: collapsedRows),
            c,
            "a press on the next card ignores a stale frame hanging over it"
        )
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 40, y: 450), rows: collapsedRows),
            nil,
            "a press above the cards does not start a reorder"
        )
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 400, y: 400), rows: collapsedRows),
            nil,
            "a press outside the lyrics column does not pick a section"
        )
        let emptyBand = SectionDragMath.SectionRowBand(id: d, rect: CGRect(x: 0, y: 370, width: 180, height: 0))
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 40, y: 400), rows: [emptyBand, collapsedBand]),
            b,
            "a zero-height row cannot take the press"
        )
        let upperBand = SectionDragMath.SectionRowBand(id: a, rect: CGRect(x: 0, y: 100, width: 180, height: 100))
        let lowerBand = SectionDragMath.SectionRowBand(id: b, rect: CGRect(x: 0, y: 40, width: 180, height: 40))
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 20, y: 92), rows: [upperBand, lowerBand]),
            a,
            "a gap closer to the upper row stays with that row"
        )
        expectEqual(
            SectionDragMath.sectionRowID(at: CGPoint(x: 20, y: 88), rows: [upperBand, lowerBand]),
            b,
            "a gap closer to the lower row stays with that row"
        )
        expectEqual(intent(primary, 80, 0, ended: true), .reorder, "primary drag to the right is reorder, not Imagine")
        expectEqual(intent(primary, -80, 0, ended: true), .reorder, "primary drag to the left is reorder, not delete")
        expect(intent(primary, 80, 0) != .revealImagine, "primary drag does not reveal Imagine")
        expect(intent(primary, -80, 0) != .revealDelete, "primary drag does not reveal delete")
        expect(intent(primary, 0, 0, ended: true) != .contextMenu, "primary release is not the section menu")

        expectEqual(intent(secondary, 0, 0), .pending, "secondary press without movement is not a reveal yet")
        expectEqual(intent(secondary, 0, 0, ended: true), .contextMenu, "secondary release without a drag stays the section menu")
        expectEqual(intent(secondary, 10, 0, ended: true), .contextMenu, "secondary movement under the reveal distance is not a reveal")
        expect(intent(secondary, 0, 0, ended: true) != .revealImagine, "a right-click without a drag does not reveal Imagine")
        expect(intent(secondary, 0, 0, ended: true) != .revealDelete, "a right-click without a drag does not reveal delete")
        expectEqual(intent(secondary, 40, 0), .revealImagine, "secondary drag to the right reveals Imagine")
        expectEqual(intent(secondary, -40, 0), .revealDelete, "secondary drag to the left reveals delete")
        expectEqual(intent(secondary, 80, 10, ended: true), .revealImagine, "held secondary drag that moves right reveals Imagine")
        expectEqual(intent(secondary, -80, 10, ended: true), .revealDelete, "held secondary drag that moves left reveals delete")
        expect(intent(secondary, 80, 0) != .reorder, "secondary drag does not reorder")
        expect(intent(secondary, -80, 0) != .reorder, "secondary drag left does not reorder")
        expect(intent(secondary, 0, 80, ended: true) != .reorder, "secondary vertical movement does not reorder")
        expectEqual(intent(secondary, 0, 80, ended: true), .contextMenu, "secondary vertical release is still the section menu")
        expectEqual(intent(secondary, 40, 20), .pending, "secondary drag that is not clearly horizontal waits")
        expectEqual(intent(secondary, 1, 0, alreadyRevealing: true), .revealImagine, "once revealing, a positive move stays on Imagine")
        expectEqual(intent(secondary, -1, 40, alreadyRevealing: true), .revealDelete, "once revealing, a negative move stays on delete")
        expectEqual(
            intent(SectionDragMath.sectionPointerButton(rightButton: true), 50, 0),
            .revealImagine,
            "trackpad two-finger drag reported as the right button reveals Imagine when it moves right"
        )
        expectEqual(
            intent(SectionDragMath.sectionPointerButton(rightButton: true), -50, 0),
            .revealDelete,
            "trackpad two-finger drag reported as the right button reveals delete when it moves left"
        )

        let natural = SectionDragMath.trackpadFingerDelta(scrollingDeltaX: 30, scrollingDeltaY: 4, naturalScrolling: true)
        expectEqual(natural.x, CGFloat(30), "natural two-finger drag to the right stays positive")
        expectEqual(natural.y, CGFloat(4), "natural two-finger drag keeps its vertical delta")
        let classic = SectionDragMath.trackpadFingerDelta(scrollingDeltaX: 30, scrollingDeltaY: 4, naturalScrolling: false)
        expectEqual(classic.x, CGFloat(-30), "non-natural scrolling is flipped back to the finger direction")
        expectEqual(
            SectionDragMath.trackpadSectionScroll(fingerX: 50, fingerY: 4, ended: false),
            .reveal(.revealImagine),
            "unpressed two-finger drag right reveals Imagine"
        )
        expectEqual(
            SectionDragMath.trackpadSectionScroll(fingerX: -50, fingerY: 4, ended: true),
            .reveal(.revealDelete),
            "unpressed two-finger drag left reveals delete"
        )
        expectEqual(
            SectionDragMath.trackpadSectionScroll(fingerX: 6, fingerY: 40, ended: false),
            .pass,
            "vertical two-finger scroll still scrolls the page"
        )
        expectEqual(
            SectionDragMath.trackpadSectionScroll(fingerX: 12, fingerY: 2, ended: false),
            .hold,
            "horizontal two-finger drag locks before the reveal distance"
        )
        expectEqual(
            SectionDragMath.trackpadSectionScroll(fingerX: 12, fingerY: 2, ended: true),
            .pass,
            "a short unpressed two-finger drag does not open the section menu"
        )
        expect(
            SectionDragMath.trackpadSectionScroll(fingerX: 80, fingerY: 0, ended: true) != .reveal(.reorder),
            "unpressed two-finger drag does not reorder"
        )

        let changeNotes = [
            ["【改动】", "【改動】", "【Changed】", "【変更】", "【변경】", "【Cambios】"],
            ["段落拖动开关", "段落拖動開關", "Section Drag", "セクションドラッグ", "섹션 드래그", "arrastrar secciones"],
            ["左键长按", "左鍵長按", "left-button", "左ボタン", "왼쪽 버튼", "botón izquierdo"],
            ["右键", "右鍵", "right-button", "右ボタン", "오른쪽 버튼", "botón derecho"],
            ["双指", "雙指", "two-finger", "二本指", "두 손가락", "dos dedos"],
            ["Imagine", "Imagine", "Imagine", "Imagine", "Imagine", "Imagine"],
            ["部分UI交互动画", "部分UI互動動畫", "UI interaction animations", "UI操作のアニメーション", "UI 상호작용 애니메이션", "animaciones de interacción"],
        ]
        let shownLatest = ChangelogContent.displayedEntries.first { $0.version == "v1.8.5" && $0.isLatest }
        expect(shownLatest != nil, "displayed latest changelog is v1.8.5")
        if let shownLatest {
            expectEqual(shownLatest.date, "2026-10-13", "displayed v1.8.5 date is October 13")
            for (index, lang) in uiLangs.enumerated() {
                let body = shownLatest.markdown(for: lang)
                expect(!body.isEmpty, "displayed v1.8.5 \(lang.rawValue) body is non-empty")
                for phrases in beatNotes {
                    expect(body.contains(phrases[index]), "displayed v1.8.5 \(lang.rawValue) mentions \(phrases[index])")
                }
                expect(body.contains(romajiNotes[index]), "displayed v1.8.5 \(lang.rawValue) mentions romaji preview")
                let plain = ChangelogDisplayText.fromMarkdown(body)
                expect(plain.contains("【") && plain.contains("•"), "displayed v1.8.5 \(lang.rawValue) uses 【】 and •")
                expect(!plain.contains("##") && !plain.contains("**") && !plain.contains("`"), "displayed v1.8.5 \(lang.rawValue) is not markdown")
            }
        }
        let shown184 = ChangelogContent.displayedEntries.first { $0.version == "v1.8.4" }
        expect(shown184 != nil && shown184?.isLatest == false, "displayed v1.8.4 is present and not latest")
        if let shown184 {
            for (index, lang) in uiLangs.enumerated() {
                let body = shown184.markdown(for: lang)
                for phrases in changeNotes {
                    expect(body.contains(phrases[index]), "displayed v1.8.4 \(lang.rawValue) mentions \(phrases[index])")
                }
                for phrases in fixNotes {
                    expect(body.contains(phrases[index]), "displayed v1.8.4 \(lang.rawValue) still mentions \(phrases[index])")
                }
            }
        }
        let source184 = ChangelogContent.entries.first { $0.version == "v1.8.4" }
        if let source184 {
            expect(!source184.isLatest, "source v1.8.4 is not latest")
            for (index, lang) in uiLangs.enumerated() {
                let body = source184.markdown(for: lang)
                expect(body.contains(changeNotes[0][index]), "source v1.8.4 \(lang.rawValue) has the change heading")
            }
        }

        let guideMust = [
            ["左键长按", "左鍵長按", "left button", "左ボタン", "왼쪽 버튼", "botón izquierdo"],
            ["右键", "右鍵", "right button", "右ボタン", "오른쪽 버튼", "botón derecho"],
            ["双指", "雙指", "two-finger", "二本指", "두 손가락", "dos dedos"],
            ["不必按下", "不必按下", "no press", "押し込み不要", "누르지 않아도", "sin pulsar"],
            ["Imagine", "Imagine", "Imagine", "Imagine", "Imagine", "Imagine"],
        ]
        let guideForbid = [
            ["默认关闭", "預設關閉", "off by default", "既定オフ", "기본 꺼짐", "apagado por defecto"],
            ["向右滑", "向右滑", "swipe a lyric", "右に滑らせ", "오른쪽으로 밀면", "desliza una sección"],
            ["段落拖动开关", "段落拖動開關", "Section Drag", "セクションドラッグ", "섹션 끌기", "interruptor de arrastrar"],
        ]
        let guideNow = [
            ["Command+Z", "Command+Z", "Command+Z", "Command+Z", "Command+Z", "Command+Z"],
            ["浅红色遮罩", "淺紅色遮罩", "light red mask", "薄い赤の覆い", "옅은 붉은 가림", "máscara roja clara"],
            ["段落拍数", "段落拍數", "section beat count", "セクションの拍数", "섹션 박자 수", "pulsos de la sección"],
            ["歌曲信息下面的分界线", "歌曲資訊下面的分界線", "divider under the song info", "曲情報の下の区切り線", "곡 정보 아래 구분선", "línea bajo la información"],
        ]
        let guideImagineForbid = [
            "可能无法撤销", "可能無法撤銷", "irreversible or wrong", "取り消せなかったり", "되돌릴 수 없거나", "puede no deshacerse", "cannot be undone",
        ]
        var undoLines = ["# Undo operations", ""]
        for (index, lang) in uiLangs.enumerated() {
            let guide = UsageGuideContent.sections(for: lang).map(\.bodyMarkdown).joined(separator: "\n")
            expect(!guide.isEmpty, "usage guide \(lang.rawValue) has body text")
            for phrases in guideMust {
                expect(guide.contains(phrases[index]), "usage guide \(lang.rawValue) names \(phrases[index])")
            }
            for phrases in guideForbid {
                expect(!guide.contains(phrases[index]), "usage guide \(lang.rawValue) does not say \(phrases[index])")
            }
            for phrases in guideNow {
                expect(guide.contains(phrases[index]), "usage guide \(lang.rawValue) names \(phrases[index])")
            }
            for phrase in guideImagineForbid {
                expect(!guide.contains(phrase), "usage guide \(lang.rawValue) does not say Imagine cannot be undone (\(phrase))")
            }
            let actions = SongEditAction.guidePhrases(for: lang)
            expectEqual(actions.count, SongEditAction.allCases.count, "\(lang.rawValue) lists every undo action")
            undoLines.append("## \(lang.rawValue)")
            for (action, phrase) in zip(SongEditAction.allCases, actions) {
                expect(!phrase.isEmpty, "\(lang.rawValue) names \(action.rawValue)")
                print("UNDO_OP \(lang.rawValue) \(action.rawValue) \(phrase)")
                undoLines.append("- \(action.rawValue): \(phrase)")
            }
            undoLines.append("")
        }
        if let scratch = ProcessInfo.processInfo.environment["SMELODY_SCRATCH"], !scratch.isEmpty {
            let url = URL(fileURLWithPath: scratch).appendingPathComponent("undo-operations.md")
            try? undoLines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }

        let kept = SectionUndoSnapshot(id: "sec-a", body: "keep me", beatCount: 8)
        let gone = SectionUndoSnapshot(id: "sec-b", body: "bring me back", beatCount: 4)
        let beforeDelete = SongUndoSnapshot(id: "song-1", title: "Tune", beat: "4/4", sections: [kept, gone])
        let afterDelete = SongUndoSnapshot(id: "song-1", title: "Tune", beat: "4/4", sections: [kept])
        var deleteStack = SongEditUndoStack()
        deleteStack.push(SongEditRecord(action: .deleteSection, changes: [.restore(beforeDelete)]))
        let sectionBack = SongEditLibrary.applying(deleteStack.undo()!, to: [afterDelete])
        expectEqual(sectionBack[0].sections.map(\.body), ["keep me", "bring me back"], "undo restores a deleted section")

        let librarySong = SongUndoSnapshot(id: "song-2", title: "Whole", beat: "4/4", folderIsTrash: false, sections: [kept])
        var trashStack = SongEditUndoStack()
        trashStack.push(SongEditRecord(action: .moveSongToTrash, changes: [.restore(librarySong)]))
        let songBack = SongEditLibrary.applying(trashStack.undo()!, to: [])
        expectEqual(songBack.map(\.title), ["Whole"], "undo puts a removed song back in the library")
        expectEqual(songBack[0].folderIsTrash, false, "the restored song is not left in the trash")

        let beforeBeat = SongUndoSnapshot(id: "song-3", title: "Meter", beat: "4/4", sections: [kept])
        let afterBeat = SongUndoSnapshot(id: "song-3", title: "Meter", beat: "3/4", sections: [kept])
        var beatStack = SongEditUndoStack()
        beatStack.push(SongEditRecord(action: .editSongBeat, changes: [.restore(beforeBeat)]))
        let beatBack = SongEditLibrary.applying(beatStack.undo()!, to: [afterBeat])
        expectEqual(beatBack[0].beat, "4/4", "undo restores a changed parameter")

        let beforeImagine = SongUndoSnapshot(
            id: "song-4",
            title: "Old Title",
            sections: [SectionUndoSnapshot(id: "sec-a", body: "old lyric")]
        )
        let afterImagine = SongUndoSnapshot(
            id: "song-4",
            title: "New Title",
            sections: [SectionUndoSnapshot(id: "sec-a", body: "new lyric")]
        )
        var imagineStack = SongEditUndoStack()
        imagineStack.push(SongEditRecord(action: .imagineWrite, changes: [.restore(beforeImagine)]))
        let imagineBack = SongEditLibrary.applying(imagineStack.undo()!, to: [afterImagine])
        expectEqual(imagineBack[0].title, "Old Title", "undo restores the title from before Imagine")
        expectEqual(imagineBack[0].sections[0].body, "old lyric", "undo restores the lyric from before Imagine")

        let base = SongUndoSnapshot(id: "song-5", title: "Base", beat: "4/4", sections: [SectionUndoSnapshot(id: "sec-a", body: "one")])
        let afterParam = SongUndoSnapshot(id: "song-5", title: "Base", beat: "6/8", sections: [SectionUndoSnapshot(id: "sec-a", body: "one")])
        let afterBoth = SongUndoSnapshot(id: "song-5", title: "Base", beat: "6/8", sections: [SectionUndoSnapshot(id: "sec-a", body: "two")])
        var chain = SongEditUndoStack()
        chain.push(SongEditRecord(action: .editSongBeat, changes: [.restore(base)]))
        chain.push(SongEditRecord(action: .imagineWrite, changes: [.restore(afterParam)]))
        var chainSongs = [afterBoth]
        let firstUndo = chain.undo()!
        chainSongs = SongEditLibrary.applying(firstUndo, to: chainSongs)
        expectEqual(firstUndo.action, .imagineWrite, "the later action undoes first")
        expectEqual(chainSongs[0].sections[0].body, "one", "first undo restores the Imagine lyric")
        expectEqual(chainSongs[0].beat, "6/8", "first undo leaves the earlier parameter change")
        let secondUndo = chain.undo()!
        chainSongs = SongEditLibrary.applying(secondUndo, to: chainSongs)
        expectEqual(secondUndo.action, .editSongBeat, "the earlier action undoes second")
        expectEqual(chainSongs[0].beat, "4/4", "second undo restores the parameter")
        expectEqual(chainSongs[0].sections[0].body, "one", "second undo keeps the lyric already restored")
        expect(chain.undo() == nil, "the stack is empty after both undos")

        let sectionFlight = ImagineFlight.section("sec-a")
        expect(sectionFlight.blocks(sectionID: "sec-a"), "one section in flight blocks that section")
        expect(!sectionFlight.blocks(sectionID: "sec-b"), "one section in flight leaves the others usable")
        expect(ImagineFlight.song.blocks(sectionID: "sec-a"), "a whole-song request blocks every section")
        expect(ImagineFlight.song.blocks(sectionID: "sec-b"), "a whole-song request blocks the other sections too")
        expect(!ImagineFlight.idle.blocks(sectionID: "sec-a"), "finished or cancelled blocks none")

        let firstRun = ImagineRunBook.start(previous: nil, songID: "song-a", flight: .section("sec-a"))
        expectEqual(firstRun.generation, 1, "the first Imagine request is generation 1")
        expect(ImagineRunBook.blocks(run: firstRun, songID: "song-a", sectionID: "sec-a"), "the session blocks the section in flight")
        expect(!ImagineRunBook.blocks(run: firstRun, songID: "song-a", sectionID: "sec-b"), "the session leaves other sections of that song usable")
        expect(!ImagineRunBook.blocks(run: firstRun, songID: "song-b", sectionID: "sec-a"), "another song is not blocked by this run")
        expect(ImagineRunBook.isRunning(run: firstRun, songID: "song-a"), "the in-flight song is running")
        expect(!ImagineRunBook.isRunning(run: firstRun, songID: "song-b"), "a different song is not running")
        let newerRun = ImagineRunBook.start(previous: firstRun, songID: "song-a", flight: .song)
        expectEqual(newerRun.generation, 2, "a newer Imagine request gets the next generation")
        let staleFinish = ImagineRunBook.finish(current: newerRun, generation: firstRun.generation)
        expect(!staleFinish.mayWrite, "a stale completion must not write")
        expectEqual(staleFinish.run, newerRun, "a stale completion leaves the newer run in place")
        expect(ImagineRunBook.blocks(run: staleFinish.run, songID: "song-a", sectionID: "sec-a"), "a stale completion leaves the newer flight blocking this section")
        expect(ImagineRunBook.blocks(run: staleFinish.run, songID: "song-a", sectionID: "sec-b"), "a stale completion leaves the newer whole-song flight blocking every section")
        let ownedFinish = ImagineRunBook.finish(current: staleFinish.run, generation: newerRun.generation)
        expect(ownedFinish.mayWrite, "the current generation may write")
        expect(ownedFinish.run?.flight == .idle, "finishing the current generation clears the flight")
        expect(ownedFinish.run?.generation == newerRun.generation, "finishing keeps the generation")
        expect(!ImagineRunBook.blocks(run: ownedFinish.run, songID: "song-a", sectionID: "sec-a"), "a finished run blocks nothing")
        expect(!ImagineRunBook.isRunning(run: ownedFinish.run, songID: "song-a"), "a finished run is not still running")
        let afterFinish = ImagineRunBook.start(previous: ownedFinish.run, songID: "song-a", flight: .section("sec-b"))
        expect(afterFinish.generation > newerRun.generation, "the next request does not reuse a finished generation")
        let cancelledRun = ImagineRunBook.cancel(current: afterFinish)
        expect(cancelledRun?.generation == afterFinish.generation, "cancel keeps the generation")
        expect(cancelledRun?.flight == .idle, "cancel clears the flight")
        expect(!ImagineRunBook.isRunning(run: cancelledRun, songID: "song-a"), "cancel is not still running")
        let parkedFinish = ImagineRunBook.finish(current: cancelledRun, generation: afterFinish.generation)
        expect(!parkedFinish.mayWrite, "a completion after cancel must not write")
        expect(parkedFinish.run?.generation == afterFinish.generation, "a late finish does not drop the cancelled generation")
        expect(!ImagineRunBook.blocks(run: parkedFinish.run, songID: "song-a", sectionID: "sec-a"), "cancel then a late completion blocks nothing")
        let restarted = ImagineRunBook.start(previous: parkedFinish.run, songID: "song-a", flight: .song)
        expect(restarted.generation > afterFinish.generation, "a request after cancel does not reuse the cancelled generation")
        expect(restarted.generation != 1, "cancel does not let the next request restart at generation 1")
        let staleAfterCancel = ImagineRunBook.finish(current: restarted, generation: afterFinish.generation)
        expect(!staleAfterCancel.mayWrite, "the cancelled generation must not write over the new request")
        expect(staleAfterCancel.run == restarted, "a stale finish after cancel leaves the newer run in place")
        expect(ImagineRunBook.blocks(run: staleAfterCancel.run, songID: "song-a", sectionID: "sec-a"), "a stale finish after cancel leaves the newer flight blocked")
        expect(ImagineRunBook.blocks(run: staleAfterCancel.run, songID: "song-a", sectionID: "sec-b"), "a stale finish after cancel leaves every section of that flight blocked")
        expect(ImagineRunBook.isRunning(run: staleAfterCancel.run, songID: "song-a"), "the newer flight is still running after the stale finish")
        let onlyNew = ImagineRunBook.finish(current: staleAfterCancel.run, generation: restarted.generation)
        expect(onlyNew.mayWrite, "only the generation started after cancel may write")
        expect(!ImagineRunBook.blocks(run: onlyNew.run, songID: "song-a", sectionID: "sec-a"), "that generation's own finish clears the mask")
        let tempoBefore = SongUndoSnapshot(id: "song-bpm", title: "Tempo", bpm: 120, musicalKey: "C Major")
        expect(SongFieldUndo.committed(before: tempoBefore, bpm: 120, musicalKey: "C Major", field: .bpm) == nil, "leaving BPM unchanged records nothing")
        let bpmUndo = SongFieldUndo.committed(before: tempoBefore, bpm: 90, musicalKey: "C Major", field: .bpm)
        expect(bpmUndo?.bpm == 120, "leaving a changed BPM keeps the previous tempo")
        var bpmStack = SongEditUndoStack()
        bpmStack.push(SongEditRecord(action: .editSongBPM, changes: [.restore(bpmUndo!)]))
        let bpmNow = SongUndoSnapshot(id: "song-bpm", title: "Tempo", bpm: 90, musicalKey: "C Major")
        let bpmBack = SongEditLibrary.applying(bpmStack.undo()!, to: [bpmNow])
        expect(bpmBack[0].bpm == 120, "undo restores BPM after the field is left")
        expect(SongFieldUndo.committed(before: tempoBefore, bpm: 120, musicalKey: "C Major", field: .key) == nil, "leaving the key unchanged records nothing")
        let keyUndo = SongFieldUndo.committed(before: tempoBefore, bpm: 120, musicalKey: "A Minor", field: .key)
        expect(keyUndo?.musicalKey == "C Major", "leaving a changed key keeps the previous key")
        var keyStack = SongEditUndoStack()
        keyStack.push(SongEditRecord(action: .editSongKey, changes: [.restore(keyUndo!)]))
        let keyNow = SongUndoSnapshot(id: "song-bpm", title: "Tempo", bpm: 120, musicalKey: "A Minor")
        let keyBack = SongEditLibrary.applying(keyStack.undo()!, to: [keyNow])
        expect(keyBack[0].musicalKey == "C Major", "undo restores the key after the field is left")
        let clearedTempo = SongUndoSnapshot(id: "song-bpm", title: "Tempo", bpm: nil, musicalKey: nil)
        expect(SongFieldUndo.committed(before: clearedTempo, bpm: nil, musicalKey: "", field: .key) == nil, "an empty key matches an unset key")
        expect(SongFieldUndo.committed(before: clearedTempo, bpm: 100, musicalKey: nil, field: .bpm)?.bpm == nil, "the first BPM can be undone back to unset")
        expect(!SongFieldUndo.discardsStaleFieldUndo(isLyricsEditor: true), "lyrics keep their own undo stack")
        expect(SongFieldUndo.discardsStaleFieldUndo(isLyricsEditor: false), "BPM and key drop a stale field undo on re-entry")
        let notesNow = SongUndoSnapshot(
            id: "song-notes",
            title: "Notes",
            sections: [SectionUndoSnapshot(id: "sec-a", body: "lyric", notes: "after", translation: "old")]
        )
        expect(
            SongFieldUndo.committedSectionText(current: notesNow, sectionID: "sec-a", field: .notes, before: "after") == nil,
            "closing unchanged notes records nothing"
        )
        expect(
            SongFieldUndo.committedSectionText(current: notesNow, sectionID: "missing", field: .notes, before: "before") == nil,
            "a missing section does not record a notes undo"
        )
        let notesUndo = SongFieldUndo.committedSectionText(current: notesNow, sectionID: "sec-a", field: .notes, before: "before")
        expect(notesUndo?.sections.first?.notes == "before", "closing notes keeps the previous text")
        expect(notesUndo?.sections.first?.body == "lyric", "closing notes does not revert lyrics typed alongside")
        expect(notesUndo?.sections.first?.translation == "old", "closing notes leaves the translation alone")
        var notesStack = SongEditUndoStack()
        notesStack.push(SongEditRecord(action: .editSectionNotes, changes: [.restore(notesUndo!)]))
        let notesBack = SongEditLibrary.applying(notesStack.undo()!, to: [notesNow])
        expect(notesBack[0].sections[0].notes == "before", "undo restores notes after the panel closes")
        let translationUndo = SongFieldUndo.committedSectionText(
            current: notesNow,
            sectionID: "sec-a",
            field: .translation,
            before: "earlier"
        )
        expect(translationUndo?.sections.first?.translation == "earlier", "closing translation keeps the previous text")
        expect(translationUndo?.sections.first?.notes == "after", "closing translation leaves notes alone")
        var translationStack = SongEditUndoStack()
        translationStack.push(SongEditRecord(action: .editSectionTranslation, changes: [.restore(translationUndo!)]))
        let translationBack = SongEditLibrary.applying(translationStack.undo()!, to: [notesNow])
        expect(translationBack[0].sections[0].translation == "earlier", "undo restores translation after the panel closes")
        let ideaNow = SongUndoSnapshot(
            id: "song-idea",
            title: "Idea",
            ideas: [
                IdeaUndoSnapshot(id: "idea-a", content: "after", ideaType: "Setting"),
                IdeaUndoSnapshot(id: "idea-b", content: "other", ideaType: "Note"),
            ]
        )
        expect(
            SongFieldUndo.committedIdeaText(current: ideaNow, ideaID: "idea-a", before: "after") == nil,
            "leaving unchanged idea text records nothing"
        )
        expect(
            SongFieldUndo.committedIdeaText(current: ideaNow, ideaID: "missing", before: "before") == nil,
            "a missing idea does not record a text undo"
        )
        let ideaUndo = SongFieldUndo.committedIdeaText(current: ideaNow, ideaID: "idea-a", before: "before")
        expect(ideaUndo?.ideas.first?.content == "before", "leaving idea text keeps the previous wording")
        expect(ideaUndo?.ideas.first?.ideaType == "Setting", "leaving idea text does not revert its type")
        expect(ideaUndo?.ideas.dropFirst().first?.content == "other", "leaving one idea leaves the others alone")
        var ideaStack = SongEditUndoStack()
        ideaStack.push(SongEditRecord(action: .editIdeaContent, changes: [.restore(ideaUndo!)]))
        let ideaBack = SongEditLibrary.applying(ideaStack.undo()!, to: [ideaNow])
        expect(ideaBack[0].ideas[0].content == "before", "undo restores idea text after the field is left")
        var composerStack = SongEditUndoStack()
        composerStack.push(SongEditRecord(action: .editIdeaContent, changes: [.composer(text: "draft")]))
        let composerBack = SongEditLibrary.applying(composerStack.undo()!, to: [ideaNow])
        expect(composerBack == [ideaNow], "an unsent idea draft undo does not rewrite the song")
        expect(SongLanguageEdit.toggled(["ja"], code: "ja") == nil, "clicking the last language does not change the list")
        expectEqual(SongLanguageEdit.toggled(["ja", "en"], code: "en") ?? [], ["ja"], "turning a language off drops only that language")
        expectEqual(SongLanguageEdit.toggled(["ja"], code: "en") ?? [], ["ja", "en"], "turning a language on appends it")

        let sourceRoots = [
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent(),
            URL(fileURLWithPath: "/Users/vlan_channel/.minimax-agent-cn/projects/SimpleMelody"),
        ]
        func shippedSource(_ relative: String) -> String {
            for root in sourceRoots {
                let url = root.appendingPathComponent(relative)
                if let text = try? String(contentsOf: url, encoding: .utf8), text.contains("struct") {
                    return text
                }
            }
            return ""
        }
        let editorSource = shippedSource("SimpleMelody/Views/Editor/SongEditorView.swift")
        let sectionSource = shippedSource("SimpleMelody/Views/Editor/SectionEditorView.swift")
        let contentSource = shippedSource("SimpleMelody/Views/ContentView.swift")
        expect(editorSource.contains("ImagineBusyMask"), "editor source names the Imagine mask")
        expect(editorSource.contains("Color.red.opacity(0.16)"), "the mask is a light red overlay")
        expect(editorSource.contains("imagineBlocked"), "the mask follows the blocked-section state")
        expect(editorSource.contains("keyCode == 53"), "Command-Esc still uses the Escape key code")
        expect(editorSource.contains(".command"), "Command-Esc still requires Command")
        expect(editorSource.contains("ImagineRunBook.finish"), "editor finishes only the current Imagine generation")
        expect(editorSource.contains("ImagineRunBook.start(previous: run"), "the next Imagine request continues from the kept generation")
        expect(editorSource.contains("ImagineRunBook.cancel(current: run)"), "cancel stores the generation the book kept")
        expect(editorSource.contains("SongLanguageEdit.toggled"), "language edits go through the pure toggle")
        expect(editorSource.contains("SongFieldUndo.committed"), "BPM and key undo when the field is left")
        expect(editorSource.contains("SongFieldUndo.discardsStaleFieldUndo"), "clicking back into BPM or key drops the stale field undo")
        let confirmSource = sourceRoots.compactMap { root -> String? in
            let url = root.appendingPathComponent("SimpleMelody/Settings/DeleteConfirmator.swift")
            return try? String(contentsOf: url, encoding: .utf8)
        }.first ?? ""
        expect(confirmSource.contains("func confirm"), "delete confirmation source was read")
        expect(!confirmSource.contains("此操作暂不可恢复"), "delete confirmation no longer says the action cannot be restored yet")
        expect(!editorSource.contains("imagineFlight = .idle"), "editor does not clear the flight before the owner check")
        expect(!editorSource.contains("@State private var imagineFlight"), "flight does not live on the recreated editor")
        expect(!editorSource.contains("@State private var imagineTask"), "the Imagine task does not live on the recreated editor")
        expect(!editorSource.contains("imagineCancel"), "leaving the editor does not stop Command-Esc")
        expect(contentSource.contains("@StateObject private var imagineSession"), "ContentView owns the Imagine session")
        expect(sectionSource.contains("ImagineBusyMask"), "the section view draws the light red mask")
        expect(sectionSource.contains("imagineBlocked"), "the section view follows the blocked state")
        expect(sectionSource.contains("SongFieldUndo.committedSectionText"), "notes and translation undo when that panel closes")
        let ideaSource = shippedSource("SimpleMelody/Views/IdeaPanel/IdeaPanelView.swift")
        expect(ideaSource.contains("SongFieldUndo.committedIdeaText"), "idea text undoes after the field is left")
        expect(ideaSource.contains("dropsFieldUndoOnSessionEnd: true"), "leaving idea text drops the field undo")
        expect(ideaSource.contains("recordComposer"), "the unsent idea draft undoes after the field is left")
        expect(ideaSource.contains("composerFocused"), "the idea draft tracks focus")
        expect(sectionSource.contains("dropsFieldUndoOnSessionEnd: true"), "closing notes or translation drops the field undo")
        let pronunciationSource = shippedSource("SimpleMelody/Views/Pronunciation/PronunciationEditorView.swift")
        expect(pronunciationSource.contains("func dismantleNSView"), "the text editor is torn down explicitly")
        expect(pronunciationSource.contains("prepareForRemoval"), "removing the text editor resigns and clears its undo targets")
        expect(pronunciationSource.contains("removeAllActions(withTarget:"), "window undo targets are cleared before the text view is released")
        expect(!pronunciationSource.contains("yieldsSectionReorder"), "the lyrics box does not yield its drag to section reorder")
        expect(!pronunciationSource.contains("beginSectionReorderDrag"), "the lyrics box does not start a section drag")
        expect(pronunciationSource.contains("proposedWordHit"), "double-click past a line targets the last character")
        expect(pronunciationSource.contains("selectionHighlightRects"), "a multi-line selection highlight is clipped per line")
        let previewSource = shippedSource("SimpleMelody/Views/LyricsPreview/LyricsPreviewView.swift")
        let settingsSource = shippedSource("SimpleMelody/Views/Settings/SettingsView.swift")
        expect(previewSource.contains("== .ruby"), "preview has a 注音 branch")
        expect(previewSource.contains("romajiRows"), "注音 preview asks the shipped romaji rows")
        expect(previewSource.contains("orderedAnnotations"), "注音 preview reads ruby spans on the section")
        expect(previewSource.contains("source: .notes"), "notes preview still uses the notes caption")
        expect(settingsSource.contains("PreviewCaptionSource.ruby"), "settings offers the 注音 caption")
        expect(settingsSource.contains("L(\"注音\")"), "the picker uses the existing 注音 key")
        expect(settingsSource.contains("PreviewCaptionSource.notes"), "settings still offers notes")
        expect(settingsSource.contains("PreviewCaptionSource.translation"), "settings still offers translation")
        let settingsModel = sourceRoots.compactMap { root -> String? in
            let url = root.appendingPathComponent("SimpleMelody/Settings/AppSettings.swift")
            return try? String(contentsOf: url, encoding: .utf8)
        }.first ?? ""
        expect(settingsModel.contains("PreviewCaptionSource(rawValue: raw)"), "caption source reloads from its stored raw value")
        expect(settingsModel.contains("self.previewCaptionSource = .notes"), "a missing caption source falls back to notes")
        expect(editorSource.contains("mapsPressToSectionReorder"), "section reorder refuses a press that starts in a text box")
        expect(!editorSource.contains("anchor: .center"), "section jumps do not center in the lyrics column")
        expect(editorSource.contains("proxy.scrollTo(id, anchor: .top)"), "section jumps sit on the divider under the metadata")
        expect(editorSource.contains("song.orderedSections.map(\\.id)"), "section move animation follows the sorted order")
        expect(!editorSource.contains("song.sections.map(\\.id)"), "section move animation is not keyed to the unsorted id list")
        expect(editorSource.contains("rowUnderPointer"), "only the row under the pointer starts a reorder drag")
        expect(editorSource.contains("sectionRowID"), "collapsed reorder uses the tighter row when frames overlap")
        expect(!editorSource.contains("applyFittedFrame"), "layout does not rewrite section frames")
        expect(editorSource.contains("不要在 layout 里改这个视图的 frame"), "the row tracker keeps the warning against a layout loop")
        expect(!previewSource.contains("anchor: .center"), "preview jumps do not center the section")
        expect(previewSource.contains("anchor: .top"), "preview jumps use the top edge under the metadata")
        expect(editorSource.contains("is NSTextView"), "section reorder treats text views as the text box")
        expect(!editorSource.contains(".draggable(SectionIDPayload"), "the section card is not a drag source over the text box")
        let bridgeSource = sourceRoots.compactMap { root -> String? in
            let url = root.appendingPathComponent("SimpleMelody/Engine/SongEditUndoBridge.swift")
            return try? String(contentsOf: url, encoding: .utf8)
        }.first ?? ""
        expect(bridgeSource.contains("text.window === NSApp.keyWindow"), "Command+Z does not message a text view that has left the window")

        print("----")
        print("passed=\(passed) failed=\(failed)")
        if failed > 0 {
            exit(1)
        }
    }
}

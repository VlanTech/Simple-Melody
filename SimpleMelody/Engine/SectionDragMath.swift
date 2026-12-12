// 段落落点、自动滚动速度，以及歌词框拒绝段落拖放。编辑器和测试共用这一份。

import Foundation
import CoreGraphics

enum SectionDragMath {
    /// 段落拖放的专用类型标识。不用纯文本，避免歌词框把段落编号当成歌词插进去。
    static let sectionIDTypeIdentifier = "com.simplemelody.section-id"

    /// 左键拖动超过这一点才算重排，避免和点按放光标打架。
    static let sectionReorderSlop: CGFloat = 4

    /// 右键要拖过这么远，才把 Imagine / 删除滑出来。没拖过就仍是右键菜单。
    static let sectionRevealMinimum: CGFloat = 40

    /// 左键是重排。右键是滑出按钮；触控板双指拖动若被系统报成右键，也走这一侧。
    enum SectionPointerButton: Equatable {
        case primary
        case secondary
    }

    enum SectionGestureIntent: Equatable {
        case reorder
        case revealImagine
        case revealDelete
        case contextMenu
        case pending
    }

    static func sectionPointerButton(rightButton: Bool) -> SectionPointerButton {
        rightButton ? .secondary : .primary
    }

    /// 按住并移动之后才区分动作。左键拖动只重排；右键拖动只滑出按钮。
    /// 右键松开且没有拖成水平滑动时，仍是段落菜单。
    static func sectionGestureIntent(
        button: SectionPointerButton,
        translationX: CGFloat,
        translationY: CGFloat,
        ended: Bool,
        alreadyRevealing: Bool = false
    ) -> SectionGestureIntent {
        switch button {
        case .primary:
            if hypot(translationX, translationY) >= sectionReorderSlop {
                return .reorder
            }
            return .pending
        case .secondary:
            if alreadyRevealing {
                return translationX >= 0 ? .revealImagine : .revealDelete
            }
            let horizontal = abs(translationX) >= sectionRevealMinimum
                && abs(translationX) > abs(translationY) * 2
            if !horizontal {
                return ended ? .contextMenu : .pending
            }
            return translationX > 0 ? .revealImagine : .revealDelete
        }
    }

    /// 不按下的双指拖动走滚轮。自然滚动时增量已经跟手指同向，关掉自然滚动时要翻回来。
    static func trackpadFingerDelta(
        scrollingDeltaX: CGFloat,
        scrollingDeltaY: CGFloat,
        naturalScrolling: Bool
    ) -> (x: CGFloat, y: CGFloat) {
        if naturalScrolling {
            return (scrollingDeltaX, scrollingDeltaY)
        }
        return (-scrollingDeltaX, -scrollingDeltaY)
    }

    /// 触控板不按下的双指滑动。竖直的仍滚动页面；水平的滑出按钮，不开右键菜单，也不重排。
    enum TrackpadSectionScroll: Equatable {
        case pass
        case hold
        case reveal(SectionGestureIntent)
    }

    static func trackpadSectionScroll(
        fingerX: CGFloat,
        fingerY: CGFloat,
        ended: Bool,
        alreadyRevealing: Bool = false
    ) -> TrackpadSectionScroll {
        let intent = sectionGestureIntent(
            button: .secondary,
            translationX: fingerX,
            translationY: fingerY,
            ended: false,
            alreadyRevealing: alreadyRevealing
        )
        switch intent {
        case .revealImagine, .revealDelete:
            return .reveal(intent)
        case .reorder:
            return .pass
        case .contextMenu, .pending:
            if abs(fingerY) >= sectionReorderSlop && abs(fingerY) > abs(fingerX) {
                return .pass
            }
            if abs(fingerX) > abs(fingerY) * 2 && abs(fingerX) >= sectionReorderSlop {
                return ended ? .pass : .hold
            }
            return .pass
        }
    }

    // MARK: 段落拍数

    /// 拍号分子，和节拍器同一读法。空的或读不出时按 4。
    static func sectionBeatsPerBar(meter: String) -> Int {
        let trimmed = meter.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/")
        guard parts.count == 2, let numerator = Int(parts[0]) else { return 4 }
        return max(1, min(numerator, 12))
    }

    /// 只有未设置过的段落才借用一小节。手动设置的弱起、尾拍等要按实数显示和播放。
    static func effectiveSectionBeatCount(stored: Int, meter: String) -> Int {
        stored > 0 ? stored : sectionBeatsPerBar(meter: meter)
    }

    /// 仅供生成新拍数时取最近的整小节，不用于读取已有段落。
    static func alignedSectionBeatCount(stored: Int, meter: String) -> Int {
        let step = sectionBeatsPerBar(meter: meter)
        guard stored > 0 else { return step }
        let bars = stored / step + (stored % step * 2 >= step ? 1 : 0)
        return min(max(1, bars), Int.max / step) * step
    }

    /// 普通点击按方向到相邻小节边界；⌘ 点击逐拍增减。不足一小节时减号不能反而增加。
    static func steppedSectionBeatCount(stored: Int, meter: String, barDelta: Int, singleBeat: Bool = false) -> Int {
        let shown = effectiveSectionBeatCount(stored: stored, meter: meter)
        guard barDelta != 0 else { return shown }
        let unit = singleBeat ? 1 : sectionBeatsPerBar(meter: meter)
        let base = shown / unit + (barDelta < 0 && shown % unit != 0 ? 1 : 0)
        let (target, overflow) = base.addingReportingOverflow(barDelta)
        guard !overflow, target <= Int.max / unit else { return shown }
        return target > 0 ? target * unit : min(shown, unit)
    }

    /// 连续拍点落在哪一段。拍点从 0 数，段与段之间不插空拍。越过最后一拍返回空。
    static func sectionIndex(atBeat beatIndex: Int, counts: [Int]) -> Int? {
        guard beatIndex >= 0 else { return nil }
        var start = 0
        for (index, count) in counts.enumerated() {
            let length = max(0, count)
            if length > 0, beatIndex < start + length {
                return index
            }
            start += length
        }
        return nil
    }

    /// 这一拍是不是某段的第一拍。跟段打拍用它决定何时滚到下一段。
    static func beatStartsSection(beatIndex: Int, counts: [Int]) -> Bool {
        guard beatIndex >= 0 else { return false }
        var start = 0
        for count in counts {
            let length = max(0, count)
            if length == 0 { continue }
            if beatIndex == start { return true }
            if beatIndex < start + length { return false }
            start += length
        }
        return false
    }

    /// 能唱出来的音节。标点、空格、注音标记不算。汉字、假名、韩文音节各算 1，英文按连续元音计。
    static func sungUnits(_ text: String) -> Int {
        var count = 0
        var latin = ""
        func flushLatin() {
            guard !latin.isEmpty else { return }
            count += max(1, latinVowelGroups(latin))
            latin = ""
        }
        for ch in text {
            if ch == "'" || ch == "’" || ch == "ʼ" {
                continue
            }
            if isASCIILetter(ch) {
                latin.append(ch)
                continue
            }
            flushLatin()
            if countsAsSungUnit(ch) {
                count += 1
            }
        }
        flushLatin()
        return count
    }

    /// 写词要对齐的拍数。已经设过就用设过的；没设过时，空词按一小节，有词则向上收到整小节。
    static func lyricBeatTarget(stored: Int, meter: String, lyrics: String) -> Int {
        if stored > 0 { return stored }
        let step = sectionBeatsPerBar(meter: meter)
        let units = sungUnits(lyrics)
        guard units > 0 else { return step }
        let bars = max(1, (units + step - 1) / step)
        return bars * step
    }

    private static func isASCIILetter(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
        let value = scalar.value
        return (65...90).contains(value) || (97...122).contains(value)
    }

    private static func latinVowelGroups(_ word: String) -> Int {
        let vowels = Set("aeiouy")
        var groups = 0
        var inVowel = false
        for ch in word.lowercased() {
            if vowels.contains(ch) {
                if !inVowel { groups += 1 }
                inVowel = true
            } else {
                inVowel = false
            }
        }
        return groups
    }

    private static func countsAsSungUnit(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
        let value = scalar.value
        if (48...57).contains(value) { return true }
        if (0x4E00...0x9FFF).contains(value) || (0x3400...0x4DBF).contains(value) { return true }
        if (0x3041...0x3096).contains(value) { return true }
        if (0x30A1...0x30FA).contains(value) || value == 0x30FC { return true }
        if (0xAC00...0xD7AF).contains(value) { return true }
        return false
    }

    // MARK: 放下插入

    /// 落在目标上半部时插到前面。刚好在中线算后面。
    static func insertsBefore(dropY: CGFloat, targetMidY: CGFloat) -> Bool {
        dropY < targetMidY
    }

    /// 在已去掉被拖项的顺序里计算插入下标。放不进去时返回空。
    static func insertIndex(
        targetIndex: Int,
        dropY: CGFloat,
        targetMidY: CGFloat,
        filteredCount: Int
    ) -> Int? {
        guard filteredCount >= 0, targetIndex >= 0, targetIndex < filteredCount else { return nil }
        let raw = insertsBefore(dropY: dropY, targetMidY: targetMidY) ? targetIndex : targetIndex + 1
        return min(max(raw, 0), filteredCount)
    }

    /// 完整重排。空拖动、只拖到自己身上、或找不到目标时返回空。
    /// 与目标相同的编号忽略；若除此之外没有别的项，拖到自己身上不做任何事。
    static func reorderedIDs(
        orderedIDs: [UUID],
        draggedIDs: [UUID],
        targetID: UUID,
        dropY: CGFloat,
        targetMidY: CGFloat
    ) -> [UUID]? {
        let draggedOthers = Set(draggedIDs).subtracting([targetID])
        guard !draggedOthers.isEmpty else { return nil }

        let filtered = orderedIDs.filter { !draggedOthers.contains($0) }
        guard let targetIndex = filtered.firstIndex(of: targetID) else { return nil }
        guard let index = insertIndex(
            targetIndex: targetIndex,
            dropY: dropY,
            targetMidY: targetMidY,
            filteredCount: filtered.count
        ) else { return nil }

        let draggedInOrder = orderedIDs.filter { draggedOthers.contains($0) }
        var result = filtered
        for (offset, id) in draggedInOrder.enumerated() {
            result.insert(id, at: min(index + offset, result.count))
        }
        return result
    }

    /// 非拖放的段落上下移动。上移、下移只和相邻段交换；至顶、至底放到同歌两端。
    /// 已经在那一端、或找不到这段时返回空，调用方不改序号。
    enum SectionOrderMove: Equatable {
        case up
        case down
        case top
        case bottom
    }

    static func sectionIDs(
        after move: SectionOrderMove,
        orderedIDs: [UUID],
        movingID: UUID
    ) -> [UUID]? {
        guard let index = orderedIDs.firstIndex(of: movingID) else { return nil }
        var result = orderedIDs
        switch move {
        case .up:
            guard index > 0 else { return nil }
            result.swapAt(index, index - 1)
        case .down:
            guard index + 1 < result.count else { return nil }
            result.swapAt(index, index + 1)
        case .top:
            guard index > 0 else { return nil }
            let id = result.remove(at: index)
            result.insert(id, at: 0)
        case .bottom:
            guard index + 1 < result.count else { return nil }
            let id = result.remove(at: index)
            result.append(id)
        }
        return result
    }

    /// 曲目库同一组歌曲的新顺序。上半插到目标前面，中线和下半插到后面。
    /// 拖动项里只有目标自己时保持原顺序。曲目行放下和测试都走这一份。
    static func reorderedSiblingIDs(
        orderedIDs: [UUID],
        draggedIDs: [UUID],
        targetID: UUID,
        dropY: CGFloat,
        targetMidY: CGFloat
    ) -> [UUID] {
        reorderedIDs(
            orderedIDs: orderedIDs,
            draggedIDs: draggedIDs,
            targetID: targetID,
            dropY: dropY,
            targetMidY: targetMidY
        ) ?? orderedIDs
    }

    /// 这次拖动算段落、歌曲，还是都不是。横条归哪一侧只看它。
    enum ReorderDragSubject: Equatable {
        case section
        case song
        case none
    }

    struct ReorderLineSides: Equatable {
        var songLibrary: Bool
        var sectionList: Bool
    }

    /// 拖段落时只有段落列表画横条；拖歌曲时只有曲目库画。都不是时两侧都不画。
    static func reorderLineSides(for subject: ReorderDragSubject) -> ReorderLineSides {
        switch subject {
        case .section:
            return ReorderLineSides(songLibrary: false, sectionList: true)
        case .song:
            return ReorderLineSides(songLibrary: true, sectionList: false)
        case .none:
            return ReorderLineSides(songLibrary: false, sectionList: false)
        }
    }

    /// 按下点是否在歌曲行里，由调用方用整行屏幕矩形（含左右边缘）判断。
    /// 只有这一下在歌曲行里才算拖歌曲。剪贴板上的编号本身不让曲目库认领横条。
    /// 新的段落类型或只含编号的 JSON 优先。过期剪贴板忽略。
    static func reorderDragSubject(
        pointerBeganInsideSongRow: Bool,
        pasteboardTypeIDs: [String],
        pasteboardStrings: [String],
        pasteboardChangeIsFresh: Bool
    ) -> ReorderDragSubject {
        if pasteboardChangeIsFresh {
            if pasteboardTypeIDs.contains(where: isSectionDragType)
                || pasteboardStrings.contains(where: isJSONSectionPayload) {
                return .section
            }
        }
        if pointerBeganInsideSongRow {
            return .song
        }
        return .none
    }

    /// 指针落在这一行里（含上下边缘）。纵坐标从上往下增大。
    static func pointerOwnsRow(dropY: CGFloat, rowHeight: CGFloat) -> Bool {
        rowHeight > 0 && dropY >= 0 && dropY <= rowHeight
    }

    /// 一段在屏幕上的框。原点在左下，`maxY` 是上沿。
    struct SectionRowBand: Equatable {
        var id: UUID
        var rect: CGRect
    }

    struct SectionDropSlot: Equatable {
        let targetID: UUID
        let lineY: CGFloat
        let order: [UUID]
    }

    /// 行中线划分插入区，相邻两段共享实际间距的中点。
    /// 源段落两边都等于原顺序，因此不显示可放置判定线。
    static func sectionDropSlot(
        at point: CGPoint, rows: [SectionRowBand], orderedIDs: [UUID], sourceID: UUID
    ) -> SectionDropSlot? {
        guard let source = orderedIDs.firstIndex(of: sourceID),
              let rowID = sectionRowID(at: point, rows: rows, slack: 16),
              let row = rows.first(where: { $0.id == rowID }),
              let index = orderedIDs.firstIndex(of: rowID) else { return nil }
        let gap = point.y >= row.rect.midY ? index : index + 1
        guard gap != source, gap != source + 1 else { return nil }

        let targetID: UUID
        let lineY: CGFloat
        if gap == 0 {
            targetID = row.id
            lineY = row.rect.maxY
        } else if gap == orderedIDs.count {
            targetID = row.id
            lineY = row.rect.minY
        } else {
            let upperID = orderedIDs[gap - 1]
            let lowerID = orderedIDs[gap]
            guard let upper = rows.first(where: { $0.id == upperID }),
                  let lower = rows.first(where: { $0.id == lowerID }) else { return nil }
            targetID = upper.id
            lineY = (upper.rect.minY + lower.rect.maxY) / 2
        }
        var order = orderedIDs
        order.remove(at: source)
        order.insert(sourceID, at: gap > source ? gap - 1 : gap)
        return SectionDropSlot(targetID: targetID, lineY: lineY, order: order)
    }

    /// 速度单位为点/秒，朝下为正。窄视口的上下触发区也不会重叠。
    static func sectionAutoScrollSpeed(pointer: CGPoint, viewport: CGRect) -> CGFloat {
        guard viewport.contains(pointer) else { return 0 }
        let edge = min(64, viewport.height / 4)
        guard edge > 0 else { return 0 }
        let above = max(0, 1 - (viewport.maxY - pointer.y) / edge)
        let below = max(0, 1 - (pointer.y - viewport.minY) / edge)
        return 320 * (below * below - above * above)
    }

    /// 按下或松手落在哪一段。叠在一起时认更矮的框，收起后残留的高框不能把下面的段抢走。
    /// 缝隙仍归更近的一段；只有两边一样近时才认位置更高的那一段。
    static func sectionRowID(
        at point: CGPoint,
        rows: [SectionRowBand],
        slack: CGFloat = 12
    ) -> UUID? {
        var best: (id: UUID, distance: CGFloat, height: CGFloat, top: CGFloat)?
        for row in rows {
            let rect = row.rect
            guard rect.width > 1, rect.height > 1 else { continue }
            guard point.x >= rect.minX, point.x <= rect.maxX else { continue }
            let localY = rect.maxY - point.y
            let distance: CGFloat
            if localY < 0 {
                distance = -localY
            } else if localY > rect.height {
                distance = localY - rect.height
            } else {
                distance = 0
            }
            guard distance <= slack else { continue }
            if let current = best {
                let closer = distance < current.distance - 0.5
                let sameDistance = abs(distance - current.distance) <= 0.5
                let insideBoth = sameDistance && distance <= 0.5 && current.distance <= 0.5
                let tighter = insideBoth && rect.height < current.height - 0.5
                let sameHeight = !insideBoth || abs(rect.height - current.height) <= 0.5
                let higher = sameDistance && sameHeight && !tighter && rect.maxY > current.top + 0.5
                if !closer && !tighter && !higher { continue }
            }
            best = (row.id, distance, rect.height, rect.maxY)
        }
        return best?.id
    }

    /// 顶头那一首，插到前面的区域占行高的三分之二。
    static let groupTopBeforeFraction: CGFloat = 2.0 / 3.0
    /// 垫底那一首，从行高的三分之一起算插到后面。
    static let groupBottomBeforeFraction: CGFloat = 1.0 / 3.0
    /// 栏内第一首的上方、最后一首的下方，这个距离内仍算那一条边。
    static let groupEdgeSlack: CGFloat = 28

    /// 一条高亮横线的归属。同一栏里相邻两首只共用上一首的下沿。
    struct SongReorderLineSpan: Equatable {
        var id: UUID
        var minY: CGFloat
        var height: CGFloat
        /// 根目录歌曲共用一个值，每个文件夹用自己的。
        var groupID: UUID
        var isGroupTop: Bool
        var isGroupBottom: Bool
        var maxY: CGFloat { minY + height }
    }

    struct SongReorderLineWinner: Equatable {
        var id: UUID
        var insertsBefore: Bool
    }

    /// 顶头放宽上沿，垫底放宽下沿。只有一首时仍在中线分开。其余歌曲在中线分开。
    static func reorderSplitY(rowHeight: CGFloat, isGroupTop: Bool, isGroupBottom: Bool) -> CGFloat {
        guard rowHeight > 0 else { return 0 }
        if isGroupTop && !isGroupBottom {
            return rowHeight * groupTopBeforeFraction
        }
        if isGroupBottom && !isGroupTop {
            return rowHeight * groupBottomBeforeFraction
        }
        return rowHeight / 2
    }

    /// 同一栏两首之间只留上一首的下沿。下一首的上沿不画。
    /// 栏内第一首的上方、最后一首的下方用更宽的边距。
    static func exclusiveReorderClaim(
        pointerY: CGFloat,
        rows: [SongReorderLineSpan],
        edgeSlack: CGFloat = groupEdgeSlack
    ) -> SongReorderLineWinner? {
        let rows = rows.filter { $0.height > 0 }.sorted { lhs, rhs in
            if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        guard !rows.isEmpty else { return nil }

        var inside: (span: SongReorderLineSpan, distance: CGFloat)?
        for row in rows {
            let dropY = pointerY - row.minY
            guard pointerOwnsRow(dropY: dropY, rowHeight: row.height) else { continue }
            let distance = abs(dropY - row.height / 2)
            if let current = inside {
                if distance < current.distance {
                    inside = (row, distance)
                }
            } else {
                inside = (row, distance)
            }
        }
        if let inside {
            return line(for: inside.span, dropY: pointerY - inside.span.minY, rows: rows)
        }

        var nearest: (winner: SongReorderLineWinner, distance: CGFloat, minY: CGFloat)?
        func consider(_ winner: SongReorderLineWinner, distance: CGFloat, minY: CGFloat) {
            if let current = nearest {
                let closer = distance < current.distance
                let tiePreferUpper = distance == current.distance && minY < current.minY
                if closer || tiePreferUpper {
                    nearest = (winner, distance, minY)
                }
            } else {
                nearest = (winner, distance, minY)
            }
        }

        for index in rows.indices {
            let row = rows[index]
            if index + 1 < rows.count {
                let next = rows[index + 1]
                if row.groupID == next.groupID, pointerY > row.maxY, pointerY < next.minY {
                    let distance = min(pointerY - row.maxY, next.minY - pointerY)
                    consider(
                        SongReorderLineWinner(id: row.id, insertsBefore: false),
                        distance: distance,
                        minY: row.minY
                    )
                }
            }
            if edgeSlack > 0, row.isGroupTop {
                let above = row.minY - pointerY
                if above > 0, above <= edgeSlack {
                    consider(
                        SongReorderLineWinner(id: row.id, insertsBefore: true),
                        distance: above,
                        minY: row.minY
                    )
                }
            }
            if edgeSlack > 0, row.isGroupBottom {
                let below = pointerY - row.maxY
                if below > 0, below <= edgeSlack {
                    consider(
                        SongReorderLineWinner(id: row.id, insertsBefore: false),
                        distance: below,
                        minY: row.minY
                    )
                }
            }
        }
        return nearest?.winner
    }

    /// 非顶头歌曲的“插到前面”画在同一栏上一首的下沿，避免一条缝两根线。
    private static func line(
        for row: SongReorderLineSpan,
        dropY: CGFloat,
        rows: [SongReorderLineSpan]
    ) -> SongReorderLineWinner {
        let split = reorderSplitY(
            rowHeight: row.height,
            isGroupTop: row.isGroupTop,
            isGroupBottom: row.isGroupBottom
        )
        let before = insertsBefore(dropY: dropY, targetMidY: split)
        if before, !row.isGroupTop, let previous = previousSameGroup(of: row, in: rows) {
            return SongReorderLineWinner(id: previous.id, insertsBefore: false)
        }
        return SongReorderLineWinner(id: row.id, insertsBefore: before)
    }

    private static func previousSameGroup(
        of row: SongReorderLineSpan,
        in rows: [SongReorderLineSpan]
    ) -> SongReorderLineSpan? {
        guard let index = rows.firstIndex(where: { $0.id == row.id }), index > 0 else { return nil }
        let previous = rows[index - 1]
        guard previous.groupID == row.groupID else { return nil }
        return previous
    }

    // MARK: 拖动期间的自动滚动定时器

    /// 与系统拖放时的事件跟踪运行循环同名。写成字符串，测试才能不依赖界面框架编译本文件。
    static let eventTrackingRunLoopMode = RunLoop.Mode(rawValue: "NSEventTrackingRunLoopMode")

    /// 自动滚动定时器必须同时加进这些模式。common 含默认模式；
    /// 拖放走的是事件跟踪模式，只登记默认模式的定时器不会触发。
    static let autoScrollTimerRunLoopModes: [RunLoop.Mode] = [.common, eventTrackingRunLoopMode]

    /// 在拖放跟踪循环里重复触发的定时器。不用只跑默认模式的定时器。调用方必须作废它。
    @discardableResult
    static func scheduleAutoScrollTimer(
        interval: TimeInterval,
        on runLoop: RunLoop = .main,
        action: @escaping () -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            action()
        }
        for mode in autoScrollTimerRunLoopModes {
            runLoop.add(timer, forMode: mode)
        }
        return timer
    }

    // MARK: 歌词框拒绝段落拖放

    /// 字符串是段落编号时为真。纯文本编号、四周空白，以及只含编号的 JSON 都算。
    static func isSectionIDPayload(_ string: String) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        if UUID(uuidString: trimmed) != nil { return true }
        let unquoted = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        if unquoted != trimmed, UUID(uuidString: unquoted) != nil { return true }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object.count == 1,
              let id = object["id"] as? String,
              UUID(uuidString: id) != nil else {
            return false
        }
        return true
    }

    /// 歌词文本框应拒绝这次放下。专用类型一出现就拒绝；编号晚一点才变成字符串也拒绝。
    static func shouldRejectLyricsDrop(pasteboardStrings: [String], pasteboardTypeIDs: [String]) -> Bool {
        if pasteboardTypeIDs.contains(where: isSectionDragType) {
            return true
        }
        return pasteboardStrings.contains { isSectionIDPayload($0) }
    }

    private static func isSectionDragType(_ typeID: String) -> Bool {
        typeID == sectionIDTypeIdentifier || typeID.hasSuffix(sectionIDTypeIdentifier)
    }

    /// 只含一个 id 键、值是编号的 JSON。裸编号字符串不算，那也可能是歌曲。
    private static func isJSONSectionPayload(_ string: String) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{",
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object.count == 1,
              let id = object["id"] as? String,
              UUID(uuidString: id) != nil else {
            return false
        }
        return true
    }

    static func shouldAcceptLyricsStringDrop(_ string: String) -> Bool {
        !isSectionIDPayload(string)
    }
}

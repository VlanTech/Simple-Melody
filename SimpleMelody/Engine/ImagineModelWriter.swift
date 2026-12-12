import Foundation
import SwiftData

/// 请求开始时的不可变上下文。完成时重新按 ID 找到作品，绝不使用已拆掉视图的模型引用。
struct ImagineWriteRequest {
    let songID: UUID
    let baseline: ImagineDocument
    let action: ImagineAction
    let scope: ImagineScope
    let keepCurrentFormat: Bool
    let allowSongBasics: Bool
    let targetLanguage: String
    let userPrompt: String
    let requirements: ImagineTaskRequirements

    init(
        songID: UUID,
        baseline: ImagineDocument,
        action: ImagineAction,
        scope: ImagineScope,
        keepCurrentFormat: Bool,
        allowSongBasics: Bool = false,
        targetLanguage: String = "",
        userPrompt: String = "",
        interfaceLanguage: AppLanguage = LocalizationManager.shared.language,
        requirements: ImagineTaskRequirements? = nil
    ) {
        self.songID = songID
        self.baseline = baseline
        self.action = action
        self.scope = scope
        self.keepCurrentFormat = keepCurrentFormat
        self.allowSongBasics = allowSongBasics
        self.targetLanguage = targetLanguage
        self.userPrompt = userPrompt
        self.requirements = requirements ?? ImagineWorkflow.requirements(
            action: action,
            scope: scope,
            document: baseline,
            targetLanguage: targetLanguage,
            userPrompt: userPrompt,
            keepCurrentFormat: keepCurrentFormat,
            allowSongBasics: allowSongBasics,
            interfaceLanguage: interfaceLanguage
        )
    }
}

enum ImagineWriteOutcome: Equatable {
    case applied
    case unchanged
    case overreach
    case invalid([ImagineValidationIssue])
    case stale
    case unavailable
}

enum ImagineExecutionResult: Equatable {
    case cancelled
    case sendFailed(ImagineSendError)
    case writeOutcome(ImagineWriteOutcome)
    case saveFailed(String)
}

@MainActor
enum ImagineModelWriter {
    static func capture(_ song: Song) -> ImagineDocument {
        ImagineDocument(
            title: song.title, artist: song.artist, languages: song.languages.joined(separator: ","),
            bpm: song.bpm, musicalKey: song.musicalKey, beat: song.beat,
            ideas: song.orderedIdeas.map(\.content).joined(separator: "\n"),
            ideaItems: song.orderedIdeas.map {
                ImagineIdea(id: $0.id.uuidString, ideaType: $0.ideaType, content: $0.content)
            },
            sections: song.orderedSections.map { section in
                ImagineSection(
                    id: section.id.uuidString, marker: section.marker, body: section.body,
                    translation: section.translation, notes: section.notes,
                    annotations: readings(section), beatCount: section.beatCount
                )
            }
        )
    }

    /// 在解析或定向修复前核对目标仍在库且基线未变更。返回 nil 表示可继续。
    static func preflight(request: ImagineWriteRequest, context: ModelContext) throws -> ImagineWriteOutcome? {
        let id = request.songID
        let songs = try context.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id }))
        guard let song = songs.first, !song.isDeleted, song.folder?.isSystem != true else { return .unavailable }
        if case .section(let target) = request.scope,
           !song.sections.contains(where: { $0.id.uuidString.caseInsensitiveCompare(target) == .orderedSame }) {
            return .unavailable
        }
        let current = capture(song)
        if ImagineWriteSafety.isTargetStale(
            baseline: request.baseline, current: current,
            action: request.action, scope: request.scope
        ) {
            return .stale
        }
        return nil
    }

    static func apply(
        reply: String,
        request: ImagineWriteRequest,
        context: ModelContext,
        repairLock: ImagineRepairLock? = nil,
        persist: (ModelContext) throws -> Void = { try $0.save() },
        beforeWrite: (Song) -> (() -> Void) = { _ in {} }
    ) throws -> ImagineWriteOutcome {
        let id = request.songID
        let songs = try context.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id }))
        guard let song = songs.first, !song.isDeleted, song.folder?.isSystem != true else { return .unavailable }
        if case .section(let target) = request.scope,
           !song.sections.contains(where: { $0.id.uuidString.caseInsensitiveCompare(target) == .orderedSame }) {
            return .unavailable
        }
        let current = capture(song)
        if ImagineWriteSafety.isTargetStale(
            baseline: request.baseline, current: current,
            action: request.action, scope: request.scope
        ) {
            return .stale
        }
        let parsed = ImagineWorkflow.applyResult(
            reply: reply,
            action: request.action,
            scope: request.scope,
            document: request.baseline,
            keepCurrentFormat: request.keepCurrentFormat,
            allowSongBasics: request.allowSongBasics,
            targetLanguage: request.targetLanguage,
            userPrompt: request.userPrompt,
            requirements: request.requirements,
            repairLock: repairLock
        )
        guard !parsed.overreach else { return .overreach }
        guard parsed.issues.isEmpty else { return .invalid(parsed.issues) }
        guard parsed.document != request.baseline else { return .unchanged }
        guard let merged = ImagineWriteSafety.merge(
            baseline: request.baseline, result: parsed.document, current: current,
            action: request.action, scope: request.scope
        ) else { return .stale }
        guard merged != current else { return .unchanged }
        // 先保存此前的作者编辑。失败时还没有任何 AI 改动，不回滚这些待保存内容。
        try persist(context)
        let restoreInMemory = restorationPoint(song)
        let commitUndo = beforeWrite(song)
        do {
            try context.transaction {
                if request.action == .create, case .song = request.scope {
                    writeCreativeSong(merged, to: song, context: context)
                } else {
                    for proposed in merged.sections {
                        if case .section(let target) = request.scope,
                           proposed.id.caseInsensitiveCompare(target) != .orderedSame { continue }
                        guard let section = song.sections.first(where: { $0.id.uuidString == proposed.id }) else { continue }
                        switch request.action {
                        case .translate:
                            section.translation = proposed.translation
                        case .furigana:
                            replaceReadingsIfChanged(proposed.annotations, in: section, context: context)
                        case .create:
                            section.body = proposed.body
                            section.translation = proposed.translation
                            section.notes = proposed.notes
                            section.beatCount = proposed.beatCount
                            replaceReadingsIfChanged(proposed.annotations, in: section, context: context)
                        }
                    }
                }
                song.updatedAt = Date()
                try persist(context)
            }
        } catch {
            // MainActor 同步事务内只有本次 AI 改动；作者原有编辑已在上面保存。
            context.processPendingChanges()
            context.rollback()
            // rollback 恢复持久层，但 SwiftData 已注册对象的属性缓存仍可能是新值。
            // 用同一批原对象恢复本次写回前的字段和关系，保住 ID、日期和手动来源。
            restoreInMemory()
            context.processPendingChanges()
            throw error
        }
        commitUndo()
        return .applied
    }

    private static func restorationPoint(_ song: Song) -> () -> Void {
        let title = song.title, languages = song.languagesString
        let bpm = song.bpm, key = song.musicalKey, beat = song.beat, updatedAt = song.updatedAt
        let sections = song.sections, ideas = song.ideas
        let restoreSections: [() -> Void] = sections.map { section in
            let order = section.order, body = section.body, translation = section.translation
            let notes = section.notes, beats = section.beatCount, annotations = section.annotations
            return {
                section.song = song
                section.order = order
                section.body = body
                section.translation = translation
                section.notes = notes
                section.beatCount = beats
                section.annotations = annotations
                for annotation in annotations { annotation.section = section }
            }
        }
        let restoreIdeas: [() -> Void] = ideas.map { idea in
            let order = idea.order, type = idea.ideaType, content = idea.content
            return {
                idea.song = song
                idea.order = order
                idea.ideaType = type
                idea.content = content
            }
        }
        return {
            song.title = title
            song.languagesString = languages
            song.bpm = bpm
            song.musicalKey = key
            song.beat = beat
            song.updatedAt = updatedAt
            song.sections = sections
            song.ideas = ideas
            restoreSections.forEach { $0() }
            restoreIdeas.forEach { $0() }
        }
    }

    private static func writeCreativeSong(_ document: ImagineDocument, to song: Song, context: ModelContext) {
        song.title = document.title
        song.languages = document.languages.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        song.bpm = document.bpm
        song.musicalKey = document.musicalKey
        song.beat = document.beat
        let previousSections = song.sections
        var keptSections = Set<UUID>()
        for (index, proposed) in document.sections.enumerated() {
            let section: SongSection
            if let existing = previousSections.first(where: { $0.id.uuidString == proposed.id }) {
                section = existing
            } else {
                let type = ImagineWorkflow.sectionTypeName(fromMarker: proposed.marker)
                section = SongSection(order: index, typeName: type, customTag: proposed.marker)
                if let id = UUID(uuidString: proposed.id) { section.id = id }
                if type == "Custom" {
                    section.customName = proposed.marker.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                }
                section.song = song
                song.sections.append(section)
            }
            keptSections.insert(section.id)
            section.order = index
            section.body = proposed.body
            section.translation = proposed.translation
            section.notes = proposed.notes
            section.beatCount = proposed.beatCount
            replaceReadingsIfChanged(proposed.annotations, in: section, context: context)
        }
        for section in previousSections where !keptSections.contains(section.id) { context.delete(section) }
        let previousIdeas = song.ideas
        var keptIdeas = Set<UUID>()
        for (index, proposed) in document.ideaItems.enumerated() {
            let idea: SongIdea
            if let existing = previousIdeas.first(where: { $0.id.uuidString == proposed.id }) {
                idea = existing
            } else {
                idea = SongIdea(order: index)
                if let id = UUID(uuidString: proposed.id) { idea.id = id }
                idea.song = song
                song.ideas.append(idea)
            }
            keptIdeas.insert(idea.id)
            idea.order = index
            idea.content = proposed.content
            idea.ideaType = IdeaTypePreset.find(named: proposed.ideaType)?.name ?? "Inspiration"
        }
        for idea in previousIdeas where !keptIdeas.contains(idea.id) { context.delete(idea) }
    }

    private static func readings(_ section: SongSection) -> [ImagineRuby] {
        section.orderedAnnotations.map {
            ImagineRuby(rangeStart: $0.rangeStart, rangeLength: $0.rangeLength, original: $0.original, phonetic: $0.phonetic)
        }
    }

    private static func replaceReadingsIfChanged(_ items: [ImagineRuby], in section: SongSection, context: ModelContext) {
        guard readings(section) != items else { return }
        let existing = section.annotations
        var kept: [PronunciationAnnotation] = []
        var used = Set<UUID>()
        for item in items {
            if let annotation = existing.first(where: {
                !used.contains($0.id) && $0.rangeStart == item.rangeStart && $0.rangeLength == item.rangeLength
                    && $0.original.utf16.elementsEqual(item.original.utf16)
                    && $0.phonetic.utf16.elementsEqual(item.phonetic.utf16)
            }) {
                used.insert(annotation.id)
                kept.append(annotation)
            } else {
                let annotation = PronunciationAnnotation(
                    rangeStart: item.rangeStart, rangeLength: item.rangeLength,
                    original: item.original, phonetic: item.phonetic, language: "ja", isAutoGenerated: true
                )
                annotation.section = section
                kept.append(annotation)
            }
        }
        section.annotations = kept
        for annotation in existing where !used.contains(annotation.id) { context.delete(annotation) }
    }
}

/// 编排单轮 Imagine 请求与至多一次定向修复；整轮只允许在全部校验通过后提交一次。
@MainActor
enum ImagineExecutionCoordinator {
    static func run(
        composed: ImagineComposeResult,
        writeRequest: ImagineWriteRequest,
        context: ModelContext,
        isStillActive: () -> Bool,
        send: (ImagineComposeResult) async -> Result<String, ImagineSendError>,
        persist: (ModelContext) throws -> Void = { try $0.save() },
        beforeWrite: (Song) -> (() -> Void) = { _ in {} }
    ) async -> ImagineExecutionResult {
        guard isStillActive() else { return .cancelled }
        let first = await send(composed)
        guard isStillActive() else { return .cancelled }
        let firstReply: String
        switch first {
        case .success(let text):
            firstReply = text
        case .failure(.cancelled):
            return .cancelled
        case .failure(let error):
            return .sendFailed(error)
        }

        do {
            if let early = try ImagineModelWriter.preflight(request: writeRequest, context: context) {
                return .writeOutcome(early)
            }
        } catch {
            return .saveFailed(error.localizedDescription)
        }

        let evaluated = ImagineWorkflow.applyResult(
            reply: firstReply,
            action: writeRequest.action,
            scope: writeRequest.scope,
            document: writeRequest.baseline,
            keepCurrentFormat: writeRequest.keepCurrentFormat,
            allowSongBasics: writeRequest.allowSongBasics,
            targetLanguage: writeRequest.targetLanguage,
            userPrompt: writeRequest.userPrompt,
            requirements: writeRequest.requirements
        )

        if evaluated.overreach {
            return .writeOutcome(.overreach)
        }

        if evaluated.issues.isEmpty {
            return commit(
                reply: firstReply,
                request: writeRequest,
                context: context,
                isStillActive: isStillActive,
                persist: persist,
                beforeWrite: beforeWrite
            )
        }

        // 首轮未通过严格校验：原稿保持不动；若仍处于同一有效轮次，发起至多一次定向修复，
        // 并在内存保存首轮归属明确且已通过字段的锁定，供修复提示与最终提交前精确 UTF-16 核对共同使用。
        guard isStillActive() else { return .cancelled }
        let repairLock = evaluated.repairLock
        let repairComposed = ImagineWorkflow.composeRepair(
            composed: composed,
            previousReply: firstReply,
            issues: evaluated.issues,
            document: writeRequest.baseline,
            parsedDraft: evaluated.parsedDraft,
            repairLock: repairLock
        )
        let second = await send(repairComposed)
        guard isStillActive() else { return .cancelled }
        let repairedReply: String
        switch second {
        case .success(let text):
            repairedReply = text
        case .failure(.cancelled):
            return .cancelled
        case .failure:
            return .writeOutcome(.invalid(evaluated.issues))
        }

        return commit(
            reply: repairedReply,
            request: writeRequest,
            context: context,
            repairLock: repairLock,
            isStillActive: isStillActive,
            persist: persist,
            beforeWrite: beforeWrite
        )
    }

    private static func commit(
        reply: String,
        request: ImagineWriteRequest,
        context: ModelContext,
        repairLock: ImagineRepairLock? = nil,
        isStillActive: () -> Bool,
        persist: (ModelContext) throws -> Void,
        beforeWrite: (Song) -> (() -> Void)
    ) -> ImagineExecutionResult {
        guard isStillActive() else { return .cancelled }
        do {
            let outcome = try ImagineModelWriter.apply(
                reply: reply,
                request: request,
                context: context,
                repairLock: repairLock,
                persist: persist,
                beforeWrite: beforeWrite
            )
            return .writeOutcome(outcome)
        } catch {
            return .saveFailed(error.localizedDescription)
        }
    }
}

// 左侧曲目列表
// v1.5.2: 多选（Set<UUID>）+ 批量操作菜单 + 文件夹歌曲完整右键 + 批量导入

import SwiftUI
import SwiftData
import AppKit
import Observation

/// List constructs row values even for offscreen songs. Build the menu tree only when SwiftUI requests it.
private struct SongMenuContent<Actions: View>: View {
    @ViewBuilder let actions: () -> Actions

    var body: some View { actions() }
}

struct SongSidebarView: View {
    /// 根目录歌曲共用这一栏。文件夹用自己的 id，避免和根目录串成同一条缝。
    private static let rootReorderGroup = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var editUndo: SongEditUndoCenter
    @EnvironmentObject private var imagineSession: ImagineSession
    let songs: [Song]
    @Binding var selectedSongIDs: Set<UUID>
    @State private var reorder = SongLibraryReorder()
    /// v1.7.9 Delta+: 排序 + 搜索状态由 ContentView 持有（保证切歌方向判定和 UI 显示顺序一致）
    @Binding var sortMode: SongSortMode
    @Binding var searchText: String

    @Query(sort: [SortDescriptor(\SongFolder.sortOrder, order: .forward)])
    private var folders: [SongFolder]

    /// 根层级文件夹（不含回收站，回收站单独放最底）
    private var rootFolders: [SongFolder] {
        folders.filter { !$0.isSystem && $0.parent == nil }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var trashFolder: SongFolder? {
        folders.first { $0.isSystem }
    }

    /// 根目录歌曲（不在任何文件夹里）
    private var rootSongs: [Song] {
        Song.inManualOrder(songs.filter { $0.folder == nil })
    }

    private func filtered(_ list: [Song]) -> [Song] {
        guard !searchText.isEmpty else { return list }
        return list.filter { song in
            song.title.localizedCaseInsensitiveContains(searchText) ||
            song.artist.localizedCaseInsensitiveContains(searchText) ||
            song.tagsString.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            searchBar
            Divider()
            selectionToolbar
            Divider()
            songList
            Divider()
            footer
        }
        .background(Color(NSColor.controlBackgroundColor))
    }

    // MARK: 头部

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "music.note")
                .appFont(14, weight: .medium)
                .foregroundStyle(.tint)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 0) {
                Text(L("曲目库"))
                    .appFont(14, weight: .semibold)
                Text("\(songs.count) \(L("首"))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Picker(L("排序方式"), selection: $sortMode) {
                    Label(L("手动排序"), systemImage: "hand.draw").tag(SongSortMode.manual)
                    Label(L("最近修改"), systemImage: "clock").tag(SongSortMode.recent)
                    Label(L("标题"), systemImage: "textformat").tag(SongSortMode.title)
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .imageScale(.small)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 28)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: 搜索栏

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(L("搜索曲目"), text: $searchText)
                .textFieldStyle(.plain)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: 选中工具栏（v1.7.4 Gamma: 只在多选时显示，单选不弹出"已选 1 项"）

    @ViewBuilder
    private var selectionToolbar: some View {
        if selectedSongIDs.count > 1 {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                Text(selectionCountText)
                    .appFont(12, weight: .medium)
                Spacer()
                Button {
                    selectedSongIDs.removeAll()
                } label: {
                    Text(L("取消选择"))
                        .appFont(11)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.08))
        }
    }

    private var selectionCountText: String {
        if selectedSongIDs.count == 1 {
            return L("已选 1 项")
        } else {
            return L("已选 %d 项").localized(with: selectedSongIDs.count)
        }
    }

    // MARK: 列表（v1.5.2：文件夹 + 根目录 + 回收站 + 多选）

    private var songList: some View {
        let selection = selectedSongIDs
        let visibleSelection = selection.filter { !reorder.hides($0) }
        // Only batch menus consume this array. Resolve it once for all folders and rows.
        let selectedSongs = selection.count > 1 ? Song.inManualOrder(songs.filter { selection.contains($0.id) }) : []
        let topFolders = rootFolders
        return List(selection: Binding(
            get: { visibleSelection },
            set: { if reorder.sourceID == nil && reorder.settlingRows.isEmpty { selectedSongIDs = $0 } }
        )) {
            // 根目录歌曲
            let visibleRootSongs = filtered(rootSongs)
            ForEach(Array(visibleRootSongs.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    reorder: reorder,
                    groupID: Self.rootReorderGroup,
                    isGroupTop: index == 0,
                    isGroupBottom: index == visibleRootSongs.count - 1
                )
                    .tag(song.id)
                    .contextMenu {
                        SongMenuContent { songContextMenu(for: song, allSelectedSongs: selectedSongs) }
                    }
            }

            // 文件夹
            ForEach(topFolders) { folder in
                FolderSection(
                    folder: folder,
                    selectedSongIDs: $selectedSongIDs,
                    currentSelection: selectedSongs,
                    onMoveUp: { song in self.moveSongUp(song) },
                    onMoveDown: { song in self.moveSongDown(song) },
                    onMoveToFolder: { songs, target in self.moveSongsToFolder(songs, folder: target) },
                    allFolders: topFolders,
                    onFolderMoveUp: { self.moveFolderUp(folder) },
                    onFolderMoveDown: { self.moveFolderDown(folder) },
                    reorder: reorder
                )
            }

            // 系统回收站（固定最底）
            if let trash = trashFolder {
                TrashSection(
                    folder: trash,
                    selectedSongIDs: $selectedSongIDs,
                    currentSelection: selectedSongs,
                    reorder: reorder
                )
            }
        }
        .listStyle(.sidebar)
        .background {
            SongReorderAnchor(configure: { [songs, folders, context, editUndo, selection = $selectedSongIDs] view in
                reorder.configure(
                    viewport: view,
                    onSelect: { selection.wrappedValue = [$0] },
                    allowsDrop: { Self.makeSongMove(from: $0, to: $1, songs: songs, folders: folders) != nil },
                    onDrop: { source, destination in
                        guard !MCPWork.shared.isLocked else { return }
                        if let move = Self.makeSongMove(from: source, to: destination, songs: songs, folders: folders) {
                            Self.applySongMove(move, context: context, editUndo: editUndo)
                        }
                    }
                )
            })
        }
        .overlay {
            SongReorderOverlay(reorder: reorder, songs: songs, selection: selection)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onAppear { reorder.start() }
        .onDisappear { reorder.stop() }
        .overlay {
            if songs.isEmpty && folders.isEmpty {
                emptyState
            }
        }
    }

    // MARK: 歌曲右键菜单（v1.5.2：支持多选批量）

    @ViewBuilder
    private func songContextMenu(for song: Song, allSelectedSongs: [Song]) -> some View {
        // 如果右键的这首歌在 selection 里，且 selection 数量 > 1，显示批量菜单
        let isMultiSelection = allSelectedSongs.count > 1 && allSelectedSongs.contains(where: { $0.id == song.id })

        if isMultiSelection {
            multiSelectionContextMenu(songs: allSelectedSongs)
        } else {
            singleSongContextMenu(for: song)
        }
    }

    @ViewBuilder
    private func singleSongContextMenu(for song: Song) -> some View {
        let isInTrash = song.folder?.isSystem == true

        if isInTrash {
            Button(L("恢复"), systemImage: "arrow.uturn.backward.circle") {
                restoreFromTrash([song])
            }
            Divider()
            Button(L("永久删除"), systemImage: "trash.slash.fill", role: .destructive) {
                permanentlyDelete([song])
            }
            .tint(.red)
        } else {
            // v1.7.9 GT4: 列表内上移/下移（不跨文件夹）
            Button(L("上移"), systemImage: "arrow.up") { moveSongUp(song) }
            Button(L("下移"), systemImage: "arrow.down") { moveSongDown(song) }
            Divider()
            Button(L("新建段落"), systemImage: "plus.rectangle.on.rectangle") {
                addSection(to: song)
            }
            .disabled(ImagineRunBook.locksWholeSong(run: imagineSession.run, songID: song.id.uuidString))
            Button(L("复制"), systemImage: "doc.on.doc") {
                duplicate(song)
            }

            // 归并到文件夹
            if !rootFolders.isEmpty {
                Menu(L("归并到文件夹")) {
                    ForEach(rootFolders) { folder in
                        Button {
                            moveSongsToFolder([song], folder: folder)
                        } label: {
                            Label(folder.name, systemImage: "folder")
                        }
                    }
                }
            }

            Divider()
            Button(L("移到回收站"), systemImage: "trash.fill", role: .destructive) {
                moveToTrash([song])
            }
            .tint(.red)
        }
    }

    @ViewBuilder
    private func multiSelectionContextMenu(songs: [Song]) -> some View {
        let inTrashCount = songs.filter { $0.folder?.isSystem == true }.count
        let notInTrashCount = songs.count - inTrashCount

        if inTrashCount == songs.count {
            // 全部都在回收站
            Button(L("恢复"), systemImage: "arrow.uturn.backward.circle") {
                restoreFromTrash(songs)
            }
            Divider()
            Button(L("永久删除"), systemImage: "trash.slash.fill", role: .destructive) {
                permanentlyDelete(songs)
            }
            .tint(.red)
        } else if notInTrashCount == songs.count {
            // 全部都不在回收站
            Button(L("批量导出"), systemImage: "square.and.arrow.up") {
                exportSongs(songs)
            }
            Divider()

            // 合并到新文件夹
            Button(L("合并到新文件夹"), systemImage: "folder.badge.plus") {
                mergeToNewFolder(songs: songs)
            }

            // 合并到现有文件夹
            if !rootFolders.isEmpty {
                Menu(L("合并到文件夹")) {
                    ForEach(rootFolders) { folder in
                        Button {
                            moveSongsToFolder(songs, folder: folder)
                        } label: {
                            Label(folder.name, systemImage: "folder")
                        }
                    }
                }
            }

            Divider()
            Button(L("批量移到回收站"), systemImage: "trash.fill", role: .destructive) {
                moveToTrash(songs)
            }
            .tint(.red)
        } else {
            // 混合（部分在回收站）：显示简化菜单
            Button(L("批量移到回收站"), systemImage: "trash.fill", role: .destructive) {
                moveToTrash(songs)
            }
            .tint(.red)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note.list")
                .appFont(32)
                .foregroundStyle(.tertiary)
            Text(searchText.isEmpty ? L("还没有歌曲") : L("没有匹配的歌曲"))
                .font(.callout)
                .foregroundStyle(.secondary)
            if searchText.isEmpty {
                Button(L("新建第一首")) { addSong() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding()
    }

    // MARK: 底部

    private var footer: some View {
        HStack(spacing: 6) {
            Button {
                addSong()
            } label: {
                Label(L("新建歌曲"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .help(L("新建歌曲"))

            Divider()
                .frame(height: 18)

            Button {
                addFolder()
            } label: {
                Label(L("新建文件夹"), systemImage: "folder.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .help(L("新建文件夹"))

            Divider()
                .frame(height: 18)

            // 导入歌曲：支持单文件或多文件批量
            Button {
                importSongs()
            } label: {
                Label(L("导入歌曲"), systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .help(L("导入 .smelody.txt 文件（可多选）"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
    }

    // MARK: 操作 - 单首歌曲

    private func addSong() {
        let new = Song(title: "\(L("新歌曲")) \(songs.count + 1)", sortOrder: songs.count)
        context.insert(new)
        let section = SongSection(order: 0, typeName: "Verse")
        section.song = new
        new.sections.append(section)
        try? context.save()
        editUndo.recordCreated(.createSong, songs: [new])
        selectedSongIDs = [new.id]
    }

    private func addSection(to song: Song) {
        guard !ImagineRunBook.locksWholeSong(run: imagineSession.run, songID: song.id.uuidString) else { return }
        editUndo.record(.addSection, songs: [song])
        let next = SongSection(order: song.orderedSections.count, typeName: "Verse")
        next.song = song
        song.sections.append(next)
        song.updatedAt = Date()
        try? context.save()
    }

    /// 导入歌曲（v1.5.2：支持多选文件）
    private func importSongs() {
        guard !MCPWork.shared.isLocked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = L("导入")
        panel.message = L("选择要导入的 .smelody.txt 文件（可多选）")
        panel.title = L("导入歌曲")

        panel.begin { response in
            guard !MCPWork.shared.isLocked, response == .OK, !panel.urls.isEmpty else { return }
            var importedCount = 0
            var firstImported: Song?
            for url in panel.urls {
                do {
                    let text = try String(contentsOf: url, encoding: .utf8)
                    let song = try SongImporter.importFromText(text, into: context)
                    importedCount += 1
                    if firstImported == nil { firstImported = song }
                } catch {
                    continue
                }
            }
            try? context.save()
            if let first = firstImported {
                selectedSongIDs = [first.id]
            }
            let alert = NSAlert()
            alert.messageText = L("导入成功")
            alert.informativeText = L("导入成功 (%d 首歌曲)").localized(with: importedCount)
            alert.alertStyle = .informational
            alert.addButton(withTitle: L("确定"))
            alert.runModal()
        }
    }

    /// 批量导入文件夹（v1.5.2：只扫顶层，不递归套娃，归到同名文件夹）
    private func importFolder() {
        guard !MCPWork.shared.isLocked else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = L("导入")
        panel.message = L("导入文件夹（不递归套娃，归到同名文件夹）")
        panel.title = L("批量导入文件夹")

        panel.begin { response in
            guard !MCPWork.shared.isLocked, response == .OK, let url = panel.url else { return }
            do {
                let count = try SongImporter.importFolderFlat(at: url, into: context)
                let alert = NSAlert()
                alert.messageText = L("导入成功")
                alert.informativeText = L("导入成功 (%d 首歌曲)").localized(with: count)
                alert.alertStyle = .informational
                alert.addButton(withTitle: L("确定"))
                alert.runModal()
            } catch {
                let alert = NSAlert()
                alert.messageText = L("导入失败")
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
                alert.addButton(withTitle: L("确定"))
                alert.runModal()
            }
        }
    }

    private func duplicate(_ song: Song) {
        do {
            let copy = try SongCopyService.duplicateSong(song, in: context, title: song.title + " " + L("副本"))
            editUndo.recordCreated(.duplicateSong, songs: [copy])
        } catch { NSAlert(error: error).runModal() }
    }

    /// v1.5: 删除歌曲 = 移到回收站（v1.5.2：支持批量）
    private func moveToTrash(_ list: [Song]) {
        guard !list.isEmpty else { return }
        let title = list.count == 1
            ? (list[0].title.isEmpty ? L("未命名") : list[0].title)
            : L("已选 %d 项").localized(with: list.count)
        let message = list.count == 1
            ? DeleteConfirmator.singleSongTrashMessage(
                sectionCount: list[0].orderedSections.count,
                ideaCount: list[0].orderedIdeas.count,
                translations: list[0].orderedSections.map(\.translation)
            )
            : L("将 %d 首歌曲移到回收站？\n\n").localized(with: list.count)
                + L("在回收站中再次删除才能永久删除")

        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        guard let trash = SongFolder.fetchTrashFolder(context: context) else { return }
        editUndo.record(.moveSongToTrash, songs: list)

        let idsToRemove = Set(list.map { $0.id })
        for song in list {
            song.folder = trash
        }
        try? context.save()
        // v1.7.4 Beta: 播放 trash 音效
        TrashSound.play()
        // 如果当前选中包含这些，从 selection 移除
        selectedSongIDs.subtract(idsToRemove)
    }

    private func restoreFromTrash(_ list: [Song]) {
        editUndo.record(.restoreSongFromTrash, songs: list)
        for song in list {
            song.folder = nil
        }
        try? context.save()
    }

    private func permanentlyDelete(_ list: [Song]) {
        let title = list.count == 1
            ? (list[0].title.isEmpty ? L("未命名") : list[0].title)
            : L("已选 %d 项").localized(with: list.count)
        let message = L("将歌曲永久删除？此操作不可恢复！")

        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        let idsToRemove = Set(list.map { $0.id })
        for song in list {
            context.delete(song)
        }
        try? context.save()
        // v1.7.4 Beta: 播放 trash 音效
        TrashSound.play()
        selectedSongIDs.subtract(idsToRemove)
    }

    /// 把歌曲移到指定文件夹
    private func moveSongsToFolder(_ list: [Song], folder: SongFolder) {
        editUndo.record(.moveSongToFolder, songs: list)
        for song in list {
            song.folder = folder
        }
        try? context.save()
    }

    /// 批量合并到新文件夹
    private func mergeToNewFolder(songs: [Song]) {
        let alert = NSAlert()
        alert.messageText = L("合并到新文件夹")
        alert.informativeText = L("输入文件夹名")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("确定"))
        alert.addButton(withTitle: L("取消"))

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        textField.placeholderString = L("新文件夹")
        alert.accessoryView = textField

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        let folder = SongFolder(name: name, sortOrder: folders.count)
        context.insert(folder)
        editUndo.record(.moveSongToFolder, songs: songs)
        for song in songs {
            song.folder = folder
        }
        try? context.save()
        selectedSongIDs.removeAll()
    }

    /// 批量导出
    private func exportSongs(_ list: [Song]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L("选择这里")
        panel.message = L("选择保存批量导出的目录")
        panel.title = L("批量导出")

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let result = SongExporter.exportSelected(list, to: url)

            let alert = NSAlert()
            alert.messageText = result.failed.isEmpty ? L("导出完成") : L("导出部分失败")
            alert.informativeText = L("成功 %d 首，失败 %d 首").localized(with: result.success, result.failed.count)
            alert.alertStyle = result.failed.isEmpty ? .informational : .warning
            alert.addButton(withTitle: L("确定"))
            alert.runModal()
        }
    }

    private func filenameTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date())
    }

    private func addFolder() {
        let alert = NSAlert()
        alert.messageText = L("新建文件夹")
        alert.informativeText = L("输入文件夹名")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("确定"))
        alert.addButton(withTitle: L("取消"))

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        textField.placeholderString = L("新文件夹")
        alert.accessoryView = textField

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }
        let name = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        let folder = SongFolder(name: name, sortOrder: folders.count)
        context.insert(folder)
        try? context.save()
    }

    private func moveToRoot(_ list: [Song]) {
        editUndo.record(.moveSongToFolder, songs: list)
        for song in list {
            song.folder = nil
        }
        try? context.save()
    }

    // MARK: 拖拽排序（v1.7.8 Beta）

    /// 拖到根目录某首歌上：移到根目录，并按落点插进这一整组。
    private struct SongMove {
        let song: Song
        let folder: SongFolder?
        let order: [Song]
    }

    /// 使用完整目录顺序，搜索隐藏的歌曲保留相对次序。
    private static func makeSongMove(
        from sourceID: UUID, to destination: SongLibraryReorder.Destination, songs: [Song], folders: [SongFolder]
    ) -> SongMove? {
        guard let source = songs.first(where: { $0.id == sourceID }) else { return nil }
        let folder: SongFolder?
        let targetID: UUID?
        let before: Bool
        switch destination {
        case .song(let id, let insertsBefore):
            guard id != sourceID, let target = songs.first(where: { $0.id == id }),
                  target.folder?.isSystem != true else { return nil }
            folder = target.folder
            targetID = id
            before = insertsBefore
        case .folder(let id):
            guard let target = folders.first(where: { $0.id == id && !$0.isSystem }) else { return nil }
            folder = target
            targetID = nil
            before = false
        }
        let original = folder?.orderedSongs ?? Song.inManualOrder(songs.filter { $0.folder == nil })
        var order = original.filter { $0.id != sourceID }
        if let targetID {
            guard let index = order.firstIndex(where: { $0.id == targetID }) else { return nil }
            order.insert(source, at: before ? index : index + 1)
        } else {
            order.append(source)
        }
        guard order.map(\.id) != original.map(\.id) else { return nil }
        return SongMove(song: source, folder: folder, order: order)
    }

    private static func applySongMove(_ move: SongMove, context: ModelContext, editUndo: SongEditUndoCenter) {
        let changesFolder = move.song.folder?.id != move.folder?.id
        let touched = move.order.enumerated().compactMap { index, song in
            song.sortOrder != index || song.id == move.song.id ? song : nil
        }
        editUndo.record(changesFolder ? .moveSongToFolder : .reorderSongs, songs: touched)
        if changesFolder { move.song.folder = move.folder }
        for (index, song) in move.order.enumerated() where song.sortOrder != index {
            song.sortOrder = index
        }
        try? context.save()
    }

    // v1.7.9 GT4: 列表内上移/下移（不跨文件夹，仅交换同列表内 sortOrder）
    private func moveSongUp(_ song: Song) {
        let siblings = song.folder?.orderedSongs ?? rootSongs
        guard let idx = siblings.firstIndex(where: { $0.id == song.id }), idx > 0 else { return }
        let prev = siblings[idx - 1]
        editUndo.record(.reorderSongs, songs: [song, prev])
        let tmp = song.sortOrder
        song.sortOrder = prev.sortOrder
        prev.sortOrder = tmp
        try? context.save()
    }

    private func moveSongDown(_ song: Song) {
        let siblings = song.folder?.orderedSongs ?? rootSongs
        guard let idx = siblings.firstIndex(where: { $0.id == song.id }), idx < siblings.count - 1 else { return }
        let next = siblings[idx + 1]
        editUndo.record(.reorderSongs, songs: [song, next])
        let tmp = song.sortOrder
        song.sortOrder = next.sortOrder
        next.sortOrder = tmp
        try? context.save()
    }

    // v1.7.9 GT5: 文件夹列表内上移/下移（仅在文件夹间交换 sortOrder）
    // 注意：List 渲染顺序是「根目录歌曲 ForEach」在前、「文件夹 ForEach」在后，
    // 所以文件夹 sortOrder 变化不会让文件夹越过根目录歌曲
    private func moveFolderUp(_ folder: SongFolder) {
        let siblings = rootFolders
        guard let idx = siblings.firstIndex(where: { $0.id == folder.id }), idx > 0 else { return }
        let prev = siblings[idx - 1]
        let tmp = folder.sortOrder
        folder.sortOrder = prev.sortOrder
        prev.sortOrder = tmp
        try? context.save()
    }

    private func moveFolderDown(_ folder: SongFolder) {
        let siblings = rootFolders
        guard let idx = siblings.firstIndex(where: { $0.id == folder.id }), idx < siblings.count - 1 else { return }
        let next = siblings[idx + 1]
        let tmp = folder.sortOrder
        folder.sortOrder = next.sortOrder
        next.sortOrder = tmp
        try? context.save()
    }

}

// MARK: - 文件夹分组视图（v1.5.2：完整歌曲右键菜单）

private struct FolderSection: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var editUndo: SongEditUndoCenter
    @EnvironmentObject private var imagineSession: ImagineSession
    @Bindable var folder: SongFolder
    @Binding var selectedSongIDs: Set<UUID>
    let currentSelection: [Song]
    /// v1.7.9 GT4: 上移/下移回调（列表内排序，不跨文件夹）
    let onMoveUp: (Song) -> Void
    let onMoveDown: (Song) -> Void
    /// v1.7.9 GT4: 移到其他文件夹回调（参数：歌曲列表 + 目标文件夹）
    let onMoveToFolder: ([Song], SongFolder) -> Void
    /// v1.7.9 GT4: 所有根文件夹（用于"移到其他文件夹"子菜单，排除当前文件夹）
    let allFolders: [SongFolder]
    /// v1.7.9 GT5: 文件夹自身的上移/下移回调（文件夹间排序，不越过根目录歌曲）
    let onFolderMoveUp: () -> Void
    let onFolderMoveDown: () -> Void
    let reorder: SongLibraryReorder

    @State private var isExpanded: Bool = true

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            let visibleSongs = folder.orderedSongs
            ForEach(Array(visibleSongs.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    reorder: reorder,
                    groupID: folder.id,
                    isGroupTop: index == 0,
                    isGroupBottom: index == visibleSongs.count - 1
                )
                    .tag(song.id)
                    .contextMenu {
                        SongMenuContent { songContextMenu(for: song) }
                    }
            }
        } label: {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Color(hex: folder.colorHex) ?? .accentColor)
                    Text(folder.name)
                        .appFont(12, weight: .semibold)
                        .lineLimit(1)
                    Spacer()
                    Text("\(folder.songs.count)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 只禁止标题行选中，文件夹内的曲目继续参与列表选择。
            .selectionDisabled()
            .background {
                SongReorderAnchor(id: folder.id, target: .folder, reorder: reorder)
            }
            // v1.7.4 Gamma: 文件夹右键菜单移到 label 内部 HStack 后，
            // 之前放在 DisclosureGroup 整体外会拦截 children 的右键事件
            // → 导致 FolderSection 内的歌曲右键不出菜单
            .contextMenu {
                // v1.7.9 GT5: 文件夹列表内上移/下移（不越过根目录歌曲）
                Button(L("上移"), systemImage: "arrow.up") { onFolderMoveUp() }
                Button(L("下移"), systemImage: "arrow.down") { onFolderMoveDown() }
                Divider()
                Button(L("重命名"), systemImage: "pencil") {
                    renameFolder(folder)
                }
                Button(L("解散文件夹"), systemImage: "tray.and.arrow.up") {
                    disbandFolder(folder)
                }
                Divider()
                Button(L("导出文件夹"), systemImage: "square.and.arrow.up") {
                    exportFolder(folder)
                }
                Divider()
                Button(L("删除文件夹"), systemImage: "trash.fill", role: .destructive) {
                    deleteFolder(folder)
                }
                .tint(.red)
            }
        }
        .help(L("单击展开/折叠文件夹"))
    }

    /// v1.5.2: 文件夹内歌曲完整右键菜单
    @ViewBuilder
    private func songContextMenu(for song: Song) -> some View {
        let isMultiSelection = currentSelection.count > 1 && currentSelection.contains(where: { $0.id == song.id })

        if isMultiSelection {
            // 多选菜单
            Button(L("批量导出"), systemImage: "square.and.arrow.up") {
                exportBatch(currentSelection)
            }
            Divider()
            // v1.7.9 GT4: 批量移到其他文件夹
            let otherFolders = allFolders.filter { $0.id != folder.id }
            if !otherFolders.isEmpty {
                Menu(L("批量移到其他文件夹")) {
                    ForEach(otherFolders) { f in
                        Button {
                            onMoveToFolder(currentSelection, f)
                        } label: {
                            Label(f.name, systemImage: "folder")
                        }
                    }
                }
            }
            Button(L("批量移到根目录"), systemImage: "arrow.up.forward") {
                editUndo.record(.moveSongToFolder, songs: currentSelection)
                for s in currentSelection { s.folder = nil }
                try? context.save()
            }
            Divider()
            Button(L("批量移到回收站"), systemImage: "trash.fill", role: .destructive) {
                moveToTrashBatch(currentSelection)
            }
            .tint(.red)
        } else {
            // 单选菜单
            // v1.7.9 GT4: 列表内上移/下移（不跨文件夹）
            Button(L("上移"), systemImage: "arrow.up") { onMoveUp(song) }
            Button(L("下移"), systemImage: "arrow.down") { onMoveDown(song) }
            Divider()
            Button(L("新建段落"), systemImage: "plus.rectangle.on.rectangle") {
                guard !ImagineRunBook.locksWholeSong(run: imagineSession.run, songID: song.id.uuidString) else { return }
                editUndo.record(.addSection, songs: [song])
                let next = SongSection(order: song.orderedSections.count, typeName: "Verse")
                next.song = song
                song.sections.append(next)
                song.updatedAt = Date()
                try? context.save()
            }
            .disabled(ImagineRunBook.locksWholeSong(run: imagineSession.run, songID: song.id.uuidString))
            Button(L("复制"), systemImage: "doc.on.doc") {
                duplicate(song)
            }
            Divider()
            // v1.7.9 GT4: 移到其他文件夹（排除当前文件夹）
            let otherFolders = allFolders.filter { $0.id != folder.id }
            if !otherFolders.isEmpty {
                Menu(L("移到其他文件夹")) {
                    ForEach(otherFolders) { f in
                        Button {
                            onMoveToFolder([song], f)
                        } label: {
                            Label(f.name, systemImage: "folder")
                        }
                    }
                }
            }
            Button(L("移到根目录"), systemImage: "arrow.up.forward") {
                editUndo.record(.moveSongToFolder, songs: [song])
                song.folder = nil
                try? context.save()
            }
            Divider()
            Button(L("移到回收站"), systemImage: "trash.fill", role: .destructive) {
                guard let trash = SongFolder.fetchTrashFolder(context: context) else { return }
                editUndo.record(.moveSongToTrash, songs: [song])
                song.folder = trash
                try? context.save()
            }
            .tint(.red)
        }
    }

    private func renameFolder(_ folder: SongFolder) {
        let alert = NSAlert()
        alert.messageText = L("重命名")
        alert.informativeText = L("输入新文件夹名")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("确定"))
        alert.addButton(withTitle: L("取消"))

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        textField.stringValue = folder.name
        alert.accessoryView = textField

        if alert.runModal() == .alertFirstButtonReturn {
            let newName = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !newName.isEmpty else { return }
            folder.name = newName
            try? context.save()
        }
    }

    private func disbandFolder(_ folder: SongFolder) {
        let message = L("将解散文件夹") + "「\(folder.name)」\n"
            + L("所有歌曲将移到根目录，文件夹本身会被删除。")

        guard DeleteConfirmator.confirm(title: L("解散文件夹"), message: message) else { return }
        editUndo.record(.disbandFolder, songs: folder.orderedSongs)
        for song in folder.orderedSongs {
            song.folder = nil
        }
        context.delete(folder)
        try? context.save()
    }

    /// v1.6: 删除文件夹（先移到回收站，回收站里再删才永久删除）
    private func deleteFolder(_ folder: SongFolder) {
        let songCount = folder.orderedSongs.count
        let message = L("将永久删除文件夹及其中所有歌曲？此操作不可恢复！")
        guard DeleteConfirmator.confirm(title: L("删除文件夹"), message: message) else { return }

        // 把所有歌曲移到回收站（用户可在回收站二次删除）
        guard let trash = SongFolder.fetchTrashFolder(context: context) else { return }
        for song in folder.orderedSongs {
            song.folder = trash
        }
        // 删除文件夹本身
        context.delete(folder)
        try? context.save()
        // v1.7.4 Beta: 播放 trash 音效
        TrashSound.play()
        _ = songCount  // 显式忽略（用于语义清晰）
    }

    private func exportFolder(_ folder: SongFolder) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L("选择这里")
        panel.message = L("选择保存导出文件夹的目录")
        panel.title = L("导出文件夹")

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let result = SongExporter.exportFolder(folder, to: url)
            let alert = NSAlert()
            alert.messageText = result.failed.isEmpty ? L("导出完成") : L("导出部分失败")
            alert.informativeText = "成功 \(result.success) 首"
            alert.alertStyle = result.failed.isEmpty ? .informational : .warning
            alert.addButton(withTitle: L("确定"))
            alert.runModal()
        }
    }

    private func duplicate(_ song: Song) {
        do {
            let copy = try SongCopyService.duplicateSong(song, in: context, title: song.title + " " + L("副本"))
            editUndo.recordCreated(.duplicateSong, songs: [copy])
        } catch { NSAlert(error: error).runModal() }
    }

    private func exportBatch(_ list: [Song]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L("选择这里")
        panel.title = L("批量导出")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let result = SongExporter.exportSelected(list, to: url)
            let alert = NSAlert()
            alert.messageText = result.failed.isEmpty ? L("导出完成") : L("导出部分失败")
            alert.informativeText = L("成功 %d 首，失败 %d 首").localized(with: result.success, result.failed.count)
            alert.alertStyle = result.failed.isEmpty ? .informational : .warning
            alert.addButton(withTitle: L("确定"))
            alert.runModal()
        }
    }


    private func moveToTrashBatch(_ list: [Song]) {
        let title = L("已选 %d 项").localized(with: list.count)
        let message = L("将 %d 首歌曲移到回收站？\n\n").localized(with: list.count)
            + L("在回收站中再次删除才能永久删除")
        guard DeleteConfirmator.confirm(title: title, message: message) else { return }
        guard let trash = SongFolder.fetchTrashFolder(context: context) else { return }
        editUndo.record(.moveSongToTrash, songs: list)
        for song in list {
            song.folder = trash
        }
        try? context.save()
        let ids = Set(list.map { $0.id })
        selectedSongIDs.subtract(ids)
    }

    private func filenameTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date())
    }
}

// MARK: - 回收站分组视图

private struct TrashSection: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var editUndo: SongEditUndoCenter
    @Bindable var folder: SongFolder
    @Binding var selectedSongIDs: Set<UUID>
    let currentSelection: [Song]
    let reorder: SongLibraryReorder

    @State private var isExpanded: Bool = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(folder.orderedSongs) { song in
                // v1.7.8 Beta: 回收站里的歌曲不支持拖入（onDrop 不传，等于空回调）
                SongRow(song: song, reorder: reorder)
                    .tag(song.id)
                    .contextMenu {
                        let isMultiSelection = currentSelection.count > 1 && currentSelection.contains(where: { $0.id == song.id })
                        if isMultiSelection {
                            Button(L("批量恢复"), systemImage: "arrow.uturn.backward.circle") {
                                editUndo.record(.restoreSongFromTrash, songs: currentSelection)
                                for s in currentSelection { s.folder = nil }
                                try? context.save()
                            }
                            Divider()
                            Button(L("批量永久删除"), systemImage: "trash.slash.fill", role: .destructive) {
                                let title = L("已选 %d 项").localized(with: currentSelection.count)
                                let message = L("将歌曲永久删除？此操作不可恢复！")
                                guard DeleteConfirmator.confirm(title: title, message: message) else { return }
                                for s in currentSelection { context.delete(s) }
                                try? context.save()
                                TrashSound.play()
                                selectedSongIDs.removeAll()
                            }
                            .tint(.red)
                        } else {
                            Button(L("恢复"), systemImage: "arrow.uturn.backward.circle") {
                                editUndo.record(.restoreSongFromTrash, songs: [song])
                                song.folder = nil
                                try? context.save()
                            }
                            Divider()
                            Button(L("永久删除"), systemImage: "trash.slash.fill", role: .destructive) {
                                let message = L("将歌曲永久删除？此操作不可恢复！")
                                guard DeleteConfirmator.confirm(title: song.title, message: message) else { return }
                                context.delete(song)
                                try? context.save()
                                TrashSound.play()
                                selectedSongIDs.removeAll()
                            }
                            .tint(.red)
                        }
                    }
            }
        } label: {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash.fill")
                        .foregroundStyle(Color(hex: folder.colorHex) ?? .red)
                    Text(L("回收站"))
                        .appFont(12, weight: .semibold)
                        .foregroundStyle(.red)
                    Spacer()
                    Text("\(folder.songs.count)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .selectionDisabled()
            .background {
                SongReorderAnchor(id: folder.id, target: .blocked, reorder: reorder)
            }
        }
        .help(L("单击展开/折叠回收站"))
    }
}

enum SongSortMode: Hashable {
    case manual, recent, title
}

private struct SongRow: View {
    let song: Song
    let reorder: SongLibraryReorder
    var groupID: UUID?
    var isGroupTop = false
    var isGroupBottom = false

    var body: some View {
        let lifted = reorder.hides(song.id)
        SongRowLabel(song: song)
            .opacity(lifted ? 0 : 1)
            .accessibilityHidden(lifted)
            .animation(nil, value: lifted)
            .background {
                let target = groupID.map { SongLibraryReorder.RowTarget.song(group: $0, first: isGroupTop, last: isGroupBottom) }
                SongReorderAnchor(id: song.id, target: target ?? .trashSong, reorder: reorder)
            }
    }
}

private struct SongRowLabel: View {
    let song: Song

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(
                        colors: [.accentColor.opacity(0.8), .accentColor.opacity(0.5)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 32, height: 32)
                Image(systemName: "music.note")
                    .foregroundStyle(.white)
                    .appFont(14, weight: .semibold)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title.isEmpty ? L("未命名") : song.title)
                    .appFont(13, weight: .medium)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if !song.artist.isEmpty {
                        Text(song.artist)
                            .lineLimit(1)
                    }
                    Text("·")
                    Text("\(song.sections.count) \(L("段"))")
                    if let bpm = song.bpm {
                        Text("·")
                        Text("\(bpm) BPM")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }
}

private struct SongReorderOverlay: View {
    let reorder: SongLibraryReorder
    let songs: [Song]
    let selection: Set<UUID>

    var body: some View {
        Color.clear.overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(reorder.settlingRows) { row in
                    if let song = songs.first(where: { $0.id == row.id }) {
                        card(song, rect: row.rect, lift: row.lift)
                            .opacity(row.visible ? 1 : 0)
                            .transition(.identity)
                    }
                }
                if let state = reorder.presentation, let song = songs.first(where: { $0.id == state.id }) {
                    if let hit = state.hit {
                        let rect = hit.rect
                        if case .folder = hit.destination {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Color.accentColor, lineWidth: 2)
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY)
                                .zIndex(1)
                        } else {
                            Capsule()
                                .fill(Color.accentColor)
                                .overlay {
                                    Capsule().strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 0.5)
                                }
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY)
                                .zIndex(1)
                        }
                    }
                    card(song, rect: state.floatingRow, lift: 1)
                        .transition(.identity)
                }
            }
        }
        .clipped()
    }

    private func card(_ song: Song, rect: CGRect, lift: Double) -> some View {
        let selected = selection.contains(song.id)
        let background: Color = selected ? .accentColor : Color(nsColor: .controlBackgroundColor).opacity(lift)
        return SongRowLabel(song: song)
            .padding(.horizontal, 8)
            .frame(width: rect.width + 16, height: rect.height)
            .foregroundStyle(selected ? Color.white : .primary)
            .background(background, in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.2 * lift), radius: 5, y: 3)
            .offset(x: rect.minX - 8, y: rect.minY)
    }
}

@Observable
private final class SongLibraryReorder {
    enum Destination: Equatable {
        case song(UUID, before: Bool)
        case folder(UUID)
    }

    enum RowTarget: Equatable {
        case song(group: UUID, first: Bool, last: Bool)
        case trashSong
        case folder
        case blocked

        var isDraggable: Bool {
            switch self {
            case .song, .trashSong: return true
            case .folder, .blocked: return false
            }
        }
    }

    struct Hit: Equatable {
        let destination: Destination
        let rect: CGRect
    }

    struct Presentation: Equatable {
        let id: UUID
        let floatingRow: CGRect
        let hit: Hit?
    }

    struct SettlingRow: Identifiable {
        let id: UUID
        var rect: CGRect
        var visible = true
        var lift: Double = 0
    }

    private final class Anchor {
        weak var view: NSView?
        let target: RowTarget

        init(view: NSView, target: RowTarget) {
            self.view = view
            self.target = target
        }
    }

    private(set) var sourceID: UUID?
    private(set) var presentation: Presentation?
    private(set) var settlingRows: [SettlingRow] = []
    @ObservationIgnored private weak var viewport: NSView?
    @ObservationIgnored private weak var scrollView: NSScrollView?
    @ObservationIgnored private var anchors: [UUID: Anchor] = [:]
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var windowObserver: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var press: (id: UUID, point: CGPoint)?
    @ObservationIgnored private var pointer: CGPoint?
    @ObservationIgnored private var sourceFrame: CGRect = .zero
    @ObservationIgnored private var grabOffset: CGSize = .zero
    @ObservationIgnored private var consumesMouseUp = false
    @ObservationIgnored private var lastDestination: Destination?
    @ObservationIgnored private var lastDestinationAllowed = false
    @ObservationIgnored private var settlingToken: UUID?
    @ObservationIgnored private var onSelect: (UUID) -> Void = { _ in }
    @ObservationIgnored private var allowsDrop: (UUID, Destination) -> Bool = { _, _ in false }
    @ObservationIgnored private var onDrop: (UUID, Destination) -> Void = { _, _ in }

    func configure(
        viewport: NSView,
        onSelect: @escaping (UUID) -> Void,
        allowsDrop: @escaping (UUID, Destination) -> Bool,
        onDrop: @escaping (UUID, Destination) -> Void
    ) {
        self.viewport = viewport
        self.onSelect = onSelect
        self.allowsDrop = allowsDrop
        self.onDrop = onDrop
        lastDestination = nil
    }

    func register(id: UUID, view: NSView, target: RowTarget) {
        if let current = anchors[id], current.view === view, current.target == target { return }
        anchors[id] = Anchor(view: view, target: target)
    }

    func unregister(id: UUID, view: NSView) {
        if anchors[id]?.view === view { anchors[id] = nil }
    }

    func hides(_ id: UUID) -> Bool {
        sourceID == id || settlingRows.contains { $0.id == id }
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: nil
        ) { [weak self] notification in
            guard let self, notification.object as? NSWindow === self.viewport?.window else { return }
            self.clearDrag()
            self.clearSettlement()
        }
    }

    func stop() {
        clearDrag()
        clearSettlement()
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        monitor = nil
        windowObserver = nil
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        timer?.invalidate()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let viewport, let window = viewport.window, event.window === window else { return event }
        let point = event.locationInWindow
        switch event.type {
        case .leftMouseDown:
            clearDrag()
            clearSettlement()
            consumesMouseUp = false
            guard ReorderDragCenter.shared.subject == .none,
                  event.modifierFlags.intersection([.shift, .command]).isEmpty,
                  viewport.convert(viewport.bounds, to: nil).contains(point),
                  let id = anchors.first(where: { id, anchor in
                      guard anchor.target.isDraggable, let view = anchor.view, let frame = rowFrame(id),
                            let clip = view.enclosingScrollView?.contentView else { return false }
                      return frame.intersection(clip.convert(clip.bounds, to: nil)).contains(point)
                  })?.key else { return event }
            // List 会在按下时进入自己的跟踪循环。先区分普通单击和整行拖动。
            press = (id, point)
            return nil
        case .leftMouseDragged:
            if sourceID == nil {
                guard !consumesMouseUp, let press else { return event }
                let start = press.point
                guard let frame = rowFrame(press.id),
                      ReorderDragCenter.shared.subject == .none,
                      SectionDragMath.sectionGestureIntent(
                          button: .primary, translationX: point.x - start.x,
                          translationY: point.y - start.y, ended: false
                      ) == .reorder else { return nil }
                sourceFrame = frame
                grabOffset = CGSize(width: start.x - frame.minX, height: frame.maxY - start.y)
                scrollView = anchors[press.id]?.view?.enclosingScrollView
                consumesMouseUp = true
                sourceID = press.id
                ReorderDragCenter.shared.setSubject(.song)
            }
            pointer = point
            refresh(at: point)
            updateTimer()
            return nil
        case .leftMouseUp:
            let click = press
            press = nil
            guard consumesMouseUp else {
                guard let click else { return event }
                if rowFrame(click.id)?.contains(point) == true {
                    let document = anchors[click.id]?.view?.enclosingScrollView?.documentView
                    if !window.makeFirstResponder(document) { window.makeFirstResponder(nil) }
                    onSelect(click.id)
                }
                return nil
            }
            consumesMouseUp = false
            if let id = sourceID, let hit = hit(at: point), allowsDrop(id, hit.destination) {
                settleDrop(id: id, hit: hit)
            } else {
                settleBack()
            }
            return nil
        case .keyDown where event.keyCode == 53 && sourceID != nil:
            settleBack()
            return nil
        default:
            break
        }
        return event
    }

    private func rowFrame(_ id: UUID) -> CGRect? {
        guard let window = viewport?.window, let view = anchors[id]?.view,
              view.window === window, !view.isHiddenOrHasHiddenAncestor,
              view.bounds.width > 1, view.bounds.height > 1 else { return nil }
        return view.convert(view.bounds, to: nil)
    }

    private var scrollBounds: CGRect? {
        guard let viewport, let clip = scrollView?.contentView else { return nil }
        return viewport.convert(viewport.bounds, to: nil).intersection(clip.convert(clip.bounds, to: nil))
    }

    private func relativeFrame(_ frame: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(x: frame.minX - bounds.minX, y: bounds.maxY - frame.maxY,
               width: frame.width, height: frame.height)
    }

    /// List 在换序后立即应用目标位置。过渡期间使用释放前的行位置，布局完成后再移动到新位置。
    private func settleDrop(id: UUID, hit: Hit) {
        guard let viewport, let clip = scrollBounds else {
            clearDrag()
            return
        }
        let bounds = viewport.convert(viewport.bounds, to: nil)
        let rows: [SettlingRow] = anchors.compactMap { id, anchor in
            guard anchor.target.isDraggable, let frame = rowFrame(id), frame.intersects(clip) else { return nil }
            let start = presentation.flatMap { $0.id == id ? $0.floatingRow : nil } ?? relativeFrame(frame, in: bounds)
            return SettlingRow(id: id, rect: start)
        }
        settle(rows) { onDrop(id, hit.destination) }
    }

    private func settleBack() {
        guard let state = presentation else {
            clearDrag()
            return
        }
        settle([SettlingRow(id: state.id, rect: state.floatingRow, lift: 1)])
    }

    private func settle(_ rows: [SettlingRow], applyOrder: () -> Void = {}) {
        let token = UUID()
        settlingToken = token
        settlingRows = rows
        clearDrag()
        applyOrder()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [weak self] in
            guard let self, self.settlingToken == token, let viewport = self.viewport else { return }
            viewport.window?.contentView?.layoutSubtreeIfNeeded()
            let bounds = viewport.convert(viewport.bounds, to: nil)
            let finalRows = self.settlingRows.map { row in
                guard let frame = self.rowFrame(row.id), frame.intersects(bounds) else {
                    return SettlingRow(id: row.id, rect: row.rect, visible: false)
                }
                return SettlingRow(id: row.id, rect: self.relativeFrame(frame, in: bounds))
            }
            withAnimation(SongEditUndoCenter.sectionReorderAnimation, completionCriteria: .removed) {
                self.settlingRows = finalRows
            } completion: { [weak self] in
                guard self?.settlingToken == token else { return }
                self?.clearSettlement()
            }
        }
    }

    private func clearSettlement() {
        settlingToken = nil
        if !settlingRows.isEmpty { settlingRows = [] }
    }

    /// 判定线和松手都取这里的落点，使用窗口坐标和实际行间距。
    private func hit(at point: CGPoint) -> Hit? {
        guard let bounds = scrollBounds, bounds.contains(point) else { return nil }
        var frames: [UUID: CGRect] = [:]
        var spans: [SectionDragMath.SongReorderLineSpan] = []
        for (id, anchor) in anchors {
            guard let frame = rowFrame(id), frame.intersects(bounds) else { continue }
            switch anchor.target {
            case .song(let group, let first, let last):
                frames[id] = frame
                spans.append(.init(id: id, minY: -frame.maxY, height: frame.height,
                                   groupID: group, isGroupTop: first, isGroupBottom: last))
            case .folder:
                if (frame.minY...frame.maxY).contains(point.y) {
                    return Hit(destination: .folder(id), rect: frame.insetBy(dx: -4, dy: -2))
                }
            case .trashSong, .blocked:
                if (frame.minY...frame.maxY).contains(point.y) { return nil }
            }
        }
        guard let claim = SectionDragMath.exclusiveReorderClaim(pointerY: -point.y, rows: spans),
              let frame = frames[claim.id],
              let span = spans.first(where: { $0.id == claim.id }) else { return nil }
        let lineY: CGFloat
        if claim.insertsBefore {
            lineY = frame.maxY
        } else if let next = spans.filter({ $0.groupID == span.groupID && $0.minY > span.minY }).min(by: { $0.minY < $1.minY }) {
            lineY = (frame.minY - next.minY) / 2
        } else {
            lineY = frame.minY
        }
        guard (bounds.minY...bounds.maxY).contains(lineY) else { return nil }
        return Hit(destination: .song(claim.id, before: claim.insertsBefore),
                   rect: CGRect(x: frame.minX, y: lineY - 1.25, width: frame.width, height: 2.5))
    }

    private func refresh(at point: CGPoint) {
        guard let id = sourceID, let viewport else { return }
        let bounds = viewport.convert(viewport.bounds, to: nil)
        let candidate = hit(at: point)
        if candidate?.destination != lastDestination {
            lastDestination = candidate?.destination
            lastDestinationAllowed = candidate.map { allowsDrop(id, $0.destination) } ?? false
        }
        let line = lastDestinationAllowed ? candidate.map {
            Hit(destination: $0.destination, rect: relativeFrame($0.rect, in: bounds))
        } : nil
        let floatingRow = CGRect(x: point.x - grabOffset.width - bounds.minX,
                                 y: bounds.maxY - point.y - grabOffset.height,
                                 width: sourceFrame.width, height: sourceFrame.height)
        let next = Presentation(id: id, floatingRow: floatingRow, hit: line)
        if presentation != next { presentation = next }
    }

    private var scrollSpeed: CGFloat {
        guard let pointer, let bounds = scrollBounds else { return 0 }
        return SectionDragMath.sectionAutoScrollSpeed(pointer: pointer, viewport: bounds)
    }

    private func updateTimer() {
        guard scrollSpeed != 0 else {
            stopTimer()
            return
        }
        if timer == nil {
            timer = SectionDragMath.scheduleAutoScrollTimer(interval: 1 / 60) { [weak self] in self?.tick() }
        }
    }

    private func tick() {
        guard let scrollView, let pointer else { stopTimer(); return }
        let clip = scrollView.contentView
        let delta = scrollSpeed / 60 * (clip.isFlipped ? 1 : -1)
        let next = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: delta))
        if next.origin != clip.bounds.origin {
            clip.scroll(to: next.origin)
            scrollView.reflectScrolledClipView(clip)
        }
        refresh(at: pointer)
        updateTimer()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func clearDrag() {
        stopTimer()
        press = nil
        pointer = nil
        scrollView = nil
        lastDestination = nil
        presentation = nil
        if sourceID != nil {
            sourceID = nil
            ReorderDragCenter.shared.setSubject(.none)
        }
    }
}

/// AppKit 挂点给出实际行宽、行间距和滚动裁剪后的窗口坐标。
private struct SongReorderAnchor: NSViewRepresentable {
    let configure: (NSView) -> Void
    var unregister: ((NSView) -> Void)?

    init(configure: @escaping (NSView) -> Void) {
        self.configure = configure
    }

    init(id: UUID, target: SongLibraryReorder.RowTarget, reorder: SongLibraryReorder) {
        configure = { [weak reorder] view in reorder?.register(id: id, view: view, target: target) }
        unregister = { [weak reorder] view in reorder?.unregister(id: id, view: view) }
    }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.unregister = unregister
        configure(view)
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) { view.unregister?(view) }

    final class AnchorView: NSView {
        var unregister: ((NSView) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

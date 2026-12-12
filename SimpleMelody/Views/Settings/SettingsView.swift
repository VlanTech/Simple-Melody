// 设置面板（v1.3 重构）
// 顶部可扩展内容（主题/语言/备份/删除警告/更新日志）
// 底部固定"关于 Simple Melody"（永远最底，版本号 + 开发者署名 Vlan_Tech）

import SwiftUI
import SwiftData
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var imagineSession: ImagineSession
    @Environment(\.modelContext) private var modelContext

    @ObservedObject private var loc = LocalizationManager.shared
    @Bindable private var appSettings = AppSettings.shared

    @State private var showMCP = false
    @FocusState private var mcpEntryFocused: Bool
    @AccessibilityFocusState private var mcpEntryAccessible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBackingUp = false
    @State private var isRestoring = false
    @State private var apiBaseURL = ""
    @State private var apiModelName = ""
    @State private var apiKeyDraft = ""
    @State private var apiTesting = false
    @State private var apiTestMessage = ""
    @State private var apiCredentialsBusy = false
    @State private var apiCredentialsLoaded = false
    @State private var apiStorageMessage = ""
    @State private var apiStorageFailed = false
    private let apiKeyStore = LLMAPIKeyStore.shared

    /// v1.4: 用 OpenWindowAction 打开独立 changelog window
    @Environment(\.openWindow) private var openWindow

    @ObservedObject private var updateChecker = UpdateChecker.shared
    @ObservedObject private var mcpService = MCPService.shared

    /// 当前应用版本号（与 AppReleaseMath.displayVersion 同源）
    private let currentVersion = AppReleaseMath.displayVersion
    private let developerName = "Vlan_Tech"

    var body: some View {
        ZStack {
            generalSettings
                .opacity(showMCP ? 0 : 1)
                .disabled(showMCP)
                .accessibilityHidden(showMCP)
            if showMCP {
                MCPSettingsView { setMCPVisible(false) }
                    .transition(.opacity)
            }
        }
        .onChange(of: showMCP) { _, visible in
            if !visible {
                mcpEntryFocused = true
                mcpEntryAccessible = true
            }
        }
    }

    private func setMCPVisible(_ visible: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
            showMCP = visible
        }
    }

    private var generalSettings: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                LazyVStack(spacing: 16) {
                    // ====== 顶部可扩展内容（未来新功能加在这里） ======

                    // 主题
                    SettingsGroup(title: L("主题"), icon: "paintpalette") {
                        Picker("", selection: Binding(
                            get: { themeManager.theme },
                            set: { themeManager.setTheme($0) }
                        )) {
                            ForEach(AppTheme.allCases) { theme in
                                Text(theme.displayName).tag(theme)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    SettingsGroup(title: L("字体大小"), icon: "textformat.size") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text(L("较小"))
                                    .appFont(11)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                Slider(
                                    value: $appSettings.fontScale,
                                    in: Double(AppFontMetrics.minScale)...Double(AppFontMetrics.maxScale),
                                    step: 0.05
                                )
                                Text(L("较大"))
                                    .appFont(16, weight: .medium)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                            Text("\(Int((appSettings.fontScale * 100).rounded()))%")
                                .appFont(12)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    // 界面语言：列表，含跟随系统。不再为每种语言放一颗按钮。
                    SettingsGroup(title: L("界面语言"), icon: "globe") {
                        Picker(L("界面语言"), selection: languageSelection) {
                            Text(L("跟随系统")).tag(LanguagePreference.followSystemToken)
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang.rawValue)
                            }
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()
                    }

                    SettingsGroup(title: L("接入大模型"), icon: "key") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("供以后的注音、翻译等功能使用"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(L("供应商网址"))
                                .appFont(13, weight: .medium)
                            TextField(L("供应商网址"), text: $apiBaseURL)
                                .disabled(apiCredentialsBusy)
                                .textFieldStyle(.roundedBorder)
                            Text(L("模型名"))
                                .appFont(13, weight: .medium)
                            TextField(L("模型名"), text: $apiModelName)
                                .disabled(apiCredentialsBusy)
                                .textFieldStyle(.roundedBorder)
                            Text(L("模型名可以留空"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(L("API Key"))
                                .appFont(13, weight: .medium)
                            SecureField(L("API Key"), text: $apiKeyDraft)
                                .disabled(apiCredentialsBusy)
                                .textFieldStyle(.roundedBorder)
                            Text(L("留空保留已保存的 Key；点击清除才会删除"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !apiCredentialsLoaded {
                                Button(L("读取已保存的 Key")) {
                                    Task { await loadAPIPreferences() }
                                }
                                .controlSize(.small)
                                .disabled(apiCredentialsBusy)
                            }
                            HStack {
                                Button(L("保存")) {
                                    Task { await saveAPIPreferences() }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                Button(L("清除")) {
                                    Task { await clearAPIPreferences() }
                                }
                                .controlSize(.small)
                                Button(L("测试连接")) {
                                    Task { await testAPIConnection() }
                                }
                                .controlSize(.small)
                                .disabled(apiTesting || apiCredentialsBusy)
                                Spacer()
                            }
                            .disabled(apiCredentialsBusy)
                            if !apiStorageMessage.isEmpty {
                                HStack {
                                    Text(apiStorageMessage).font(.caption).foregroundStyle(.secondary)
                                    if apiStorageFailed {
                                        Button(L("重试")) { Task { await loadAPIPreferences() } }
                                            .disabled(apiCredentialsBusy)
                                    }
                                }
                            }
                            if !apiTestMessage.isEmpty {
                                Text(apiTestMessage)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(L("建议选用参数量更大的模型，以便翻译、注音和创作更准确"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    SettingsGroup(title: L("MCP 接入管理"), icon: "link") {
                        Button {
                            setMCPVisible(true)
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("MCP 接入管理"))
                                        .appFont(13, weight: .medium)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(L("mcp.entry.subtitle"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 8)
                                HStack(spacing: 5) {
                                    ZStack {
                                        if mcpService.listening {
                                            Circle()
                                                .fill(Color.green.opacity(0.22))
                                                .frame(width: 12, height: 12)
                                        }
                                        Circle()
                                            .fill(mcpService.listening ? Color.green : Color.secondary.opacity(0.55))
                                            .frame(width: 7, height: 7)
                                    }
                                    .frame(width: 12, height: 12)
                                    .accessibilityHidden(true)
                                    Text(MCPManagementPresenter.status(mcpService.managementSnapshot))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Image(systemName: "chevron.right")
                                    .imageScale(.small)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .focused($mcpEntryFocused)
                        .accessibilityFocused($mcpEntryAccessible)
                        .accessibilityLabel(L("MCP 接入管理") + "，" + MCPManagementPresenter.status(mcpService.managementSnapshot))
                        .accessibilityIdentifier("mcp-settings-entry")
                    }

                    // 数据管理
                    SettingsGroup(title: L("数据管理"), icon: "externaldrive") {
                        VStack(alignment: .leading, spacing: 10) {
                            // 一键备份（v1.5：保留文件夹结构）
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("一键备份曲目库"))
                                        .appFont(13, weight: .medium)
                                    Text(L("完整备份作品、文件夹和回收站"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    backupAllSongs()
                                } label: {
                                    if isBackingUp {
                                        ProgressView()
                                            .controlSize(.small)
                                            .frame(width: 70)
                                    } else {
                                        Label(L("备份"), systemImage: "square.and.arrow.down.on.square")
                                            .font(.caption)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(isBackingUp || isRestoring)
                                Button(L("恢复备份")) { restoreLibrary() }
                                    .controlSize(.small)
                                    .disabled(isBackingUp || isRestoring || (imagineSession.run.map { $0.flight != .idle } ?? false))
                            }

                            Divider()

                            // 删除警告开关（v1.4：修复 Toggle 显示错位 — 改为 HStack 显式布局）
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("删除前显示确认弹窗"))
                                        .appFont(13, weight: .medium)
                                        .lineLimit(1)
                                    Text(L("删除歌曲、段落或灵感前先确认"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                // v1.7.5 Beta: 强制 frame 尺寸 + onAppear 强制 layout（避免 NSSwitch 首次渲染 thumb 不显示）
                                SystemSwitchToggle(isOn: $appSettings.confirmBeforeDelete)
                                    .frame(width: 38, height: 22)
                                    .fixedSize()
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    // 技能炼成（v1.7.6 Gamma：词炼成 + 曲炼成的导出入口，位置在帮助上方）

                    SettingsGroup(title: L("技能炼成"), icon: "wand.and.stars") {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                openWindow(id: "skill-export")
                            } label: {
                                HStack {
                                    Image(systemName: "wand.and.stars")
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("技能炼成"))
                                            .appFont(13, weight: .medium)
                                        Text(L("把 Simple Melody 的歌词 Skill 导出给 AI Agent 用"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .imageScale(.small)
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 帮助
                    SettingsGroup(title: L("帮助"), icon: "questionmark.circle") {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                // v1.4: 改为打开独立 Window（自带标题栏 + cmd+W）
                                openWindow(id: "changelog")
                            } label: {
                                HStack {
                                    Image(systemName: "doc.text.magnifyingglass")
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("查看更新日志"))
                                            .appFont(13, weight: .medium)
                                        Text(L("查看每个版本的更新内容"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .imageScale(.small)
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            // v1.7.5 Beta: 使用指南（与更新日志同格式，按语言适配）
                            Button {
                                openWindow(id: "usage")
                            } label: {
                                HStack {
                                    Image(systemName: "book.pages")
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("使用指南"))
                                            .appFont(13, weight: .medium)
                                        Text(L("软件介绍 + 各功能使用说明（随界面语言切换）"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .imageScale(.small)
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 歌词预览小字
                    SettingsGroup(title: L("歌词预览"), icon: "text.viewfinder") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("预览段落小字"))
                                .appFont(13, weight: .medium)
                            Text(L("预览段落小字说明"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("", selection: $appSettings.previewCaptionSource) {
                                Text(L("笔记")).tag(PreviewCaptionSource.notes)
                                Text(L("译文")).tag(PreviewCaptionSource.translation)
                                Text(L("注音")).tag(PreviewCaptionSource.ruby)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }

                    // 下载链接（v1.7.7 Beta：在版本信息上方；v1.8.0：检查更新 + 启动自检）
                    downloadLinkSection

                    // ====== 底部固定"关于"栏目（永远最底） ======
                    aboutSection

                    Spacer(minLength: 8)
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(NSColor.windowBackgroundColor))
        .onAppear { loadCachedAPIPreferences() }
    }

    @MainActor
    private func loadCachedAPIPreferences() {
        let cached = apiKeyStore.cachedConnection()
        let saved = cached ?? apiKeyStore.preferences()
        apiBaseURL = saved.baseURL; apiModelName = saved.modelName; apiKeyDraft = saved.apiKey
        apiCredentialsLoaded = cached != nil
    }

    @MainActor
    private func loadAPIPreferences() async {
        guard !apiCredentialsBusy else { return }
        apiCredentialsBusy = true
        apiCredentialsLoaded = false
        defer { apiCredentialsBusy = false }
        do {
            let saved = try await apiKeyStore.loadAsync()
            guard !Task.isCancelled else { return }
            apiKeyDraft = saved.apiKey
            apiCredentialsLoaded = true
            apiStorageMessage = ""; apiStorageFailed = false
        } catch {
            apiStorageMessage = L("钥匙串操作失败，请重试")
            apiStorageFailed = true
        }
    }

    @MainActor
    private func saveAPIPreferences() async {
        guard !apiCredentialsBusy else { return }
        apiCredentialsBusy = true
        let connection = LLMConnection(baseURL: apiBaseURL, modelName: apiModelName, apiKey: apiKeyDraft)
        defer { apiCredentialsBusy = false }
        do {
            if connection.apiKey.isEmpty {
                apiKeyStore.savePreferences(baseURL: connection.baseURL, modelName: connection.modelName)
                apiStorageMessage = L("保存成功")
            } else {
                try await apiKeyStore.saveAsync(connection)
                apiCredentialsLoaded = true
                apiStorageMessage = L("已保存到系统钥匙串")
            }
            apiStorageFailed = false
        } catch {
            apiStorageMessage = L("钥匙串操作失败，请重试"); apiStorageFailed = false
        }
    }

    @MainActor
    private func clearAPIPreferences() async {
        guard !apiCredentialsBusy else { return }
        apiCredentialsBusy = true
        defer { apiCredentialsBusy = false }
        do {
            try await apiKeyStore.clearAsync()
            apiCredentialsLoaded = true
            apiBaseURL = ""; apiModelName = ""; apiKeyDraft = ""; apiTestMessage = ""
            apiStorageMessage = ""; apiStorageFailed = false
        } catch {
            apiStorageMessage = L("钥匙串操作失败，请重试"); apiStorageFailed = false
        }
    }

    @MainActor
    private func testAPIConnection() async {
        guard !apiTesting, !apiCredentialsBusy else { return }
        apiTesting = true
        defer { apiTesting = false }
        if apiKeyDraft.isEmpty {
            await loadAPIPreferences()
            guard apiCredentialsLoaded else { return }
        }
        let connection = LLMConnection(baseURL: apiBaseURL, modelName: apiModelName, apiKey: apiKeyDraft)
        guard ImagineAPI.chatRequest(connection: connection, system: "ping", user: "ping") != nil else {
            apiTestMessage = L("请先填写供应商网址和 API Key")
            return
        }
        apiTestMessage = L("正在测试连接")
        let outcome = await ImagineAPI.checkLive(connection)
        apiTestMessage = outcome == .success ? L("连接成功") : L("连接失败")
    }

    /// 跟随系统时选中「跟随系统」，而不是它此刻解析出的那种语言。
    private var languageSelection: Binding<String> {
        Binding(
            get: {
                loc.followsSystem ? LanguagePreference.followSystemToken : loc.language.rawValue
            },
            set: { raw in
                if raw == LanguagePreference.followSystemToken {
                    loc.setFollowSystem()
                } else if let lang = AppLanguage(rawValue: raw) {
                    loc.setLanguage(lang)
                }
            }
        )
    }


    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "gearshape.fill")
                .appFont(18, weight: .medium)
                .foregroundStyle(.tint)
            Text(L("设置"))
                .appFont(16, weight: .semibold)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.regularMaterial)
        // v1.7.3 Delta: 设置面板内也应用 ThemeManager（之前只在主视图加，这里也加确保设置本身跟随系统设置）
        .preferredColorScheme(themeManager.preferredColorScheme)
    }

    // MARK: 下载链接（v1.7.7 Beta：在版本信息上方；v1.8.0：检查更新 + 启动自检）

    /// 下载、检查更新、启动时检查放在同一个二级菜单里，不再占一级分组。
    private var downloadLinkSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                Button {
                    if let url = URL(string: AppReleaseMath.downloadPageURL) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(L("下载链接"), systemImage: "arrow.up.right.square")
                }
                Button {
                    updateChecker.checkFromSettings()
                } label: {
                    Label(L("检查版本更新"), systemImage: "arrow.clockwise")
                }
                .disabled(updateChecker.isChecking)
                Toggle(L("启动时检查更新"), isOn: $appSettings.autoCheckUpdates)
            } label: {
                HStack {
                    Image(systemName: "arrow.down.app.fill")
                        .foregroundStyle(.tint)
                    Text(L("下载链接"))
                        .appFont(13, weight: .medium)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            if !updateChecker.statusText.isEmpty {
                Text(updateChecker.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 关于栏目（永远最底，固定位置）

    private var aboutSection: some View {
        VStack(spacing: 10) {
            // Logo + 名字（v1.7.7 Beta：优先用 logo_monogram assetset，失败兜底仍用 music.note 符号）
            HStack(spacing: 12) {
                Image(nsImage: NSImage(named: "logo_monogram")
                      ?? NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)!)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40, height: 40)
                    .shadow(color: .accentColor.opacity(0.2), radius: 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Simple Melody")
                        .appFont(16, weight: .bold, design: .rounded)
                    Text("\(currentVersion) · \(L("Apple Silicon 原生"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            // 详细信息
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("版本"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(currentVersion)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                }
                HStack {
                    Text(L("开发者"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(developerName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("vlantech@126.com")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Text(L("平台"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("macOS 14+ · Apple Silicon")
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
                HStack {
                    Text(L("界面语言"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(loc.language.displayName)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }

            // 版权
            Text("© 2026 Simple Melody · \(developerName)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.accentColor.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.accentColor.opacity(0.15), lineWidth: 1)
        )
    }

    // MARK: - 操作

    /// 一键备份所有歌曲（v1.5：保留文件夹层级）
    private func backupAllSongs() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = L("选择这里")
        panel.message = L("选择保存备份的文件夹")
        panel.title = L("备份曲目库")

        panel.begin { response in
            guard response == .OK, let folderURL = panel.url else { return }
            NSApp.keyWindow?.makeFirstResponder(nil)
            isBackingUp = true

            let snapshot: SongExporter.LibrarySnapshot
            do {
                // 读取关系与渲染文本都在模型所属执行环境完成。
                snapshot = try fetchBackupSnapshot()
            } catch {
                isBackingUp = false
                let alert = NSAlert()
                alert.messageText = L("备份部分失败")
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
                alert.addButton(withTitle: L("确定"))
                alert.runModal()
                return
            }
            let scopedAccess = folderURL.startAccessingSecurityScopedResource()
            DispatchQueue.global(qos: .userInitiated).async {
                let result = SongExporter.backupLibrary(snapshot, to: folderURL)
                DispatchQueue.main.async {
                    if scopedAccess { folderURL.stopAccessingSecurityScopedResource() }
                    isBackingUp = false
                    let alert = NSAlert()
                    if result.isComplete {
                        alert.messageText = L("备份完成")
                        alert.informativeText = L("成功备份 %d 首歌曲到\n%@").localized(
                            with: result.archivedSongCount ?? result.success, result.directoryURL?.path ?? folderURL.path
                        )
                        alert.alertStyle = .informational
                    } else {
                        alert.messageText = L("备份部分失败")
                        let details = result.failures.map { "\($0.relativePath): \($0.message)" }.joined(separator: "\n")
                        alert.informativeText = L("成功 %d 首，失败 %d 首").localized(with: result.success, result.failedSongCount)
                            + "\n\n" + details
                        alert.alertStyle = .warning
                    }
                    alert.addButton(withTitle: L("确定"))
                    alert.runModal()
                }
            }
        }
    }

    @MainActor
    private func restoreLibrary() {
        guard !MCPWork.shared.isLocked else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = L("恢复备份")
        panel.message = L("选择完整备份中的 library.smelody-backup.json")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            isRestoring = true
            let scoped = url.startAccessingSecurityScopedResource()
            Task { @MainActor in
                defer {
                    isRestoring = false
                    if scoped { url.stopAccessingSecurityScopedResource() }
                }
                do {
                    let archive = try await Task.detached(priority: .userInitiated) {
                        try LibraryArchive.decode(Data(contentsOf: url))
                    }.value
                    guard !Task.isCancelled, !MCPWork.shared.isLocked else { return }
                    let confirm = NSAlert()
                    confirm.messageText = L("恢复曲目库")
                    confirm.informativeText = L("将恢复 %d 首歌曲并替换当前曲库。替换前会自动保存当前曲库的完整副本。").localized(with: archive.songs.count)
                    confirm.alertStyle = .warning
                    confirm.addButton(withTitle: L("取消"))
                    confirm.addButton(withTitle: L("恢复"))
                    guard confirm.runModal() == .alertSecondButtonReturn else { return }
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                               appropriateFor: nil, create: true)
                    let result = try archive.restore(in: modelContext,
                        safetyDirectory: support.appendingPathComponent("SimpleMelody/RestoreSafety", isDirectory: true),
                        beforeReplacing: { NotificationCenter.default.post(name: .libraryWillRestore, object: nil) })
                    NotificationCenter.default.post(name: .libraryRestored, object: UUID())
                    let alert = NSAlert()
                    alert.messageText = L("恢复完成")
                    alert.informativeText = L("已恢复 %d 首歌曲。恢复前的曲库副本：\n%@").localized(with: result.songs, result.safetyURL.path)
                    alert.addButton(withTitle: L("确定")); alert.runModal()
                } catch {
                    let alert = NSAlert()
                    alert.messageText = L("恢复失败")
                    alert.informativeText = error.localizedDescription
                    alert.addButton(withTitle: L("确定")); alert.runModal()
                }
            }
        }
    }

    /// fetch 失败必须向上报告，不能把读取失败当作空曲库备份成功。
    @MainActor
    private func fetchBackupSnapshot() throws -> SongExporter.LibrarySnapshot {
        let songsDescriptor = FetchDescriptor<Song>(sortBy: [SortDescriptor(\.sortOrder)])
        let allSongs = try modelContext.fetch(songsDescriptor)
        let foldersDescriptor = FetchDescriptor<SongFolder>(sortBy: [SortDescriptor(\.sortOrder)])
        let allFolders = try modelContext.fetch(foldersDescriptor)
        return try SongExporter.captureLibrarySnapshot(songs: allSongs, folders: allFolders)
    }
}

// MARK: - 设置分组

struct SettingsGroup<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                Text(title)
                    .appFont(12, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            content()
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(NSColor.controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.secondary.opacity(0.1), lineWidth: 1)
                )
        }
    }
}

extension AppTheme {
    var displayName: String {
        switch self {
        case .system: return L("跟随系统")
        case .light: return L("浅色")
        case .dark: return L("深色")
        }
    }
}

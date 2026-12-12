import AppKit
import SwiftUI
import XCTest

final class MCPManagementUITests: XCTestCase {
    @MainActor
    func testKnownPlatformAndCustomClientsUseAppropriateLabelsAndIcons() {
        let provider = MCPPlatformIconProvider()
        let custom = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "My Custom Studio", "version": "0.9.1"])
        XCTAssertNil(provider.icon(for: custom))
        XCTAssertEqual(custom.displayLabelWithVersion, "My Custom Studio 0.9.1")
        XCTAssertEqual(MCPClientTextBadge.abbreviatedText(for: "My Custom Studio"), "MC")
        XCTAssertEqual(MCPClientTextBadge.abbreviatedText(for: "IndieEditor"), "IE")
        XCTAssertEqual(MCPClientTextBadge.abbreviatedText(for: "CustomIDE"), "CI")
        XCTAssertEqual(MCPClientTextBadge.abbreviatedText(for: "旋律工坊"), "旋")
        XCTAssertEqual(MCPClientTextBadge.formattedVersion("0.9.1"), "v0.9.1")
        XCTAssertEqual(MCPClientTextBadge.formattedVersion("v2.38.0"), "v2.38.0")
        XCTAssertNil(MCPClientTextBadge.formattedVersion("  "))

        for platform in [MCPKnownPlatform.antigravity, .vscodeCopilot, .cursor, .jetBrains, .codex, .dsh] {
            XCTAssertNotNil(MCPPlatformIconProvider.fallbackAssetName(for: platform))
        }
        let known = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "Antigravity IDE", "version": "2.38.0"])
        XCTAssertEqual(known.platform, .antigravity)
        XCTAssertEqual(known.displayLabelWithVersion, "Antigravity IDE 2.38.0")
    }

    @MainActor
    func testStatusAndGuideUseSharedLocalAccessInAllLanguages() {
        let localization = LocalizationManager.shared
        let previous = localization.language
        let followedSystem = localization.followsSystem
        defer {
            if followedSystem { localization.setFollowSystem() }
            else { localization.setLanguage(previous) }
        }
        let forbiddenEngineeringTerms = [
            "已实测", "已實測", "待实机验收", "待實機驗收", "预留适配", "預留適配", "待验收", "待驗收",
            "Awaiting local verification"
        ]
        for language in AppLanguage.allCases {
            localization.setLanguage(language)
            let messages = [
                MCPManagementPresenter.status(.init()),
                MCPManagementPresenter.status(.init(enabled: true)),
                MCPManagementPresenter.status(.init(enabled: true, listening: true))
            ]
            XCTAssertEqual(Set(messages).count, 3)
            XCTAssertFalse(messages.contains { $0.hasPrefix("mcp.") })
            let guideTitle = L("mcp.open.guide_title")
            XCTAssertFalse(guideTitle.hasPrefix("mcp."), "Missing guide title in \(language)")

            let guide = UsageGuideContent.sections(for: language).map(\.bodyMarkdown).joined(separator: "\n")
            for token in ["MCP_CONNECT.md", "workflow_get", "MCP stdio", "API"] {
                XCTAssertTrue(guide.contains(token), "\(language) missing \(token)")
            }
            for forbidden in forbiddenEngineeringTerms {
                XCTAssertFalse(guide.contains(forbidden), "\(language) guide contains forbidden term: \(forbidden)")
            }
        }
    }

    func testSemanticMCPTranslationsCoverSixLanguagesWithMatchingPlaceholders() {
        let pattern = try! NSRegularExpression(pattern: "%(?:@|d)")
        let translations = LocalizationManager.mcpSemanticTranslations
        XCTAssertNotNil(translations["mcp.open.policy_summary"])
        XCTAssertNotNil(translations["mcp.open.guide_title"])
        XCTAssertNotNil(translations["mcp.open.no_clients_hint"])
        XCTAssertNotNil(translations["mcp.open.copy_code"])
        let forbiddenEngineeringTerms = ["已实测", "已實測", "待实机验收", "待實機驗收", "预留适配", "預留適配", "待验收"]
        for (key, values) in translations {
            XCTAssertEqual(values.count, 6, key)
            XCTAssertTrue(values.allSatisfy { !$0.isEmpty }, key)
            for value in values {
                for forbidden in forbiddenEngineeringTerms {
                    XCTAssertFalse(value.contains(forbidden), "Translation \(key) contains forbidden term \(forbidden)")
                }
            }
            let placeholders = values.map { value in
                pattern.matches(in: value, range: NSRange(value.startIndex..., in: value))
                    .compactMap { Range($0.range, in: value).map { String(value[$0]) } }.sorted()
            }
            XCTAssertTrue(placeholders.allSatisfy { $0 == placeholders.first }, key)
        }
    }

    func testProminentButtonStyleContrastMeetsWCAGAcrossSchemesStatesAndAccents() {
        let accents: [(String, MCPSRGBColor)] = [
            ("HostLight", MCPProminentButtonPalette.systemAccentSRGB(for: .light)),
            ("HostDark", MCPProminentButtonPalette.systemAccentSRGB(for: .dark)),
            ("Lime(#B5D65A)", MCPSRGBColor(r: 181.0 / 255.0, g: 214.0 / 255.0, b: 90.0 / 255.0)),
            ("AppleBlue(#007AFF)", MCPSRGBColor(r: 0.0, g: 122.0 / 255.0, b: 1.0)),
            ("AppleBlueDark(#0A84FF)", MCPSRGBColor(r: 10.0 / 255.0, g: 132.0 / 255.0, b: 1.0)),
            ("Purple(#AF52DE)", MCPSRGBColor(r: 175.0 / 255.0, g: 82.0 / 255.0, b: 222.0 / 255.0)),
            ("Red(#FF3B30)", MCPSRGBColor(r: 1.0, g: 59.0 / 255.0, b: 48.0 / 255.0)),
            ("Orange(#FF9500)", MCPSRGBColor(r: 1.0, g: 149.0 / 255.0, b: 0.0)),
            ("Yellow(#FFCC00)", MCPSRGBColor(r: 1.0, g: 204.0 / 255.0, b: 0.0)),
            ("Green(#28CD41)", MCPSRGBColor(r: 40.0 / 255.0, g: 205.0 / 255.0, b: 65.0 / 255.0)),
            ("Graphite(#8E8E93)", MCPSRGBColor(r: 142.0 / 255.0, g: 142.0 / 255.0, b: 147.0 / 255.0))
        ]
        for (name, accent) in accents {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                for inactive in [false, true] {
                    for pressed in [false, true] {
                        let enabled = MCPProminentButtonPalette.resolve(
                            accentSRGB: accent,
                            colorScheme: scheme,
                            isEnabled: true,
                            isPressed: pressed,
                            isInactive: inactive
                        )
                        let approval = MCPProminentButtonPalette.resolve(
                            accentSRGB: accent, colorScheme: scheme, isEnabled: true,
                            isPressed: pressed, isInactive: inactive, minimumContrast: 8
                        )
                        XCTAssertGreaterThanOrEqual(approval.contrastRatio, 8)
                        XCTAssertGreaterThanOrEqual(
                            enabled.contrastRatio, 4.5,
                            "Enabled contrast failed WCAG 4.5:1 for \(name) scheme=\(scheme) inactive=\(inactive) pressed=\(pressed): \(enabled.contrastRatio)"
                        )
                        XCTAssertGreaterThanOrEqual(
                            enabled.contrastRatio, MCPProminentButtonPalette.minimumEnabledContrast,
                            "Enabled contrast below target 5.5:1 for \(name) scheme=\(scheme) inactive=\(inactive) pressed=\(pressed)"
                        )
                    }
                }
                let disabled = MCPProminentButtonPalette.resolve(
                    accentSRGB: accent,
                    colorScheme: scheme,
                    isEnabled: false,
                    isPressed: false,
                    isInactive: false
                )
                XCTAssertGreaterThanOrEqual(disabled.contrastRatio, 4.5, "Disabled contrast below 4.5:1 for \(scheme)")
            }
        }
    }

    func testNeutralSecondaryButtonPaletteIsLightInLightModeAndMeetsHighContrastInAllStates() {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for inactive in [false, true] {
                for pressed in [false, true] {
                    let colors = MCPProminentButtonPalette.resolveNeutral(
                        colorScheme: scheme,
                        isEnabled: true,
                        isPressed: pressed,
                        isInactive: inactive,
                        minimumContrast: 8.0
                    )
                    XCTAssertGreaterThanOrEqual(
                        colors.contrastRatio, 8.0,
                        "Neutral button contrast below 8:1 for scheme=\(scheme) inactive=\(inactive) pressed=\(pressed): \(colors.contrastRatio)"
                    )
                    if scheme == .light {
                        // 浅色模式次要按钮必须是清透浅色底 + 深炭黑字，绝不回归为沉重黑块
                        XCTAssertGreaterThan(
                            colors.background.relativeLuminance, 0.70,
                            "Light mode secondary button background must remain light, got L=\(colors.background.relativeLuminance)"
                        )
                        XCTAssertLessThan(colors.foreground.relativeLuminance, 0.05)
                    } else {
                        XCTAssertLessThan(colors.background.relativeLuminance, 0.12)
                        XCTAssertGreaterThan(colors.foreground.relativeLuminance, 0.80)
                    }
                }
            }
            let disabled = MCPProminentButtonPalette.resolveNeutral(
                colorScheme: scheme,
                isEnabled: false,
                isPressed: false,
                isInactive: false
            )
            XCTAssertGreaterThanOrEqual(disabled.contrastRatio, 4.5, "Disabled neutral contrast below 4.5:1 for \(scheme)")
        }
    }

    func testMarkdownParserStructuresBundledConnectGuideWithoutRawFences() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let guideURL = root.appendingPathComponent("SimpleMelody/Resources/MCP_CONNECT.md")
        let markdown = try String(contentsOf: guideURL, encoding: .utf8)
        let blocks = MCPMarkdownParser.parse(markdown)

        XCTAssertTrue(blocks.contains { if case .heading(1, _) = $0 { return true }; return false })
        XCTAssertTrue(blocks.contains { if case .heading(2, _) = $0 { return true }; return false })
        XCTAssertTrue(blocks.contains { if case .heading(3, _) = $0 { return true }; return false })
        XCTAssertTrue(blocks.contains { if case .divider = $0 { return true }; return false })
        XCTAssertTrue(blocks.contains { if case .quote = $0 { return true }; return false })

        let codeBlocks = blocks.compactMap { block -> (String?, String)? in
            if case .codeBlock(let lang, let code) = block { return (lang, code) }
            return nil
        }
        XCTAssertGreaterThanOrEqual(codeBlocks.count, 4, "Connect guide should include mcpServers, VS Code servers, --client, and bash code blocks")
        XCTAssertTrue(codeBlocks.contains { $0.0?.lowercased() == "json" && $0.1.contains("\"mcpServers\"") })
        XCTAssertTrue(codeBlocks.contains { $0.0?.lowercased() == "json" && $0.1.contains("\"servers\"") && $0.1.contains("\"stdio\"") })
        XCTAssertTrue(codeBlocks.contains { $0.0?.lowercased() == "bash" && $0.1.contains("--guide") })
        XCTAssertTrue(markdown.contains(".vscode/mcp.json"))

        for block in blocks {
            if case .paragraph(let text) = block {
                XCTAssertFalse(text.contains("```"), "Raw markdown fence leaked into paragraph: \(text)")
            }
        }
    }

    @MainActor
    func testApprovalPresenterDeduplicatesActionsHidesUUIDsAndFormatsPathTransition() {
        let client = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "Antigravity IDE", "version": "2.38.0"])
        let workUUID = UUID().uuidString
        let summary = MCPPendingApprovalSummary(
            id: UUID(),
            source: client,
            verifiedScope: .library,
            actions: [.rollbackWork, .rollbackWork],
            targets: [
                MCPApprovalTargetSummary(
                    action: .rollbackWork,
                    kind: .workRound,
                    savedLabel: workUUID,
                    savedPath: nil,
                    draftLabel: nil,
                    draftPath: nil,
                    itemCount: 1
                ),
                MCPApprovalTargetSummary(
                    action: .rollbackWork,
                    kind: .song,
                    savedLabel: "Ocean Dawn",
                    savedPath: "/Trash",
                    draftLabel: "Ocean Dawn",
                    draftPath: "/Authorized Folder",
                    itemCount: 1
                )
            ],
            effect: .immediateAfterApproval,
            settingsChange: nil,
            untrustedReason: nil,
            expiresAt: Date().addingTimeInterval(120)
        )

        let title = MCPApprovalTargetPresenter.deduplicatedActionTitle(for: summary)
        XCTAssertEqual(title, L("申请回滚工作轮"))
        XCTAssertFalse(title.contains("·"), "Duplicate rollback action should be deduplicated into one title")

        let items = MCPApprovalTargetPresenter.displayItems(for: summary.targets)
        XCTAssertEqual(items.count, 1, "Machine workRound UUID placeholder must be hidden")
        XCTAssertEqual(items[0].title, "Ocean Dawn")
        XCTAssertNil(items[0].subtitle)
        XCTAssertEqual(items[0].pathTransition?.from, "/Trash")
        XCTAssertEqual(items[0].pathTransition?.to, "/Authorized Folder")
        XCTAssertFalse(items[0].title.contains(workUUID))
    }

    @MainActor
    func testDraftMovesKeepSavedPathVisibleWithAndWithoutFinalDestination() {
        let trash = "/\(L("回收站"))"
        let targets: [MCPApprovalTargetSummary] = [
            .init(action: .trashSongs, kind: .song, savedLabel: "Same title", savedPath: "/Album A",
                  draftLabel: "Same title", draftPath: "/Editing", itemCount: 1, destinationPath: trash),
            .init(action: .trashSongs, kind: .song, savedLabel: "Same title", savedPath: "/Album B",
                  draftLabel: "Same title", draftPath: "/Editing", itemCount: 1, destinationPath: trash),
            .init(action: .disbandFolders, kind: .song, savedLabel: "Same title", savedPath: "/Album B",
                  draftLabel: "Same title", draftPath: "/Editing", itemCount: 1, destinationPath: "/Parent"),
            .init(action: .trashFolderContents, kind: .folder, savedLabel: "Album", savedPath: "/Old/Album",
                  draftLabel: "Album", draftPath: "/Editing/Album", itemCount: 1)
        ]
        let paths = MCPApprovalTargetPresenter.displayItems(for: targets).map(\.pathChange)
        XCTAssertEqual(paths, [
            .init(saved: "/Album A", draft: "/Editing", destination: trash),
            .init(saved: "/Album B", draft: "/Editing", destination: trash),
            .init(saved: "/Album B", draft: "/Editing", destination: "/Parent"),
            .init(saved: "/Old/Album", draft: "/Editing/Album", destination: nil)
        ])
    }

    @MainActor
    func testBatchTrashApprovalExposesAllSevenAndTenTargetsWithoutTruncation() {
        let client = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "Cursor", "version": "1.0"])
        for count in [6, 7, 10] {
            let targets = (1...count).map { index in
                MCPApprovalTargetSummary(
                    action: .trashSongs,
                    kind: .song,
                    savedLabel: "Batch Song \(index)",
                    savedPath: "/Album",
                    draftLabel: "Batch Song \(index)",
                    draftPath: "/Album",
                    itemCount: 1,
                    destinationPath: "/\(L("回收站"))",
                    detailLines: ["2 段 · 1 条灵感"],
                    actionLabel: L("mcp.approval.item.trash_song")
                )
            }
            let summary = MCPPendingApprovalSummary(
                id: UUID(),
                source: client,
                verifiedScope: .library,
                verifiedScopeLabel: L("mcp.open.scope_library"),
                actions: [.trashSongs],
                targets: targets,
                effect: .stagedUntilCommit,
                settingsChange: nil,
                untrustedReason: "Clean up drafts",
                expiresAt: Date().addingTimeInterval(120)
            )

            let items = MCPApprovalTargetPresenter.displayItems(for: summary.targets)
            XCTAssertEqual(items.count, count, "Must never silently truncate batch of \(count) songs")
            XCTAssertEqual(items.first?.title, "Batch Song 1")
            XCTAssertEqual(items.last?.title, "Batch Song \(count)")
            if count >= 7 {
                XCTAssertEqual(items[6].title, "Batch Song 7")
            }
            XCTAssertTrue(items.allSatisfy { $0.pathTransition?.from == "/Album" && $0.pathTransition?.to == "/\(L("回收站"))" })
            XCTAssertEqual(
                MCPApprovalTargetPresenter.targetCountText(for: items.count),
                L("mcp.approval.target_count.many").localized(with: count)
            )

            let host = NSHostingView(
                rootView: MCPApprovalCard(approval: summary) { _, _ in }
                    .appTypography(AppFontMetrics.maxScale)
                    .frame(width: 480)
            )
            host.frame = NSRect(x: 0, y: 0, width: 480, height: 520)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.height, 0)
        }
    }

    @MainActor
    func testFolderDisbandAndTrashFolderContentsAreClearlyDistinguishedForIdenticalFolderAndSong() {
        let client = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "Antigravity IDE", "version": "2.38.0"])

        let disbandSummary = MCPPendingApprovalSummary(
            id: UUID(),
            source: client,
            verifiedScope: .library,
            verifiedScopeLabel: L("mcp.open.scope_library"),
            actions: [.disbandFolders],
            targets: [
                MCPApprovalTargetSummary(
                    action: .disbandFolders,
                    kind: .folder,
                    savedLabel: "Draft Album",
                    savedPath: "/Draft Album",
                    draftLabel: "Draft Album",
                    draftPath: "/Draft Album",
                    itemCount: 1,
                    destinationPath: "/",
                    detailLines: [L("移至目的地 %@").localized(with: "/")],
                    actionLabel: L("解散文件夹")
                ),
                MCPApprovalTargetSummary(
                    action: .disbandFolders,
                    kind: .song,
                    savedLabel: "Night Train",
                    savedPath: "/Draft Album",
                    draftLabel: "Night Train",
                    draftPath: "/Draft Album",
                    itemCount: 1,
                    destinationPath: "/",
                    detailLines: ["2 段 · 0 条灵感"],
                    actionLabel: L("mcp.approval.item.move_to_parent")
                )
            ],
            effect: .stagedUntilCommit,
            settingsChange: nil,
            untrustedReason: nil,
            expiresAt: Date().addingTimeInterval(120)
        )

        let trashFolderSummary = MCPPendingApprovalSummary(
            id: UUID(),
            source: client,
            verifiedScope: .library,
            verifiedScopeLabel: L("mcp.open.scope_library"),
            actions: [.trashFolderContents],
            targets: [
                MCPApprovalTargetSummary(
                    action: .trashFolderContents,
                    kind: .folder,
                    savedLabel: "Draft Album",
                    savedPath: "/Draft Album",
                    draftLabel: "Draft Album",
                    draftPath: "/Draft Album",
                    itemCount: 1,
                    destinationPath: nil,
                    detailLines: [L("删除文件夹 %d · 移入回收站歌曲 %d").localized(with: 1, 1)],
                    actionLabel: L("删除文件夹并移内容入回收站")
                ),
                MCPApprovalTargetSummary(
                    action: .trashFolderContents,
                    kind: .song,
                    savedLabel: "Night Train",
                    savedPath: "/Draft Album",
                    draftLabel: "Night Train",
                    draftPath: "/Draft Album",
                    itemCount: 1,
                    destinationPath: "/\(L("回收站"))",
                    detailLines: ["2 段 · 0 条灵感"],
                    actionLabel: L("mcp.approval.item.trash_song")
                )
            ],
            effect: .stagedUntilCommit,
            settingsChange: nil,
            untrustedReason: nil,
            expiresAt: Date().addingTimeInterval(120)
        )

        let disbandTitle = MCPApprovalTargetPresenter.deduplicatedActionTitle(for: disbandSummary)
        let trashTitle = MCPApprovalTargetPresenter.deduplicatedActionTitle(for: trashFolderSummary)
        XCTAssertNotEqual(disbandTitle, trashTitle, "Disband and trash-folder-contents must have distinct approval titles")

        let disbandConsequence = MCPApprovalTargetPresenter.consequenceSummary(for: disbandSummary)
        let trashConsequence = MCPApprovalTargetPresenter.consequenceSummary(for: trashFolderSummary)
        XCTAssertNotNil(disbandConsequence)
        XCTAssertNotNil(trashConsequence)
        XCTAssertNotEqual(disbandConsequence, trashConsequence)

        let disbandItems = MCPApprovalTargetPresenter.displayItems(for: disbandSummary.targets)
        let trashItems = MCPApprovalTargetPresenter.displayItems(for: trashFolderSummary.targets)
        XCTAssertEqual(disbandItems.count, 2)
        XCTAssertEqual(trashItems.count, 2)
        XCTAssertNotEqual(disbandItems, trashItems)
        XCTAssertEqual(disbandItems[1].pathTransition, .init(from: "/Draft Album", to: "/"))
        XCTAssertEqual(trashItems[1].pathTransition, .init(from: "/Draft Album", to: "/\(L("回收站"))"))
        XCTAssertFalse(disbandItems[1].isDestructiveDestination)
        XCTAssertTrue(trashItems[1].isDestructiveDestination)
        XCTAssertNotEqual(disbandItems[1].actionBadge, trashItems[1].actionBadge)

        // 即使调用方仅传最小字段，强类型 action 也必须区分两者
        let minimalDisband = MCPApprovalTargetPresenter.displayItems(for: [
            .init(action: .disbandFolders, kind: .song, savedLabel: "Night Train", savedPath: "/Draft Album", draftLabel: "Night Train", draftPath: "/Draft Album", itemCount: 1)
        ])
        let minimalTrash = MCPApprovalTargetPresenter.displayItems(for: [
            .init(action: .trashFolderContents, kind: .song, savedLabel: "Night Train", savedPath: "/Draft Album", draftLabel: "Night Train", draftPath: "/Draft Album", itemCount: 1)
        ])
        XCTAssertNotEqual(minimalDisband, minimalTrash)
        XCTAssertEqual(minimalTrash[0].pathTransition?.to, "/\(L("回收站"))")
    }

    @MainActor
    func testSectionsAnnotationsIdeasAndUUIDNamedSongPreserveFullDetailsAndScope() {
        let client = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "VS Code", "version": "1.99"])

        // 1. 删除单段 vs 清空全曲标题与后果明确区分，并携带具体段落明细
        let deleteOneSection = MCPPendingApprovalSummary(
            id: UUID(),
            source: client,
            verifiedScope: .songs([UUID()]),
            verifiedScopeLabel: L("mcp.open.song_count").localized(with: 1),
            actions: [.deleteSections],
            targets: [
                .init(action: .deleteSections, kind: .section, savedLabel: "Moonlight", savedPath: "/",
                      draftLabel: "Moonlight", draftPath: "/", itemCount: 1,
                      detailLines: ["移除段落 1 · 译文 1 · 笔记 0 · 注音 2", "2. 副歌"])
            ],
            effect: .stagedUntilCommit,
            settingsChange: nil,
            untrustedReason: nil,
            expiresAt: Date().addingTimeInterval(120)
        )
        let clearAllSections = MCPPendingApprovalSummary(
            id: UUID(),
            source: client,
            verifiedScope: .songs([UUID()]),
            verifiedScopeLabel: L("mcp.open.song_count").localized(with: 1),
            actions: [.clearSections],
            targets: [
                .init(action: .clearSections, kind: .section, savedLabel: "Moonlight", savedPath: "/",
                      draftLabel: "Moonlight", draftPath: "/", itemCount: 3,
                      detailLines: ["移除段落 3 · 译文 3 · 笔记 1 · 注音 4", "1. 主歌", "2. 副歌", "3. 尾声"])
            ],
            effect: .stagedUntilCommit,
            settingsChange: nil,
            untrustedReason: nil,
            expiresAt: Date().addingTimeInterval(120)
        )
        XCTAssertNotEqual(
            MCPApprovalTargetPresenter.deduplicatedActionTitle(for: deleteOneSection),
            MCPApprovalTargetPresenter.deduplicatedActionTitle(for: clearAllSections)
        )
        XCTAssertNil(MCPApprovalTargetPresenter.consequenceSummary(for: deleteOneSection))
        XCTAssertNotNil(MCPApprovalTargetPresenter.consequenceSummary(for: clearAllSections))
        XCTAssertEqual(MCPApprovalTargetPresenter.displayItems(for: clearAllSections.targets)[0].detailLines.count, 4)

        // 2. 注音与灵感删除保留具体位置、读音与预览明细
        let annotationItems = MCPApprovalTargetPresenter.displayItems(for: [
            .init(action: .deleteAnnotations, kind: .annotation, savedLabel: "Tokyo Rain", savedPath: "/JP",
                  draftLabel: "Tokyo Rain", draftPath: "/JP", itemCount: 1,
                  detailLines: ["1. 主歌", "移除注音 1", "1. 明日 → あした (ja)"])
        ])
        XCTAssertTrue(annotationItems[0].detailLines.contains("1. 明日 → あした (ja)"))

        let ideaItems = MCPApprovalTargetPresenter.displayItems(for: [
            .init(action: .deleteIdeas, kind: .idea, savedLabel: "Tokyo Rain", savedPath: "/JP",
                  draftLabel: "Tokyo Rain", draftPath: "/JP", itemCount: 1,
                  detailLines: ["移除灵感 1", "2. 旋律 · 副歌第二拍切分进鼓"])
        ])
        XCTAssertTrue(ideaItems[0].detailLines.contains("2. 旋律 · 副歌第二拍切分进鼓"))

        // 3. 真实歌曲以 UUID 命名时必须原样展示，仅按 .workRound 字段类型隐藏内部工作轮 ID
        let realUUIDSongTitle = "550E8400-E29B-41D4-A716-446655440000"
        let internalWorkID = UUID().uuidString
        let mixedItems = MCPApprovalTargetPresenter.displayItems(for: [
            .init(action: .rollbackWork, kind: .workRound, savedLabel: internalWorkID, savedPath: nil,
                  draftLabel: nil, draftPath: nil, itemCount: 1),
            .init(action: .trashSongs, kind: .song, savedLabel: realUUIDSongTitle, savedPath: "/Experiments",
                  draftLabel: realUUIDSongTitle, draftPath: "/Experiments", itemCount: 1,
                  destinationPath: "/\(L("回收站"))")
        ])
        XCTAssertEqual(mixedItems.count, 1)
        XCTAssertEqual(mixedItems[0].title, realUUIDSongTitle, "Real song titled as a UUID must never be stripped")
        XCTAssertNotEqual(mixedItems[0].title, L("申请移到回收站"))
        XCTAssertFalse(mixedItems.contains { $0.title == internalWorkID })

        // 4. 工作轮遮罩透传 verifiedScopeLabel 且卡片可在窄栏最大字号正常布局
        XCTAssertEqual(clearAllSections.verifiedScopeLabel, L("mcp.open.song_count").localized(with: 1))
        let cardHost = NSHostingView(
            rootView: MCPApprovalCard(approval: clearAllSections) { _, _ in }
                .appTypography(AppFontMetrics.maxScale)
                .frame(width: 480)
        )
        cardHost.frame = NSRect(x: 0, y: 0, width: 480, height: 520)
        cardHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(cardHost.fittingSize.height, 0)
    }

    @MainActor
    func testMarkdownGuideAndClientLabelLayoutCleanlyAtNarrowWidthAndMaxFontScale() {
        let sample = """
        # Simple Melody MCP
        ## 1. Setup
        - **Homepage**: https://github.com/VlanTech/Simple-Melody
        ```json
        {"mcpServers":{"simplemelody":{"command":"/Applications/SimpleMelody.app/Contents/Helpers/simplemelody-mcp","args":["serve"]}}}
        ```
        > Client identity is display-only.
        """
        let guideHost = NSHostingView(
            rootView: MCPMarkdownGuideView(markdown: sample)
                .appTypography(AppFontMetrics.maxScale)
                .frame(width: 480)
        )
        guideHost.frame = NSRect(x: 0, y: 0, width: 480, height: 520)
        guideHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(guideHost.fittingSize.height, 0)

        let custom = MCPClientIdentity.resolve(cliClient: nil, clientInfo: ["title": "My Custom Studio", "version": "0.9.1"])
        let labelHost = NSHostingView(
            rootView: MCPClientLabel(client: custom, subtitle: .connected("Connected"))
                .appTypography(AppFontMetrics.maxScale)
                .frame(width: 440)
        )
        labelHost.frame = NSRect(x: 0, y: 0, width: 440, height: 48)
        labelHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(labelHost.fittingSize.height, 0)
    }
}

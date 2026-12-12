#!/usr/bin/env python3
"""Profile the real views with an in-memory fixture; never launch the installed app.

Requires a macOS GUI session and Xcode. The timer measures main-run-loop delays,
not display FPS. Source instrumentation exists only in the output directory.
"""

import argparse
import hashlib
import json
from pathlib import Path
import statistics
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def panel_failures(data):
    failures = []
    if data["credentialReads"] != 0:
        failures.append("Opening settings accessed the credential vault")
    for index, check in enumerate(data["panelChecks"]):
        label = f"step {index} ({check['mode']})"
        if check["mode"] == "off":
            if check.get("columnVisibleWidth") != 0:
                failures.append(label + ": closed panel remains visible")
            continue
        if not check.get("verticalSeparator") or not check.get("separatorAtLeadingEdge"):
            failures.append(label + ": missing vertical separator at the leading edge")
        if index > 0 and check.get("intermediatePositions", 0) < 2:
            failures.append(label + ": transition has no intermediate positions")
        target_width = 480 if check["mode"] == "settings" else 320
        if not check["samples"] or any(abs(sample["width"] - target_width) > 1 for sample in check["samples"]):
            failures.append(label + ": content width changed during the animation")
    return failures


def strip_previews(source):
    out = []
    idx = 0
    marker = "\n#Preview {"
    while True:
        pos = source.find(marker, idx)
        if pos == -1:
            out.append(source[idx:])
            break
        out.append(source[idx:pos])
        brace = source.find("{", pos)
        depth = 0
        cur = brace
        while cur < len(source):
            ch = source[cur]
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    cur += 1
                    break
            cur += 1
        idx = cur
    return "".join(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", default="working", help="Git ref or working")
    parser.add_argument("--configuration", choices=["Debug", "Release"], default="Debug")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--output", required=True)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--panels-only", action="store_true", help="Check separators, panel transitions and credential reads in a synthetic window")
    modes.add_argument("--editor-drag", action="store_true", help="Drive section dragging and undo with AppKit events")
    modes.add_argument("--editor-bottom", action="store_true", help="Check the last section at the native lyrics scroll limit")
    modes.add_argument("--editor-caret", action="store_true", help="Check native focus in the metronome, lyrics, notes and translations")
    modes.add_argument("--library-drag", action="store_true", help="Drive song library moves with AppKit events")
    args = parser.parse_args()
    editor_probe = args.editor_drag or args.editor_bottom or args.editor_caret
    if args.runs < 1:
        parser.error("--runs must be positive")
    out = Path(args.output).resolve()
    out.mkdir(parents=True, exist_ok=True)
    resources = out / "resources"
    resources.mkdir(exist_ok=True)
    audio_hashes = {}
    for name in ["tick.wav", "tock.wav"]:
        data = (ROOT / "SimpleMelody/Resources" / name).read_bytes()
        (resources / name).write_bytes(data)
        audio_hashes[name] = hashlib.sha256(data).hexdigest()

    def git(*arguments):
        return subprocess.check_output(["git", *arguments], cwd=ROOT, text=True)

    def read(name):
        return (ROOT / name).read_text() if args.ref == "working" else git("show", f"{args.ref}:{name}")

    names = ([str(path.relative_to(ROOT)) for path in (ROOT / "SimpleMelody").rglob("*.swift")]
             if args.ref == "working" else git("ls-tree", "-r", "--name-only", args.ref, "SimpleMelody").splitlines())
    sources = []
    for name in sorted(names):
        if not name.endswith(".swift") or name.endswith("SimpleMelodyApp.swift"):
            continue
        source = strip_previews(read(name))
        if name.endswith("Metronome.swift"):
            for sound in ["tick", "tock"]:
                query = f'Bundle.main.url(forResource: "{sound}", withExtension: "wav")'
                if query not in source:
                    raise RuntimeError("Metronome resource lookup changed: " + sound)
                source = source.replace(query, f"ProbeAudioResources.{sound}")
            source = source.replace("p.prepareToPlay()", "ProbeMetrics.audioPreparations += 1\n            p.prepareToPlay()")
        if name.endswith(("AppSettings.swift", "LocalizationManager.swift")):
            source = source.replace("UserDefaults.standard", "ProbeDefaults.settings")
            source = source.replace("UserDefaults = .standard", "UserDefaults = ProbeDefaults.settings")
        if name.endswith("AppSettings.swift"):
            source = source.replace("defaults: UserDefaults = .standard", "defaults: UserDefaults = ProbeDefaults.settings")
        if name.endswith("ThemeManager.swift"):
            source = source.replace('@AppStorage("app.theme.choice")', '@AppStorage("app.theme.choice", store: ProbeDefaults.settings)')
        if name.endswith(("ContentView.swift", "SongEditorView.swift", "SettingsView.swift")):
            label = Path(name).stem
            source = source.replace("var body: some View {", f'var body: some View {{\n        let _ = ProbeMetrics.body("{label}")', 1)
        if name.endswith("SongUICopy.swift") and "vault: any LLMCredentialVault = SystemLLMCredentialVault()" in source:
            source = source.replace("defaults: UserDefaults = .standard", "defaults: UserDefaults = ProbeDefaults.settings")
            source = source.replace("vault: any LLMCredentialVault = SystemLLMCredentialVault()", "vault: any LLMCredentialVault = ProbeCredentialVault()")
            source += "\nprivate struct ProbeCredentialVault: LLMCredentialVault {\n    func read() throws -> String? { ProbeMetrics.credentialReads += 1; return nil }\n    func write(_ value: String) throws {}\n    func remove() throws {}\n}\n"
        if args.editor_caret and name.endswith("MetronomeView.swift"):
            for anchor, key in [('.help(L("节拍器"))', 'meterTrigger'), ('.accessibilityLabel("BPM")', 'tempoField')]:
                source = source.replace(anchor, anchor + f'.background(ProbePanelMarker(key: "{key}"))', 1)
        if name.endswith("PronunciationEditorView.swift"):
            source = source.replace("func fittedHeight(forWidth width: CGFloat) -> CGFloat {",
                                    "func fittedHeight(forWidth width: CGFloat) -> CGFloat {\n        ProbeMetrics.fits += 1")
            source = source.replace("layoutManager.ensureLayout(for: textContainer)",
                                    "ProbeMetrics.ensures += 1\n        layoutManager.ensureLayout(for: textContainer)")
            source = source.replace("    layout.ensureLayout(for: container)\n    return max(",
                                    "    ProbeMetrics.ensures += 1\n    layout.ensureLayout(for: container)\n    return max(")
            source = source.replace("func updateNSView(_ scrollView: NSScrollView, context: Context) {",
                                    "func updateNSView(_ scrollView: NSScrollView, context: Context) {\n        ProbeMetrics.updates += 1")
        if name.endswith("ContentView.swift"):
            if args.library_drag:
                source = source.replace('.onChange(of: editingSongID, initial: true) { _, nextID in',
                                        '.onChange(of: editingSongID, initial: true) { _, nextID in\n'
                                        '            ProbeMetrics.librarySelection = nextID')
            if args.panels_only or editor_probe:
                for mode in ["idea", "preview", "settings"]:
                    source = source.replace(f'.id("{mode}")', f'.id("{mode}").background(ProbePanelMarker(key: "{mode}"))')
                source = source.replace('.allowsHitTesting(rightPanelMode != .off)',
                                        '.background(ProbePanelMarker(key: "rightColumn")).allowsHitTesting(rightPanelMode != .off)')
                source = source.replace('.overlay(alignment: .leading) { Divider() }',
                                        '.overlay(alignment: .leading) { Divider().background(ProbePanelMarker(key: "separator")) }')
                source = source.replace('.frame(width: 1 / max(1, displayScale))',
                                        '.frame(width: 1 / max(1, displayScale)).background(ProbePanelMarker(key: "separator"))')
            source = source.replace("@State private var selectedSongIDs: Set<UUID> = []",
                                    "@State private var selectedSongIDs: Set<UUID> = Set(ProbeMetrics.songIDs.prefix(1))")
            source = source.replace("UpdateChecker.shared.checkOnLaunch()", "// No network in the fixture.")
            if editor_probe:
                source = source.replace('@State private var rightPanelMode: RightPanelMode = .idea',
                                        '@State private var rightPanelMode: RightPanelMode = .off')
                source = source.replace('                .id(song.id)\n',
                                        '                .id(song.id).background(ProbePanelMarker(key: "songEditor." + song.id.uuidString))\n', 1)
            source = source.replace('.navigationTitle("")', '''.navigationTitle("")
        .onReceive(NotificationCenter.default.publisher(for: ProbeMetrics.command)) { note in
            let command = note.object as? String ?? ""
            if command == "song" {
                ProbeMetrics.songIndex = (ProbeMetrics.songIndex + 1) % ProbeMetrics.songIDs.count
                let id = ProbeMetrics.songIDs[ProbeMetrics.songIndex]
                selectedSongIDs = [id]; primarySongID = id
            } else if command == "focusFirst" {
                focusBodyOnNextSectionChange = true
                activeSectionID = songs.first(where: { $0.id == editingSongID })?.orderedSections.first?.id
            } else if command == "first" || command == "last" {
                let sections = songs.first(where: { $0.id == editingSongID })?.orderedSections ?? []
                activeSectionID = command == "first" ? sections.first?.id : sections.last?.id
                ProbeMetrics.requestedSection = activeSectionID
            } else if let mode = RightPanelMode(rawValue: command) { setRightPanel(mode) }
        }''')
            if "private func panelBinding(" in source:
                source = source.replace("setRightPanel(mode)",
                                        "panelBinding(mode == .off ? visibleRightPanel : mode).wrappedValue = mode != .off")
                source = source.replace('.allowsHitTesting(visibleRightPanel != .off)',
                                        '.background(ProbePanelMarker(key: "rightColumn")).allowsHitTesting(visibleRightPanel != .off)')
            if "private func selectSongs(" in source:
                source = source.replace("selectedSongIDs = [id]; primarySongID = id", "selectSongs([id], primary: id)")
        if name.endswith("SongEditorView.swift"):
            source = source.replace('.background(Color(NSColor.textBackgroundColor))', '''.background(Color(NSColor.textBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: ProbeMetrics.command)) { note in
            let command = note.object as? String ?? ""
            if command == "metadata" { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showMetadata.toggle() } }
            if command == "notes" { withAnimation(.easeInOut(duration: 0.2)) { for section in song.sections { sectionPanels[section.id] = sectionPanels[section.id] == .notes ? SectionSidePanel.none : .notes } } }
            if command == "translation" { for section in song.sections { sectionPanels[section.id] = .translation } }
            if command == "collapse" { withAnimation(.easeInOut(duration: 0.2)) { for section in song.sections { section.isCollapsed.toggle() } } }
        }''', 1)
            if editor_probe:
                source = source.replace('let showsDelete = actionsEnabled && offsetX < 0',
                                        'let showsDelete = actionsEnabled && offsetX < 0\n'
                                        '        let _ = ProbeMetrics.recordActions(section.id, enabled: actionsEnabled, '
                                        'side: showsImagine ? 1 : showsDelete ? -1 : 0)')
                source = source.replace('        .clipped()\n        .contentShape(Rectangle())',
                                        '        .clipped()\n        .contentShape(Rectangle())\n'
                                        '        .onChange(of: isLifted, initial: true) { _, hidden in\n'
                                        '            ProbeMetrics.hiddenRows[section.id] = hidden\n'
                                        '        }')
                source = source.replace('.offset(x: line.minX, y: line.minY - line.height / 2)',
                                        '.background(ProbePanelMarker(key: "dropLine"))\n'
                                        '                        .offset(x: line.minX, y: line.minY - line.height / 2)')
                source = source.replace('.offset(x: state.cardLeading, y: state.cardTop)',
                                        '.background(ProbePanelMarker(key: "liftedCard"))\n'
                                        '                .offset(x: state.cardLeading, y: state.cardTop)')
                source = source.replace('func register(id: UUID, row: NSView, enabled: Bool) {',
                                        'func register(id: UUID, row: NSView, enabled: Bool) {\n'
                                        '        ProbeMetrics.panelViews["row." + id.uuidString] = row')
                source = source.replace('sectionReorder.viewport = view',
                                        'sectionReorder.viewport = view\n                ProbeMetrics.panelViews["dragViewport"] = view')
                source = source.replace('.id(section.id)',
                                        '.id(section.id).background(ProbePanelMarker(key: "movingRow." + section.id.uuidString))', 1)
        if name.endswith("IdeaPanelView.swift") and editor_probe:
            source = source.replace('            .padding(6)',
                                    '            .background(ProbePanelMarker(key: "ideaEditor." + idea.id.uuidString))\n'
                                    '            .padding(6)', 1)
        if name.endswith("SongSidebarView.swift") and args.library_drag:
            source = source.replace('anchors[id] = Anchor(view: view, target: target)',
                                    'anchors[id] = Anchor(view: view, target: target)\n'
                                    '        ProbeMetrics.panelViews["library." + id.uuidString] = view')
            source = source.replace('private(set) var sourceID: UUID?',
                                    'private(set) var sourceID: UUID? { didSet { ProbeMetrics.liftedSong = sourceID } }')
            source = source.replace('private(set) var presentation: Presentation?',
                                    'private(set) var presentation: Presentation? { didSet {\n'
                                    '        ProbeMetrics.songGhost = presentation?.floatingRow\n'
                                    '        ProbeMetrics.songDropIndicator = presentation?.hit?.rect\n'
                                    '    } }')
            source = source.replace('.offset(x: rect.minX - 8, y: rect.minY)',
                                    '.background(ProbePanelMarker(key: "libraryMotion." + song.id.uuidString))\n'
                                    '            .offset(x: rect.minX - 8, y: rect.minY)')
        if name.endswith(("SongEditorView.swift", "LyricsPreviewView.swift")):
            column = "editor" if name.endswith("SongEditorView.swift") else "preview"
            source = source.replace(".accessibilityHidden(true)",
                                    f'.accessibilityHidden(true).background(ProbeMarker(key: "{column}.footer", column: "{column}"))', 1)
            source = source.replace(".id(section.id)",
                                    f'.id(section.id).background(ProbeMarker(key: "{column}." + section.id.uuidString, column: "{column}"))', 1)
            source = source.replace('.contentMargins(.vertical, 0, for: .scrollContent)',
                                    f'.contentMargins(.vertical, 0, for: .scrollContent).background(ProbeMarker(key: "{column}.viewport", column: "{column}")).coordinateSpace(name: "probe.{column}")', 1)
        destination = out / "sources" / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_text(source)
        sources.append(str(destination))

    app = read("SimpleMelody/SimpleMelodyApp.swift")
    support = out / "sources" / "AppSupport.swift"
    audio_support = "enum ProbeAudioResources {\n" + "\n".join(
        f"    static let {name}: URL? = URL(fileURLWithPath: {json.dumps(str(resources / (name + '.wav')), ensure_ascii=False)})"
        for name in ["tick", "tock"]) + "\n}\n"
    support.write_text("import SwiftUI\nimport AppKit\n" + audio_support + app[app.index("struct SongCommands: Commands"):])
    # Use one current measurement harness for both historical and working sources.
    probe = (ROOT / "SimpleMelodyTests/AnimationProbe.swift").read_text()
    if "@State private var appSettings" in app:
        probe = probe.replace("@ObservedObject private var settings", "@State private var settings")
    probe_source = out / "sources" / "AnimationProbe.swift"
    probe_source.write_text(probe)
    sources.extend([str(support), str(probe_source)])
    command = ["xcrun", "swiftc", "-Onone" if args.configuration == "Debug" else "-O",
               "-parse-as-library", "-module-cache-path", str(out / "modulecache"),
               "-o", str(out / "probe"), *sources]
    with (out / "compile.log").open("w") as log:
        compiled = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    if compiled.returncode:
        print((out / "compile.log").read_text()[-8000:])
        raise SystemExit(compiled.returncode)

    runs = []
    for index in range(args.runs):
        log_path = out / f"run-{index + 1}.log"
        with log_path.open("w") as log:
            arguments = [str(out / "probe")]
            if args.panels_only:
                arguments += ["--panels-only", str(out / f"panels-{index + 1}")]
            if editor_probe:
                arguments += ["--editor-drag", str(out / f"drag-{index + 1}")]
            if args.editor_bottom:
                arguments += ["--scroll-bottom"]
            if args.editor_caret:
                arguments += ["--check-caret"]
            if args.library_drag:
                arguments += ["--library-drag", str(out / f"library-{index + 1}")]
            result = subprocess.run(arguments, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, timeout=90)
        lines = log_path.read_text().splitlines()
        if result.returncode:
            print("\n".join(lines[-15:]))
            raise SystemExit(result.returncode)
        data = json.loads(next(line for line in reversed(lines) if line.startswith("{")))
        if args.panels_only:
            data["failures"] = panel_failures(data)
        runs.append(data)
        print(f"run {index + 1}: {json.dumps(data, ensure_ascii=False, sort_keys=True)}", flush=True)
    summary = {"ref": args.ref, "baseCommit": git("rev-parse", "HEAD" if args.ref == "working" else args.ref).strip(),
               "configuration": args.configuration, "audioResourcesSHA256": audio_hashes, "runs": runs,
               "medians": {} if args.panels_only or editor_probe or args.library_drag else {key: statistics.median(run[key] for run in runs)
                           for key in ["fits", "ensures", "updates", "heartbeatP95ms", "heartbeatMaxMs"]},
               "note": "Main-run-loop timer delays in an isolated fixture, not display FPS or an attached Xcode debugger."}
    (out / "results.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")
    print("medians: " + json.dumps(summary["medians"], sort_keys=True), flush=True)
    if args.panels_only and args.ref == "working" and any(run["failures"] for run in runs):
        raise SystemExit("Panel regression checks failed; see results.json")


if __name__ == "__main__":
    main()

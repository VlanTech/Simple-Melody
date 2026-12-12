import SwiftUI

/// 主界面和浮窗共用一个时钟。关闭浮窗后可继续跟着歌词试拍，停止后回到歌曲设定。
struct MetronomeView: View {
    let controller: MetronomeController
    let timing: SongTiming
    let followCounts: (String) -> [Int]
    let save: (SongTiming, SongTiming) throws -> Bool

    @State private var presented = false
    @FocusState private var triggerFocused: Bool
    @State private var draft = MetronomeDraft(SongTiming(bpm: nil, beat: "4/4"))
    @Environment(\.isEnabled) private var isEnabled

    private var playing: Bool { controller.isRunning || controller.isFollowing }
    private var effective: SongTiming { draft.timing ?? timing }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                // 让浮窗关闭时焦点回到入口，避免系统改选歌曲标题。
                triggerFocused = true
                presented.toggle()
            } label: {
                HStack(spacing: 7) {
                    let preview = draft != MetronomeDraft(timing)
                    Image(systemName: preview ? "headphones" : "metronome")
                        .frame(width: 16)
                        .accessibilityLabel(preview ? L("试拍") : L("节拍器"))
                    Text(effective.beat).lineLimit(1).frame(width: 38)
                    Divider().frame(height: 12)
                    Text(effective.bpm.map { "\($0) BPM" } ?? (playing ? "120 BPM" : "— BPM"))
                        .lineLimit(1).frame(width: 61)
                    Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .font(.callout.weight(.medium).monospacedDigit())
                .padding(.horizontal, 9).frame(height: 28)
                .contentShape(Rectangle())
            }
            .focusable()
            .focused($triggerFocused)
            .focusEffectDisabled(!NSApp.isFullKeyboardAccessEnabled)
            .help(L("节拍器"))
            .popover(isPresented: $presented, arrowEdge: .bottom) {
                MetronomePanel(controller: controller, original: timing, draft: $draft, save: save)
            }

            Button {
                syncPlayback()
                controller.toggle()
            } label: {
                HStack(spacing: 5) {
                    BeatLight(controller: controller)
                    Image(systemName: controller.isRunning ? "stop.fill" : "play.fill").imageScale(.small)
                    Text(controller.isRunning ? L("停止") : L("打拍"))
                }
                .padding(.horizontal, 8).frame(height: 24)
                .background((controller.isRunning ? Color.red : Color.accentColor).opacity(0.17),
                            in: RoundedRectangle(cornerRadius: 6))
            }
            .help(controller.isRunning ? L("停止节拍器") : L("启动节拍器"))
            Button {
                if controller.isFollowing {
                    controller.stopFollow()
                } else {
                    syncPlayback()
                    controller.startFollow(counts: followCounts(effective.beat))
                }
            } label: {
                Label(controller.isFollowing ? L("停止") : L("跟段"),
                      systemImage: controller.isFollowing ? "stop.fill" : "text.line.first.and.arrowtriangle.forward")
                    .imageScale(.small).padding(.horizontal, 6).frame(height: 24)
                    .contentShape(Rectangle())
            }
            .help(controller.isFollowing ? L("停止按段落打拍") : L("按段落打拍"))
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.medium))
        .fixedSize()
        .padding(.trailing, 3)
        .background(ThemeColor.mediumFill, in: RoundedRectangle(cornerRadius: 8))
        .onChange(of: timing, initial: true) { _, value in
            draft = MetronomeDraft(value)
            controller.update(bpm: value.bpm, beat: value.beat)
        }
        .onChange(of: draft) { _, value in
            if value.timing != nil { syncPlayback() }
        }
        .onChange(of: presented) { _, open in
            if !open && (!playing || draft.timing == nil) { draft = MetronomeDraft(timing) }
        }
        .onChange(of: playing) { _, active in
            if !active && !presented { draft = MetronomeDraft(timing) }
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { presented = false; controller.stopAll() }
        }
        .onDisappear { controller.stopAll() }
    }

    private func syncPlayback() {
        controller.update(bpm: effective.bpm, beat: effective.beat)
    }
}

/// 只有指示灯和浮窗拍点读取脉冲，避免每拍重算歌曲和段落。
private struct BeatLight: View {
    let controller: MetronomeController
    @State private var lit = false

    var body: some View {
        let active = controller.isRunning || controller.isFollowing
        Circle()
            .fill(Color.accentColor)
            .frame(width: 7, height: 7)
            .scaleEffect(lit && active ? 1.65 : 1)
            .opacity(lit && active ? 1 : (active ? 0.62 : 0.4))
            .animation(.easeOut(duration: 0.09), value: lit)
            .task(id: controller.pulse) {
                guard active else { return }
                lit = true
                try? await Task.sleep(for: .milliseconds(100))
                if !Task.isCancelled { lit = false }
            }
            .accessibilityHidden(true)
    }
}

private struct MetronomePanel: View {
    let controller: MetronomeController
    let original: SongTiming
    @Binding var draft: MetronomeDraft
    let save: (SongTiming, SongTiming) throws -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var taps = TapTempo()
    @State private var saveFailed = false
    @FocusState private var closeFocused: Bool

    private var playing: Bool { controller.isRunning || controller.isFollowing }
    private var speed: Int { draft.timing?.bpm ?? 120 }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(L("节拍器")).font(.title3.bold())
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.title3)
                }
                .buttonStyle(.plain).help(L("关闭")).accessibilityLabel(L("关闭"))
                .focusable()
                .focused($closeFocused)
                .focusEffectDisabled(!NSApp.isFullKeyboardAccessEnabled)
                .keyboardShortcut(.cancelAction)
            }
            BeatPattern(controller: controller)
            Divider()
            tempoEditor
            meterPicker
            ClickOptions(controller: controller)
                .font(.callout)
                .padding(10)
                .background(ThemeColor.subtleFill, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L("细分、音色与触感"))
            Divider()
            HStack(spacing: 10) {
                Button(L("保存到歌曲")) {
                    guard let value = draft.timing else { return }
                    do {
                        if try save(value, original) { dismiss() }
                        else { saveFailed = true }
                    } catch { saveFailed = true }
                }
                .disabled(draft.timing == nil || draft.timing == original)
                .alert(L("保存失败"), isPresented: $saveFailed) {}
                Button {
                    if playing {
                        controller.stopAll()
                    } else if let value = draft.timing {
                        controller.update(bpm: value.bpm, beat: value.beat)
                        controller.start()
                    }
                } label: {
                    Label(playing ? L("停止试拍") : L("开始试拍"), systemImage: playing ? "stop.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MCPProminentButtonStyle())
                .disabled(!playing && draft.timing == nil)
            }
            .controlSize(.large)
            Text(L("仅保存速度和拍号")).font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 362)
        .defaultFocus($closeFocused, true)
    }

    private var originalLabel: String {
        let speed = original.bpm.map { "\($0) BPM" } ?? "— BPM"
        let meter = original.beat.isEmpty ? "4/4" : original.beat
        return [L("歌曲设定"), speed, meter].joined(separator: "  ·  ")
    }

    private var tempoEditor: some View {
        VStack(spacing: 8) {
            HStack {
                step(-1)
                Spacer()
                TextField("120", text: $draft.tempo)
                    .textFieldStyle(.plain)
                    .font(.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit())
                    .multilineTextAlignment(.center)
                    .frame(width: 100)
                    .accessibilityLabel("BPM")
                    .onSubmit { if draft.timing != nil { draft.tempo = draft.timing?.bpm.map(String.init) ?? "" } }
                Text("BPM").font(.headline).foregroundStyle(.secondary)
                Spacer()
                step(1)
            }
            Group {
                if draft.timing == nil {
                    Text("20 – 300 BPM").foregroundStyle(.red)
                } else if draft.timing?.bpm == nil {
                    Text(L("未设速度，按 120 BPM 试拍")).foregroundStyle(.secondary)
                } else {
                    Text(originalLabel).foregroundStyle(.secondary)
                }
            }
            .font(.caption.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.85)
            HStack {
                Button {
                    if let value = taps.tap(at: ProcessInfo.processInfo.systemUptime) {
                        draft.tempo = String(value)
                    }
                } label: {
                    Label(L("Tap 测速"), systemImage: "hand.tap").frame(maxWidth: .infinity)
                }
                Button {
                    taps = TapTempo()
                    draft = MetronomeDraft(original)
                } label: {
                    Text(L("用歌曲设定")).frame(maxWidth: .infinity)
                }
            }
            .controlSize(.large)
        }
    }

    private func step(_ delta: Int) -> some View {
        Button {
            draft.step(delta)
            taps = TapTempo()
        } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.headline).frame(width: 24, height: 25)
        }
        .buttonRepeatBehavior(.enabled)
        .disabled(delta > 0 ? speed >= 300 : speed <= 20)
        .accessibilityLabel(delta > 0 ? "+1 BPM" : "−1 BPM")
    }

    private var meterPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("拍号")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(BeatPreset.standard.prefix(4)) { preset in
                    Button {
                        draft.meter = preset.rawValue
                    } label: {
                        Text(preset.rawValue).monospacedDigit().frame(maxWidth: .infinity, minHeight: 26)
                            .background(draft.meter == preset.rawValue ? Color.accentColor.opacity(0.26) : ThemeColor.mediumFill,
                                        in: Capsule())
                            .overlay(Capsule().stroke(Color.accentColor, lineWidth: draft.meter == preset.rawValue ? 1 : 0))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(draft.meter == preset.rawValue ? .isSelected : [])
                }
                Menu {
                    ForEach(BeatPreset.standard.dropFirst(4)) { preset in
                        Button(preset.rawValue) { draft.meter = preset.rawValue }
                    }
                    Divider()
                    ForEach([2, 4, 8, 16], id: \.self) { bottom in
                        Menu("… / \(bottom)") {
                            ForEach(1...12, id: \.self) { count in
                                Button("\(count)/\(bottom)") { draft.meter = "\(count)/\(bottom)" }
                            }
                        }
                    }
                } label: {
                    Text(BeatPreset.standard.prefix(4).contains(where: { $0.rawValue == draft.meter })
                         ? L("自定义") : draft.meter)
                }
                .fixedSize()
            }
        }
    }
}

private struct BeatPattern: View {
    let controller: MetronomeController

    var body: some View {
        let count = controller.strengths.count
        let compact = count > 6
        let diameter: CGFloat = compact ? 23 : 36
        let columns = compact ? (count + 1) / 2 : count
        let active = controller.isRunning || controller.isFollowing
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
            ForEach(Array(controller.strengths.enumerated()), id: \.offset) { index, strength in
                let current = active && controller.pulse != 0 && (index + 1) % count == controller.currentBeat
                Button { controller.cycleBeat(index) } label: {
                    VStack(spacing: compact ? 1 : 4) {
                        Text(String(index + 1)).font((compact ? Font.caption : .body).bold().monospacedDigit())
                            .foregroundStyle(current ? Color(nsColor: .selectedMenuItemTextColor) : .primary)
                            .frame(width: diameter, height: diameter)
                            .background(current ? Color(nsColor: .selectedContentBackgroundColor) :
                                (strength == .silent ? ThemeColor.mediumFill : Color.accentColor.opacity(0.16)), in: Circle())
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: strength == .strong ? 2 : 0))
                        Text(L(strength.rawValue)).font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(L("切换强拍、弱拍和静音"))
            }
        }
        // 一至两行共用同样的空间，换拍号时下方按钮保持原位。
        .frame(height: 80)
    }
}

private struct ClickOptions: View {
    @Bindable var controller: MetronomeController

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                Text(L("细分"))
                Picker(L("细分"), selection: Binding(get: { controller.subdivision }, set: { controller.setSubdivision($0) })) {
                    ForEach(1...4, id: \.self) { value in Text("×\(value)").tag(value) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            HStack(spacing: 0) {
                Picker(L("音色"), selection: $controller.tone) {
                    ForEach(ClickTone.allCases, id: \.self) { tone in Text(L(tone.rawValue)).tag(tone) }
                }
                .fixedSize()
                Spacer(minLength: 8)
                Toggle(L("触控板反馈"), isOn: $controller.haptics)
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
            }
            HStack {
                Image(systemName: "speaker.fill")
                Slider(value: $controller.volume, in: 0...1).accessibilityLabel(L("音量"))
                Image(systemName: "speaker.wave.3.fill")
            }
        }
    }
}

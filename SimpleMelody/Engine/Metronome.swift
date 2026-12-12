// 共享按需准备的短音池。仅在打拍时使用一个主线程计时器，UI 只观察整拍。
import AppKit
import AVFoundation
import Observation

// MARK: - 池化播放器

/// 池化的短音播放器：N 个 AVAudioPlayer 实例循环使用
/// 解决单实例 AVAudioPlayer 多次 play() 会被截断的问题
final class ClickPlayerPool {
    private let players: [AVAudioPlayer]
    private var nextIndex: Int = 0

    /// 300 BPM × 4 细分的最短间隔是 50 ms，两个样本分别为 50 / 60 ms。轮换三路留出余量。
    init?(url: URL, count: Int = 3) {
        var pool: [AVAudioPlayer] = []
        for _ in 0..<count {
            // 每个实例独立加载
            guard let p = try? AVAudioPlayer(contentsOf: url) else { continue }
            p.prepareToPlay()  // 预解码，避免 play() 时延迟
            p.volume = 1.0
            pool.append(p)
        }
        guard !pool.isEmpty else { return nil }
        self.players = pool
    }

    /// 播放一次（不等前一个音完成，直接触发新的）
    @MainActor func play(volume: Float) {
        let p = players[nextIndex]
        nextIndex = (nextIndex + 1) % players.count
        // 重新从头播放；如果上一个还没播完会被截断（这是短音，正常）
        p.volume = volume
        p.currentTime = 0
        p.play()
    }
}

// MARK: - 控制器

protocol MetronomeSoundPlaying: Sendable {
    @MainActor func play(accent: Bool, volume: Float)
}

/// 初始化在线程池完成；交接后只在 MainActor 播放，不并发访问 AVAudioPlayer。
private struct PreparedMetronomeSounds: MetronomeSoundPlaying, @unchecked Sendable {
    let tick: ClickPlayerPool?
    let tock: ClickPlayerPool?
    @MainActor func play(accent: Bool, volume: Float) { (accent ? tock : tick)?.play(volume: volume) }
}

private enum MetronomeSounds {
    // 首次真的启动打拍才创建，共用这一次准备结果；切歌不重复建立播放器。
    static let prepared: Task<any MetronomeSoundPlaying, Never> = Task.detached(priority: .userInitiated) {
        let tick = Bundle.main.url(forResource: "tick", withExtension: "wav")
        let tock = Bundle.main.url(forResource: "tock", withExtension: "wav")
        return PreparedMetronomeSounds(tick: tick.flatMap { ClickPlayerPool(url: $0) },
                                       tock: tock.flatMap { ClickPlayerPool(url: $0) })
    }
    static func load() async -> any MetronomeSoundPlaying { await prepared.value }
}

enum BeatStrength: String, CaseIterable {
    case strong = "强", weak = "弱", silent = "静音"
    var next: Self {
        switch self {
        case .strong: return .weak
        case .weak: return .silent
        case .silent: return .strong
        }
    }
}

enum ClickTone: String, CaseIterable {
    case classic = "经典", high = "清脆", low = "低沉"
}

struct TapTempo {
    private var taps: [TimeInterval] = []

    mutating func tap(at time: TimeInterval) -> Int? {
        if let last = taps.last {
            let gap = time - last
            if gap < 0.15 { return nil }
            if gap > 3.15 { taps.removeAll(keepingCapacity: true) }
        }
        taps.append(time)
        if taps.count > 6 { taps.removeFirst() }
        guard taps.count > 1 else { return nil }
        let bpm = 60 * Double(taps.count - 1) / (time - taps[0])
        return max(20, min(300, Int(bpm.rounded())))
    }
}

struct MetronomeDraft: Equatable {
    var tempo: String
    var meter: String

    init(_ timing: SongTiming) {
        tempo = timing.bpm.map(String.init) ?? ""
        meter = timing.beat.isEmpty ? "4/4" : timing.beat
    }

    var timing: SongTiming? {
        let raw = tempo.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return SongTiming(bpm: nil, beat: meter) }
        guard let bpm = Int(raw), (20...300).contains(bpm) else { return nil }
        return SongTiming(bpm: bpm, beat: meter)
    }

    mutating func step(_ delta: Int) {
        tempo = String(max(20, min(300, (timing?.bpm ?? 120) + delta)))
    }
}

@MainActor
@Observable
final class MetronomeController {
    var isRunning: Bool = false
    /// 按各段拍数往下打。和自由打拍共用一个计时器，不会同时响。
    var isFollowing: Bool = false
    /// 跟段打拍刚进入的段落下标。空表示没在跟。
    var followSectionIndex: Int? = nil
    var currentBeat = 0
    private(set) var pulse = 0
    private(set) var strengths: [BeatStrength] = [.weak, .weak, .weak, .strong]
    var tone: ClickTone = .classic
    var volume: Float = 1
    var haptics = false
    private(set) var subdivision = 1
    @ObservationIgnored private var subBeat = 0
    @ObservationIgnored private var mutedBeat = false
    @ObservationIgnored private var meter = "4/4"

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var bpm: Int = 120
    @ObservationIgnored private var beatsPerMeasure: Int = 4
    @ObservationIgnored private var followCounts: [Int] = []
    @ObservationIgnored private var followCursor = 0
    @ObservationIgnored private var beatsLeft = 0
    /// 这一轮计时还要不要继续。最后一拍响完会关掉，避免再排下一次。
    @ObservationIgnored private var armed = false

    @ObservationIgnored private var sounds: (any MetronomeSoundPlaying)?
    @ObservationIgnored private var soundTask: Task<Void, Never>?
    private let loadSounds: @Sendable () async -> any MetronomeSoundPlaying

    init(loadSounds: @escaping @Sendable () async -> any MetronomeSoundPlaying = { await MetronomeSounds.load() }) {
        self.loadSounds = loadSounds
    }

    func update(bpm: Int?, beat: String) {
        let speed = max(20, min(bpm ?? 120, 300))
        let changed = self.bpm != speed
        self.bpm = speed
        if meter != beat {
            // 跟段的段落拍数按原拍号对齐，换拍号后不能继续沿用。
            if isFollowing { stopFollow() }
            meter = beat
            beatsPerMeasure = Self.beatsCount(from: beat)
            strengths = Array(repeating: .weak, count: beatsPerMeasure - 1) + [.strong]
            currentBeat = 0
            subBeat = 0
        }
        if changed, timer != nil { armTimer() }
    }

    func cycleBeat(_ index: Int) {
        guard strengths.indices.contains(index) else { return }
        strengths[index] = strengths[index].next
    }

    func setSubdivision(_ count: Int) {
        guard (1...4).contains(count), count != subdivision else { return }
        subdivision = count
        subBeat = 0
        if timer != nil { armTimer() }
    }

    /// 从拍号解析每小节拍数，与段落编辑器共用相同规则。
    static func beatsCount(from beat: String) -> Int {
        SectionDragMath.sectionBeatsPerBar(meter: beat)
    }

    func toggle() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isRunning else { return }
        disarm()
        endFollow()
        isRunning = true
        currentBeat = 0
        scheduleTimer()
    }

    func stop() {
        isRunning = false
        if !isFollowing {
            disarm()
            currentBeat = 0
        }
    }

    /// 离开歌曲时两种打拍都停。
    func stopAll() {
        isRunning = false
        endFollow()
        disarm()
        currentBeat = 0
    }

    /// 按各段实际拍数连续打，允许段落在小节中间交接。
    func startFollow(counts: [Int]) {
        guard !counts.isEmpty else { return }
        isRunning = false
        disarm()
        endFollow()
        followCounts = counts
        isFollowing = true
        currentBeat = 0
        scheduleTimer()
    }

    func stopFollow() {
        endFollow()
        if !isRunning {
            disarm()
            currentBeat = 0
        }
    }

    private func disarm() {
        armed = false
        subBeat = 0
        timer?.invalidate()
        timer = nil
        soundTask?.cancel()
        soundTask = nil
    }

    private func endFollow() {
        isFollowing = false
        followSectionIndex = nil
        followCounts = []
        followCursor = 0
        beatsLeft = 0
    }

    private func scheduleTimer() {
        armed = true
        guard sounds != nil else {
            guard soundTask == nil else { return }
            let load = loadSounds
            soundTask = Task { [weak self] in
                let prepared = await load()
                guard !Task.isCancelled, let self else { return }
                self.sounds = prepared
                self.soundTask = nil
                guard self.armed, self.isRunning || self.isFollowing else { return }
                self.scheduleTimer()
            }
            return
        }
        fireBeat()
        if armed { armTimer() }
    }

    // 调速时只重排下次到期时间，避免连按加减或 Tap 时重复触发第一拍。
    private func armTimer() {
        timer?.invalidate()
        let interval = 60 / (Double(bpm) * Double(subdivision))
        let clock = Timer(timeInterval: interval, repeats: true) { [weak self] clock in
            MainActor.assumeIsolated {
                guard let self, self.timer === clock, self.armed else { return }
                self.fireBeat()
            }
        }
        clock.fireDate = Date(timeIntervalSinceNow: interval)
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    private func click(accent: Bool, level: Float) {
        guard volume > 0 else { return }
        let useLow = tone == .classic ? accent : tone == .low
        let gain: Float = tone == .classic || accent ? 1 : 0.55
        sounds?.play(accent: useLow, volume: volume * level * gain)
    }

    private func fireBeat() {
        guard isFollowing || isRunning else { return }
        defer { if armed { subBeat = (subBeat + 1) % subdivision } }
        if subBeat != 0 {
            if !mutedBeat { click(accent: false, level: 0.4) }
            if isFollowing, beatsLeft == 0, followCursor == followCounts.count, subBeat == subdivision - 1 {
                finishFollow()
            }
            return
        }
        if isFollowing, beatsLeft == 0 {
            // 只在段落交界处移动一次游标，不按每拍从第一段重新扫描。
            while followCursor < followCounts.count && followCounts[followCursor] <= 0 { followCursor += 1 }
            guard followCursor < followCounts.count else { finishFollow(); return }
            followSectionIndex = followCursor
            beatsLeft = followCounts[followCursor]
            followCursor += 1
        }
        let strength = strengths[currentBeat]
        mutedBeat = strength == .silent
        if !mutedBeat {
            click(accent: strength == .strong, level: 1)
            if haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        currentBeat = (currentBeat + 1) % beatsPerMeasure
        pulse &+= 1
        if isFollowing {
            beatsLeft -= 1
            if beatsLeft == 0, followCursor == followCounts.count, subdivision == 1 { finishFollow() }
        }
    }

    /// 最后一拍已经响过。不再排下一拍，闪烁留给这一拍。
    private func finishFollow() {
        disarm()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.armed, !self.isRunning else { return }
            self.endFollow()
        }
    }

    deinit {
        timer?.invalidate()
        soundTask?.cancel()
    }
}

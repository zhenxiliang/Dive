import AVFoundation
import Speech

/// On-device recognition. Audio never leaves the Mac. The system's dictation tells when somebody speaks and where the words lie;
/// what they said is read from the same sound by the better model (Listener), if it is there.
@MainActor final class Voice {
    enum Event { case partial(Utterance), lull(Utterance), pause(Utterance), resumed(Int), final(Utterance), level(Float), failed(String), fetching(Bool) }
    var on: ((Event) -> Void)?
    private(set) var running = false

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var feed: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private let meter = Meter(), tape = Tape()

    private var finals: [(CMTimeRange, String, [Word])] = []
    private struct Word { var s: String; var from: Double; var to: Double }
    private var volatile = ""
    private var cut = CMTime.zero
    /// `rough`: as dictated by the system. `text`: what counts.
    private var rough = "", text = ""
    // MARK: the better model's part
    /// Where the sentence begins in the sound, how far it has been read, and how far the latest request goes. In seconds.
    private var from = 0.0, covered = 0.0, asked = 0.0
    private var askedAt = 0.0, order = 0, answered = true, full = false, closing = 0.0, took = 0.0
    /// It did not answer in time: this sentence goes by the system's dictation.
    private var alone = false
    private var better: Bool { !alone && sixteen && Listener.shared.ready }
    private var sixteen = false
    private var changedAt = 0.0
    private var paused = false, lulled = false
    private var uid = 0, began = 0.0
    private var now: Utterance { Utterance(id: uid, at: began, text: text) }
    /// How long it has been quiet, for measuring.
    var silence: Double { nowMs() - meter.now.1 }
    /// Heard but not yet a finished sentence.
    var pending: Utterance? { text.folded.isEmpty ? nil : judged(now) }
    private var clock: Double { meter.time.seconds }
    /// Whose voice it has been since a moment on the wall clock.
    func speaker(since t: Double) -> Who { Voiceprint.shared.who(max(0, clock - (nowMs() - t) / 1000), clock).who }
    /// Marks what somebody else said, so that a friend's words never become part of the owner's sentence.
    private func judged(_ u: Utterance) -> Utterance {
        guard Voiceprint.shared.on else { return u }
        var u = u, words = finals.flatMap(\.2)
        let from = clock - (nowMs() - u.at) / 1000, end = clock - min(silence, 3000) / 1000
        if !volatile.isEmpty { words.append(Word(s: volatile, from: words.last?.to ?? from, to: max(end, (words.last?.to ?? from) + 0.1))) }
        let whose = Voiceprint.shared.speakers(words.map { ($0.from, $0.to) })
        if whose.contains(.other), whose.contains(where: { $0 != .other }) {
            u.words = Self.share(u.text, words.map(\.s), whose.map { $0 != .other })
            u.who = whose.contains(.me) ? .me : .unsure
        } else {
            u.who = whose.contains(.me) ? .me : whose.first ?? Voiceprint.shared.who(from, end + 0.1).who
        }
        return u
    }
    /// Who said which part. The times belong to the system's words, so the better text is laid alongside them.
    nonisolated static func share(_ text: String, _ words: [String], _ mine: [Bool]) -> [Utterance.Piece] {
        let a = zip(words, mine).flatMap { w, m in w.map { ($0, m) } }, b = Array(text)
        guard !a.isEmpty, String(a.map(\.0)) != text else { return zip(words, mine).map { Utterance.Piece(s: $0, mine: $1) } }
        // Fewest changes from one to the other; syllables that sound alike cost less.
        var d = [[Double]](repeating: [Double](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { for j in 0...b.count {
            if i == 0 { d[i][j] = Double(j); continue }
            if j == 0 { d[i][j] = Double(i); continue }
            let x = a[i - 1].0, y = b[j - 1], c = x == y ? 0 : Hearing.pinyin(x) == Hearing.pinyin(y) ? 0.2 : 1.1
            d[i][j] = min(d[i - 1][j - 1] + c, d[i - 1][j] + 1, d[i][j - 1] + 1)
        } }
        var owner = [Bool?](repeating: nil, count: b.count), i = a.count, j = b.count
        while i > 0, j > 0 {
            let x = a[i - 1].0, y = b[j - 1], c = x == y ? 0 : Hearing.pinyin(x) == Hearing.pinyin(y) ? 0.2 : 1.1
            if abs(d[i][j] - d[i - 1][j - 1] - c) < 1e-9 { owner[j - 1] = a[i - 1].1; i -= 1; j -= 1 } else if abs(d[i][j] - d[i - 1][j] - 1) < 1e-9 { i -= 1 } else { j -= 1 }
        }
        var out: [Utterance.Piece] = [], last = owner.compactMap { $0 }.first ?? true
        for (k, c) in b.enumerated() { last = owner[k] ?? last; if out.last?.mine == last { out[out.count - 1].s.append(c) } else { out.append(.init(s: String(c), mine: last)) } }
        return out
    }
    /// The recognizer trails the audio. Each silence first forces it to hand over its final text.
    private var checkedAt = 0.0, recorded = false
    private var flushing = false, flushed = false, flushAt = 0.0

    /// Acoustic silence before thinking starts, and before the sentence counts as finished.
    static let lullMs = 120.0, pauseMs = 240.0, endMs = 640.0

    /// Written on the audio thread, read on the main thread.
    final class Meter: @unchecked Sendable {
        private let l = NSLock()
        private var level: Float = 0, floor: Float = 0.004, loud = 0.0, frames: Int64 = 0, voiced: Int64 = 0
        var rate = 16000.0
        func add(_ b: AVAudioPCMBuffer) {
            guard let p = b.floatChannelData?[0], b.frameLength > 0 else { return }
            var s: Float = 0
            for i in 0..<Int(b.frameLength) { s += p[i] * p[i] }
            let r = (s / Float(b.frameLength)).squareRoot()
            l.withLock {
                level = r
                floor = r < floor ? floor * 0.8 + r * 0.2 : floor * 0.998 + r * 0.002
                if r > max(0.006, floor * 2.6) { loud = nowMs(); voiced = frames + Int64(Double(b.frameLength) * rate / b.format.sampleRate) }
            }
        }
        func advance(_ n: Int64) { l.withLock { frames += n } }
        var time: CMTime { l.withLock { CMTime(value: frames, timescale: CMTimeScale(rate)) } }
        var now: (Float, Double) { l.withLock { (level, loud) } }
        /// Where in the sound a voice was last heard, in seconds.
        var end: Double { l.withLock { Double(voiced) / rate } }
        func reset() { l.withLock { frames = 0; voiced = 0; loud = 0; floor = 0.004 } }
    }
    /// The last minute of sound, in memory only, so that a sentence can be read again from its beginning.
    final class Tape: @unchecked Sendable {
        private let l = NSLock()
        private var ring = [Float](repeating: 0, count: 16000 * 60), total = 0
        func add(_ b: AVAudioPCMBuffer) {
            let n = Int(b.frameLength)
            l.withLock {
                let c = ring.count
                if let p = b.floatChannelData?[0] { for i in 0..<n { ring[(total + i) % c] = p[i] } }
                else if let p = b.int16ChannelData?[0] { for i in 0..<n { ring[(total + i) % c] = Float(p[i]) / 32768 } }
                total += n
            }
        }
        func cut(_ a: Double, _ b: Double) -> [Float] {
            l.withLock { let lo = max(0, total - ring.count, Int(a * 16000)), hi = min(total, Int(b * 16000)); return lo < hi ? (lo..<hi).map { ring[$0 % ring.count] } : [] }
        }
        func reset() { l.withLock { total = 0; for i in ring.indices { ring[i] = 0 } } }
    }

    private static func problem(_ s: String) -> NSError { NSError(domain: "Dive", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }

    /// Opening takes a moment. Switched off meanwhile, it must not go live afterwards.
    private var session = 0, opening = false
    var live: Bool { engine.isRunning }
    func start() async {
        guard !running else { return }
        running = true; session += 1
        let mine = session
        while opening { try? await Task.sleep(for: .milliseconds(15)) }
        guard running, mine == session else { return }
        opening = true; defer { opening = false }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { running = false; on?(.failed("没有麦克风权限")); return }
        guard running, mine == session else { return }
        do {
            let input = engine.inputNode
            let native = input.outputFormat(forBus: 0)
            guard native.sampleRate > 0 else { throw Self.problem("找不到可用的麦克风") }
            wanted = try await prepare()
            guard running, mine == session else { teardown(); return }
            try attach()
            tickLoop()
        } catch { fail(error.localizedDescription) }
    }
    private var wanted: AVAudioFormat?, watching = false
    /// Connects whatever microphone is current. Called again when headphones come or go.
    private func attach() throws {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        let input = engine.inputNode, native = input.outputFormat(forBus: 0)
        guard native.sampleRate > 0, let want = wanted else { throw Self.problem("找不到可用的麦克风") }
        guard let conv = AVAudioConverter(from: native, to: want), let cont = feed else { throw Self.problem("麦克风格式不支持") }
        conv.primeMethod = .none
        let meter = self.meter, tape = self.tape
        input.installTap(onBus: 0, bufferSize: 1024, format: native) { b, _ in Self.push(b, conv, want, meter, tape, cont) }
        engine.prepare()
        try engine.start()
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.reattach() } }
    }
    #if DEV
    /// Seconds of sound received so far, and what the system does when headphones are unplugged.
    var received: Double { meter.time.seconds }
    func unplug() { engine.stop(); NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine) }
    #endif
    /// The engine stops itself when the input device changes; without this Dive would go on "listening" to nothing.
    func reattach() {
        guard running, !opening, ticker != nil else { return }
        let mine = session
        Task {
            for wait in [150, 500, 1200] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard running, mine == session else { return }
                if (try? attach()) != nil { Trace.shared.log("mic_changed"); return }
            }
            fail("麦克风断开了，重新点一下麦克风")
        }
    }

    /// Runs a recording through the same path at real-time pace. Used to test without a person speaking.
    func play(file: URL) async throws {
        guard !running else { return }
        running = true; recorded = true; defer { recorded = false }
        do {
            let f = try AVAudioFile(forReading: file)
            let want = try await prepare()
            guard let conv = AVAudioConverter(from: f.processingFormat, to: want), let cont = feed else { throw Self.problem("录音格式不支持") }
            conv.primeMethod = .none
            tickLoop()
            let n: AVAudioFrameCount = AVAudioFrameCount(f.processingFormat.sampleRate / 40)
            while running, f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n) {
                try f.read(into: b, frameCount: n)
                Self.push(b, conv, want, meter, tape, cont)
                try? await Task.sleep(for: .milliseconds(25))
            }
            // Trailing silence lets the end of the sentence be detected the normal way.
            for _ in 0..<70 where running {
                guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n) else { break }
                b.frameLength = n
                Self.push(b, conv, want, meter, tape, cont)
                try? await Task.sleep(for: .milliseconds(25))
            }
            stop()
        } catch { stop(); throw error }
    }

    private func prepare() async throws -> AVAudioFormat {
        let t = await Dictation.transcriber()
        if await !Dictation.shared.here(t) {
            on?(.fetching(true)); let ok = await Dictation.shared.provide()
            guard ok else { throw Self.problem("系统的中文听写没装上，先打字也行。连上网再点一次麦克风") }
            if running { on?(.fetching(false)) }
        }
        let a = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        guard let want = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else { throw Self.problem("没有可用的音频格式") }
        let (seq, cont) = AsyncStream<AnalyzerInput>.makeStream()
        feed = cont
        analyzer = a
        meter.reset(); meter.rate = want.sampleRate; Voiceprint.shared.restart()
        tape.reset(); sixteen = want.sampleRate == 16000; Listener.shared.wake(); fresh(); askedAt = 0
        finals = []; volatile = ""; rough = ""; text = ""; cut = .zero; paused = false; flushing = false; flushed = false
        reader = Task { [weak self] in
            do { for try await r in t.results { self?.take(r) } }
            catch { if !Task.isCancelled { self?.fail("听写中断：\(error.localizedDescription)") } }
        }
        try await a.start(inputSequence: seq)
        return want
    }

    nonisolated private static func push(_ b: AVAudioPCMBuffer, _ conv: AVAudioConverter, _ want: AVAudioFormat, _ meter: Meter, _ tape: Tape, _ cont: AsyncStream<AnalyzerInput>.Continuation) {
        meter.add(b)
        let cap = AVAudioFrameCount((Double(b.frameLength) * want.sampleRate / b.format.sampleRate).rounded(.up)) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: want, frameCapacity: cap) else { return }
        var used = false
        conv.convert(to: out, error: nil) { _, st in
            if used { st.pointee = .noDataNow; return nil }
            used = true; st.pointee = .haveData; return b
        }
        guard out.frameLength > 0 else { return }
        meter.advance(Int64(out.frameLength))
        Voiceprint.shared.hear(out); tape.add(out)
        cont.yield(AnalyzerInput(buffer: out))
    }

    /// Changes each time listening starts, so that a late answer never lands on the next turn.
    private var uidOfTurn = 0
    private func tickLoop() {
        uidOfTurn += 1; checkedAt = 0
        if !recorded { Company.shared.restart() }
        ticker = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)); if Task.isCancelled { return }; self?.tick() }
        }
    }
    private func fail(_ s: String) { stop(); on?(.failed(s)) }

    func stop() {
        guard running else { return }
        running = false
        teardown()
    }
    private func teardown() {
        ticker?.cancel(); ticker = nil
        // The tap outlives an engine that stopped by itself; left behind, the next start would crash.
        engine.stop(); engine.inputNode.removeTap(onBus: 0)
        feed?.finish(); feed = nil
        reader?.cancel(); reader = nil
        let a = analyzer
        analyzer = nil
        Task { await a?.cancelAndFinishNow() }
        text = ""; rough = ""; volatile = ""; finals = []; fresh()
        Listener.shared.sleep()
    }

    private func take(_ r: SpeechTranscriber.Result) {
        // Anything that began before the cut belongs to a sentence that is already closed.
        guard r.range.start >= cut else { return }
        let s = String(r.text.characters)
        if r.isFinal {
            let from = r.range.start.seconds, to = r.range.end.seconds
            finals.append((r.range, s, r.text.runs.map { run in Word(s: String(r.text[run.range].characters), from: run.audioTimeRange?.start.seconds ?? from, to: run.audioTimeRange?.end.seconds ?? to) })); volatile = ""
        } else { volatile = s }
        let now = (finals.map(\.1).joined() + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
        guard now.folded != rough.folded else { rough = now; if !better { text = now }; return }
        // Where the words begin in the audio, not when they were recognised.
        if rough.folded.isEmpty {
            uid += 1; began = nowMs() - max(0, (meter.time - r.range.start).seconds * 1000)
            fresh(); from = max(cut.seconds, r.range.start.seconds - 0.4)
        }
        rough = now
        guard better else { heard(now); return }
        // "停" must take hold at once. Only the finished sentence decides whether it was one.
        if Ear.stops.contains(Talk.clean(now).folded) { on?(.partial(Utterance(id: uid, at: began, text: now))) }
        if text.isEmpty { read(.onward) }
    }
    /// The sentence as it now stands.
    private func heard(_ s: String) {
        guard s.folded != text.folded else { text = s; return }
        text = s
        changedAt = nowMs(); lulled = false
        if paused { paused = false; on?(.resumed(uid)) }
        if !text.isEmpty, !behind { on?(.partial(self.now)) }
    }
    private func fresh() { covered = 0; asked = 0; answered = true; alone = false; full = false; closing = 0; order += 1 }
    private enum Pass { case onward, last }
    /// Has the sentence read up to this moment. A newer request replaces one still under way.
    /// The model always hears it from the beginning, with its last version as a draft to check, which makes it quick.
    /// Once they have really stopped it hears the last syllable to its end, and that is what counts.
    private func read(_ pass: Pass) {
        let to = clock, sound = tape.cut(from, to)
        let draft = text
        order += 1; asked = to; askedAt = nowMs(); answered = false
        if pass == .last { closing = to }
        let mine = order, id = uid, t0 = nowMs()
        Task { [weak self] in
            let h = await Listener.shared.hear(sound, draft: draft, thorough: pass == .last)
            guard let self, self.running, mine == self.order, id == self.uid, !self.rough.isEmpty else { return }
            self.answered = true
            guard let h else { self.giveUp(); return }
            self.took = Double(h.ms); self.covered = to; self.full = pass == .last
            Trace.shared.log("read", ["ms": h.ms, "inside": h.inside, "wait": Int(nowMs() - t0) - h.ms, "sound": Int((to - self.from) * 1000), "len": h.text.count, "sure": Int(h.sure * 100), "pass": "\(pass)"])
            self.heard(h.text)
        }
    }
    private func giveUp() { alone = true; Trace.shared.log("ears_late"); heard(rough) }
    /// Reads on while they speak, and once more as soon as they stop.
    private func keepUp(_ quiet: Double) {
        guard better, !rough.folded.isEmpty else { return }
        if !answered, nowMs() - askedAt > 2500 { giveUp(); return }
        let end = meter.end
        // While they go on talking, the model rests at least as long as it works.
        // Only the last reading may cut another short. Between syllables it is quiet for a moment too, and on a busy Mac
        // readings that kept replacing one another would never be finished.
        // One that already covers the last word may finish first: on a slow Mac it is what there will be to go by.
        // Listened to twice, because a last syllable can be too soft to count as a voice.
        if quiet > 230 {
            if asked < end || answered && (closing < end + 0.2 || quiet > 430 && closing < end + 0.3) { read(.last) }
        }
        else if answered, quiet > 90 ? asked < end : nowMs() - askedAt > max(260, took * 2.2) { read(.onward) }
    }
    /// The microphone is being switched off in the middle of a sentence. What has not been read yet is read now.
    func tail() -> () async -> Utterance? {
        guard !rough.folded.isEmpty else { return { nil } }
        let u = judged(Utterance(id: uid, at: began, text: text.folded.isEmpty ? rough : text))
        guard better, covered < meter.end else { return { u } }
        let sound = tape.cut(from, clock)
        return { guard let h = await Listener.shared.hear(sound, thorough: true) else { return u }; var v = u; v.text = h.text; v.words = []; return v }
    }
    private func tick() {
        let (lv, loud) = meter.now
        if !recorded, nowMs() - checkedAt > 400 {
            checkedAt = nowMs()
            let mine = uidOfTurn
            Task.detached { let who = Company.recording(); await MainActor.run { [weak self] in
                guard let self, self.running, mine == self.uidOfTurn else { return }
                Company.shared.update(who)
            } }
        }
        on?(.level(lv))
        let quiet = nowMs() - loud
        // Somebody speaks up while a film has been talking: what they say is a sentence of its own, not the end of the film's.
        if hushed, quiet < 120, !voiceless { let at = meter.end; Trace.shared.log("spoke_up"); discard(); cut = CMTime(seconds: max(0, at - 0.45), preferredTimescale: 16000) }
        hushed = voiceless && clock - from > 1.5 && !rough.folded.isEmpty
        keepUp(quiet)
        let whole = better ? covered >= meter.end : true
        if quiet > Self.lullMs, whole, !behind, !lulled, !paused, !text.folded.isEmpty, better || nowMs() - changedAt > 30 { lulled = true; on?(.lull(judged(now))) }
        if quiet < 60, lulled, !paused { lulled = false }
        if quiet < 90 { flushed = false }
        guard loud > 0 else { return }
        if quiet > Self.pauseMs && !flushed && !flushing && (!text.isEmpty || quiet < 900) {
            flushing = true; flushAt = nowMs()
            let a = analyzer, t = meter.time
            Task { [weak self] in
                try? await a?.finalize(through: t)
                self?.flushing = false; self?.flushed = true
            }
            return
        }
        // The system heard words where the better model finds none: a noise, or music.
        if better, text.folded.isEmpty, !rough.folded.isEmpty, whole, answered, quiet > Self.endMs { Trace.shared.log("nothing", ["len": rough.count]); discard(); return }
        guard !text.folded.isEmpty else { return }
        let still = nowMs() - changedAt
        // A pause only opens and looks, so the quick reading will do; the end of a sentence waits for the closing one.
        let steady = better ? whole : flushed || nowMs() - flushAt > 700
        let settled = better ? whole && (full && (answered || quiet > 760) || quiet > 900) : steady
        if steady && !paused && !behind && quiet > Self.pauseMs && still > 40 { paused = true; on?(.pause(judged(now))) }
        // The second rule covers rooms too noisy for the silence rule.
        // A message being dictated has pauses for breath in it.
        let wait = Talk.isDangling(text) ? 1900 : Talk.isDictating(text) ? 1500 : Safety.meansToSend(text) ? 1200 : Self.endMs
        let stale = still > max(1900, wait + 600) && (!better || answered && covered > clock - 0.6)
        if settled && quiet > wait && still > 60 || stale || nowMs() - began > 45_000 { end() }
    }
    /// Closes the utterance; later results that belong to it are ignored.
    private func end() {
        let u = judged(now), far = voiceless
        if far { faint = nowMs() - faintAt > 20_000 ? 1 : faint + 1; faintAt = nowMs() } else { faint = 0 }
        discard()
        // A film or music in the room: sentence upon sentence, none of them with a voice at the microphone. One or two may be somebody speaking
        // softly, and are let through; real requests do not come later than that in such a row.
        if faint > 2 { Trace.shared.log("backdrop", ["len": u.text.count]); return }
        on?(.final(u))
    }
    /// How many sentences in a row came without a voice being heard at the microphone.
    private var faint = 0, faintAt = -1e12, hushed = false
    /// Words were made out, but nothing as loud as a voice nearby has been heard since they began.
    private var voiceless: Bool { nowMs() - meter.now.1 > max(0, clock - from) * 1000 + 400 }
    private var behind: Bool { faint > 1 && nowMs() - faintAt < 20_000 && voiceless }
    /// Drops what was heard so far, e.g. after a spoken "stop".
    func discard() {
        // What the better model has read is done with, even if the system's words for it are still on their way.
        if better, covered > 0 { cut = max(cut, CMTime(seconds: min(covered, meter.end + 0.1), preferredTimescale: 16000)) }
        cut = finals.last.map { max($0.0.end, cut) } ?? cut
        if !volatile.isEmpty { cut = meter.time; let a = analyzer, c = cut; Task { try? await a?.finalize(through: c) } }
        text = ""; rough = ""; volatile = ""; finals = []; paused = false; lulled = false; fresh()
    }
}

/// The system's own dictation in Chinese. It tells where a sentence begins and ends, whichever model writes it down, so without it nothing
/// is heard at all. Not every Mac has it. Then the system fetches it, once, and nobody has to go looking for a switch.
@MainActor final class Dictation: ObservableObject {
    static let shared = Dictation()
    @Published private(set) var progress: Double?
    @Published private(set) var missing = false
    private var job: Task<Bool, Never>?
    #if DEV
    /// A Mac without it: how many seconds it takes to come, or less than nothing when it cannot be had.
    static var pretend: Double?
    #endif

    static func transcriber() async -> SpeechTranscriber {
        let zh = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "zh-CN")) ?? Locale(identifier: "zh_CN")
        // The system model is shared, but each app has to reserve the language before it counts as installed.
        if await !AssetInventory.reservedLocales.contains(where: { $0.identifier == zh.identifier }) { _ = try? await AssetInventory.reserve(locale: zh) }
        return SpeechTranscriber(locale: zh, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.audioTimeRange])
    }
    @discardableResult func here(_ t: SpeechTranscriber) async -> Bool {
        var ok = await AssetInventory.status(forModules: [t]) == .installed
        #if DEV
        if Self.pretend != nil { ok = false }
        #endif
        if missing == ok { missing = !ok }
        return ok
    }
    /// However many ask for it, it is fetched once.
    func provide() async -> Bool {
        if let job { return await job.value }
        let j = Task { await fetch() }; job = j
        let ok = await j.value; job = nil
        Trace.shared.log("dictation", ["ok": ok]); return ok
    }
    private func fetch() async -> Bool {
        let t = await Self.transcriber()
        if await here(t) { return true }
        progress = 0; defer { progress = nil }
        #if DEV
        if let s = Self.pretend {
            for i in 0..<20 where s > 0 { progress = Double(i) / 20; try? await Task.sleep(for: .seconds(s / 20)) }
            if s > 0 { Self.pretend = nil }
            return await here(t)
        }
        #endif
        do {
            if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) {
                let watch = Task { while !Task.isCancelled { progress = min(1, max(0, r.progress.fractionCompleted)); try? await Task.sleep(for: .milliseconds(300)) } }
                defer { watch.cancel() }
                try await r.downloadAndInstall()
            }
        } catch { Trace.shared.log("voice_error", ["e": "dictation \((error as NSError).domain) \((error as NSError).code)"]) }
        return await here(t)
    }
}

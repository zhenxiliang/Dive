import AVFoundation
import CoreML

enum Who: Equatable { case me, other, unsure, off }

/// Tells the owner's voice from anyone else's. Only a few hundred numbers describing the voice are kept, on this Mac; never a recording.
/// Model: pyannote community-1 / WeSpeaker speaker embedding, converted to Core ML by FluidInference (CC-BY-4.0, see Models/NOTICE.md).
final class Voiceprint: @unchecked Sendable {
    static let shared = Voiceprint()
    struct Profile: Codable { var prints: [[Float]]; var fit: [Float]; var at = Date()
        /// Thresholds follow how alike this person's own samples were: a noisy room or a poor microphone lowers them all.
        private var mean: Float { fit.reduce(0, +) / Float(max(1, fit.count)) }
        var cut: Float { min(0.42, max(0.28, mean * 0.55)) }
        var sure: Float { min(0.58, max(0.42, mean * 0.75)) }
    }
    static let rate = 16000
    private(set) var last = ""
    private let lock = NSLock(), q = DispatchQueue(label: "dive.voiceprint", qos: .userInitiated)
    private var nets: (MLModel, MLModel)?
    private var kept: Profile?
    private var ring = [Float](repeating: 0, count: 16000 * 50), total = 0
    private var seen: [(from: Int, to: Int, score: Float, print: [Float])] = []

    private static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/" + (Prefs.headless ? "voice-test.json" : "voice.json")) }
    var profile: Profile? { lock.withLock { kept } }
    var enrolled: Bool { profile != nil }
    /// Knows the owner's voice, and is asked to go by it.
    var on: Bool { Prefs.onlyMe && lock.withLock { kept != nil && nets != nil } }

    /// Slow the first time; call it off the main thread.
    func load() {
        q.sync {
            if lock.withLock({ kept == nil }), let d = try? Data(contentsOf: Self.file), let p = try? JSONDecoder().decode(Profile.self, from: d), !p.prints.isEmpty { lock.withLock { kept = p } }
            open()
        }
    }
    private func open() {
        guard nets == nil, let dir = Bundle.main.resourceURL?.appendingPathComponent("Voiceprint") else { return }
        let c = MLModelConfiguration(); c.computeUnits = .all
        guard let a = try? MLModel(contentsOf: dir.appendingPathComponent("FBank.mlmodelc"), configuration: c), let b = try? MLModel(contentsOf: dir.appendingPathComponent("Embedding.mlmodelc"), configuration: c) else { Trace.shared.log("voiceprint_error"); return }
        lock.withLock { nets = (a, b) }
        // The first run compiles for this chip.
        _ = embed([Float](repeating: 0.01, count: Self.rate))
    }
    private func write(_ p: Profile?) {
        lock.withLock { kept = p }
        guard let p, let d = try? JSONEncoder().encode(p) else { try? FileManager.default.removeItem(at: Self.file); return }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        FileManager.default.createFile(atPath: Self.file.path, contents: d, attributes: [.posixPermissions: 0o600])
    }
    func forget() { q.sync { write(nil) } }

    // MARK: the model

    /// The model listens to ten seconds; anything shorter is repeated to fill them.
    private func embed(_ x: [Float]) -> [Float]? {
        guard let (f, e) = lock.withLock({ nets }), !x.isEmpty, let a = try? MLMultiArray(shape: [1, 1, 160000], dataType: .float32), let w = try? MLMultiArray(shape: [1, 589], dataType: .float32) else { return nil }
        let p = a.dataPointer.bindMemory(to: Float.self, capacity: 160000), m = w.dataPointer.bindMemory(to: Float.self, capacity: 589)
        for i in 0..<160000 { p[i] = x[i % x.count] }
        for i in 0..<589 { m[i] = 1 }
        guard let fb = try? f.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": a])).featureValue(for: "fbank_features")?.multiArrayValue,
              let o = try? e.prediction(from: MLDictionaryFeatureProvider(dictionary: ["fbank_features": fb, "weights": w])).featureValue(for: "embedding")?.multiArrayValue else { return nil }
        return Self.unit((0..<o.count).map { o[$0].floatValue })
    }
    private static func unit(_ v: [Float]) -> [Float] { let l = v.reduce(0) { $0 + $1 * $1 }.squareRoot(); return v.map { $0 / max(l, 1e-6) } }
    private static func dot(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
    /// Only the parts where somebody speaks.
    static func voiced(_ x: [Float]) -> [Float] {
        let n = 320
        guard x.count >= n else { return [] }
        let e = stride(from: 0, to: x.count - n + 1, by: n).map { i in (x[i..<i + n].reduce(0) { $0 + $1 * $1 } / Float(n)).squareRoot() }
        let s = e.sorted(), floor = s[s.count / 10], top = s[min(s.count - 1, s.count * 95 / 100)], gate = max(0.004, min(floor * 2.5, top * 0.35), top * 0.12)
        var out: [Float] = []; out.reserveCapacity(x.count)
        for (k, v) in e.enumerated() where v > gate { out += x[k * n..<(k + 1) * n] }
        return out
    }

    // MARK: learning a voice

    enum Lesson: Error { case short, mixed, broken
        var text: String { switch self { case .short: return "说话的时间太短，再录一次"; case .mixed: return "听起来不止一个人，或者环境太吵，换个安静的地方再录一次"; case .broken: return "声纹模型没能打开" } }
    }
    /// Returns how consistent the samples were, from 0 to 1.
    func learn(_ raw: [Float], more: Bool) throws -> Float {
        try q.sync {
            open()
            let x = Self.voiced(raw), w = Self.rate * 6 / 5
            guard x.count >= Self.rate * 6 else { throw Lesson.short }
            let parts = stride(from: 0, to: x.count - w + 1, by: w / 2).compactMap { embed(Array(x[$0..<$0 + w])) }
            guard parts.count >= 6 else { throw Lesson.broken }
            let sum = parts.reduce([Float](repeating: 0, count: parts[0].count)) { zip($0, $1).map { $0 + $1 } }
            // Each piece against all the others.
            let fit = parts.map { p in Self.dot(p, Self.unit(zip(sum, p).map { $0 - $1 })) }, mean = fit.reduce(0, +) / Float(fit.count)
            guard mean >= 0.45, fit.filter({ $0 < 0.35 }).count * 5 <= fit.count else { throw Lesson.mixed }
            var p = more ? lock.withLock { kept } ?? Profile(prints: [], fit: []) : Profile(prints: [], fit: [])
            p.prints.append(Self.unit(sum)); p.fit.append(mean)
            if p.prints.count > 4 { p.prints.removeFirst(); p.fit.removeFirst() }
            write(p)
            return mean
        }
    }

    // MARK: listening along

    func restart() { lock.withLock { total = 0; seen = [] } }
    /// Called on the audio thread with the same samples the recogniser gets.
    func hear(_ b: AVAudioPCMBuffer) {
        guard on else { lock.withLock { total += Int(b.frameLength) }; return }
        let n = Int(b.frameLength)
        lock.withLock {
            let c = ring.count
            if let p = b.floatChannelData?[0] { for i in 0..<n { ring[(total + i) % c] = p[i] } }
            else if let p = b.int16ChannelData?[0] { for i in 0..<n { ring[(total + i) % c] = Float(p[i]) / 32768 } }
            total += n
        }
    }
    private func slice(_ a: Int, _ b: Int) -> [Float] {
        lock.withLock { let lo = max(0, max(a, total - ring.count)), hi = min(b, total); return lo < hi ? (lo..<hi).map { ring[$0 % ring.count] } : [] }
    }
    /// Stretches of speech between pauses. People hardly ever take over from one another without one.
    private func turns(_ from: Double, _ to: Double) -> [(from: Int, to: Int)] {
        let a = max(0, Int(from * Double(Self.rate))), x = slice(a, Int(to * Double(Self.rate))), n = 320
        guard x.count >= n * 10 else { return [] }
        let e = stride(from: 0, to: x.count - n + 1, by: n).map { i in (x[i..<i + n].reduce(0) { $0 + $1 * $1 } / Float(n)).squareRoot() }
        let s = e.sorted(), floor = s[s.count / 10], top = s[min(s.count - 1, s.count * 95 / 100)], gate = max(0.004, min(floor * 2.5, top * 0.35), top * 0.12)
        var out: [(from: Int, to: Int)] = [], still = 99
        for (k, v) in e.enumerated() {
            if v > gate { if still >= 8 { out.append((k, k + 1)) } else { out[out.count - 1].to = k + 1 }; still = 0 } else { still += 1 }
        }
        // Half a second is too little to tell a voice by; join it to whichever neighbour is closer.
        var i = 0
        while out.count > 1, i < out.count {
            guard out[i].to - out[i].from < 25 else { i += 1; continue }
            let before = i > 0 ? out[i].from - out[i - 1].to : Int.max, after = i + 1 < out.count ? out[i + 1].from - out[i].to : Int.max
            if before <= after { out[i - 1].to = out[i].to; out.remove(at: i); i = max(0, i - 1) } else { out[i + 1].from = out[i].from; out.remove(at: i) }
        }
        return out.map { (a + $0.from * n, a + $0.to * n) }
    }
    private func score(_ t: (from: Int, to: Int)) -> Float? {
        // A turn is judged once; asking again at the end of the sentence costs nothing.
        if let s = seen.first(where: { abs($0.from - t.from) < 800 && abs($0.to - t.to) < 800 }) { return s.score }
        let x = Self.voiced(slice(t.from, t.to))
        guard x.count >= Self.rate * 3 / 10, let v = embed(Array(x.prefix(Self.rate * 10))), let p = lock.withLock({ kept }) else { return nil }
        let s = p.prints.map { Self.dot($0, v) }.max() ?? 0
        seen.append((t.from, t.to, s, v)); if seen.count > 60 { seen.removeFirst(30) }
        return s
    }
    private func verdict(_ s: Float, _ samples: Int, _ p: Profile) -> Who {
        // Little to go on: be slower to call somebody a stranger, not quicker to call them the owner.
        s >= p.sure ? .me : s < p.cut - (samples < Self.rate ? 0.08 : 0) ? .other : .unsure
    }
    /// Whose voice it was between two moments, in seconds since listening began: that of whoever spoke longest.
    func who(_ from: Double, _ to: Double) -> (who: Who, score: Float) {
        guard on, let p = profile else { return (.off, 0) }
        return q.sync {
            var sum: [(Who, Int, Float)] = []
            for t in turns(from, to) { if let s = score(t) { let w = verdict(s, t.to - t.from, p); if let i = sum.firstIndex(where: { $0.0 == w }) { sum[i].1 += t.to - t.from; sum[i].2 = max(sum[i].2, s) } else { sum.append((w, t.to - t.from, s)) } } }
            return sum.max { $0.1 < $1.1 }.map { ($0.0, $0.2) } ?? (.unsure, 0)
        }
    }
    /// For each stretch of words, whose turn it falls in.
    func speakers(_ l: [(from: Double, to: Double)]) -> [Who] {
        guard on, let p = profile, let a = l.first, let z = l.last else { return l.map { _ in .off } }
        return q.sync { () -> [Who] in
            var t: [((from: Int, to: Int), Who)] = turns(max(0, a.from - 0.3), z.to + 0.2).map { x in (x, score(x).map { verdict($0, x.to - x.from, p) } ?? .unsure) }
            #if DEV
            last = "段 " + t.map { x in String(format: "%.2f-%.2f=%.2f", Double(x.0.from) / 16000, Double(x.0.to) / 16000, score(x.0) ?? -1) }.joined(separator: " ") + " 词 " + l.map { String(format: "%.1f", $0.from) }.joined(separator: " ")
            #endif
            guard !t.isEmpty else { return l.map { _ in .unsure } }
            // Two alike voices may both sound a little like the owner. Set against the stretch that surely is the owner's, they come apart.
            func voice(_ x: (from: Int, to: Int)) -> (score: Float, print: [Float])? { seen.first { abs($0.from - x.from) < 800 && abs($0.to - x.to) < 800 }.map { ($0.score, $0.print) } }
            if let best = t.compactMap({ voice($0.0) }).max(by: { $0.score < $1.score }), best.score >= p.sure {
                for i in t.indices { if let v = voice(t[i].0), v.score < best.score, case let like = Self.dot(v.print, best.print), like < (v.score < p.sure ? 0.5 : 0.4) { t[i].1 = .other } }
            }
            return l.map { w in
                let lo = Int(w.from * Double(Self.rate)), hi = Int(w.to * Double(Self.rate)), mid = (lo + hi) / 2
                func shared(_ x: (from: Int, to: Int)) -> Int { min(hi, x.to) - max(lo, x.from) }
                func away(_ x: (from: Int, to: Int)) -> Int { max(0, x.from - mid, mid - x.to) }
                return t.max { (shared($0.0) > 0 ? shared($0.0) : -away($0.0)) < (shared($1.0) > 0 ? shared($1.0) : -away($1.0)) }!.1
            }
        }
    }
}

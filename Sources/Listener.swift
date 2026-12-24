import CryptoKit
import Foundation

/// Speech models that run on this Mac. The files come from Hugging Face or its Chinese counterpart ModelScope, which hold the very same ones,
/// once, and only when the person asks for them.
struct EarModel: Equatable, Sendable {
    struct Part: Equatable, Sendable { let name: String, remote: String, size: Int64, sum: String }
    let id: String, title: String, repo: String, parts: [Part]
    var size: Int64 { parts.reduce(0) { $0 + $1.size } }
    var gigabytes: String { String(format: "%.1f GB", Double(size) / 1e9) }
    var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/Ears/\(id)") }
    /// Checked when it was downloaded; afterwards the sizes are enough.
    var installed: Bool { parts.allSatisfy { p in ((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(p.name).path))?[.size] as? Int64) == p.size } }

    /// The small one, by the person's choice: light on disk and memory, and measured on real voices nearly as accurate as the one three times its size.
    static let standard = EarModel(id: "qwen3-asr-0.6b", title: "Qwen3-ASR 0.6B", repo: "ggml-org/Qwen3-ASR-0.6B-GGUF", parts: [
        .init(name: "model.gguf", remote: "Qwen3-ASR-0.6B-Q8_0.gguf", size: 804_749_536, sum: "05c9e10cecb37f6fc0cac0e786195dba82f12c15021f0b8a09473dbf3b6f090d"),
        .init(name: "mmproj.gguf", remote: "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", size: 214_392_544, sum: "3b5e371a03e7d14bc1b5a66f38ff3c5eec3a99b3f96deb72b3814da9adafb16d")])
    /// Where a file can be had. Many networks in China do not reach the first.
    func links(_ p: Part) -> [URL] { ["https://huggingface.co/\(repo)/resolve/main/\(p.remote)", "https://www.modelscope.cn/models/\(repo)/resolve/master/\(p.remote)"].compactMap(URL.init(string:)) }
    static var current: EarModel? { standard.installed ? standard : nil }
}

/// The better ear. The model runs in a program of its own (Listener/listener.cpp): sound goes in, text comes out, nothing leaves the Mac.
/// Without it, or whenever it fails, Dive goes by the system's own dictation.
final class Listener: @unchecked Sendable {
    static let shared = Listener()
    struct Heard: Sendable { var text: String, sure: Double, ms: Int, inside: Int }
    private struct Ask { let done: CheckedContinuation<Heard?, Never>; let at: Double }
    private let q = DispatchQueue(label: "dive.listener", qos: .userInteractive)
    private var process: Process?, line: FileHandle?, asks: [UInt32: Ask] = [:], n: UInt32 = 0, rest = Data()
    private var falls: [Double] = [], leaving: DispatchWorkItem?
    private let l = NSLock()
    private var up = false, name = ""
    var ready: Bool { l.withLock { up } }
    var running: String { l.withLock { up ? name : "" } }
    private static var program: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Ears/DiveEars") }

    /// Takes a second or two. Until then the system's dictation does the work.
    func wake() {
        q.async { [self] in
            leaving?.cancel(); leaving = nil
            guard process == nil, Prefs.betterEar, let m = EarModel.current, FileManager.default.isExecutableFile(atPath: Self.program.path) else { return }
            falls.removeAll { nowMs() - $0 > 600_000 }
            guard falls.count < 3 else { return }
            let p = Process(), input = Pipe(), output = Pipe(), t = nowMs()
            p.executableURL = Self.program
            p.arguments = m.parts.map { m.folder.appendingPathComponent($0.name).path }
            p.environment = ["HOME": NSHomeDirectory()]
            p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
            p.qualityOfService = .userInteractive
            // Writing to a program that has just died must not take Dive along.
            _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            output.fileHandleForReading.readabilityHandler = { [weak self] h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil; return }
                self?.q.async { self?.take(d, p, since: t) }
            }
            p.terminationHandler = { [weak self] p in self?.q.async { self?.gone(p) } }
            do { try p.run() } catch { Trace.shared.log("ears_error", ["e": error.localizedDescription]); falls.append(nowMs()); return }
            process = p; line = input.fileHandleForWriting; rest = Data()
            l.withLock { name = m.title }
        }
    }
    /// The microphone is off. The memory is given back unless it comes on again soon.
    func sleep(after s: Double = 300) {
        q.async { [self] in
            leaving?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.close() }
            leaving = w; q.asyncAfter(deadline: .now() + s, execute: w)
        }
    }
    /// Quitting: the program ends by itself as soon as its input closes.
    func stop() { q.sync { close() } }
    private func close() {
        l.withLock { up = false }
        try? line?.close(); line = nil; process = nil
        asks.values.forEach { $0.done.resume(returning: nil) }; asks = [:]
    }
    private func gone(_ p: Process) {
        guard p === process else { return }
        falls.append(nowMs()); Trace.shared.log("ears_gone", ["code": Int(p.terminationStatus), "times": falls.count])
        close(); wake()
    }
    private func take(_ d: Data, _ p: Process, since t: Double) {
        guard p === process else { return }
        rest.append(d)
        while let i = rest.firstIndex(of: 10) {
            let s = String(decoding: rest[rest.startIndex..<i], as: UTF8.self); rest.removeSubrange(rest.startIndex...i)
            if s == "ready" { l.withLock { up = true }; Trace.shared.log("ears_ready", ["ms": Int(nowMs() - t), "model": l.withLock { name }]); continue }
            let f = s.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard f.count == 5, let id = UInt32(f[0]), let a = asks.removeValue(forKey: id) else { continue }
            a.done.resume(returning: f[4] == "-" || f[4] == "!" ? nil : Heard(text: f[4].trimmingCharacters(in: .whitespaces), sure: Double(f[2]) ?? 0, ms: Int(nowMs() - a.at), inside: Int(f[1]) ?? 0))
        }
    }
    /// A newer request overtakes an older one, which then gets nil. `draft`: what was made of it so far; the model
    /// checks that in one go and writes only where it disagrees.
    /// The language is named in advance. Left to guess, a list of English app names made it translate Chinese commands into English;
    /// English speech still comes out in English.
    func read(_ sound: [Float], context: String, draft: String = "") async -> Heard? {
        guard let h = await ask(sound, context, draft) else { return nil }
        guard !context.isEmpty, Self.recited(h.text, context) else { return h }
        // Read again without the list, and without a draft that may already carry it.
        Trace.shared.log("recited", ["len": h.text.count])
        return await ask(sound, "", "")
    }
    private func ask(_ sound: [Float], _ context: String, _ draft: String) async -> Heard? {
        guard ready, !sound.isEmpty else { return nil }
        return await withCheckedContinuation { c in
            q.async { [self] in
                guard ready, let line else { c.resume(returning: nil); return }
                n &+= 1
                let id = n, words = Data(context.utf8), head = Data(draft.utf8)
                asks[id] = Ask(done: c, at: nowMs())
                var d = Data(); d.reserveCapacity(16 + words.count + head.count + sound.count * 4)
                for v in [id, UInt32(words.count), UInt32(head.count), UInt32(sound.count)] { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
                d.append(words); d.append(head); sound.withUnsafeBytes { d.append(contentsOf: $0) }
                #if DEV
                if Prefs.headless { try? d.write(to: URL(fileURLWithPath: NSTemporaryDirectory() + "dive-ear.bin")) }
                #endif
                do { try line.write(contentsOf: d) } catch { asks.removeValue(forKey: id)?.done.resume(returning: nil) }
                // Stuck: end it, and a fresh one starts.
                q.asyncAfter(deadline: .now() + 6) { [weak self] in
                    guard let self, let a = asks.removeValue(forKey: id) else { return }
                    a.done.resume(returning: nil); process?.terminate()
                }
            }
        }
    }

    /// Names this person is likely to say: their own words first, then the apps they have, as they are written. The model spells what it hears
    /// accordingly. A short clean list helps; hundreds of obscure names do harm.
    /// Kept for a while, because the model remembers an unchanged list from one sentence to the next.
    static var context: String {
        cache.withLock {
            guard nowMs() - madeAt > 20_000 else { return made }
            madeAt = nowMs()
            var out: [String] = [], seen = Set<String>()
            for w in Prefs.words + Hotwords.store.fixes.values.sorted() + Hotwords.learned.prefix(40) + Apps.shownNames.prefix(60) where w.count <= 24 && seen.insert(w.lowercased()).inserted { out.append(w) }
            // One to a line: strung together in a sentence, the small model read them out fourteen times in 240 when speech had only just begun, and this way never.
            made = out.joined(separator: "\n")
            return made
        }
    }
    /// With little to write down the model may read out its word list instead. Nobody says four names of it in a row, in that order.
    static func recited(_ s: String, _ list: String) -> Bool {
        let l = list.split(separator: "\n").map { $0.lowercased() }, t = s.lowercased()
        guard l.count >= 4 else { return false }
        var from = t.startIndex, run = 0, last = -2
        // Names are looked for as written, so that those of two words count as one.
        while from < t.endIndex {
            if last >= 0, last + 1 < l.count, let r = t.range(of: l[last + 1], range: from..<t.endIndex), t.distance(from: from, to: r.lowerBound) <= 2 { run += 1; last += 1; from = r.upperBound }
            else if let k = l.firstIndex(where: { t[from...].hasPrefix($0) }) { run = 1; last = k; from = t.index(from, offsetBy: l[k].count) }
            else { run = 0; last = -2; from = t.index(after: from) }
            if run >= 4 { return true }
        }
        return false
    }
    private static let cache = NSLock()
    nonisolated(unsafe) private static var made = "", madeAt = -1e9
}

/// Fetches a speech model, piece by piece, and checks it before it is used.
@MainActor final class EarStore: ObservableObject {
    static let shared = EarStore()
    @Published private(set) var progress: Double?
    @Published private(set) var note = ""
    @Published private(set) var installed = EarModel.current
    private var job: Task<Void, Never>?
    func refresh() { let c = EarModel.current; if c != installed { installed = c } }
    func fetch(_ m: EarModel) {
        guard job == nil else { return }
        progress = 0; note = ""
        job = Task {
            defer { job = nil; progress = nil; refresh() }
            do {
                try FileManager.default.createDirectory(at: m.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let room = (try? m.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
                guard room > m.size + 2 << 30 else { note = "硬盘空间不够，要留出 \(m.gigabytes)"; return }
                var before: Int64 = 0
                for p in m.parts {
                    let base = before
                    try await Self.get(p, of: m) { got in Task { @MainActor in if self.job != nil { self.progress = Double(base + got) / Double(m.size) } } }
                    before += p.size
                }
                note = ""; Listener.shared.wake()
            } catch is CancellationError { note = "已暂停，下次接着下" }
            catch { note = (error as? URLError)?.code == .cancelled ? "已暂停，下次接着下" : "没下完：\(error is URLError ? "两个下载源都连不上，看看网络" : error.localizedDescription)。再点一次继续" }
        }
    }
    func pause() { job?.cancel() }
    func remove() { Listener.shared.stop(); try? FileManager.default.removeItem(at: EarModel.standard.folder); refresh() }

    #if DEV
    /// Places a test pretends cannot be reached.
    nonisolated(unsafe) static var down: [String] = []
    #endif
    nonisolated(unsafe) static var chunk: Int64 = 16 << 20
    /// One piece of a file. A place that sends anything else, or less, does not count as having it.
    nonisolated private static func piece(_ u: URL, _ from: Int64, _ n: Int64, wait: Double) async throws -> Data {
        #if DEV
        if down.contains(where: { u.host()?.contains($0) == true }) { throw URLError(.cannotConnectToHost) }
        #endif
        var r = URLRequest(url: u, timeoutInterval: wait)
        r.setValue("bytes=\(from)-\(from + n - 1)", forHTTPHeaderField: "Range")
        let (x, a) = try await URLSession.shared.data(for: r)
        guard (a as? HTTPURLResponse)?.statusCode == 206, x.count == Int(n) else { throw URLError(.badServerResponse) }
        return x
    }
    /// Both places are asked for the same small piece; the one that has it first comes first.
    nonisolated static func rank(_ l: [URL], size: Int64) async -> [URL] {
        let n = min(size, chunk, 1 << 20)
        let first = await withTaskGroup(of: URL?.self) { g in
            for u in l { g.addTask { (try? await piece(u, 0, n, wait: 12)) == nil ? nil : u } }
            for await u in g { if let u { g.cancelAll(); return URL?.some(u) } }
            return nil
        }
        return first.map { f in [f] + l.filter { $0 != f } } ?? l
    }
    /// Goes on from where it stopped last time, whichever place it came from: the pieces are the same, and the whole is checked at the end.
    nonisolated private static func get(_ p: EarModel.Part, of m: EarModel, _ tell: @escaping @Sendable (Int64) -> Void) async throws {
        let to = m.folder.appendingPathComponent(p.name), part = to.appendingPathExtension("part"), fm = FileManager.default
        if ((try? fm.attributesOfItem(atPath: to.path))?[.size] as? Int64) == p.size { tell(p.size); return }
        if !fm.fileExists(atPath: part.path) { fm.createFile(atPath: part.path, contents: nil) }
        let f = try FileHandle(forWritingTo: part); defer { try? f.close() }
        var got = Int64(try f.seekToEnd())
        if got > p.size { try f.truncate(atOffset: 0); got = 0 }
        tell(got)
        var places = got < p.size ? await rank(m.links(p), size: p.size) : []
        while got < p.size {
            try Task.checkCancellation()
            let n = min(chunk, p.size - got)
            var d = Data(), tries = 0
            while true {
                do { d = try await piece(places[0], got, n, wait: 30); break }
                catch {
                    // The other place takes over at once; only when both have failed is there a pause.
                    try Task.checkCancellation(); tries += 1; places.append(places.removeFirst())
                    Trace.shared.log("ears_place", ["to": places[0].host() ?? "", "tries": tries])
                    if tries >= 6 { throw error }; if tries % places.count == 0 { try await Task.sleep(for: .seconds(Double(tries))) }
                }
            }
            try f.write(contentsOf: d); got += Int64(d.count); tell(got)
        }
        try f.synchronize()
        // Not the file it should be: start over next time rather than run something unknown.
        guard try sum(part) == p.sum else { try? fm.removeItem(at: part); throw NSError(domain: "Dive", code: 2, userInfo: [NSLocalizedDescriptionKey: "文件校验不对"]) }
        try? fm.removeItem(at: to); try fm.moveItem(at: part, to: to)
    }
    nonisolated private static func sum(_ u: URL) throws -> String {
        let f = try FileHandle(forReadingFrom: u); defer { try? f.close() }
        var h = SHA256()
        while let d = try f.read(upToCount: 8 << 20), !d.isEmpty { h.update(data: d) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

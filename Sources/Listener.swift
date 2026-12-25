import CryptoKit
import Foundation
import Network

/// Speech models that run on this Mac. The files come from Hugging Face or its Chinese counterpart ModelScope, which hold the very same ones,
/// once.
struct EarModel: Equatable, Sendable {
    struct Part: Equatable, Sendable { let name: String, remote: String, size: Int64, sum: String }
    let id: String, title: String, repo: String, parts: [Part]
    var size: Int64 { parts.reduce(0) { $0 + $1.size } }
    var gigabytes: String { String(format: "%.1f GB", Double(size) / 1e9) }
    var folder: URL {
        #if DEV
        if let p = ProcessInfo.processInfo.environment["DIVE_EARS"] { return URL(fileURLWithPath: p).appendingPathComponent(id) }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive/Ears/\(id)")
    }
    /// Checked when it was downloaded; afterwards the sizes are enough.
    var installed: Bool { parts.allSatisfy { p in ((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(p.name).path))?[.size] as? Int64) == p.size } }

    /// The small one, by the person's choice: light on disk and memory, and measured on real voices nearly as accurate as the one three times its size.
    static let standard = EarModel(id: "qwen3-asr-0.6b", title: "Qwen3-ASR 0.6B", repo: "ggml-org/Qwen3-ASR-0.6B-GGUF", parts: [
        .init(name: "model.gguf", remote: "Qwen3-ASR-0.6B-Q8_0.gguf", size: 804_749_536, sum: "05c9e10cecb37f6fc0cac0e786195dba82f12c15021f0b8a09473dbf3b6f090d"),
        .init(name: "mmproj.gguf", remote: "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", size: 214_392_544, sum: "3b5e371a03e7d14bc1b5a66f38ff3c5eec3a99b3f96deb72b3814da9adafb16d")])
    /// Comes with the full installer. Copied out once, which on this disk takes neither time nor room, so that it outlives an update.
    var packed: URL? { Bundle.main.resourceURL.map { $0.appendingPathComponent("Ears/\(id)") }.flatMap { d in parts.allSatisfy { p in ((try? FileManager.default.attributesOfItem(atPath: d.appendingPathComponent(p.name).path))?[.size] as? Int64) == p.size } ? d : nil } }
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

    /// Of all the words this person uses, the few that sound like some part of what was heard. Rare words are written right 8 times in 36
    /// without being named, 22 times when named alone, and only 15 times among sixty others: so only what may be meant is named.
    static func meant(_ heard: String) -> [String] {
        let app = Hearing.called(heard, Apps.titles, lately: Apps.lately)
        return Array((app + near(heard).filter { !app.contains($0) }).prefix(4))
    }
    private static func near(_ heard: String) -> [String] { Hearing.near(heard, Hotwords.all + Hotwords.store.fixes.values.sorted() + Apps.spokenNames + Hotwords.recent, most: 4) }
    /// Listens without naming anything: a standing list of names made "Claude" into "Chrome" and "Codex" into "DeepSeek".
    /// Then once more where one of this person's words may have been meant. The second hearing only counts if it brings out
    /// such a word, with no less certainty, and leaves the rest of the sentence as it was: named words can also lead astray.
    func hear(_ sound: [Float], draft: String = "", thorough: Bool) async -> Heard? {
        guard let h = await read(sound, context: "", draft: draft) else { return nil }
        guard thorough else { return h }
        let l = Self.meant(h.text)
        guard !l.isEmpty, let g = await read(sound, context: l.joined(separator: "\n")), g.sure > h.sure - 0.03, let w = l.first(where: { g.text.contains($0) }), Hearing.agree(h.text, g.text, but: w) else { return h }
        Trace.shared.log("reheard", ["len": w.count])
        return Heard(text: g.text, sure: g.sure, ms: h.ms + g.ms, inside: h.inside + g.inside)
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
}

/// Fetches a speech model, piece by piece, and checks it before it is used.
@MainActor final class EarStore: ObservableObject {
    static let shared = EarStore()
    @Published private(set) var progress: Double?
    @Published private(set) var note = ""
    @Published private(set) var installed = EarModel.current
    /// Why it has not begun by itself: no network, or one that is paid for by the amount.
    enum Held { case offline, metered }
    @Published private(set) var held: Held?
    /// Where the pieces are coming from, as people call it.
    @Published private(set) var source = ""
    var from: String { source.isEmpty ? "" : source == "魔搭" ? "，从魔搭下载" : "，从 \(source) 下载" }
    var finished: () -> Void = {}
    private var job: Task<Void, Never>?, net: NWPathMonitor?, falls = 0
    func refresh() { let c = EarModel.current; if c != installed { installed = c } }
    /// At the start: out of the installer if it came with one, otherwise from the network, unless the person has once said no.
    func provide(_ m: EarModel = .standard) {
        guard installed == nil, job == nil, net == nil, Prefs.betterEar else { return }
        guard let from = m.packed else {
            guard !Prefs.earDeclined else { return }
            // A gigabyte is not to go over a phone's connection unasked. It begins as soon as there is another one.
            let w = NWPathMonitor(); net = w
            w.pathUpdateHandler = { p in
                let on = p.status == .satisfied, paid = p.isExpensive || p.isConstrained
                Task { @MainActor in
                    let s = EarStore.shared
                    guard s.net === w else { return }
                    guard on, !paid else { s.held = on ? .metered : .offline; return }
                    if s.installed == nil { s.fetch(m) }
                }
            }
            w.start(queue: .global(qos: .utility)); return
        }
        let to = m.folder
        job = Task {
            defer { job = nil; refresh() }
            let ok = await Task.detached(priority: .utility) { () -> Bool in
                let fm = FileManager.default
                guard (try? fm.createDirectory(at: to, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return false }
                for p in m.parts {
                    let a = from.appendingPathComponent(p.name), b = to.appendingPathComponent(p.name)
                    guard (try? Self.sum(a)) == p.sum else { return false }
                    try? fm.removeItem(at: b); guard (try? fm.copyItem(at: a, to: b)) != nil else { return false }
                }
                return true
            }.value
            Trace.shared.log("ears_unpacked", ["ok": ok]); if ok { Listener.shared.wake() }
        }
    }
    func fetch(_ m: EarModel) {
        guard job == nil else { return }
        net?.cancel(); net = nil; held = nil
        progress = 0; note = ""; Prefs.earDeclined = false
        job = Task {
            defer { job = nil; progress = nil; source = ""; refresh(); if installed != nil { falls = 0; finished() } }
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
            } catch let e as URLError where e.code != .cancelled && falls < 5 {
                // Gone for a while, as a network will be. What has been fetched is kept.
                falls += 1; note = "网络断了，过一会儿自己接着下"; let wait = 20.0 * Double(falls)
                Task { try? await Task.sleep(for: .seconds(wait)); if !Prefs.earDeclined { self.provide(m) } }
            } catch is CancellationError { note = "已暂停，下次接着下" }
            catch { note = (error as? URLError)?.code == .cancelled ? "已暂停，下次接着下" : "没下完：\(error is URLError ? "两个下载源都连不上，看看网络" : error.localizedDescription)。再点一次继续" }
        }
    }
    func pause() { Prefs.earDeclined = true; net?.cancel(); net = nil; held = nil; job?.cancel() }
    func remove() { Prefs.earDeclined = true; Listener.shared.stop(); try? FileManager.default.removeItem(at: EarModel.standard.folder); refresh() }

    #if DEV
    func stopForTest() { job?.cancel() }
    func pretend(_ h: Held?) { held = h }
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
        func told() { let h = places.first?.host() ?? ""; Task { @MainActor in shared.source = h.contains("modelscope") ? "魔搭" : h.contains("huggingface") ? "Hugging Face" : "" } }
        told()
        // Pieces of about three seconds each, waiting included: the bar moves on a slow line, and little is lost between pieces on a fast one.
        var step = min(chunk, 1 << 20)
        while got < p.size {
            try Task.checkCancellation()
            let n = min(step, p.size - got), began = nowMs()
            var d = Data(), tries = 0
            while true {
                do { d = try await piece(places[0], got, n, wait: 30); break }
                catch {
                    // The other place takes over at once; only when both have failed is there a pause.
                    try Task.checkCancellation(); tries += 1; places.append(places.removeFirst()); told()
                    Trace.shared.log("ears_place", ["to": places[0].host() ?? "", "tries": tries])
                    if tries >= 6 { throw error }; if tries % places.count == 0 { try await Task.sleep(for: .seconds(Double(tries))) }
                }
            }
            try f.write(contentsOf: d); got += Int64(d.count); tell(got)
            step = min(chunk, max(256 << 10, Int64(Double(n) / max(1, nowMs() - began) * 3000)))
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

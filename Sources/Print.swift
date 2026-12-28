import Accelerate
import CoreVideo
import NaturalLanguage
import Vision

/// What is written in the picture, read on this Mac while the model is already at work: for looking up later, never for the round at hand.
/// It knows of no app and no kind of document, only of letters and where they stand.
enum Print {
    /// Where it stands is counted in pixels, from the top left. Behind every word that may have been misread stands "(?)".
    struct Piece: Equatable { var text: String, box: CGRect
        /// The list of controls says it too.
        var told = false }
    /// `hush`: there is a password field or a human check that is only drawn, so nothing of that screen may be kept.
    struct Page { var rows: [[Piece]] = [], width = 1.0, hush = false }

    // MARK: reading

    /// `glance`: the reduced picture it was seen in, line by line. As long as that has not changed, nothing is taken or read again.
    private struct Past { let id: CGWindowID, w: Int, h: Int, glance: [Int], sums: [Int], read: [Piece], given: [Piece], form: Form }
    private static let queue = DispatchQueue(label: "dive.print", qos: .utility, autoreleaseFrequency: .workItem), lock = NSLock()
    nonisolated(unsafe) private static var past: [Past] = [], waiting = 0
    /// One picture at a time, behind everything else. Nil when they come faster than they can be read.
    /// `seen`: the reduced picture that is there anyway. `sharp`: the same with every pixel, as long as nothing has moved since; otherwise the reduced one has to do, as it is the one of that moment.
    /// `list`: what the list of controls says already. `said`: the plain words in it and where they stand, from 0 to 1.
    static func page(of id: CGWindowID, seen: CVPixelBuffer, list: [String], said: [(text: String, at: CGRect)] = [], sharp: () async -> CVPixelBuffer?) async -> Page? {
        func page(_ p: Past) -> Page {
            let r = rows(told(p.read + p.given, list)); guard secret(r, p.form) else { return Page(rows: fresh(r), width: Double(p.w)) }
            forget(id); return Page(hush: true)
        }
        let look = sums(seen)
        if let p = lock.withLock({ past.first { $0.id == id && $0.glance == look } }) { return page(p) }
        let ahead = lock.withLock { waiting += 1; return waiting - 1 }; guard ahead < 6 else { lock.withLock { waiting -= 1 }; return nil }
        nonisolated(unsafe) let it = await sharp() ?? seen
        // On a busy Mac what comes last of all may not come at all: with one still in line, this takes its turn like other work.
        return page(await withCheckedContinuation { c in queue.async(qos: ahead > 0 ? .userInitiated : .utility, flags: .enforceQoS) {
            let t = nowMs(), (now, part) = renew(it, id, look, said)
            lock.withLock { waiting -= 1; past.removeAll { $0.id == id }; past.append(now); if past.count > 4 { past.removeFirst() } }
            Trace.shared.log("print", ["ms": Int(nowMs() - t), "part": Int(part * 100), "read": now.read.count, "given": now.given.count, "w": now.w]); c.resume(returning: now)
        } })
    }
    /// The same frame, but for a caret that blinks.
    static func same(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Bool {
        let w = CVPixelBufferGetWidth(a), h = CVPixelBufferGetHeight(a); guard w == CVPixelBufferGetWidth(b), h == CVPixelBufferGetHeight(b) else { return false }
        CVPixelBufferLockBaseAddress(a, .readOnly); CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(a, .readOnly); CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let p = CVPixelBufferGetBaseAddress(a), let q = CVPixelBufferGetBaseAddress(b) else { return false }
        var from = Int.max, to = -1
        for y in 0..<h {
            let r = p + y * CVPixelBufferGetBytesPerRow(a), s = q + y * CVPixelBufferGetBytesPerRow(b); if memcmp(r, s, w * 4) == 0 { continue }
            let k = r.assumingMemoryBound(to: UInt32.self), l = s.assumingMemoryBound(to: UInt32.self)
            from = min(from, (0..<w).first { k[$0] != l[$0] } ?? w); to = max(to, (0..<w).last { k[$0] != l[$0] } ?? -1); if to - from > 4 { return false }
        }
        return true
    }
    /// Whether two pictures of different size show the same. Compared small, where the way they were made larger or smaller no longer matters but a changed word does.
    static func alike(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Bool {
        let w = CVPixelBufferGetWidth(b) / 6, h = CVPixelBufferGetHeight(b) / 6; guard w > 8, h > 8 else { return false }
        func small(_ pb: CVPixelBuffer) -> [UInt8] {
            CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            var out = [UInt8](repeating: 0, count: w * h * 4), from = vImage_Buffer(data: CVPixelBufferGetBaseAddress(pb), height: vImagePixelCount(CVPixelBufferGetHeight(pb)), width: vImagePixelCount(CVPixelBufferGetWidth(pb)), rowBytes: CVPixelBufferGetBytesPerRow(pb))
            out.withUnsafeMutableBytes { var to = vImage_Buffer(data: $0.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4); vImageScale_ARGB8888(&from, &to, nil, vImage_Flags(kvImageNoFlags)) }
            return out
        }
        // Measured: the same page differs by 9 at most, one that has turned by 24 at least, even in faint small print.
        return !zip(small(a), small(b)).contains { abs(Int($0) - Int($1)) > 14 }
    }
    static func forget(_ id: CGWindowID? = nil) { lock.withLock { past.removeAll { id == nil || $0.id == id } } }
    /// The stream has only a few pictures to go round, so none of them is kept.
    static func copy(_ a: CVPixelBuffer) -> CVPixelBuffer? {
        var b: CVPixelBuffer?; let h = CVPixelBufferGetHeight(a)
        guard CVPixelBufferCreate(nil, CVPixelBufferGetWidth(a), h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b) == kCVReturnSuccess, let b else { return nil }
        CVPixelBufferLockBaseAddress(a, .readOnly); CVPixelBufferLockBaseAddress(b, []); defer { CVPixelBufferUnlockBaseAddress(a, .readOnly); CVPixelBufferUnlockBaseAddress(b, []) }
        guard let p = CVPixelBufferGetBaseAddress(a), let q = CVPixelBufferGetBaseAddress(b) else { return nil }
        let m = CVPixelBufferGetBytesPerRow(a), n = CVPixelBufferGetBytesPerRow(b)
        if m == n { memcpy(q, p, m * h) } else { for y in 0..<h { memcpy(q + y * n, p + y * m, min(m, n)) } }
        return b
    }
    /// Only what looks different from the last time this window was read; and the share of it that was.
    private static func renew(_ pb: CVPixelBuffer, _ id: CGWindowID, _ glance: [Int], _ said: [(text: String, at: CGRect)]) -> (Past, Double) {
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), sums = sums(pb), old = lock.withLock { past.first { $0.id == id && $0.w == w && $0.h == h && $0.sums.count == sums.count } }
        var bands: [Range<Int>] = []
        for y in 0..<sums.count where old?.sums[y] != sums[y] { let a = max(0, y * 2 - 12), b = min(h, y * 2 + 14); if let l = bands.last, l.upperBound + 40 >= a { bands[bands.count - 1] = l.lowerBound..<b } else { bands.append(a..<b) } }
        // A line that was there is read again as a whole or not at all.
        bands = bands.map { b in (old?.read ?? []).filter { $0.box.maxY > Double(b.lowerBound) && $0.box.minY < Double(b.upperBound) }.reduce(b) { max(0, min($0.lowerBound, Int($1.box.minY) - 8))..<min(h, max($0.upperBound, Int($1.box.maxY) + 8)) } }
            .reduce(into: []) { l, b in if let k = l.last, k.upperBound >= b.lowerBound { l[l.count - 1] = min(k.lowerBound, b.lowerBound)..<max(k.upperBound, b.upperBound) } else { l.append(b) } }
        let given = bands.isEmpty ? old?.given ?? [] : taken(pb, said)
        var out = (old?.read ?? []).filter { p in !bands.contains { $0.contains(Int(p.box.midY)) } }
        for b in bands { out += read(pb, b).map { correct($0, said, Double(w), Double(h)) } }
        return (Past(id: id, w: w, h: h, glance: glance, sums: sums, read: out, given: given, form: bands.isEmpty ? old?.form ?? Form() : form(pb, out)), Double(bands.reduce(0) { $0 + $1.count }) / Double(max(1, h)))
    }
    /// Reading is what costs. Where the list gives the words, and as much is drawn there as they would take up, they are taken from the list, letter for letter, and blotted out before the rest is read.
    /// Lists also tell of what is covered up. So what comes before and after in the list must fit as well: that all of them do by chance hardly happens.
    private static func taken(_ pb: CVPixelBuffer, _ said: [(text: String, at: CGRect)]) -> [Piece] {
        let W = Double(CVPixelBufferGetWidth(pb)), H = Double(CVPixelBufferGetHeight(pb)), whole = CGRect(x: 0, y: 0, width: W, height: H), o = VNDetectTextRectanglesRequest()
        guard said.count > 4, (try? VNImageRequestHandler(cvPixelBuffer: pb).perform([o])) != nil, let ink = o.results?.map({ CGRect(x: $0.boundingBox.minX * W, y: (1 - $0.boundingBox.maxY) * H, width: $0.boundingBox.width * W, height: $0.boundingBox.height * H) }) else { return [] }
        func wide(_ s: String) -> Double { s.unicodeScalars.reduce(0) { $0 + ($1.value >= 0x2E80 ? 1 : $1 == " " || $1.properties.generalCategory == .otherPunctuation ? 0.3 : $1.properties.isLowercase ? 0.52 : 0.62) } }
        let all = said.compactMap { s -> (p: Piece, fits: Bool)? in
            let r = CGRect(x: s.at.minX * W, y: s.at.minY * H, width: s.at.width * W, height: s.at.height * H); guard whole.contains(r), r.width > 4, r.height > 8 else { return nil }
            let on = ink.map { ($0, $0.intersection(r)) }.filter { !$0.1.isNull && $0.1.height > $0.0.height * 0.5 }; guard !on.isEmpty else { return nil }
            let tall = on.map(\.0.height).sorted()[on.count / 2] * 1.1, there = on.reduce(0) { $0 + $1.1.width } / (wide(s.text) * tall)
            return (Piece(text: s.text.replacingOccurrences(of: "｜", with: "|"), box: r, told: true), (0.6...1.5).contains(there))
        }
        let sure = all.indices.filter { i in all[max(0, i - 2)...min(all.count - 1, i + 2)].allSatisfy(\.fits) }.map { all[$0].p }
        CVPixelBufferLockBaseAddress(pb, []); defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return [] }
        for p in sure { for y in Int(p.box.minY)..<Int(p.box.maxY) { let l = base + y * CVPixelBufferGetBytesPerRow(pb), a = Int(p.box.minX); memset_pattern4(l + a * 4, l + max(0, a - 3) * 4, Int(p.box.width) * 4) } }
        return sure
    }
    /// A word that was misread where the list has nearly the same one is spelled as in the list. Not so a figure: there it may be the list that is behind.
    private static func correct(_ p: Piece, _ said: [(text: String, at: CGRect)], _ w: Double, _ h: Double) -> Piece {
        let mid = CGPoint(x: p.box.midX / w, y: p.box.midY / h), mine = p.text.folded
        for s in said where s.at.contains(mid) && s.at.height * h < 3 * p.box.height {
            var left = Array(s.text.folded); let n = left.count, same = mine.count { c in left.firstIndex(of: c).map { left.remove(at: $0) } != nil }
            if same * 2 >= max(n, mine.count), same < max(n, mine.count), Set(AX.figures(p.text)).isSubset(of: AX.figures(s.text)) { var p = p; p.text = s.text.replacingOccurrences(of: "｜", with: "|"); return p }
        }
        return p
    }
    /// Every other line of the picture as one number.
    static func sums(_ pb: CVPixelBuffer) -> [Int] {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return [] }
        let row = CVPixelBufferGetBytesPerRow(pb), n = CVPixelBufferGetWidth(pb) * 4
        return stride(from: 0, to: CVPixelBufferGetHeight(pb), by: 2).map { var k = Hasher(); k.combine(bytes: UnsafeRawBufferPointer(start: base + $0 * row, count: n)); return k.finalize() }
    }
    /// A line as it was read: each letter with its left and right edge. `weak`: the recogniser itself has little faith in it.
    private struct Line { var box: CGRect, letters: [Letter], weak: Bool }
    private typealias Letter = (c: Character, a: Double, b: Double)
    private static func ask(_ langs: [String]) -> VNRecognizeTextRequest { let o = VNRecognizeTextRequest(); o.recognitionLevel = .accurate; o.usesLanguageCorrection = false; o.recognitionLanguages = langs; return o }
    private static func letters(_ t: VNRecognizedText, _ place: (CGRect) -> CGRect) -> [Letter] {
        t.string.indices.reduce(into: []) { l, i in
            // A space has no place of its own.
            let at = l.last?.b ?? 0, c = t.string[i]; if c.isWhitespace { l.append((" ", at, at)); return }
            let q = (try? t.boundingBox(for: i..<t.string.index(after: i))).map { place($0.boundingBox) }; l.append((c == "｜" ? "|" : c, q.map { Double($0.minX) } ?? at, q.map { Double($0.maxX) } ?? at))
        }
    }
    /// Runs of plain letters and digits; everything else stands by itself.
    private static func words(_ l: [Letter]) -> [Range<Int>] {
        l.indices.reduce(into: []) { w, i in if let k = w.last, i > 0, l[i].c.isASCII, l[i - 1].c.isASCII, l[i].c != " ", l[i - 1].c != " " { w[w.count - 1] = k.lowerBound..<(i + 1) } else { w.append(i..<(i + 1)) } }
    }
    /// Small letters are found only when the part looked at is not much larger than they are. So a large picture is read in parts that overlap;
    /// each part answers for what stands in its own share, word by word, and a line running across is put together again below.
    private static func read(_ pb: CVPixelBuffer, _ band: Range<Int>) -> [Piece] {
        let W = Double(CVPixelBufferGetWidth(pb)), H = Double(CVPixelBufferGetHeight(pb)), nx = max(1, (W / 1600).rounded(.up)), ny = max(1, (Double(band.count) / 1800).rounded(.up)), lap = 130.0
        var out: [Line] = [], ends: [(y: Double, x: Double)] = []
        func part(_ mine: CGRect, _ last: Bool) {
            // The recogniser keeps working memory for every size it has met. So there are few: the width is always the same, the height a quarter of the picture or several.
            let step = last ? mine.height + 2 * lap / 3 : H / 4, wide = min(W, mine.width + 2 * lap), tall = min(H, last ? step : ((mine.height + (ny > 1 ? 2 * lap : 0)) / step).rounded(.up) * step), r = CGRect(x: min(max(0, mine.midX - wide / 2), W - wide), y: min(max(0, mine.midY - tall / 2), H - tall), width: wide, height: tall)
            let o = ask(["zh-Hans", "en-US"]), d = VNDetectTextRectanglesRequest(); for q in [o, d] as [VNImageBasedRequest] { q.regionOfInterest = CGRect(x: r.minX / W, y: 1 - r.maxY / H, width: r.width / W, height: r.height / H) }
            try? VNImageRequestHandler(cvPixelBuffer: pb).perform(last ? [o] : [o, d])
            func place(_ b: CGRect) -> CGRect { CGRect(x: r.minX + b.minX * r.width, y: r.minY + (1 - b.maxY) * r.height, width: b.width * r.width, height: b.height * r.height) }
            // Over a page packed with small lines the recogniser gives up and says nothing. If most of the text that can be seen there was not read, it is read again in six parts.
            let seen = (d.results ?? []).map { place($0.boundingBox) }.filter { mine.contains(CGPoint(x: $0.midX, y: $0.midY)) }, had = (o.results ?? []).map { place($0.boundingBox) }
            if !last, seen.count > 24, seen.count(where: { s in !had.contains { $0.intersects(s) } }) * 2 > seen.count {
                for y in 0..<3 { for x in 0..<2 { part(CGRect(x: mine.minX + mine.width / 2 * Double(x), y: mine.minY + mine.height / 3 * Double(y), width: mine.width / 2, height: mine.height / 3), true) } }; return
            }
            for ob in o.results ?? [] {
                guard let c = ob.topCandidates(1).first else { continue }
                var box = place(ob.boundingBox), l = letters(c, place)
                guard mine.minY <= box.midY, box.midY < mine.maxY else { continue }
                if box.minX < mine.minX || box.maxX > mine.maxX {
                    // Where the part to the left left off in this line, to the letter, this one goes on.
                    let begin = ends.first { box.minX < mine.minX && $0.x < box.maxX && abs($0.y - box.midY) < box.height * 0.5 && abs($0.x - mine.minX) < lap }?.x ?? mine.minX
                    l = words(l).filter { let m = (l[$0.lowerBound].a + l[$0.upperBound - 1].b) / 2; return m >= begin && m < mine.maxX }.flatMap { l[$0] }
                    while l.first?.c == " " { l.removeFirst() }; while l.last?.c == " " { l.removeLast() }
                    guard let first = l.first, let last = l.last, first.a < last.b else { continue }
                    if box.maxX > mine.maxX { ends.append((box.midY, last.b)) }
                    box = CGRect(x: first.a, y: box.minY, width: last.b - first.a, height: box.height)
                }
                if !l.isEmpty { out.append(Line(box: box, letters: l, weak: c.confidence <= 0.3)) }
            }
        }
        for y in 0..<Int(ny) { for x in 0..<Int(nx) { part(CGRect(x: W / nx * Double(x), y: Double(band.lowerBound) + Double(band.count) / ny * Double(y), width: W / nx, height: Double(band.count) / ny), false) } }
        // The recogniser now and then passes over a whole line, and reads it well at another size. Among them were the words that give a password field away.
        let left = unread(pb, band, out.map(\.box)), known = out.map(\.box)
        for (b, l) in zip(left, look(pb, left.map { ($0, 0.8) }, ["zh-Hans", "en-US"])) {
            // A button has ink of its own around words that were read.
            let l = l.filter { c in !known.contains { b.intersects($0) && $0.minX - 4 < (c.a + c.b) / 2 && (c.a + c.b) / 2 < $0.maxX + 4 } }; guard !l.isEmpty else { continue }
            out.append(Line(box: CGRect(x: l[0].a, y: b.minY, width: max(1, l[l.count - 1].b - l[0].a), height: b.height), letters: l, weak: true))
        }
        return doubted(out, pb)
    }
    /// Without colour and at half the size.
    private static func gray(_ pb: CVPixelBuffer) -> ([UInt8], Int, Int) {
        let W = CVPixelBufferGetWidth(pb), H = CVPixelBufferGetHeight(pb), w = W / 2, h = H / 2; var half = [UInt8](repeating: 0, count: w * h * 4), out = [UInt8](repeating: 0, count: w * h)
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        half.withUnsafeMutableBytes { half in out.withUnsafeMutableBytes { out in
            var a = vImage_Buffer(data: CVPixelBufferGetBaseAddress(pb), height: vImagePixelCount(H), width: vImagePixelCount(W), rowBytes: CVPixelBufferGetBytesPerRow(pb)), b = vImage_Buffer(data: half.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4), g = vImage_Buffer(data: out.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w)
            vImageScale_ARGB8888(&a, &b, nil, vImage_Flags(kvImageNoFlags)); vImageMatrixMultiply_ARGB8888ToPlanar8(&b, &g, [29, 150, 77, 0], 256, nil, 0, vImage_Flags(kvImageNoFlags))
        } }
        return (out, w, h)
    }
    /// Where there is ink in the shape of a line that nobody has read: strong contrast within a few pixels, wider than it is high.
    private static func unread(_ pb: CVPixelBuffer, _ band: Range<Int>, _ known: [CGRect]) -> [CGRect] {
        ink(pb, band, known).filter { $0.height > 14 && $0.height < 110 && $0.width > $0.height * 1.4 }.prefix(24).sorted { $0.minY < $1.minY }
    }
    private static func ink(_ pb: CVPixelBuffer, _ band: Range<Int>, _ known: [CGRect]) -> [CGRect] {
        let (gray, w, h) = gray(pb), step = 4, cols = w / step, rows = h / step; guard cols > 8, rows > 8 else { return [] }
        var g = gray, hi = gray, lo = gray
        g.withUnsafeMutableBytes { g in hi.withUnsafeMutableBytes { hi in lo.withUnsafeMutableBytes { lo in
            func plane(_ p: UnsafeMutableRawBufferPointer) -> vImage_Buffer { vImage_Buffer(data: p.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w) }
            var g = plane(g), x = plane(hi), n = plane(lo)
            vImageMax_Planar8(&g, &x, nil, 0, 0, 7, 7, vImage_Flags(kvImageNoFlags)); vImageMin_Planar8(&g, &n, nil, 0, 0, 7, 7, vImage_Flags(kvImageNoFlags))
        } } }
        var ink = Set<Int>(); let size = Double(step * 2)
        for y in max(0, band.lowerBound / Int(size))..<min(rows, band.upperBound / Int(size)) { for x in 0..<cols { let i = (y * step + step / 2) * w + x * step + step / 2; if Int(hi[i]) - Int(lo[i]) > 36 { ink.insert(y * 1000 + x) } } }
        for k in known { for y in max(0, Int((k.minY / size).rounded(.down)) - 1)...max(0, Int(k.maxY / size) + 1) { for x in max(0, Int((k.minX / size).rounded(.down)) - 1)...max(0, Int(k.maxX / size) + 1) { ink.remove(y * 1000 + x) } } }
        // Boxes come in thousandths.
        let kx = Double(cols) * size / 1000, ky = Double(rows) * size / 1000
        return Effects.boxes(ink, Reflex.Small(w: cols * Effects.cell, h: rows * Effects.cell, px: [])).map { CGRect(x: $0.minX * kx, y: $0.minY * ky, width: $0.width * kx, height: $0.height * ky) }
    }

    // MARK: how sure

    /// What the recogniser says of its own faith tells little. What does go with being wrong is that somebody else reads something else. So every figure is cut out and read once more by the recogniser
    /// for English, which makes other mistakes, and lines of little faith, or with a figure on which the two differ, once more as a whole and a little smaller.
    /// Measured on low resolution, noise, faint print and odd fonts: of the figures read wrong about nine in ten are marked, of the right ones on a page that can be read one in a hundred.
    private static func doubted(_ lines: [Line], _ pb: CVPixelBuffer) -> [Piece] {
        let figures = lines.indices.flatMap { i in words(lines[i].letters).flatMap { figure(in: lines[i].letters, $0) }.map { (line: i, at: $0) } }
        let alone = look(pb, figures.map { f in
            // As far as the neighbours on either side, whose edges would be taken for a digit.
            let l = lines[f.line].letters, b = lines[f.line].box, near = b.height * 0.2, a = l[f.at.lowerBound].a, z = l[f.at.upperBound - 1].b
            let left = l[..<f.at.lowerBound].last { $0.c != " " }?.b ?? 0, right = l[f.at.upperBound...].first { $0.c != " " }?.a ?? .infinity
            return (CGRect(x: max(a - near, min(a, left)), y: b.minY, width: min(z + near, max(z, right)) - max(a - near, min(a, left)), height: b.height), 44 / (b.height * 1.24))
        }, ["en-US"]).map { String($0.map(\.c)) }
        func odd(_ s: String, _ was: String) -> Bool { let s = bare(s), w = bare(was); return s != w && !(s.isEmpty && w.count < 3) }
        func text(_ l: [Letter], _ r: Range<Int>) -> String { String(l[r].map(\.c)) }
        let differ = figures.indices.filter { odd(alone[$0], text(lines[figures[$0].line].letters, figures[$0].at)) }, asked = Set(differ.map { figures[$0].line }).union(lines.indices.filter { lines[$0].weak })
        // Long lines in lengths that can be read.
        let parts = asked.sorted().flatMap { i in words(lines[i].letters).reduce(into: [(line: Int, at: Range<Int>)]()) { p, w in let l = lines[i].letters; if let k = p.last, l[w.upperBound - 1].b - l[k.at.lowerBound].a < 1400 { p[p.count - 1].at = k.at.lowerBound..<w.upperBound } else { p.append((i, w)) } } }
        var again: [Int: [Letter]] = [:]
        for (p, l) in zip(parts, look(pb, parts.map { p in let l = lines[p.line].letters, b = lines[p.line].box; return (CGRect(x: l[p.at.lowerBound].a - 4, y: b.minY, width: l[p.at.upperBound - 1].b - l[p.at.lowerBound].a + 8, height: b.height), 0.88) }, ["zh-Hans", "en-US"])) { again[p.line, default: []] += l }
        func there(_ i: Int, _ r: Range<Int>) -> String { let l = lines[i].letters; return String((again[i] ?? []).filter { l[r.lowerBound].a < ($0.a + $0.b) / 2 && ($0.a + $0.b) / 2 < l[r.upperBound - 1].b }.map(\.c)) }
        let of = Dictionary(grouping: figures.indices) { figures[$0].line }
        // What is in doubt in each line, and of how many words.
        let found = lines.indices.map { i -> (doubt: [Range<Int>], of: Int) in
            let l = lines[i].letters, weak = lines[i].weak, mine = of[i] ?? []; var doubt: [Range<Int>] = [], of = 0
            for w in words(l) where l[w].contains(where: { $0.c.isLetter || $0.c.isNumber }) {
                let f = mine.filter { w.contains(figures[$0].at.lowerBound) }; of += max(1, f.count)
                if f.isEmpty, weak, bare(there(i, w)) != bare(text(l, w)) { doubt.append(w) }
                for k in f { let r = figures[k].at, was = text(l, r), one = odd(alone[k], was), two = again[i] != nil && bare(there(i, r)) != bare(was); if weak ? one || two : one && two { doubt.append(r) } }
            }
            return (doubt, of)
        }
        return lines.indices.map { i in
            var l = lines[i].letters, doubt = found[i].doubt; let mine = of[i] ?? [], b = lines[i].box
            // In a worn picture a 6 and an 8 are the same few dots, and all take them for the same. That shows in how much is in doubt in the line and in those around it of about the same size: there no figure can be relied on.
            let near = lines.indices.filter { let n = lines[$0].box; return abs(n.midY - b.midY) < 8 * b.height && n.height < 1.5 * b.height && b.height < 1.5 * n.height }.reduce((0, 0)) { ($0.0 + found[$1].doubt.count, $0.1 + found[$1].of) }
            if doubt.count * 5 > found[i].of || near.0 * 20 > near.1 * 3 {
                let some = !doubt.isEmpty; doubt = Array(Set(doubt + mine.map { figures[$0].at })).sorted { $0.upperBound < $1.upperBound }
                if some, doubt.last!.upperBound < l.count { doubt.append((l.count - 1)..<l.count) }
            }
            // Backwards, so that the places still hold. When both others agree with each other, theirs is more often right.
            for (n, r) in doubt.enumerated().reversed() {
                // One mark for a run of words; a figure always has its own.
                let k = mine.first { figures[$0].at == r }, next = k == nil && n + 1 < doubt.count && doubt[n + 1].lowerBound == r.upperBound, take = k.flatMap { k in let t = there(i, r).filter { !$0.isWhitespace }; return bare(t) == bare(alone[k]) && !bare(t).isEmpty && bare(t) != bare(text(l, r)) ? t : nil }
                l.replaceSubrange(r, with: ((take ?? text(l, r)) + (next ? "" : "(?)")).map { ($0, l[r.lowerBound].a, l[r.upperBound - 1].b) })
            }
            return Piece(text: text(l, l.indices), box: lines[i].box)
        }
    }
    /// The figures and codes in a word: "2,904.5,ref" holds "2,904.5".
    private static func figure(in l: [Letter], _ w: Range<Int>) -> [Range<Int>] {
        func body(_ i: Int) -> Bool { l[i].c.isLetter || l[i].c.isNumber }
        var out: [Range<Int>] = []
        for i in w where body(i) { if let k = out.last, i == k.upperBound || i == k.upperBound + 1 && (l[i - 1].c == "-" || ".,:/".contains(l[i - 1].c) && l[i].c.isNumber && l[i - 2].c.isNumber) { out[out.count - 1] = k.lowerBound..<(i + 1) } else { out.append(i..<(i + 1)) } }
        return out.filter { l[$0].contains { $0.c.isNumber } }
    }
    /// For comparing: letters, digits and points. What only looks like a Latin letter counts as one.
    private static func bare(_ s: String) -> String {
        let like = Dictionary(uniqueKeysWithValues: zip("АВЕКМНОРСТУХаеорсухкг", "ABEKMHOPCTYXaeopcyxkr"))
        return String(s.map { like[$0] ?? $0 }.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
    }
    /// Parts of the picture, each by itself on a white sheet and at its own size, as many sheets as it takes: one that is too full is not read. The letters come back with their places in the picture.
    private static func look(_ pb: CVPixelBuffer, _ parts: [(at: CGRect, k: Double)], _ langs: [String]) -> [[Letter]] {
        let W = CVPixelBufferGetWidth(pb), H = CVPixelBufferGetHeight(pb), wide = 1500, high = 900, gap = 48; var x = gap, y = gap, tall = 0, page = 0, out: [[Letter]] = parts.map { _ in [] }
        let spots = parts.enumerated().map { i, p -> (i: Int, page: Int, from: CGRect, to: CGRect) in
            let r = p.at.insetBy(dx: 0, dy: -p.at.height * 0.12).intersection(CGRect(x: 0, y: 0, width: W, height: H)).integral, w = min(wide - 2 * gap, max(4, Int(r.width * p.k))), h = min(high - 2 * gap, max(4, Int(r.height * p.k)))
            if x > gap, x + w > wide - gap { x = gap; y += tall + gap / 2; tall = 0 }
            if y + h > high - gap { page += 1; x = gap; y = gap; tall = 0 }
            defer { x += w + gap; tall = max(tall, h) }; return (i, page, r, CGRect(x: x, y: y, width: w, height: h))
        }
        var sheet: CVPixelBuffer?; guard !parts.isEmpty, CVPixelBufferCreate(nil, wide, high, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &sheet) == kCVReturnSuccess, let sheet else { return out }
        for page in 0...page {
            let mine = spots.filter { $0.page == page }
            CVPixelBufferLockBaseAddress(pb, .readOnly); CVPixelBufferLockBaseAddress(sheet, [])
            if let a = CVPixelBufferGetBaseAddress(pb), let b = CVPixelBufferGetBaseAddress(sheet) {
                let m = CVPixelBufferGetBytesPerRow(pb), n = CVPixelBufferGetBytesPerRow(sheet); memset(b, 255, n * high)
                for s in mine where s.from.width >= 4 && s.from.height >= 4 {
                    var from = vImage_Buffer(data: a + Int(s.from.minY) * m + Int(s.from.minX) * 4, height: vImagePixelCount(s.from.height), width: vImagePixelCount(s.from.width), rowBytes: m)
                    var to = vImage_Buffer(data: b + Int(s.to.minY) * n + Int(s.to.minX) * 4, height: vImagePixelCount(s.to.height), width: vImagePixelCount(s.to.width), rowBytes: n)
                    vImageScale_ARGB8888(&from, &to, nil, vImage_Flags(kvImageHighQualityResampling))
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, .readOnly); CVPixelBufferUnlockBaseAddress(sheet, [])
            let o = ask(langs); try? VNImageRequestHandler(cvPixelBuffer: sheet).perform([o])
            for ob in o.results ?? [] {
                guard let c = ob.topCandidates(1).first else { continue }; let mid = (1 - ob.boundingBox.midY) * Double(high)
                for l in letters(c, { CGRect(x: $0.minX * Double(wide), y: 0, width: $0.width * Double(wide), height: 1) }) where l.c != " " {
                    let x = (l.a + l.b) / 2; guard let s = mine.first(where: { $0.to.insetBy(dx: -Double(gap) / 3, dy: -Double(gap) / 5).contains(CGPoint(x: x, y: mid)) }) else { continue }
                    let k = s.from.width / s.to.width; out[s.i].append((l.c, s.from.minX + (l.a - s.to.minX) * k, s.from.minX + (l.b - s.to.minX) * k))
                }
            }
        }
        return out.map { $0.sorted { $0.a < $1.a } }
    }

    // MARK: putting in order

    /// What stands side by side makes one row. A page that was put in askew is set straight first: at the angle at which most of it lines up.
    static func rows(_ all: [Piece]) -> [[Piece]] {
        guard !all.isEmpty else { return [] }
        let tall = all.map(\.box.height).sorted()[all.count / 2]
        func level(_ p: Piece, _ s: Double) -> Double { p.box.midY - s * p.box.midX }
        func lined(_ s: Double) -> Int { let y = all.map { level($0, s) }.sorted(); return zip(y, y.dropFirst()).count { $1 - $0 < tall * 0.2 } }
        let straight = lined(0); var slope = 0.0, best = straight + max(2, all.count / 8)
        for k in 1...16 { for s in [Double(k) * 0.005, Double(k) * -0.005] { let n = lined(s); if n > best { best = n; slope = s } } }
        var out: [[Piece]] = [], at = 0.0
        for p in all.sorted(by: { level($0, slope) < level($1, slope) }) {
            let y = level(p, slope)
            if let l = out.last, y - at < 0.45 * min(p.box.height, l.map(\.box.height).min()!) { at += (y - at) / Double(l.count + 1); out[out.count - 1].append(p) } else { out.append([p]); at = y }
        }
        // One line often comes in several pieces.
        return out.map { r in r.sorted { $0.box.minX < $1.box.minX }.reduce(into: [Piece]()) { l, p in
            guard let q = l.last, p.box.minX - q.box.maxX < 0.9 * min(p.box.height, q.box.height), max(p.box.height, q.box.height) < 1.6 * min(p.box.height, q.box.height) else { l.append(p); return }
            let gap = q.text.last?.isASCII == true && p.text.first?.isASCII == true || p.box.minX - q.box.maxX > 0.5 * p.box.height
            l[l.count - 1] = Piece(text: q.text + (gap ? " " : "") + p.text, box: q.box.union(p.box), told: q.told && p.told)
        } }
    }
    /// Which of it the list says already. In a figure every digit counts, in words a letter may have been misread.
    static func told(_ all: [Piece], _ list: [String]) -> [Piece] {
        let said = list.joined(separator: "\n"), flat = said.folded, had = pairs(flat), figures = Set(AX.figures(said))
        return all.map { p in
            var p = p; let f = p.text.folded, two = pairs(f)
            // What was taken from the list itself is there word for word, or was cut short there.
            p.told = f.isEmpty || flat.contains(f) || !p.told && f.count > 3 && Set(AX.figures(p.text)).isSubset(of: figures) && Double(two.count { had.contains($0) }) >= 0.75 * Double(two.count); return p
        }
    }
    /// Rows of which the list says all are left out, except right above or below something it does not know: under a price drawn into a picture stands the name of the thing.
    static func fresh(_ rows: [[Piece]]) -> [[Piece]] {
        func close(_ i: Int, _ j: Int) -> Bool {
            rows.indices.contains(j) && rows[j].contains { n in !n.told && rows[i].contains { $0.box.minX < n.box.maxX && n.box.minX < $0.box.maxX && abs($0.box.midY - n.box.midY) < 4 * n.box.height } }
        }
        return rows.indices.filter { i in rows[i].contains { !$0.told } || close(i, i - 1) || close(i, i + 1) }.map { rows[$0] }
    }
    static func pairs(_ f: String) -> Set<String> { Set(zip(f, f.dropFirst()).map { String([$0, $1]) }) }
    /// As it is kept and shown: after each piece how far from the left it stands, in thousandths, which tells what belongs under which heading.
    static func lines(_ rows: [[Piece]], _ width: Double) -> [String] { rows.map { $0.map { "\($0.text) @\(Int(($0.box.midX / width * 1000).rounded()))" }.joined(separator: "｜") } }

    // MARK: what may not be kept

    /// What a page has of a form: boxes to write in or to press, and rows of one and the same sign, as they stand for what must not be seen.
    struct Form { var boxes: [CGRect] = [], runs: [CGRect] = [], picture = false }
    private static func form(_ pb: CVPixelBuffer, _ read: [Piece]) -> Form {
        let (g, w, h) = gray(pb); var lines: [(y: Int, a: Int, b: Int)] = [], out = Form()
        return g.withUnsafeBufferPointer { g in
            // A drawn edge is as strong at its end as where it began; the edges of letters are not.
            for y in 0..<(h - 1) { var from = -1, last = -9, first = 0
                func close() { if from >= 0, last - from >= 20 { lines.append((y, from, last)) }; from = -1 }
                for x in 0..<w { let d = Int(g[(y + 1) * w + x]) - Int(g[y * w + x])
                    if abs(d) >= 3 { if from >= 0, (d > 0) != (first > 0) || abs(d - first) > 14 && x - from > 3 { close() }; if from < 0 { from = x; first = d }; if x - from == 3 { first = d }; last = x } else if from >= 0, x - last > 2 { close() }
                }; close()
            }
            // An upper and a lower edge of the same length, closed at both sides.
            func closed(_ x: Int, _ a: Int, _ b: Int) -> Bool { var n = 0; for y in (a + 5)..<(b - 4) { if (max(1, x - 3)...min(w - 1, x + 4)).contains(where: { abs(Int(g[y * w + $0]) - Int(g[y * w + $0 - 1])) >= 3 }) { n += 1 } }; return n * 10 > (b - a - 9) * 7 }
            for (i, t) in lines.enumerated() { for u in lines[(i + 1)...] { let d = u.y - t.y; if d > 62 { break }; if d < 16 || abs(u.a - t.a) > 5 || abs(u.b - t.b) > 5 { continue }
                if closed(t.a, t.y, u.y), closed(t.b, t.y, u.y) { let r = CGRect(x: t.a * 2, y: t.y * 2, width: (t.b - t.a) * 2, height: d * 2); if !out.boxes.contains(where: { $0.insetBy(dx: -12, dy: -12).contains(r) }) { out.boxes.append(r) } }; break
            } }
            // A line to write on: by itself, not one of the rules of a table, and not across the whole page.
            for l in lines where l.b - l.a > 90 && !read.contains(where: { $0.box.minX > Double(l.b * 2) - 6 && $0.box.minX < Double(l.b * 2) + 40 && $0.box.minY < Double(l.y * 2) && $0.box.maxY > Double(l.y * 2) - 8 }) && (l.b - l.a) * 10 < w * 8 && !out.boxes.contains(where: { $0.insetBy(dx: -8, dy: -8).intersects(CGRect(x: l.a * 2, y: l.y * 2, width: (l.b - l.a) * 2, height: 2)) }) && lines.count(where: { abs($0.a - l.a) < 4 && abs($0.b - l.b) < 4 && abs($0.y - l.y) > 3 }) < 3 {
                let r = CGRect(x: l.a * 2, y: max(0, l.y * 2 - 56), width: (l.b - l.a) * 2, height: 56); if !out.boxes.contains(where: { $0.intersects(r) }) { out.boxes.append(r) }
            }
            // Rows of one sign: blots of the same width at the same distance, and each like the one before it, which letters are not.
            func run(_ r: CGRect, _ signs: Bool) -> CGRect? {
                let x0 = max(0, Int(r.minX / 2)), x1 = min(w, Int(r.maxX / 2)), y0 = max(0, Int(r.minY / 2)), y1 = min(h, Int(r.maxY / 2)); guard x1 - x0 > 12, y1 - y0 > 4 else { return nil }
                var tone = [Int](repeating: 0, count: 256); for y in y0..<y1 { for x in x0..<x1 { tone[Int(g[y * w + x])] += 1 } }; let ground = tone.indices.max { tone[$0] < tone[$1] }!
                var blots: [(a: Int, b: Int)] = []; for x in x0..<x1 { if (y0..<y1).contains(where: { abs(Int(g[$0 * w + x]) - ground) > 45 }) { if let l = blots.last, l.b == x - 1 { blots[blots.count - 1].b = x } else { blots.append((x, x)) } } }
                guard blots.count >= 4 else { return nil }; let wide = blots.map { $0.b - $0.a + 1 }.sorted()[blots.count / 2], step = zip(blots, blots.dropFirst()).map { $1.a - $0.a }.sorted()[(blots.count - 1) / 2]
                var best = (0, 0), n = 0; for i in blots.indices { 
                    let same = abs(blots[i].b - blots[i].a + 1 - wide) <= max(1, wide / 6)
                    func like() -> Bool { var off = 0, all = 1; for y in y0..<y1 { for x in 0..<wide { let u = Int(g[y * w + min(w - 1, blots[i].a + x)]), v = Int(g[y * w + min(w - 1, blots[i - 1].a + x)]); off += abs(u - v); all += abs(u - ground) } }; return off * 2 < all }
                    n = same ? (n > 0 && abs(blots[i].a - blots[i - 1].a - step) <= max(1, step / 8) && (signs || like()) ? n + 1 : 1) : 0; if n > best.0 { best = (n, i) }
                }
                return best.0 >= 4 && best.0 * 10 >= blots.count * 8 ? CGRect(x: blots[best.1 - best.0 + 1].a * 2, y: y0 * 2, width: (blots[best.1].b - blots[best.1 - best.0 + 1].a + 1) * 2, height: (y1 - y0) * 2) : nil
            }
            out.picture = ink(pb, 0..<CVPixelBufferGetHeight(pb), []).contains { $0.width > Double(w) * 0.5 && $0.height > Double(h) * 0.36 && $0.height < Double(h) * 1.9 }
            // What was not read, or taken for rings and dots, is no writing: there a row of some that are full and some that are empty counts too.
            let odd = read.filter { p in let t = p.text.replacingOccurrences(of: "(?)", with: "").filter { !$0.isWhitespace }; return t.count { ($0.isLetter || $0.isNumber) && !"〇oO0cC".contains($0) } * 2 < t.count || t.count > 3 && Set(t.lowercased()).count <= 2 }.map(\.box)
            let clear = read.map(\.box).filter { !odd.contains($0) }, rows = (odd + ink(pb, 0..<CVPixelBufferGetHeight(pb), clear).filter { $0.height < 70 && $0.width < 70 }).sorted { $0.midY < $1.midY }
                .reduce(into: [[CGRect]]()) { l, r in if let k = l.last?.last, r.midY - k.midY < 9 { l[l.count - 1].append(r) } else { l.append([r]) } }.map { $0.reduce(CGRect.null) { $0.union($1) } }
            for (r, signs) in out.boxes.filter({ b in !clear.contains { b.contains(CGPoint(x: $0.midX, y: $0.midY)) } }).map({ ($0.insetBy(dx: 10, dy: 8), false) }) + (odd + rows + unread(pb, 0..<CVPixelBufferGetHeight(pb), clear)).map({ r in (r.insetBy(dx: -r.height * 6, dy: 0), !clear.contains { $0.intersects(r.insetBy(dx: -r.height * 6, dy: 0)) }) }) { if let k = run(r, signs), !out.runs.contains(where: { $0.intersects(k) }) { out.runs.append(k) } }
            return out
        }
    }
    /// A short piece of text that names something to be kept secret; what is left of it after that name.
    private static func hidden(in s: String) -> String? {
        let t = s.replacingOccurrences(of: "(?)", with: "").lowercased(); guard t.count < 34, t.range(of: "[，。；;!！]", options: .regularExpression) == nil else { return nil }
        guard t.range(of: "^(修改|更改|重置|更换|管理|change|reset|update|manage)", options: .regularExpression) == nil else { return nil }
        return t.replacingOccurrences(of: " ", with: "").range(of: "密码|口令|密钥|私钥|密语|暗号|暗语|助记词|凭据|(验证|动态|安全|授权|通行|解锁|校验)码|passw(ord|d)?s?|passcode|passphrase|passkey|secret|credentials?|recoverykey|(security|access|one-time|verification|unlock|recovery|auth)code|privatekey|cvv|(^|[^a-z])(pin|otp)([^a-z]|$)|(pin|otp)$", options: .regularExpression).map { String(t.replacingOccurrences(of: " ", with: "")[$0.upperBound...]) } ?? (t.range(of: "\\b(pin|otp)\\b", options: .regularExpression).map { String(t[$0.upperBound...]) })
    }
    nonisolated(unsafe) static var why = ""
    /// A password field or a human check that is only drawn: no list gives it away. Its wording is endless, its shape is not: hardly any words, something to press, a box, a row of one sign.
    /// In doubt it is one: a page like that lost costs nothing.
    static func secret(_ rows: [[Piece]], _ form: Form = Form()) -> Bool {
        let rows = rows.map { $0.map { var p = $0; p.text = p.text.replacingOccurrences(of: "(?)", with: ""); return p } }, new = rows.map { $0.filter { !$0.told } }.filter { !$0.isEmpty }, all = new.flatMap { $0 }; why = ""
        let texts = new.map { $0.map(\.text).joined(separator: " ") } + all.map(\.text), flat = texts.map(\.folded)
        if Safety.isHumanCheck(texts) || Safety.isHumanCheck(flat) || flat.contains(where: { f in ["slidetoverify", "notarobot", "youarehuman", "youareahuman", "dragtheslider", "selectallimages", "selectallsquares", "completethepuzzle"].contains { near(Array($0), in: Array(f)) != nil } }) { why = "human"; return true }
        // Letters in all: a character of Chinese counts as much as half a word.
        func count(_ l: [Piece]) -> Int { l.reduce(0) { $0 + $1.text.split(separator: " ").reduce(0) { $0 + max(1, $1.count { $0.isLetter && !$0.isASCII } / 2) } } }
        let words = count(all), few = words <= 45
        // A page may be full of text and the box to sign in lie on top of it: then it is empty around that box.
        func lonely(_ r: CGRect) -> Bool { few || count(all.filter { $0.box.minX > r.minX - 0.4 * r.width && $0.box.maxX < r.maxX + 0.4 * r.width && abs($0.box.midY - r.midY) < 5 * r.height }) <= 25 }
        func inside(_ b: CGRect) -> [Piece] { all.filter { b.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) } }
        // What is pressed has its words in the middle; what is written in is empty or begins at the left.
        let press = form.boxes.filter { b in let t = inside(b).reduce(CGRect.null) { $0.union($1.box) }; return !t.isNull && abs(t.midX - b.midX) < 0.06 * b.width + 6 && !form.runs.contains { $0.intersects(b) } }, write = form.boxes.filter { !press.contains($0) && $0.width > $0.height * 2.2 }
        // Four or more small boxes of one size in one row, and no second row of them: one digit goes into each.
        let small = form.boxes.filter { b in b.width < b.height * 1.6 && b.height < b.width * 1.6 && !inside(b).contains { $0.text.count { $0.isLetter } > 1 } }
        let cells = small.filter { b in small.count { abs($0.midY - b.midY) < 6 && abs($0.width - b.width) < 8 } >= 4 && !small.contains { abs($0.midX - b.midX) < 6 && abs($0.midY - b.midY) > 10 } }
        func beside(_ p: CGRect, _ r: CGRect) -> Bool { p.midY > r.minY - 8 && p.midY < r.maxY + 8 && r.minX > p.midX || r.minY >= p.midY && r.minY - p.maxY < 3 * p.height && r.minX < p.maxX && p.minX < r.maxX || r.contains(CGPoint(x: p.midX, y: p.midY)) }
        // Leaders and numbers with stars in them end in figures at the right.
        let masks = cells + form.runs.filter { r in !all.contains { $0.box.minX > r.maxX - 4 && abs($0.box.midY - r.midY) < $0.box.height && $0.text.contains(where: \.isNumber) && !$0.text.contains(where: \.isLetter) } }
        for (i, r) in rows.enumerated() { for (j, p) in r.enumerated() where !p.told {
            guard let rest = hidden(in: p.text) else { continue }
            let bare = rest.replacingOccurrences(of: #"[（(].*?[)）]|\d+\s*[-–~至到]?\s*\d*\s*(位|个|digits?|char\w*|-digit)\w*"#, with: "", options: .regularExpression), next = j + 1 < r.count ? r[j + 1] : nil
            let given = bare.count { $0.isNumber } > 2 || next.map { n in n.text.contains { $0.isLetter || $0.isNumber } && !press.contains { $0.contains(CGPoint(x: n.box.midX, y: n.box.midY)) } } == true
            // "Password last changed", "set", "help": something about it, not the field.
            let about = bare.count { $0.isLetter } > 1
            let near = (write + masks).contains { beside(p.box, $0) }
            if near || masks.count > 0 && few || !given && !about && few && (!press.isEmpty || words <= 14) { why = "word: \(p.text) near \(near) given \(given) row \(i)"; return true }
        } }
        if masks.contains(where: { m in write.contains { $0.intersects(m) } || few && all.contains { beside($0.box, m) && $0.box.maxX < m.minX } }) { why = "mask \(masks) in \(write)"; return true }
        // One digit to a box, or a row of rings over the keys for the digits.
        if few, !cells.isEmpty || !masks.isEmpty && Set(all.map(\.text.folded).filter { $0.count == 1 && $0.first!.isNumber }).count > 2 { why = "cells"; return true }
        // Nothing but the shape so far: a small form with an empty box. If it is there to let somebody in, or what is asked for does not sound like an ordinary thing, that is enough.
        let blank = write.filter { w in inside(w).allSatisfy { $0.box.minX < w.minX + 0.2 * w.width } }
        if (1...3).contains(blank.count) || !few, blank.contains(where: lonely) {
            let mine = few ? flat : all.filter { p in blank.contains { abs($0.midY - p.box.midY) < 5 * $0.height && p.box.minX > $0.minX - 0.4 * $0.width && p.box.maxX < $0.maxX + 0.4 * $0.width } }.map(\.text.folded)
            if let t = mine.first(where: { $0.count < 24 && $0.range(of: "登录|登陆|解锁|开锁|身份|验证|signin|login|unlock|verify|confirmits|welcomeback|欢迎回来", options: .regularExpression) != nil }) { why = "enter: \(t)"; return true }
            // Of each box only the words next to it.
            let label = blank.filter(lonely).compactMap { b in all.filter { p in beside(p.box, b) && !press.contains { $0.contains(CGPoint(x: p.box.midX, y: p.box.midY)) } }.min { abs($0.box.midY - b.midY) < abs($1.box.midY - b.midY) } }
            if let l = label.first(where: { p in p.text.count < (p.text.contains { !$0.isASCII && $0.isLetter } ? 13 : 30) && !p.text.contains("@") && akin(p.text.lowercased()) }) { why = "form: \(l.text)"; return true }
        }
        // Hardly a word, and they are about proving something, or say what to do with a picture.
        if words <= 20, let t = flat.first(where: { $0.count < 60 && $0.range(of: (words <= 12 ? "verif|验证|" : "") + "captcha|真人|滑块|安全检查|securitycheck|(不是|证明|确认).{0,4}(机器|程序|人类|本人)|(not|prove|are|am|im).{0,9}(bot|robot|human|person)|(按|依).{0,3}(次|序).{0,2}点" + (form.picture || form.boxes.count > 5 ? "|(点击|点选|选出|选择|找出|勾选|拖|滑|按住|旋转|转到|移动).{0,8}(所有|每|图中|下图|缺口|拼图|方格|箭头|图形|文字|方向)|(select|pick|click|tap|choose|drag|slide|match|rotate|hold)(all|every|each|until|the(arrow|slider|puzzle|piece|odd))" : ""), options: .regularExpression) != nil }) { why = "proof: \(t)"; return true }
        why = "no: boxes \(form.boxes.count) write \(write.map { $0.integral }) press \(press.count) blank \(blank.count) runs \(form.runs.map { $0.integral }) masks \(masks.count) words \(words)"; return false
    }
    /// Things to be kept secret and ordinary ones a form asks for: how near something is in meaning to either, by the language model that comes with the Mac. Right about nine times in ten, so it only settles what the shape leaves open.
    private static let kin: [(yes: [String], no: [String])] = [
        (["密码", "登录口令", "短信验证码", "安全码", "暗号", "密钥", "授权码", "通行证", "解锁图案", "私密问题的答案", "只有你知道的词", "保险柜的数字组合", "身份凭证", "钥匙", "动态令牌", "指纹或面容", "秘密", "取款密码"],
         ["姓名", "手机", "电话", "邮箱", "优惠码", "手机号码", "收货地址", "数量", "备注", "公司名称", "出生日期", "搜索", "订单编号", "金额", "邮箱地址", "城市", "主题", "快递单号", "优惠券", "房间号", "到达时间", "学校", "人数", "车牌", "发票", "邮编", "留言", "身高体重", "网址", "职业", "取件号", "联系人"]),
        (["password", "passcode", "PIN", "one-time code", "security code", "secret phrase", "private key", "verification code", "access key", "unlock pattern", "answer to your secret question", "safe combination", "credentials", "authenticator token", "master key", "magic word", "fingerprint"],
         ["name", "email", "phone", "phone number", "address", "quantity", "notes", "company", "date of birth", "search", "order number", "amount", "email address", "city", "subject", "tracking number", "coupon", "room number", "arrival time", "school", "number of people", "invoice number", "postal code", "message", "height and weight", "website", "job title", "promo code", "title"])]
    private static let speech = NSLock()
    nonisolated(unsafe) private static var settledKin: [String: Bool] = [:], vectors: [String: [Double]] = [:]
    private static func akin(_ s: String) -> Bool {
        speech.withLock {
            if let v = settledKin[s] { return v }
            let han = s.contains { !$0.isASCII && $0.isLetter }, l: NLLanguage = han ? .simplifiedChinese : .english, e = kin[han ? 0 : 1]
            guard s.count(where: { $0.isLetter }) > 1, let m = NLContextualEmbedding(language: l), m.hasAvailableAssets, (try? m.load()) != nil else { return false }; defer { m.unload() }
            func vector(_ s: String) -> [Double] {
                if let v = vectors[s] { return v }
                var v = [Double](repeating: 0, count: m.dimension); (try? m.embeddingResult(for: s, language: l))?.enumerateTokenVectors(in: s.startIndex..<s.endIndex) { x, _ in for i in x.indices { v[i] += x[i] }; return true }
                let n = max(1e-9, v.reduce(0) { $0 + $1 * $1 }.squareRoot()); return v.map { $0 / n }
            }
            let mine = vector(s)
            func near(_ l: [String]) -> Double { l.map { w in let v = vector(w); vectors[w] = v; return zip(mine, v).reduce(0) { $0 + $1.0 * $1.1 } }.sorted().suffix(2).reduce(0, +) / 2 }
            let so = near(e.yes) > near(e.no); if settledKin.count > 500 { settledKin = [:] }; settledKin[s] = so; return so
        }
    }
    /// The same rows without what was typed. Nothing read off a picture is spelled for certain, and a long message runs over several lines:
    /// so it is looked for by its letters, one in six of which may be wrong, in what stands below each other as well as side by side.
    static func veil(_ rows: [[Piece]], _ typed: [String]) -> [[Piece]] {
        var rows = rows; let had = pairs(rows.joined().map(\.text.folded).joined(separator: "\n"))
        // A block is a run of lines that begin at the same place, one close below the other.
        var blocks: [[(Int, Int)]] = []
        for (i, r) in rows.enumerated() { for (j, p) in r.enumerated() {
            if let k = blocks.lastIndex(where: { b in let q = rows[b.last!.0][b.last!.1].box, h = min(q.height, p.box.height); return b.last!.0 < i && abs(q.minX - p.box.minX) < h && p.box.minY - q.maxY < h * 1.2 }) { blocks[k].append((i, j)) } else { blocks.append([(i, j)]) }
        } }
        for t in typed.sorted(by: { $0.count > $1.count }) {
            let want = Array(t.folded), two = pairs(t.folded); guard want.count > 1, two.count { had.contains($0) } * 2 >= min(two.count, 8) else { continue }
            for b in blocks {
                // Every letter with the piece it stands in.
                var letters: [(Character, Int, String.Index)] = []
                for (n, (i, j)) in b.enumerated() { let s = rows[i][j].text; for k in s.indices { for c in String(s[k]).folded { letters.append((c, n, k)) } } }
                var from = 0
                while let r = near(want, in: letters[from...].map(\.0)) {
                    let hit = letters[(from + r.lowerBound)..<(from + r.upperBound)]
                    for n in Set(hit.map(\.1)) { let k = hit.filter { $0.1 == n }.map(\.2), (i, j) = b[n]; blot(&rows[i][j].text, k.min()!, k.max()!) }
                    from += r.upperBound; if from >= letters.count { break }
                }
                // Part of a long one, the rest of which is out of view.
                for (i, j) in b { let f = Array(rows[i][j].text.folded); if f.count >= 6, f.count < want.count, near(f, in: want) != nil { rows[i][j].text = hidden(f.count) } }
            }
        }
        return rows.map { $0.map { var p = $0; let n = p.text.count { $0 == blank }; if n > 0 { p.text = p.text.replacingOccurrences(of: "\(blank)+", with: hidden(n), options: .regularExpression) }; return p } }
    }
    private static let blank: Character = "\u{1}"
    private static func hidden(_ n: Int) -> String { "[\(n) 字]" }
    /// Letter for letter, so that the places of all others stay as they are.
    private static func blot(_ s: inout String, _ a: String.Index, _ b: String.Index) {
        let n = s.distance(from: s.startIndex, to: a), m = s.distance(from: a, to: b) + 1; var l = Array(s); for k in n..<(n + m) { l[k] = blank }; s = String(l)
    }
    /// Where a run of letters comes closest to `want`, if no more than one in six is wrong, missing or too many.
    static func near(_ want: [Character], in all: [Character]) -> Range<Int>? {
        guard !want.isEmpty, all.count >= want.count - want.count / 6 else { return nil }
        // Costs for having come this far in `want` at each place of `all`, each with the place it began.
        var cost = Array(repeating: 0, count: all.count + 1), start = Array(0...all.count)
        for (i, w) in want.enumerated() {
            var last = cost[0], lastStart = start[0]; cost[0] = i + 1
            for j in 0..<all.count {
                let same = last + (all[j] == w ? 0 : 1), skip = cost[j + 1] + 1, more = cost[j] + 1; var s = lastStart
                last = cost[j + 1]; lastStart = start[j + 1]
                if same > min(skip, more) { s = skip <= more ? start[j + 1] : start[j] }
                cost[j + 1] = min(same, skip, more); start[j + 1] = s
            }
        }
        guard let j = cost.indices.min(by: { cost[$0] < cost[$1] }), cost[j] <= want.count / 6, start[j] < j else { return nil }
        return start[j]..<j
    }
}

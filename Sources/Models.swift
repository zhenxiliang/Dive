import AppKit

/// How a model writes positions in a screenshot. Found by testing, never assumed.
enum Space: String, Codable, CaseIterable {
    case milli, unit, pixel
    func encode(_ fx: Double, _ fy: Double, _ size: CGSize) -> String {
        switch self {
        case .milli: return "\(Int((fx * 1000).rounded())),\(Int((fy * 1000).rounded()))"
        case .unit: return String(format: "%.3f,%.3f", fx, fy)
        case .pixel: return "\(Int((fx * size.width).rounded())),\(Int((fy * size.height).rounded()))"
        }
    }
    /// To 0–1000, the form used everywhere inside Dive.
    func decode(_ x: Double, _ y: Double, _ size: CGSize) -> (Double, Double) {
        switch self {
        case .milli: return (x, y)
        case .unit: return (x * 1000, y * 1000)
        case .pixel: return (x / max(1, size.width) * 1000, y / max(1, size.height) * 1000)
        }
    }
    var rule: String {
        switch self {
        case .milli: return "坐标是 0 到 1000 的归一化值，左上角 0 0，右下角 1000 1000，相对最新的截图。"
        case .unit: return "坐标是 0 到 1 的小数，左上角 0 0，右下角 1 1，相对最新的截图。"
        case .pixel: return "坐标是最新截图里的像素位置，左上角 0 0，图的宽和高写在 [截图] 那一行。"
        }
    }
    var label: String { switch self { case .milli: return "0–1000"; case .unit: return "0–1"; case .pixel: return "像素" } }
}

struct Profile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var base: String
    var model: String
    var space: Space = .milli
    /// Request fields this service has rejected; they are left out from then on.
    var refuses: Set<String> = []
    var report = ""
    var fit: Bool?
    /// Yuan for a million tokens, as far as the person has said. Without them its use is counted but not priced.
    var inPrice: Double?, outPrice: Double?
    /// The models this service said it has.
    var offers: [String]?

    static let deepseek = Profile(id: "deepseek", name: "DeepSeek‑V4.1 Flash", base: "https://api.deepseek.com", model: "deepseek-flash", fit: true)
    var local: Bool { ["127.0.0.1", "localhost"].contains(host) }
    var host: String { URL(string: base)?.host() ?? "" }
    /// DeepSeek itself, as Dive was tested with it. Its prices, pace and habits hold for nothing else, whatever stands in its place.
    var genuine: Bool { id == Profile.deepseek.id && host == Profile.deepseek.host && model == Profile.deepseek.model }
    /// Set aside while its address changes: nothing can be sent anywhere.
    static func vacant(_ id: String) -> Profile { Profile(id: id, name: "", base: "", model: "") }
}

enum Models {
    private static let lock = NSLock()
    /// Two places, each a URL, a key and a model. The first comes filled in with DeepSeek; the second is empty until the person fills it.
    private static var mem = [Prefs.main ?? .deepseek] + (Prefs.other.map { [$0] } ?? [])
    private static var picks: [String: String] = ["fast": Prefs.brain, "deep": Prefs.brain]
    static let mainID = Profile.deepseek.id, otherID = "other"
    static func slot(_ id: String) -> Profile? { lock.withLock { mem.first { $0.id == id } } }
    static func put(_ p: Profile) { lock.withLock { if let i = mem.firstIndex(where: { $0.id == p.id }) { mem[i] = p } else { mem.append(p) }; keep(p) } }
    private static func keep(_ p: Profile) { if p.id == mainID { Prefs.main = p == .deepseek ? nil : p } else if p.id == otherID { Prefs.other = p } }
    /// Whether an address is another service than before. A key belongs to the service it was given for and never follows to another one.
    static func moved(_ old: Profile?, to base: String) -> Bool { old?.host.lowercased() != URL(string: base)?.host()?.lowercased() }
    /// Takes effect with the next command.
    static func use(_ id: String) { lock.withLock { picks["fast"] = id; picks["deep"] = id }; Prefs.brain = id }
    static var name: String { let n = pick("fast").name; return n.isEmpty ? "模型" : n }
    /// What was typed as an address, as requests need it. nil when it is no address, or one that would send the key in the clear.
    static func address(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        for tail in ["/chat/completions", "/models", "/responses", "/messages"] where s.hasSuffix(tail) { s = String(s.dropLast(tail.count)) }
        guard let u = URLComponents(string: s), let h = u.host, !h.isEmpty, u.user == nil, u.query == nil, u.scheme == "https" || u.scheme == "http" && ["127.0.0.1", "localhost"].contains(h) else { return nil }
        // DeepSeek answers under both; one spelling keeps it the same service.
        if h.lowercased() == Profile.deepseek.host, ["", "/v1"].contains(u.path) { return Profile.deepseek.base }
        return u.path.isEmpty ? s + "/v1" : s
    }
    /// The service's own spelling of a model called out by name: "Demo 1.2 Vision" is its "demo-1.2-vision".
    static func match(_ want: String, _ ids: [String]) -> String? {
        let q = want.folded; guard !q.isEmpty else { return nil }
        return ids.first { $0.folded == q } ?? ids.filter { $0.folded.contains(q) }.min { $0.count < $1.count }
    }
    static var all: [Profile] {
        get { lock.withLock { mem } }
        set { if Prefs.headless { lock.withLock { mem = newValue } } }
    }
    static func update(_ id: String, _ f: (inout Profile) -> Void) { lock.withLock { if let i = mem.firstIndex(where: { $0.id == id }) { f(&mem[i]); keep(mem[i]) } } }
    /// "fast" acts; "deep" advises and accepts the finished work. Both are the same model.
    static func pick(_ role: String) -> Profile { lock.withLock { mem.first { $0.id == picks[role] } ?? mem[0] } }
    static func choose(_ role: String, _ id: String) { lock.withLock { picks[role] = id } }

    // MARK: check-up — synthetic pictures only, nothing from the screen

    private struct Shape { let name: String; let at: CGPoint }
    private static func board(_ size: CGSize) -> (Data, [Shape])? {
        guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 0.96, alpha: 1)); c.fill(CGRect(origin: .zero, size: size))
        let colors: [(String, CGColor)] = [("红色", CGColor(red: 0.9, green: 0.15, blue: 0.15, alpha: 1)), ("蓝色", CGColor(red: 0.13, green: 0.35, blue: 0.92, alpha: 1)), ("绿色", CGColor(red: 0.1, green: 0.62, blue: 0.27, alpha: 1)), ("黄色", CGColor(red: 0.97, green: 0.72, blue: 0.05, alpha: 1)), ("紫色", CGColor(red: 0.55, green: 0.22, blue: 0.86, alpha: 1)), ("黑色", CGColor(gray: 0.05, alpha: 1))]
        var out: [Shape] = []
        for (n, col) in colors {
            var p = CGPoint.zero
            for _ in 0..<200 { p = CGPoint(x: .random(in: 60...(size.width - 60)), y: .random(in: 60...(size.height - 60))); if out.allSatisfy({ hypot($0.at.x - p.x, $0.at.y - p.y) > 120 }) { break } }
            c.setFillColor(col); c.fillEllipse(in: CGRect(x: p.x - 18, y: size.height - p.y - 18, width: 36, height: 36))
            out.append(Shape(name: n, at: p))
        }
        guard let img = c.makeImage(), let j = LiveView.jpeg(CIImage(cgImage: img)) else { return nil }
        return (j, out)
    }

    /// Learns the coordinate convention, whether commands come back clean, and how fast the model is.
    static func check(_ p0: Profile) async -> Profile {
        var p = p0
        // An uneven size keeps the three conventions apart.
        let size = CGSize(width: 1500, height: 840)
        guard let (jpeg, shapes) = board(size) else { return p }
        do {
            p.space = .milli
            let ask = "用户说：依次点一下图里的这些圆，每个只点一次：" + shapes.map { $0.name + "圆" }.joined(separator: "、") + "\n[目标] 测试板「体检」前台\n[截图] 目标窗口，\(Int(size.width))×\(Int(size.height)) 像素\n[控件] 这个应用不提供控件信息，看截图用坐标操作"
            var lines: [String] = []
            let g = try await Brain.shared.once([Msg(role: "system", text: Brain.system(p)), Msg(role: "user", text: ask, image: jpeg)], think: false, as: p, why: .trial, claim: { true }, onTail: { _ in }) { lines.append($0) }
            // `once` may have learned what this service refuses.
            p.refuses = all.first { $0.id == p.id }?.refuses ?? p.refuses
            let pts = lines.compactMap { l -> (Double, Double)? in
                guard l.contains("click") || l.contains("点") else { return nil }
                let n = l.split { !"0123456789.".contains($0) }.compactMap { Double($0) }
                return n.count >= 2 ? (n[n.count == 2 ? 0 : n.count - 2], n[n.count == 2 ? 1 : n.count - 1]) : nil
            }
            var best = (Space.milli, -1)
            for s in Space.allCases {
                let hit = zip(pts, shapes).filter { q, t in let d = s.decode(q.0, q.1, size); return hypot(d.0 / 1000 * size.width - t.at.x, d.1 / 1000 * size.height - t.at.y) < 26 }.count
                if hit > best.1 { best = (s, hit) }
            }
            p.space = best.0
            let told = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let clean = told.filter { if case .bad = Parser.parse($0, lenient: true) { return false }; return true }.count

            // Second question: read a control list and act on it in order.
            let pad = "用户说：算 58 加 7\n[目标] 计算器「计算器」前台\n[截图] 这轮没有附图\n[控件]\n" + ["7", "8", "9", "加", "4", "5", "6", "减", "0", "等于", "清除"].enumerated().map { "#\($0.offset + 1) button \"\($0.element)\"" }.joined(separator: "\n")
            var got: [String] = []
            _ = try await Brain.shared.once([Msg(role: "system", text: Brain.system(p)), Msg(role: "user", text: pad)], think: false, as: p, why: .trial, claim: { true }, onTail: { _ in }) { got.append($0) }
            let seq = got.compactMap { l -> Int? in if case .command(.click(.elem(let n), _, _)) = Parser.parse(l) { return n }; return nil }
            let right = seq.drop { $0 == 11 }.elementsEqual([6, 2, 4, 1, 10])

            p.fit = best.1 >= 5 && right && clean * 10 >= told.count * 9
            p.report = "看图 \(best.1)/6，坐标 \(p.space.label)，命令 \(clean)/\(told.count) 行合规，读控件\(right ? "正确" : "有误")，首字 \(String(format: "%.1f", g.ttft / 1000)) 秒"
            if p.fit == false { p.report += best.1 < 5 ? "。看图不够准，不建议用来操作" : "。不建议做主力" }
        } catch { p.fit = false; p.report = "没通过：\(error.localizedDescription)" }
        let done = p
        update(p.id) { $0 = done }
        Trace.shared.log("checkup", ["model": p.model, "report": p.report])
        return p
    }
}

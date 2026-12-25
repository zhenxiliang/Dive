import CoreAudio
import Foundation

/// Repairs what dictation gets wrong. The system recogniser ignores custom vocabulary, so likely words are matched
/// by sound here and passed on as hints; the model decides from the whole sentence.
enum Hearing {
    static let common = ["Skydive", "Chrome", "Safari", "YouTube", "DeepSeek", "ChatGPT", "Claude", "Codex", "GitHub", "Gemini", "Dive", "基模", "大模型", "基础模型", "多模态", "提示词", "智能体", "开源"]
    /// Foreign names as Chinese speakers' words come out in dictation.
    private static let sounds: [String: String] = ["连击": "点击", "克鲁姆": "Chrome", "克罗姆": "Chrome", "克洛姆": "Chrome", "酷乐姆": "Chrome", "油吐伯": "YouTube", "优兔": "YouTube", "迪普西克": "DeepSeek", "克劳德": "Claude", "吉特哈布": "GitHub"]

    private static let lock = NSLock()
    private static var said: [Character: String] = [:]
    static func pinyin(_ c: Character) -> String {
        if let p = lock.withLock({ said[c] }) { return p }
        let s = NSMutableString(string: String(c))
        CFStringTransform(s, nil, kCFStringTransformToLatin, false); CFStringTransform(s, nil, kCFStringTransformStripDiacritics, false)
        let p = (s as String).lowercased()
        lock.withLock { said[c] = p }
        return p
    }
    /// How far apart two words of the same length sound, in letters.
    static func apart(_ a: String, _ b: String) -> Int { a.count == b.count ? zip(a, b).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : distance(Array(pinyin($1.0)), Array(pinyin($1.1)))) } : 99 }
    /// An app named after "打开" and the like, recognised by its sound. Only there: 照片 and 地图 are ordinary words elsewhere.
    static func app(_ s: String) -> (heard: String, maybe: String)? {
        guard let m = s.range(of: "打开一下|打开|启动|切换到|切到|切回|关闭|关掉|退出|回到", options: .regularExpression) else { return nil }
        let rest = Array(String(s[m.upperBound...]).trimmingCharacters(in: .whitespaces).prefix(8))
        var best: (String, String, Int)?
        for n in Apps.spokenNames where n.allSatisfy(isHan) && rest.count >= n.count {
            let part = String(rest.prefix(n.count))
            if part == n { return nil }
            guard part.allSatisfy(isHan) else { continue }
            let d = apart(part, n)
            // Two-syllable names must sound the same; longer ones may be a little off.
            if d <= (n.count >= 4 ? 2 : n.count == 3 ? 1 : 0), best == nil || d < best!.2 { best = (part, n, d) }
        }
        return best.map { ($0.0, $0.1) }
    }
    private static func isHan(_ c: Character) -> Bool { c.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) } }
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var d = Array(0...b.count)
        for i in 0..<a.count { var p = d[0]; d[0] = i + 1; for j in 0..<b.count { let q = d[j + 1]; d[j + 1] = min(q + 1, d[j] + 1, p + (a[i] == b[j] ? 0 : 1)); p = q } }
        return d[b.count]
    }
    /// Consonants only, with silent and look-alike letters folded: Chrome, Croom and Crom all become "crm".
    private static func bones(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ch", with: "c").replacingOccurrences(of: "ph", with: "f").replacingOccurrences(of: "ck", with: "k").filter { !"aeiouyhw".contains($0) } }
    static func alike(_ a: String, _ b: String) -> Bool {
        let x = Array(a.lowercased()), y = Array(b.lowercased())
        guard x != y, x.count >= 4, y.count >= 4, abs(x.count - y.count) <= 3 else { return false }
        if bones(a) == bones(b), bones(a).count >= 3 { return true }
        return Double(distance(x, y)) / Double(max(x.count, y.count)) <= 0.34
    }
    /// The consonants of a word by kind, as they are told apart by ear: p and b, t and d, k and g, s and its like, l and r.
    private static func frame(_ s: String) -> [Character] {
        var out: [Character] = []
        let t = Array(s.lowercased().replacingOccurrences(of: "chr", with: "kr").replacingOccurrences(of: "ph", with: "f").replacingOccurrences(of: "ck", with: "k").replacingOccurrences(of: "x", with: s.first.map(isHan) == true ? "s" : "ks"))
        for (i, c) in t.enumerated() {
            let n = i + 1 < t.count ? t[i + 1] : " ", soft = "eiy".contains(n)
            let k: Character? = switch c { case "b", "p": "P"; case "d", "t": "T"; case "g", "k", "q": "K"; case "c": soft || n == "h" ? "S" : "K"; case "s", "z", "j", "x": "S"; case "l", "r": "L"; case "m": "M"; case "n": "N"; case "f", "v": "F"; default: nil }
            if let k { out.append(k) }
        }
        return out
    }
    /// Those among many words that sound like some part of what was heard, the closest first. Looser than a hint: it only decides which
    /// words the speech model is told to expect when it listens again, and the sound itself settles it.
    static func near(_ s: String, _ words: [String], most: Int = 6) -> [String] {
        let c = Array(s.filter { !"，。！？、,.!? 《》“”\"".contains($0) }), p = c.map { isHan($0) ? Array(pinyin($0)) : Array($0.lowercased()) }
        var out: [(w: String, d: Double)] = []
        let latin = s.split(whereSeparator: { !($0.isASCII && $0.isLetter) }).map(String.init)
        // One entry for each syllable or foreign word, with its consonants.
        var sounds: [[Character]] = [], cur = ""
        for x in s { if x.isASCII && x.isLetter { cur.append(x) } else { if !cur.isEmpty { sounds.append(frame(cur)); cur = "" }; if isHan(x) { sounds.append(frame(pinyin(x))) } } }
        if !cur.isEmpty { sounds.append(frame(cur)) }
        for w in words where w.count >= 2 && w.count <= 24 {
            let want = Array(w)
            guard want.allSatisfy(isHan) else {
                if latin.contains(where: { t in t.lowercased() == w.lowercased() }) { continue }
                if latin.contains(where: { t in w.split(separator: " ").contains { alike(t, String($0)) } }) { out.append((w, 0.1)); continue }
                // A foreign name comes out as syllables that share its consonants: 克洛特 and Cloud for Claude, "G Top" for GitHub.
                let b = frame(w); guard b.count >= 3 else { continue }
                var best = 9.0
                for i in 0..<sounds.count { var run: [Character] = []; for k in i..<min(sounds.count, i + b.count + 2) { run += sounds[k]; if run.count >= b.count - 1 { best = min(best, Double(distance(run, b)) / Double(b.count)) }; if run.count > b.count { break } } }
                if best <= 0.34 { out.append((w, 0.15 + best)) }
                continue
            }
            guard c.count >= want.count else { continue }
            let q = want.map { Array(pinyin($0)) }, size = Double(q.reduce(0) { $0 + $1.count })
            var best = 9.0
            for i in 0...(c.count - want.count) {
                if c[i..<(i + want.count)].elementsEqual(want) { best = 9; break }
                var d = 0; for j in q.indices { d += min(distance(p[i + j], q[j]), 4); if Double(d) > size * 0.5 { break } }
                best = min(best, Double(d) / size)
            }
            if best <= 0.42 { out.append((w, best)) }
        }
        return out.sorted { $0.d < $1.d }.prefix(most).map(\.w)
    }
    /// What somebody asked to have opened, when there is no such app: the installed ones that sound most like it. "Lombregge", "language" and
    /// even "让便笺" are how Longbridge came out. Freer than elsewhere, since an app is what is expected at that place.
    /// `lately`: apps named a while ago, which are the likeliest to be named again.
    static func called(_ s: String, _ apps: [String], most: Int = 2, sure: Bool = false, lately: [String] = []) -> [String] {
        guard let r = s.range(of: "(打开|启动|切到|切换到|进入|回到|关掉|关闭|退出)(一下|我的|那个|这个|我|的|应用程序|应用|软件|程序|app|App|APP|叫|，|,|。| )*", options: [.regularExpression, .backwards]) ?? s.range(of: "(应用程序|应用|软件)(叫|是|，|,|。| )*", options: [.regularExpression, .backwards]) else { return [] }
        let name = s[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " “”\"「」《》")).prefix { !"，。！？；、,!?;看然搜找查帮把吧”」》".contains($0) }.trimmingCharacters(in: .whitespaces)
        let known = Set(apps.map(\.folded)); guard name.count > 1, name.count < 24, !known.contains(name.folded) else { return [] }
        func sound(_ x: String) -> [Character] { var out: [Character] = [], cur = ""; for c in x { if isHan(c) { if !cur.isEmpty { out += frame(cur); cur = "" }; out += frame(pinyin(c)) } else if c.isLetter { cur.append(c) } }; if !cur.isEmpty { out += frame(cur) }; return out }
        func letters(_ x: String) -> [Character] { Array(x.map { isHan($0) ? pinyin($0) : String($0).lowercased() }.joined().filter(\.isLetter)) }
        let a = sound(name), b = letters(name); guard a.count > 1 else { return [] }
        let l = apps.compactMap { w -> (String, Double)? in
            let x = sound(w), y = letters(w); guard x.count > 2, y.count > 3 else { return nil }
            let d = Double(distance(a, x)) / Double(max(a.count, x.count)), e = Double(distance(b, y)) / Double(max(b.count, y.count))
            let again = !sure && lately.contains(w)
            return d <= (again ? 0.65 : 0.5) && d + e <= (sure ? 0.9 : again ? 1.4 : 1.22) ? (w, d + e - (again ? 0.6 : 0)) : nil
        }
        return l.sorted { $0.1 < $1.1 }.prefix(most).map(\.0)
    }
    /// Whether two hearings of one sentence are the same but for one word.
    static func agree(_ a: String, _ b: String, but w: String) -> Bool {
        let bare: (String) -> [Character] = { $0.lowercased().filter { $0.isLetter || $0.isNumber } }, x = bare(a), y = bare(b.replacingOccurrences(of: w, with: ""))
        guard abs(x.count - y.count - w.count) <= max(2, w.count) else { return false }
        guard !y.isEmpty else { return x.count <= w.count + 1 }
        // How much of the rest turns up in the first hearing, in the same order.
        var d = [Int](repeating: 0, count: x.count + 1)
        for c in y { var p = 0; for i in x.indices { let q = d[i + 1]; d[i + 1] = c == x[i] ? p + 1 : max(q, d[i]); p = q } }
        return Double(d[x.count]) >= Double(y.count) * 0.7
    }
    static func hints(_ s: String, words: [String]) -> [(heard: String, maybe: String)] {
        var out: [(String, String)] = []
        for o in Hotwords.own where !s.contains(o.word) { for h in o.heard where s.contains(h) { out.append((h, o.word)) } }
        if let a = app(s) { out.append(a) }
        for (k, v) in sounds where s.contains(k) { out.append((k, v)) }
        let known = Set(words.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
        for t in s.split(whereSeparator: { !($0.isASCII && $0.isLetter) }).map(String.init) where !known.contains(t.lowercased()) {
            if let w = words.first(where: { w in !w.contains(where: isHan) && w.split(separator: " ").contains { alike(t, String($0)) } }) { out.append((t, w)) }
        }
        let chars = Array(s)
        for w in words where w.count >= 2 && w.allSatisfy(isHan) && !s.contains(w) {
            let want = w.map(pinyin)
            guard chars.count >= want.count else { continue }
            for i in 0...(chars.count - want.count) {
                let part = chars[i..<(i + want.count)]
                guard part.allSatisfy(isHan) else { continue }
                // Same sounds, or one syllable off by a single letter (yi for ji, jin for ji).
                let off = zip(part, want).map { distance(Array(pinyin($0)), Array($1)) }
                if off.reduce(0, +) <= 1 { out.append((String(part), w)); break }
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.0).inserted }
    }
    static func note(_ s: String) -> String {
        let h = hints(s, words: Hotwords.all).prefix(5), a = called(s, Apps.titles, sure: true)
        return (h.isEmpty ? "" : "\n[听写提示] 这句话是语音听写来的，这些词可能听错了：" + h.map { "「\($0.heard)」也许是「\($0.maybe)」" }.joined(separator: "，") + "。按整句意思判断。")
            + (a.isEmpty ? "" : "\n[听写提示] 要打开的那个名字，这台 Mac 上没有；读音最像的已装应用是：\(a.joined(separator: "、"))")
    }
}

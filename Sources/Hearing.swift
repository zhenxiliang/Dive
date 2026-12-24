import CoreAudio
import Foundation

/// Repairs what dictation gets wrong. The system recogniser ignores custom vocabulary, so likely words are matched
/// by sound here and passed on as hints; the model decides from the whole sentence.
enum Hearing {
    static let common = ["Chrome", "Safari", "YouTube", "DeepSeek", "ChatGPT", "Claude", "Codex", "GitHub", "Gemini", "Dive", "基模", "大模型", "基础模型", "多模态", "提示词", "智能体", "开源"]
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
    static func hints(_ s: String, words: [String]) -> [(heard: String, maybe: String)] {
        var out: [(String, String)] = []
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
        let h = hints(s, words: Hotwords.all).prefix(5)
        return h.isEmpty ? "" : "\n[听写提示] 这句话是语音听写来的，这些词可能听错了：" + h.map { "「\($0.heard)」也许是「\($0.maybe)」" }.joined(separator: "，") + "。按整句意思判断。"
    }
}

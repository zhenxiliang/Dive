import CoreGraphics
import Foundation

/// Notices going round in circles during a long task. Each spot keeps its own account:
/// picking up a card works every time, but that says nothing about the place it can never be put down.
struct Rut {
    struct Entry { var at: CGPoint, misses = 0, hits = 0, last = 0.0, look: Reflex.Small? = nil, proven = false }
    nonisolated(unsafe) static var on = true
    private(set) var spots: [Entry] = []
    /// Close enough to be the same target; aim wanders a little from one try to the next.
    private static let near = 0.035
    private func index(_ p: CGPoint) -> Int? {
        spots.indices.filter { hypot(spots[$0].at.x - p.x, spots[$0].at.y - p.y) < Self.near }.min { hypot(spots[$0].at.x - p.x, spots[$0].at.y - p.y) < hypot(spots[$1].at.x - p.x, spots[$1].at.y - p.y) }
    }
    mutating func note(_ p: CGPoint, worked: Bool, now: Double, look: Reflex.Small? = nil) {
        let i = index(p) ?? { spots.append(Entry(at: p)); return spots.count - 1 }()
        if worked { spots[i].hits += 1; spots[i].misses = 0; spots[i].proven = true } else { spots[i].misses += 1; spots[i].hits = 0; spots[i].at = p; spots[i].look = look }
        spots[i].last = now
        if spots.count > 60 { spots.removeFirst(20) }
    }
    /// How long a spot is left alone: three tries are free, then 6, 12, 24 and at most 45 seconds.
    static func rest(_ misses: Int) -> Double { misses < 3 ? 0 : min(45_000, 6000 * pow(2, Double(misses - 3))) }
    /// Why not to click here right now. Something clearly new at the spot lifts it.
    func blocked(_ p: CGPoint, now: Double, look: Reflex.Small? = nil) -> String? {
        guard Self.on, let i = index(p) else { return nil }
        // A card that worked before and shows nothing now is most likely still picked up.
        let s = spots[i], wait = Self.rest(s.proven ? s.misses - 3 : s.misses) - (now - s.last)
        guard wait > 0 else { return nil }
        if let a = s.look, let b = look, Reflex.differs(a, b, at: p, radius: 5, over: 20) { return nil }
        return "没点：这个位置已经试了 \(s.misses) 次都没反应，\(Int((wait / 1000).rounded(.up))) 秒内不再点。换一个位置，或者先做别的"
    }
    func misses(_ p: CGPoint) -> Int { index(p).map { spots[$0].misses } ?? 0 }
    func tried(_ p: CGPoint) -> Bool { index(p) != nil }
    /// Whether this spot has answered before.
    func proven(_ p: CGPoint) -> Bool { index(p).map { spots[$0].proven } ?? false }
    /// Something else was picked up a moment ago, so this click was meant to put it down.
    func placing(_ p: CGPoint, now: Double) -> Bool { spots.contains { $0.proven && now - $0.last < 5000 && hypot($0.at.x - p.x, $0.at.y - p.y) >= Self.near } }
    /// The place that keeps refusing, still fresh enough to matter.
    func worst(now: Double) -> Entry? { spots.filter { $0.misses >= ($0.proven ? 6 : 3) && now - $0.last < 30_000 + Self.rest($0.misses) }.max { $0.misses < $1.misses } }
    /// Success at a spot already used three times or more, while another keeps refusing, is not progress.
    func idle(_ p: CGPoint, now: Double) -> Bool { guard Self.on, let w = worst(now: now), let i = index(p) else { return false }; return spots[i].hits >= 3 && hypot(w.at.x - p.x, w.at.y - p.y) >= Self.near }
    /// Told to the model in so many words, with the two steps it is swinging between.
    func warning(now: Double) -> String? {
        guard Self.on, let w = worst(now: now) else { return nil }
        func say(_ p: CGPoint) -> String { "(\(Int((p.x * 1000).rounded())), \(Int((p.y * 1000).rounded())))" }
        let other = spots.filter { $0.hits >= 3 && now - $0.last < 20_000 }.max { $0.hits < $1.hits }
        return "你在原地打转：" + (other.map { "点 \(say($0.at)) 每次都有反应，但" } ?? "") + "点 \(say(w.at)) 已经 \(w.misses) 次没有任何反应。" + (other == nil ? "" : "前一步有反应不代表整件事成了。")
            + "点它现在没有用，想想为什么，换个做法或者先做别的"
    }
}

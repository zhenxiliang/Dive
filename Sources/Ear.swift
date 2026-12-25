import Foundation

/// One sentence as heard. The number stays the same while its wording is still being revised.
struct Utterance: Equatable {
    struct Piece: Equatable { var s: String; var mine: Bool }
    let id: Int; let at: Double; var text: String
    var who = Who.off
    /// Filled in only when more than one voice was heard.
    var words: [Piece] = []
    init(id: Int, at: Double, text: String, who: Who = .off, words: [Piece] = []) { self.id = id; self.at = at; self.text = text; self.who = who; self.words = words }

    /// What the owner said, without what others threw in.
    var own: String { who == .other ? "" : words.isEmpty ? text : words.filter(\.mine).map(\.s).joined() }
    /// What the owner said after `fed`; nil when the wording was revised.
    func own(after fed: String) -> String? {
        let full = Talk.clean(text)
        guard let rest = Talk.after(fed, in: full) else { return nil }
        if who == .other { return "" }
        guard !words.isEmpty else { return rest }
        // Count back from the end, where both agree whatever was tidied away in front.
        var left = rest.folded.count, out = ""
        for w in words.reversed() {
            for c in w.s.reversed() where left > 0 { left -= String(c).folded.count; if w.mine { out.insert(c, at: out.startIndex) } }
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: " ，。；、！？,;.!?"))
    }
}

/// How much may run while the person is still speaking.
enum Hold: Equatable {
    /// They have finished: everything may run, subject to the safety gate.
    case none
    /// Prepared on a very short silence. Nothing may run yet.
    case draft
    /// They paused. Only opening and looking.
    case guess
    /// They have moved on to the next clause. Reversible steps for the clauses already finished.
    case live
}

/// What the listening side may ask of the acting side. Nothing else passes between them.
@MainActor protocol Hands: AnyObject {
    var busy: Bool { get }
    /// Something has already been done for the sentence being spoken.
    var acted: Bool { get }
    /// Dive asked a question and is waiting for the answer.
    var awaiting: Bool { get }
    /// When the yes-or-no question on the screen appeared.
    var askedAt: Double? { get }
    func start(_ goal: String, hold: Hold)
    func allow(_ h: Hold)
    func add(_ s: String, urgent: Bool, goal: String?)
    func also(_ s: String, urgent: Bool)
    func release(_ goal: String)
    func retreat()
    func halt()
    func freeze(_ on: Bool)
    func answer(_ yes: Bool)
    func ignored(_ s: String, sure: Bool)
    /// Somebody else was talking. `yes`: they, or a voice that could not be told, answered a question meant for the owner.
    func stranger(_ len: Int, yes: Bool)
}
@MainActor protocol Judge: AnyObject {
    /// `at`: when the sentence began.
    @discardableResult func weigh(_ s: String, during: String?, at: Double) -> Task<Bool, Never>
    /// Another app began recording around then, so the sentence may have been for that app.
    func contested(_ at: Double) -> Bool
    func note(_ s: String)
    func speaker(since: Double) -> Who
    /// Not taken for a task. It is remembered: the next sentence may show that it was one.
    func missed(_ s: String, judged: Bool)
    /// Whether the model was really asked about it, or it had to wait its turn.
    func asked(_ s: String) -> Bool
    /// The whole of a request that was said in pieces, once its last piece has been judged.
    func full(_ s: String) -> String
    /// Something said a moment ago is still undecided.
    var pending: Bool { get }
    func forget()
}
extension Judge {
    func missed(_ s: String, judged: Bool) {}
    func asked(_ s: String) -> Bool { true }
    func full(_ s: String) -> String { s }
    var pending: Bool { false }
    func forget() {}
}

/// Decides what each sentence is and whom it is for, and hands the result to the acting side.
@MainActor final class Ear {
    enum State: Equatable {
        case idle
        /// Work prepared on what was heard at a pause.
        case guess(Int, String)
        /// Being carried out while the person talks; the text is what has been handed over so far.
        case live(Int, String)
    }
    private(set) var state = State.idle
    private unowned let hands: Hands
    private let judge: Judge
    /// Sentences up to this number are no longer wanted: a verdict that arrives late changes nothing.
    private var void = 0
    private var last = 0
    private var steady = "", resting = "", frozen = false, strangers = 0, handedAt = 0.0
    /// The sentence without what other people threw in.
    private var kept = ""
    private func keep(_ new: String) -> String { kept += new.isEmpty ? "" : "，" + new; return kept }
    /// Clauses are judged one after another, so they are handed over in the order they were said.
    private var chain: Task<Void, Never>?

    static let stops: Set<String> = ["停", "停下", "停下来", "停止", "停停", "停一下", "别动", "先别动", "取消", "等等", "等一下", "暂停", "stop"]
    /// Words nobody says to a friend by accident. "好" and "可以" are not among them.
    static let yes: Set<String> = ["确认", "确认发送", "确认删除", "确认提交", "确认执行", "确认点击", "dive确认", "确认确认"]
    static let no: Set<String> = ["取消", "不要", "不行", "算了", "别发", "不发", "不可以", "不确认", "别点", "不用了"]

    /// Said after something Dive did not take up: "对，做吧".
    static let assent: Set<String> = ["对", "对的", "对啊", "对呀", "是", "是的", "是啊", "没错", "好", "好的", "行", "可以", "做", "做吧", "做啊", "去吧", "去做", "去做吧", "快点", "快做", "执行", "就这个", "继续", "可以做"]
    static let vague: Set<String> = ["好", "好的", "好呀", "好啊", "可以", "行", "行吧", "对", "对的", "是", "是的", "确定", "同意", "发吧", "发送", "嗯好", "ok"]

    init(_ h: Hands, _ j: Judge) { hands = h; judge = j }

    /// The words alone settle most sentences, but not while the person may be dictating "帮我写封邮件" to something else.
    private func rule(_ s: String, _ at: Double, busy: Bool = false) -> Aim.Kind {
        let k = Aim.rule(s, busy: busy || judge.pending)
        return k == .task && !Aim.called(s) && judge.contested(at) ? .unsure : k
    }

    // MARK: while they speak

    func partial(_ u: Utterance) {
        last = max(last, u.id)
        guard u.id > void else { return }
        let s = Talk.clean(u.text), f = s.folded
        // "停" takes hold at once, but only the finished sentence decides: it may turn out to be "等等我".
        if (hands.busy || state != .idle), Self.stops.contains(f) { if !frozen { frozen = true; hands.freeze(true) }; return }
        thaw()
        guard hands.askedAt == nil, let step = Talk.step(s) else { return }
        // The recogniser still revises; act only on wording that has stayed the same.
        guard step.folded == steady else { steady = step.folded; return }
        if case .guess(u.id, let t) = state {
            let first = Talk.opening(step)
            if t.folded == first.folded {
                // What was prepared at the pause turns out to be the first step: let it go ahead.
                Trace.shared.log("live", ["s": first, "ready": true])
                state = .live(u.id, t); strangers = 0; kept = t; handedAt = nowMs(); hands.allow(.live)
            } else if !hands.acted, rule(first, u.at) == .task { hands.retreat(); state = .idle }
        }
        switch state {
        case .idle where !hands.busy:
            // Only the opening clause is known to be for Dive. The rest follows one by one, each judged on its own.
            let first = Talk.opening(step)
            guard rule(first, u.at) == .task, judge.speaker(since: u.at) != .other else { return }
            handedAt = nowMs()
            Trace.shared.log("live", ["s": first])
            state = .live(u.id, first); strangers = 0; kept = first
            hands.start(first, hold: .live)
            if first.folded != step.folded { partial(u) }
        case .live(u.id, let fed):
            guard let new = Talk.after(fed, in: step), new.folded.count >= 2 else { return }
            state = .live(u.id, step)
            clause(new, after: fed, u.id, u.at)
        default: break
        }
    }
    /// A further clause of a sentence under way. Somebody else may be talking by now, so each one is judged.
    private func clause(_ new: String, after fed: String, _ id: Int, _ at: Double) {
        // Recognition trails speech by about half a second.
        let whose = judge.speaker(since: handedAt - 500), alien = whose == .other
        handedAt = nowMs()
        // The owner changing their mind needs no second opinion.
        let fix = !alien && Talk.isCorrection(new), sure = !alien && (rule(new, at) == .task || fix && whose == .me)
        if fix { hands.freeze(true) }
        let verdict = sure || alien ? nil : judge.weigh(new, during: fed, at: at)
        link { [self] in
            let ok = alien ? false : sure ? true : await verdict!.value
            if fix, !frozen { hands.freeze(false) }
            guard id > void else { return }
            if ok {
                strangers = 0
                hands.allow(.live)
                hands.add("用户接着说：\(new)\(Hearing.note(new))", urgent: fix, goal: keep(new))
            } else {
                strangers += 1
                Trace.shared.log("stranger", ["len": new.count])
                // Three in a row: the person has stopped talking to Dive and the room has taken over.
                if strangers >= 3, case .live(id, _) = state { state = .idle; void = max(void, id); hands.release(kept) }
            }
        }
    }
    private func link(_ f: @escaping @MainActor () async -> Void) {
        let before = chain
        chain = Task { await before?.value; if !Task.isCancelled { await f() } }
    }
    private func thaw() { if frozen { frozen = false; hands.freeze(false) } }

    /// A very short silence: get ready, run nothing.
    func lull(_ u: Utterance) { quiet(u, hold: .draft) }
    /// A real pause, with the wording settled.
    func pause(_ u: Utterance) { quiet(u, hold: .guess) }
    private func quiet(_ u: Utterance, hold: Hold) {
        last = max(last, u.id)
        let s = Talk.clean(u.own)
        if u.who == .other { if case .guess(u.id, _) = state, !hands.acted { hands.retreat(); state = .idle }; return }
        guard u.id > void, hands.askedAt == nil, !Self.stops.contains(s.folded), !Talk.isNoise(s), !Talk.isDangling(s) else { return }
        switch state {
        case .guess(u.id, let t):
            if t.folded == s.folded { if hold == .guess { hands.allow(.guess) }; return }
            if hands.acted { return }
            hands.retreat(); state = .idle
        case .live(u.id, let fed):
            // Asked now, so the answer is there when the sentence ends.
            if let rest = u.own(after: fed), rest.folded.count >= 2, rule(rest, u.at) != .task { judge.weigh(rest, during: fed, at: u.at) }
            return
        case .idle: break
        default: return
        }
        let kind = hands.awaiting ? .unsure : rule(s, u.at, busy: hands.busy)
        if hands.busy { if kind == .unsure { judge.weigh(s, during: nil, at: u.at) }; return }
        switch kind {
        case .chat: return
        case .task: state = .guess(u.id, s); hands.start(s, hold: hold)
        case .unsure:
            resting = s
            let v = judge.weigh(s, during: nil, at: u.at)
            guard hold == .guess else { return }
            Task { [self] in
                guard await v.value, resting == s, state == .idle, !hands.busy, u.id > void, u.id == last else { return }
                state = .guess(u.id, s); hands.start(judge.full(s), hold: .guess)
            }
        }
    }
    /// They went on after a pause.
    func resumed(_ id: Int) {
        resting = ""
        guard case .guess(id, let t) = state else { return }
        // Something was opened already: keep it and carry on from there.
        if hands.acted { state = .live(id, t); strangers = 0; kept = t } else { hands.retreat(); state = .idle }
    }

    // MARK: the sentence is over

    func final(_ u: Utterance) {
        last = max(last, u.id); resting = ""; steady = ""
        let s = Talk.clean(u.own), said = Talk.clean(u.text), f = said.folded, mine = { () -> Bool in switch self.state { case .guess(u.id, _), .live(u.id, _): return true; default: return false } }()
        guard u.id > void else { if mine { state = .idle }; return }
        let tail = said.split(whereSeparator: { "，。；！？,;!?".contains($0) }).last.map { String($0).folded } ?? ""
        if Self.stops.contains(f), hands.askedAt == nil || !Self.no.contains(f) { stopped(); hands.halt(); return }
        if mine, case .live = state, Self.stops.contains(tail) { stopped(); hands.halt(); return }
        if hands.busy, u.who != .other, hands.askedAt == nil || !Self.no.contains(f), Talk.callsOff(said) { Trace.shared.log("called_off"); stopped(); hands.halt(); return }
        thaw()
        if let t = hands.askedAt {
            // A yes counts only if it was said after the question appeared.
            if Self.yes.contains(f) {
                // Only the owner can say yes, and only to Dive. Whenever that cannot be told, they are asked to use the button.
                if u.at > t + 200 { if u.who == .me || u.who == .off, !judge.contested(u.at) { hands.answer(true) } else { hands.stranger(f.count, yes: true) } }
                return
            }
            if Self.no.contains(f) { hands.answer(false); return }
            // Said to anyone in the room as easily as to Dive. The bar tells them what to say instead.
            if Self.vague.contains(f) { return }
        }
        if s.folded.isEmpty, !f.isEmpty { hands.stranger(f.count, yes: false) }
        if Talk.isNoise(s), !(state == .idle && judge.pending && Self.assent.contains(s.folded)) {
            if mine { if case .live = state { link { [self] in hands.release(kept) } } else { hands.retreat() }; state = .idle }
            return
        }
        switch state {
        case .guess(u.id, let t):
            state = .idle
            if t.folded == s.folded { let w = judge.full(s); judge.note(s); Trace.shared.log("spec_hit"); hands.release(w); return }
            Trace.shared.log("spec_miss")
            guard hands.acted else { hands.retreat(); decide(u, s); return }
            judge.note(s)
            hands.add("用户说完了，完整的话是：\(s)\(Hearing.note(s))\n已经做过的不要重复，做得不对的改过来", urgent: true, goal: s)
            hands.release(s)
        case .live(u.id, let fed):
            state = .idle
            judge.note(s)
            guard let rest = u.own(after: fed) else {
                link { [self] in
                    hands.add("用户说完了，听写有修正，完整的话是：\(s)\(Hearing.note(s))\n已经做过的不要重复，做得不对的改过来", urgent: true, goal: s); hands.release(s)
                }
                return
            }
            Trace.shared.log("live_end", ["rest": rest])
            let sure = rest.folded.isEmpty || rule(rest, u.at) == .task, v = sure ? nil : judge.weigh(rest, during: fed, at: u.at)
            link { [self] in
                let ok = sure ? true : await v!.value
                guard u.id > void else { return }
                if ok, !rest.folded.isEmpty { hands.add("用户说完了，最后说的是：\(rest)\(Hearing.note(rest))", urgent: Talk.isCorrection(rest), goal: keep(rest)) }
                hands.release(kept)
            }
        default: decide(u, s)
        }
    }
    /// Goes to the acting side only if it is meant for Dive. When in doubt, nothing happens.
    private func decide(_ u: Utterance, _ s: String) {
        switch hands.awaiting ? .unsure : rule(s, u.at, busy: hands.busy) {
        case .task: give(s)
        case .chat: judge.missed(s, judged: true); hands.ignored(s, sure: true)
        case .unsure:
            let v = judge.weigh(s, during: nil, at: u.at)
            Task { [self] in
                let ok = await v.value
                guard u.id > void else { return }
                if ok { give(s) } else { judge.missed(s, judged: judge.asked(s)); hands.ignored(s, sure: false) }
            }
        }
    }
    /// Recognised a little late, or picked up again: it is carried out all the same.
    func late(_ s: String) { guard state == .idle else { judge.missed(s, judged: true); return }; Trace.shared.log("late"); give(s) }
    private func give(_ said: String) {
        let s = judge.full(said)
        judge.note(said)
        guard hands.busy else { hands.start(s, hold: .none); return }
        let fix = Talk.isCorrection(s)
        // Changing one's mind takes the question off the table.
        if fix, hands.askedAt != nil { hands.answer(false) }
        hands.also(s, urgent: fix)
    }

    // MARK: everything else that can end a sentence

    /// Switched off on purpose: what was said so far still counts.
    func off(_ u: Utterance?) {
        if let u, !u.text.folded.isEmpty { final(u) } else { lost() }
    }
    /// The microphone failed. The unfinished sentence is dropped; finished clauses stand.
    func lost() {
        thaw(); resting = ""; steady = ""
        switch state {
        case .guess: hands.retreat()
        case .live: link { [self] in hands.release(kept) }
        case .idle: break
        }
        state = .idle
    }
    /// The stop button, Esc twice, or a spoken stop.
    func stopped() { void = max(void, last); state = .idle; chain?.cancel(); chain = nil; frozen = false; resting = ""; steady = ""; judge.forget() }
    func typed(_ s: String) {
        switch state { case .guess: hands.retreat(); case .live: hands.release(kept); case .idle: break }
        state = .idle; resting = ""
        if hands.busy { if hands.askedAt != nil { hands.answer(false) }; hands.also(s, urgent: Talk.isCorrection(s)) } else { hands.start(s, hold: .none) }
    }
}

import Charts
import SwiftUI

/// The page of figures: the totals, one of them drawn day by day, and below that every task with what it took.
struct UsageView: View {
    enum Face: String, CaseIterable {
        case yuan = "花费", tokens = "Token", n = "请求", hit = "缓存命中"
        func say(_ s: Ledger.Sum) -> String { switch self { case .yuan: Ledger.money(s); case .tokens: Ledger.tokens(s.tokens); case .n: s.n.formatted(); case .hit: s.hit.map { String(format: "%.0f%%", $0 * 100) } ?? "—" } }
        func value(_ s: Ledger.Sum) -> Double { switch self { case .yuan: s.yuan; case .tokens: Double(s.tokens); case .n: Double(s.n); case .hit: (s.hit ?? 0) * 100 } }
    }
    enum Order: String { case at, n, tokens, yuan }
    static let teal = Color(red: 0.06, green: 0.55, blue: 0.53)
    @ObservedObject var book = Ledger.shared
    @State var span = Ledger.Span.week
    @State var face = Face.yuan
    @State var models = false
    @State var order = Order.at
    @State var open: Int?
    @State private var most = 20
    @State private var over: Int?

    var body: some View {
        let g = book.digest(span)
        Section {
            HStack {
                Text("用量").font(.system(size: 26, weight: .bold)); Spacer()
                Picker("", selection: $span) { ForEach(Ledger.Span.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().controlSize(.large).fixedSize()
            }
            .listRowSeparator(.hidden)
            HStack(spacing: 0) { ForEach(Face.allCases, id: \.self) { f in big(f, g.all) } }
            HStack(spacing: 0) {
                small("新输入", Ledger.tokens(g.all.fresh)); small("缓存过的输入", Ledger.tokens(g.all.cached)).help("前面发过、模型还记得的内容，价格低很多"); small("输出", Ledger.tokens(g.all.out)); small("做了", "\(g.deeds.count) 件事")
            }
            chart(g).frame(height: 170).padding(.vertical, 6)
        }
        Section {
            HStack {
                Picker("", selection: $models) { Text("任务 \(g.deeds.count)").tag(false); Text("模型 \(g.models.count)").tag(true) }.pickerStyle(.segmented).labelsHidden().controlSize(.large).fixedSize()
                Spacer()
            }
            if models { modelTable(g) } else { taskTable(g) }
        }
    }
    private func big(_ f: Face, _ s: Ledger.Sum) -> some View {
        Button { face = f } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(f.rawValue).font(.system(size: 14)).foregroundStyle(face == f ? .primary : .secondary)
                Text(f.say(s)).font(.system(size: 26, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Capsule().fill(face == f ? Self.teal : .clear).frame(height: 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 14).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(f.rawValue) \(f.say(s))").accessibilityAddTraits(face == f ? .isSelected : [])
    }
    private func small(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(t).font(.system(size: 13)).foregroundStyle(.secondary); Text(v).font(.system(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func chart(_ g: Ledger.Digest) -> some View {
        let every = span == .today ? 4 : span == .week ? 1 : 5
        return Chart(g.bars) { b in
            BarMark(x: .value("时间", b.id), y: .value(face.rawValue, face.value(b.sum)), width: .fixed(span == .week ? 34 : span == .today ? 16 : 13))
                .foregroundStyle(Self.teal.opacity(over == nil || over == b.id ? 1 : 0.35)).cornerRadius(3)
                .annotation(position: .top, spacing: 3) { if over == b.id { Text(face.say(b.sum)).font(.system(size: 13, weight: .semibold)).monospacedDigit().fixedSize() } }
        }
        .chartXScale(domain: -0.6...(Double(g.bars.count) - 0.4))
        .chartXAxis { AxisMarks(values: g.bars.map(\.id).filter { $0 % every == 0 }) { v in AxisValueLabel(anchor: .top) { if let i = v.as(Int.self), i < g.bars.count { Text(g.bars[i].name).font(.system(size: 13)).fixedSize() } } } }
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in AxisGridLine(); AxisValueLabel { if let y = v.as(Double.self) { Text(face == .yuan ? String(format: y == y.rounded() ? "%.0f 元" : "%.2f 元", y) : face == .hit ? "\(Int(y))%" : Ledger.tokens(Int(y))).font(.system(size: 13)) } } } }
        .chartOverlay { p in GeometryReader { r in Color.clear.contentShape(Rectangle()).onContinuousHover { h in
            guard case .active(let at) = h, let f = p.plotFrame, let x: Double = p.value(atX: at.x - r[f].minX) else { over = nil; return }
            let i = Int(x.rounded()); over = g.bars.indices.contains(i) && g.bars[i].sum.n > 0 ? i : nil
        } } }
        .accessibilityLabel("\(face.rawValue)，\(span == .today ? "按小时" : "按天")")
    }

    // MARK: tables

    private static let wide: [CGFloat] = [64, 92, 96]
    private func head(_ t: String, _ o: Order?, _ w: CGFloat?) -> some View {
        Button { if let o { order = o } } label: { HStack(spacing: 3) { Text(t); if o != nil, o == order { Image(systemName: "arrow.down").font(.system(size: 10, weight: .bold)) } }.frame(maxWidth: w == nil ? .infinity : nil, alignment: .leading).frame(width: w, alignment: .trailing).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(o == nil).font(.system(size: 13)).foregroundStyle(o != nil && o == order ? .primary : .secondary)
    }
    private func figures(_ s: Ledger.Sum) -> some View {
        HStack(spacing: 0) {
            Text(s.n.formatted()).frame(width: Self.wide[0], alignment: .trailing); Text(s.bare == s.n && s.n > 0 ? "—" : Ledger.tokens(s.tokens)).frame(width: Self.wide[1], alignment: .trailing); Text(Ledger.money(s)).fontWeight(.semibold).frame(width: Self.wide[2], alignment: .trailing)
        }
        .font(.system(size: 15)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
    }
    @ViewBuilder private func taskTable(_ g: Ledger.Digest) -> some View {
        let l = order == .at ? g.deeds : g.deeds.sorted { a, b in switch order { case .n: a.sum.n > b.sum.n; case .tokens: a.sum.tokens > b.sum.tokens; default: a.sum.yuan > b.sum.yuan } }
        HStack(spacing: 0) { head("任务", .at, nil); head("请求", .n, Self.wide[0]); head("Token", .tokens, Self.wide[1]); head("花费", .yuan, Self.wide[2]) }
        if g.rest.n > 0 {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) { Text("听你说话").font(.system(size: 15, weight: .medium)); Text("判断每句话是不是要它做事").font(.system(size: 13)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
                figures(g.rest)
            }
        }
        ForEach(l.prefix(most)) { d in
            Button { open = open == d.id ? nil : d.id } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name.isEmpty ? "没有名字" : d.name).font(.system(size: 15, weight: .medium)).lineLimit(open == d.id ? 3 : 1)
                            Text(Ledger.when(d.at) + (d.end == .going ? "，正在做" : "，用了 \(Ledger.long(d.spent))" + (d.end == .stopped ? "，中途停下" : d.end == .aside ? "，先放下了" : ""))).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if d.sum.n == 0 { Text("本机做的，没花钱").font(.system(size: 15)).foregroundStyle(.secondary) } else { figures(d.sum) }
                    }
                    if open == d.id, d.sum.n > 0 {
                        HStack(spacing: 0) { small("新输入", Ledger.tokens(d.sum.fresh)); small("缓存过的输入", Ledger.tokens(d.sum.cached)); small("输出", Ledger.tokens(d.sum.out)); small("模型", d.model) }.padding(.vertical, 4)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if l.count > most { Button("再看 \(min(50, l.count - most)) 件") { most += 50 }.controlSize(.large) }
        if l.isEmpty { Text("这段时间还没做过事").font(.system(size: 15)).foregroundStyle(.secondary) }
    }
    @ViewBuilder private func modelTable(_ g: Ledger.Digest) -> some View {
        HStack(spacing: 0) { head("模型", nil, nil); head("首字", nil, 72); head("请求", nil, Self.wide[0]); head("Token", nil, Self.wide[1]); head("花费", nil, Self.wide[2]) }
        ForEach(g.models, id: \.name) { m in
            HStack(spacing: 0) {
                Text(m.name).font(.system(size: 15, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(m.sum.timed > 0 ? String(format: "%.1f 秒", m.sum.wait / Double(m.sum.timed) / 1000) : "—").font(.system(size: 15)).monospacedDigit().frame(width: 72, alignment: .trailing)
                figures(m.sum)
            }
        }
    }
}

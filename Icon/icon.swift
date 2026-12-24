import AppKit
import SwiftUI
// 图标用代码画，改颜色和形状只改这里。画布 1024，主体按苹果的 824 圆角方格。
let S = 1024.0, B = CGRect(x: 100, y: 100, width: 824, height: 824), kind = CommandLine.arguments[1], out = CommandLine.arguments[2]
let px = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3])! : 1024
func c(_ h: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: a) }
let sp = CGColorSpace(name: CGColorSpace.sRGB)!
let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: sp, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
g.scaleBy(x: Double(px) / S, y: Double(px) / S); g.setShouldAntialias(true); g.interpolationQuality = .high
// 苹果式连续圆角
func squircle(_ r: CGRect) -> CGPath { RoundedRectangle(cornerRadius: r.width * 0.2257, style: .continuous).path(in: r).cgPath }
func lin(_ cs: [(Double, CGColor)], _ a: CGPoint, _ b: CGPoint) { g.drawLinearGradient(CGGradient(colorsSpace: sp, colors: cs.map(\.1) as CFArray, locations: cs.map { CGFloat($0.0) })!, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
func rad(_ cs: [(Double, CGColor)], _ p: CGPoint, _ r: Double) { g.drawRadialGradient(CGGradient(colorsSpace: sp, colors: cs.map(\.1) as CFArray, locations: cs.map { CGFloat($0.0) })!, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: []) }
/// 圆角多边形
func round(_ v: [CGPoint], _ r: [Double]) -> CGPath {
    let p = CGMutablePath(), n = v.count
    let s = CGPoint(x: (v[n - 1].x + v[0].x) / 2, y: (v[n - 1].y + v[0].y) / 2); p.move(to: s)
    for i in 0..<n { p.addArc(tangent1End: v[i], tangent2End: v[(i + 1) % n], radius: r[i]) }
    p.closeSubpath(); return p
}
let shape = squircle(B)
g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -10 * Double(px) / S), blur: 24 * Double(px) / S, color: c(0x000000, 0.3)); g.addPath(shape); g.setFillColor(c(0x06222B)); g.fillPath(); g.restoreGState()
g.saveGState(); g.addPath(shape); g.clip()
let small = px <= 64, tilt = 28.0, night = kind != "h", O = CGPoint(x: small ? 500 : 508, y: small ? 474 : 470)
let level = 654.0, cross = CGPoint(x: O.x - 96, y: level)
// 水上、水下
lin(night ? [(0, c(0x0A171D)), (1, c(0x15505A))] : [(0, c(0xF1FFFC)), (1, c(0xA6F5E6))], CGPoint(x: 0, y: 924), CGPoint(x: 0, y: level))
func water() -> CGPath { let w = CGMutablePath(); w.move(to: CGPoint(x: 100, y: level + 6)); w.addCurve(to: CGPoint(x: 924, y: level + 6), control1: CGPoint(x: 330, y: level - 20), control2: CGPoint(x: 690, y: level - 26)); w.addLine(to: CGPoint(x: 924, y: 100)); w.addLine(to: CGPoint(x: 100, y: 100)); w.closeSubpath(); return w }
g.saveGState(); g.addPath(water()); g.clip()
lin(night ? kind == "i" ? [(0, c(0x4BEAD3)), (0.36, c(0x15A79C)), (0.76, c(0x086069)), (1, c(0x053A47))] : [(0, c(0x2CC9B8)), (0.4, c(0x0E7F80)), (1, c(0x052F3C))] : [(0, c(0x2FD3C0)), (0.38, c(0x109A95)), (0.78, c(0x075560)), (1, c(0x053644))], CGPoint(x: 0, y: level), CGPoint(x: 0, y: 100))
rad([(0, c(0xB6FFF0, 0.55)), (1, c(0xB6FFF0, 0))], CGPoint(x: cross.x + 40, y: level - 40), 360)
g.restoreGState()
// 指针，尖朝下偏右
func arrow() -> CGPath {
    // 经典鼠标指针的轮廓：两翼、收腰、尾杆
    let k = small ? 1.12 : 1.0
    let v: [(Double, Double)] = [(0, -318), (226, 66), (72, 38), (72, 342), (-72, 342), (-72, 38), (-226, 66)]
    let t = tilt * .pi / 180
    return round(v.map { CGPoint(x: O.x + k * ($0.0 * cos(t) - $0.1 * sin(t)), y: O.y + k * ($0.0 * sin(t) + $0.1 * cos(t))) }, [24, 38, 30, 40, 40, 30, 38])
}
let body = arrow()
func ripples(front: Bool) {
    g.saveGState(); g.clip(to: CGRect(x: 0, y: front ? 0 : level - 8, width: 1024, height: front ? level - 8 : 1024))
    let ks: [Double] = small ? [1.25, 2.1] : [1.0, 1.62, 2.3], al: [Double] = small ? [1, 0.6] : [0.98, 0.62, 0.34], lw: [Double] = [17, 13, 10]
    for i in ks.indices {
        let k = ks[i]
        let rx = 138 * k, ry = 32 * k, a = al[i]
        g.setStrokeColor(night ? c(0x7DF7E2, a) : c(0xFFFFFF, a)); g.setLineWidth(small ? 26 : lw[i]); g.strokeEllipse(in: CGRect(x: cross.x - rx, y: level - 8 - ry, width: rx * 2, height: ry * 2))
    }
    g.restoreGState()
}
ripples(front: false)
g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -14 * Double(px) / S), blur: 36 * Double(px) / S, color: c(0x00262E, 0.42)); g.addPath(body); g.setFillColor(c(0xFFFFFF)); g.fillPath(); g.restoreGState()
g.saveGState(); g.addPath(body); g.clip()
lin([(0, c(0xFFFFFF)), (1, c(0xE3FFF9))], CGPoint(x: 0, y: 800), CGPoint(x: 0, y: 200))
// 折面：一半稍暗
let t = tilt * .pi / 180, o = O; func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * cos(t) - y * sin(t), y: o.y + x * sin(t) + y * cos(t)) }
let half = CGMutablePath(); half.move(to: at(0, -340)); half.addLine(to: at(420, 260)); half.addLine(to: at(0, 400)); half.closeSubpath(); g.addPath(half); g.setFillColor(c(0x0C8C88, 0.17)); g.fillPath()
// 水下的部分染上水色
g.addPath(water()); g.clip(); lin([(0, c(0x35D9C6, 0.30)), (0.5, c(0x35D9C6, 0.05)), (1, c(0x0A8F92, 0.12))], CGPoint(x: 0, y: level), CGPoint(x: 0, y: 200)); g.restoreGState()
ripples(front: true)
if !small { for (x, y, r, a) in [(284.0, 420.0, 23.0, 0.7), (338, 340, 13, 0.55), (770, 452, 17, 0.55)] { g.setStrokeColor(c(0xEFFFFB, a)); g.setLineWidth(max(5, r * 0.32)); g.strokeEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) } }
// 顶部一线高光
g.saveGState(); g.addPath(shape); g.setLineWidth(7); g.replacePathWithStrokedPath(); g.clip(); lin([(0, c(0xFFFFFF, 0.75)), (0.4, c(0xFFFFFF, 0.08)), (1, c(0xFFFFFF, 0.16))], CGPoint(x: 0, y: 924), CGPoint(x: 0, y: 100)); g.restoreGState()
g.restoreGState()
try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))

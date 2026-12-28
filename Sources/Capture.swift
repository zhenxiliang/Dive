import AppKit
import CoreImage
import ScreenCaptureKit
import UniformTypeIdentifiers

struct Shot { let jpeg: Data; let crop: CGRect; let size: CGSize; var look: Reflex.Small?; var at = 0.0; var still: Still? }
/// The very frame a picture was made from. Whoever wants to read it takes it, and then it is gone: it is large.
final class Still: @unchecked Sendable {
    private let lock = NSLock(); private var pb: CVPixelBuffer?
    init?(_ b: CVPixelBuffer) { guard let c = Print.copy(b) else { return nil }; pb = c }
    func take() -> CVPixelBuffer? { lock.withLock { defer { pb = nil }; return pb } }
}

/// Keeps a change-gated live view of the target app's window, so the newest frame is
/// already in memory when a decision is needed. Other apps are blacked out by the filter.
final class LiveView: NSObject, SCStreamOutput, SCStreamDelegate {
    private let q = DispatchQueue(label: "dive.capture", qos: .userInteractive)
    private let lock = NSLock()
    private var stream: SCStream?
    private var buffer: CVPixelBuffer?
    private var bufferCrop: CGRect = .zero
    private var pid: pid_t = 0
    private var crop: CGRect = .zero
    private var generation = 0
    private var solo: CGWindowID = 0
    /// What the stream looks through, and where its corner is.
    private var lens: (f: SCContentFilter, at: CGPoint)?
    private(set) var lastChange = 0.0
    private(set) var frames = 0
    private static let ci = CIContext(options: [.cacheIntermediates: false])

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Measured: at 1.2 megapixels it points more accurately than at full size (56 of 60 against 41), and answers sooner.
    static let maxPixels = 1_200_000.0
    static func outSize(_ r: CGRect) -> CGSize {
        let k = min(2.0, (maxPixels / Double(max(1, r.width * r.height))).squareRoot())
        // Exactly 1000 high, slightly stretched if need be. DeepSeek is asked for 0–1000 but now and then writes a height in pixels;
        // at 888 high that is off by a ninth, at 1000 the two are the same number. Measured: 14 of 20 off by more than 20 pixels before, none after.
        return CGSize(width: max(2, (r.width * k).rounded()), height: r.height <= 1400 && r.height > 40 ? 1000 : max(2, (r.height * k).rounded()))
    }

    /// Window frame plus any popup/menu the app has open right now.
    static func crop(pid: pid_t, window: CGRect, full: Bool = false) -> CGRect {
        var r = window
        if full, let d = displays().first(where: { $0.contains(CGPoint(x: window.midX, y: window.midY)) }) { return d }
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == pid && ((w[kCGWindowLayer as String] as? Int) ?? 0) > 0 {
                guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b),
                      f.width > 20, f.height > 20, f.width * f.height < 1_200_000, f.intersects(window.insetBy(dx: -80, dy: -80)) else { continue }
                r = r.union(f)
            }
        }
        for d in displays() where d.intersects(window) && d.contains(CGPoint(x: window.midX, y: window.midY)) { r = r.intersection(d) }
        return r.integral
    }
    static func displays() -> [CGRect] {
        var n: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &n)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
        CGGetActiveDisplayList(n, &ids, &n)
        return ids.map { CGDisplayBounds($0) }
    }

    /// False when the window sits on another Space or is fully hidden, where a display capture would come out black.
    static func visible(_ id: CGWindowID) -> Bool {
        guard id != 0 else { return true }
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return l.contains { ($0[kCGWindowNumber as String] as? CGWindowID) == id }
    }
    /// Some apps, WeChat among them, forbid capture of their windows. That is respected, not worked around.
    static func shareable(_ id: CGWindowID) -> Bool {
        guard id != 0 else { return true }
        let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return l.first { ($0[kCGWindowNumber as String] as? CGWindowID) == id }.map { ($0[kCGWindowSharingState as String] as? Int) != 0 } ?? true
    }
    /// True when other windows hide every part of this one. Apps stop drawing then, so animation and games stall.
    static func covered(_ id: CGWindowID) -> Bool {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var above: [CGRect] = []
        for w in l {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { continue }
            if (w[kCGWindowNumber as String] as? CGWindowID) == id {
                let on = displays()
                for i in 1..<14 { for j in 1..<14 {
                    let p = CGPoint(x: f.minX + f.width * Double(i) / 14, y: f.minY + f.height * Double(j) / 14)
                    if on.contains(where: { $0.contains(p) }) && !above.contains(where: { $0.contains(p) }) { return false }
                } }
                return true
            }
            if (w[kCGWindowOwnerPID as String] as? pid_t) != getpid(), ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.95, ((w[kCGWindowLayer as String] as? Int) ?? 0) == 0 { above.append(f) }
        }
        return false
    }
    /// How much of a window can be seen, from 0 to 1.
    static func shown(_ id: CGWindowID) -> Double {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var above: [CGRect] = []
        for w in l {
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { continue }
            if (w[kCGWindowNumber as String] as? CGWindowID) == id {
                var n = 0
                for i in 1..<14 { for j in 1..<14 { let p = CGPoint(x: f.minX + f.width * Double(i) / 14, y: f.minY + f.height * Double(j) / 14); if !above.contains(where: { $0.contains(p) }) { n += 1 } } }
                return Double(n) / 169
            }
            if (w[kCGWindowOwnerPID as String] as? pid_t) != getpid(), ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.95, ((w[kCGWindowLayer as String] as? Int) ?? 0) == 0 { above.append(f) }
        }
        return 0
    }
    #if DEV
    /// Tests: as if the window were hidden behind others.
    nonisolated(unsafe) static var alone = false
    #endif
    static func area(pid: pid_t, window w: AXUIElement) -> (crop: CGRect, solo: CGWindowID) {
        let id = AX.windowID(w), f = AX.rect(w)
        #if DEV
        if alone { return (f, id) }
        #endif
        if !visible(id) { return (f, id) }
        return (crop(pid: pid, window: f, full: AX.bool(w, "AXFullScreen")), 0)
    }

    /// `solo` captures that one window wherever it is; 0 captures the app's part of the display.
    func follow(pid: pid_t, crop: CGRect, solo: CGWindowID = 0) async {
        guard Self.allowed, crop.width > 40, crop.height > 40 else { return }
        let (same, close, gen): (Bool, Bool, Int) = lock.withLock {
            let s = self.pid == pid && self.solo == solo && stream != nil
            let c = s && abs(self.crop.minX - crop.minX) < 1 && abs(self.crop.minY - crop.minY) < 1 && abs(self.crop.width - crop.width) < 1 && abs(self.crop.height - crop.height) < 1
            if !c { generation += 1 }
            return (s, c, generation)
        }
        if close { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: solo == 0)
            if solo != 0 {
                guard let w = content.windows.first(where: { $0.windowID == solo }) else { return }
                await stop()
                // A single window always keeps its proportions. In a picture of other proportions that leaves a black strip, and everything
                // further down is taken for lying lower than it does. So it is taken as it is, and stretched when it is looked at.
                let c = Self.config(crop, crop); c.sourceRect = .zero; c.includeChildWindows = false
                let k = min(CGFloat(c.width) / crop.width, CGFloat(c.height) / crop.height); c.width = max(2, Int((crop.width * k).rounded())); c.height = max(2, Int((crop.height * k).rounded()))
                let f = SCContentFilter(desktopIndependentWindow: w), st = SCStream(filter: f, configuration: c, delegate: self)
                try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
                lock.withLock { self.stream = st; self.pid = pid; self.crop = crop; self.solo = solo; lens = (f, w.frame.origin); buffer = nil; strip = [] }
                try await st.startCapture()
                return
            }
            let mid = CGPoint(x: crop.midX, y: crop.midY)
            guard let display = content.displays.first(where: { $0.frame.contains(mid) }) ?? content.displays.first,
                  let app = content.applications.first(where: { $0.processID == pid }) else { return }
            let cfg = Self.config(crop, display.frame)
            if same, let st = lock.withLock({ stream }), display.frame.contains(CGPoint(x: self.crop.midX, y: self.crop.midY)) {
                try await st.updateConfiguration(cfg)
                lock.withLock { if gen == generation { self.crop = crop; buffer = nil; strip = [] } }
                return
            }
            await stop()
            let f = SCContentFilter(display: display, including: [app], exceptingWindows: []), st = SCStream(filter: f, configuration: cfg, delegate: self)
            try st.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
            lock.withLock { self.stream = st; self.pid = pid; self.crop = crop; self.solo = 0; lens = (f, display.frame.origin); buffer = nil; strip = [] }
            try await st.startCapture()
        } catch {
            Trace.shared.log("capture_error", ["e": "\(error.localizedDescription)"])
            // A newer request may already have put its own stream in place.
            lock.withLock { if gen == generation { stream = nil; lens = nil } }
        }
    }
    private static func config(_ crop: CGRect, _ display: CGRect) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        let z = outSize(crop)
        c.sourceRect = CGRect(x: crop.minX - display.minX, y: crop.minY - display.minY, width: crop.width, height: crop.height)
        c.width = Int(z.width); c.height = Int(z.height); c.scalesToFit = true; c.preservesAspectRatio = false
        c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        c.queueDepth = 4
        c.showsCursor = false
        c.pixelFormat = kCVPixelFormatType_32BGRA
        return c
    }
    private var bufferAt = 0.0
    /// The last second or so, small and with its times: where something came from is already known when the model answers.
    struct Glimpse { let at: Double, look: Reflex.Small, crop: CGRect }
    private var strip: [Glimpse] = []
    func recent() -> [Glimpse] { lock.withLock { strip } }
    /// The newest frame and when it came in.
    func latest() -> (CVPixelBuffer, CGRect, Double)? { lock.withLock { buffer.map { ($0, bufferCrop, bufferAt) } } }
    var running: Bool { lock.withLock { stream != nil } }
    func stop() async {
        let st = lock.withLock { () -> SCStream? in let s = stream; stream = nil; lens = nil; buffer = nil; strip = []; pid = 0; return s }
        try? await st?.stopCapture()
    }
    func stream(_ s: SCStream, didStopWithError error: Error) { lock.withLock { if s === stream { stream = nil; lens = nil; buffer = nil; strip = []; pid = 0 } } }

    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = sb.imageBuffer,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        let came = nowMs(), now = Self.probe(pb), look = Reflex.small(pb)
        lock.withLock {
            guard s === stream else { return }
            // Frames also arrive when nothing visible moved, so compare pixels. A blinking caret touches one or two samples.
            var n = 0
            let t = Float(nowMs() - self.born)
            if now.count == samples.count {
                // A spot that has kept changing for a while is a video or a spinner. Waiting for it would never end.
                for i in now.indices where abs(Int(now[i]) - Int(samples[i])) > 18 {
                    if t - hot[i].last > 220 { hot[i].since = t }
                    hot[i].last = t
                    if t - hot[i].since > 700 { samples[i] = now[i] } else { n += 1 }
                }
            } else { n = 99; hot = Array(repeating: (since: -1e6, last: -1e6), count: now.count) }
            buffer = pb; bufferCrop = crop; bufferAt = came; frames += 1
            if let look {
                if let l = strip.last, l.crop != crop || l.look.w != look.w || l.look.h != look.h { strip = [] }
                strip.append(Glimpse(at: came, look: look, crop: crop))
                strip.removeAll { came - $0.at > 1200 }; if strip.count > 40 { strip.removeFirst(strip.count - 40) }
            }
            if n > 2 { lastChange = nowMs(); samples = now }
        }
    }
    private var samples: [UInt8] = []
    private var hot: [(since: Float, last: Float)] = []
    private let born = nowMs()
    /// Green channel on a sparse grid, about 16k points.
    private static func probe(_ pb: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
        let sx = max(1, w / 160), sy = max(1, h / 100)
        var out = [UInt8](); out.reserveCapacity(17_000)
        for y in stride(from: sy / 2, to: h, by: sy) { let p = base + y * row; for x in stride(from: (y / sy % 2) * sx / 2, to: w, by: sx) { out.append(p[x * 4 + 1]) } }
        return out
    }

    /// Newest frame, encoded. Falls back to a one-shot capture when the stream has nothing yet.
    func shot(pid: pid_t, crop: CGRect) async -> Shot? {
        guard Self.allowed else { return nil }
        for _ in 0..<12 {
            let hit = lock.withLock { () -> (CVPixelBuffer, CGRect, Double)? in
                guard self.pid == pid, let b = buffer, abs(bufferCrop.width - crop.width) < 2, abs(bufferCrop.minX - crop.minX) < 2, abs(bufferCrop.minY - crop.minY) < 2 else { return nil }
                return (b, bufferCrop, bufferAt)
            }
            if let (b, c, t) = hit {
                let own = CGSize(width: CVPixelBufferGetWidth(b), height: CVPixelBufferGetHeight(b)), want = Self.outSize(c), odd = abs(own.height - want.height) > 2 || abs(own.width - want.width) > 2
                var i = CIImage(cvPixelBuffer: b); if odd { i = i.transformed(by: CGAffineTransform(scaleX: want.width / own.width, y: want.height / own.height)) }
                guard let j = Self.jpeg(i) else { continue }
                return Shot(jpeg: j, crop: c, size: odd ? want : own, look: Reflex.small(b), at: t, still: Still(b))
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return lock.withLock({ solo }) != 0 ? nil : await Self.once(pid: pid, crop: crop)
    }
    static func once(pid: pid_t, crop: CGRect) async -> Shot? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: crop.midX, y: crop.midY)) }),
              let app = content.applications.first(where: { $0.processID == pid }) else { return nil }
        let f = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: config(crop, display.frame)), let j = jpeg(CIImage(cgImage: img)) else { return nil }
        return Shot(jpeg: j, crop: crop, size: CGSize(width: img.width, height: img.height))
    }
    /// Whole display without Dive itself or apps switched off.
    static func desktop(containing p: CGPoint) async -> Shot? {
        guard allowed, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.frame.contains(p) }) ?? content.displays.first else { return nil }
        let hidden = content.applications.filter { a in
            a.processID == getpid() || Prefs.isHidden(NSRunningApplication(processIdentifier: a.processID))
        }
        let f = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        guard let img = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: config(display.frame, display.frame)), let j = jpeg(CIImage(cgImage: img)) else { return nil }
        return Shot(jpeg: j, crop: display.frame, size: CGSize(width: img.width, height: img.height))
    }
    /// How much of a picture is one flat colour.
    static func blank(_ j: Data) -> Double {
        guard let s = CGImageSourceCreateWithData(j as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return 0 }
        let w = 160, h = 100; var px = [UInt8](repeating: 0, count: w * h)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        c.interpolationQuality = .none; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = [Int](repeating: 0, count: 43); for v in px { n[Int(v) / 6] += 1 }
        return Double(n.max() ?? 0) / Double(px.count)
    }
    /// Part of what the stream shows, with every pixel the screen has. Nil when it cannot be had.
    func sharp(pid: pid_t, area r: CGRect) async -> CVPixelBuffer? {
        guard Self.allowed, r.width > 4, r.height > 4, let l = lock.withLock({ self.pid == pid ? lens : nil }) else { return nil }
        let c = SCStreamConfiguration(), px = CGFloat(l.f.pointPixelScale)
        c.showsCursor = false; c.pixelFormat = kCVPixelFormatType_32BGRA; c.sourceRect = r.offsetBy(dx: -l.at.x, dy: -l.at.y)
        c.width = max(2, Int(r.width * px)); c.height = max(2, Int(r.height * px))
        return try? await SCScreenshotManager.captureSampleBuffer(contentFilter: l.f, configuration: c).imageBuffer
    }
    /// Part of a window, enlarged so that the model gets enough to look at.
    func closeup(pid: pid_t, area r: CGRect) async -> Data? {
        guard let pb = await sharp(pid: pid, area: r) else { return nil }
        let k = min(5, max(1, 1100 / CGFloat(max(CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)))))
        return Self.jpeg(CIImage(cvPixelBuffer: pb).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1]))
    }
    static func shrink(_ j: Data, to px: Double) -> Data {
        guard let i = CIImage(data: j) else { return j }
        let k = min(1, (px / Double(i.extent.width * i.extent.height)).squareRoot())
        return k > 0.995 ? j : jpeg(i.transformed(by: CGAffineTransform(scaleX: k, y: k))) ?? j
    }
    /// Another shape for the same picture: stretched, or with an empty band below and beside it.
    static func reshape(_ j: Data, to z: CGSize, pad: Bool) -> Data? {
        guard let i = CIImage(data: j) else { return nil }
        if pad { return jpeg(i.transformed(by: CGAffineTransform(translationX: 0, y: z.height - i.extent.height)).composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: z)))) }
        return jpeg(i.transformed(by: CGAffineTransform(scaleX: z.width / i.extent.width, y: z.height / i.extent.height)).cropped(to: CGRect(origin: .zero, size: z)))
    }
    /// The newest raw frame, for local matching.
    func frame() -> (CVPixelBuffer, CGRect)? { lock.withLock { buffer.map { ($0, bufferCrop) } } }
    static func jpeg(_ i: CIImage) -> Data? {
        ci.jpegRepresentation(of: i, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.62])
    }

    /// Waits until the window has been still for `quiet` ms, or `cap` ms have passed. Returns whether anything moved.
    func settle(since: Double, quiet: Double, cap: Double) async -> Bool {
        let t0 = nowMs()
        while nowMs() - t0 < cap {
            let last = lock.withLock { lastChange }
            let moved = last > since
            if moved && nowMs() - last >= quiet { return true }
            if !moved && nowMs() - t0 >= quiet * 2.2 { return false }
            try? await Task.sleep(for: .milliseconds(12))
        }
        return lock.withLock { lastChange } > since
    }
}

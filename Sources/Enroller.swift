import AVFoundation
import SwiftUI

/// Records the owner reading a few sentences, learns the voice, and throws the recording away.
@MainActor final class Enroller: ObservableObject {
    static let script = "帮我打开微信，看看今天有没有新消息。然后把桌面上的文件整理一下，最后告诉我还有哪些没做完。今天天气不错，我想出去走走，顺便买杯咖啡。"
    /// Dive itself must not listen while the person reads commands aloud.
    static var hush: () -> Void = {}
    @Published var recording = false
    @Published var working = false
    @Published var progress = 0.0
    @Published var note = ""
    @Published var enrolled = Voiceprint.shared.enrolled
    private var engine: AVAudioEngine?, watch: Task<Void, Never>?
    private let box = Box()
    private static let need = 12.0

    final class Box: @unchecked Sendable {
        private let l = NSLock(); private var x: [Float] = []
        func add(_ b: AVAudioPCMBuffer) { if let p = b.floatChannelData?[0] { l.withLock { x.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(b.frameLength))) } } }
        var all: [Float] { l.withLock { x } }
        func clear() { l.withLock { x = [] } }
    }
    private static let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    func start(more: Bool) {
        guard !recording, !working else { return }
        Self.hush(); box.clear(); progress = 0; note = "请开始读"
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { note = "没有麦克风权限"; return }
            let g = AVAudioEngine(), native = g.inputNode.outputFormat(forBus: 0)
            guard native.sampleRate > 0, let conv = AVAudioConverter(from: native, to: Self.mono) else { note = "找不到可用的麦克风"; return }
            let box = self.box
            g.inputNode.installTap(onBus: 0, bufferSize: 1024, format: native) { b, _ in if let o = Self.convert(b, conv) { box.add(o) } }
            do { g.prepare(); try g.start() } catch { note = error.localizedDescription; return }
            engine = g; recording = true
            watch = Task {
                let t = nowMs()
                while !Task.isCancelled, nowMs() - t < 45_000 {
                    try? await Task.sleep(for: .milliseconds(250))
                    let x = box.all, said = await Task.detached { Double(Voiceprint.voiced(x).count) / 16000 }.value
                    guard recording else { return }
                    progress = min(1, said / Self.need)
                    note = said < 0.5 && nowMs() - t > 4000 ? "没听到声音，检查一下麦克风" : "已录 \(Int(said)) 秒，读完可以接着随便说几句"
                    if said >= Self.need { break }
                }
                if !Task.isCancelled { finish(more) }
            }
        }
    }
    private func close() { engine?.stop(); engine?.inputNode.removeTap(onBus: 0); engine = nil; recording = false }
    private func finish(_ more: Bool) {
        close(); working = true; note = "正在记住你的声音…"
        let x = box.all; box.clear()
        Task {
            let r = await Task.detached { () -> Result<Float, Error> in Result { try Voiceprint.shared.learn(x, more: more) } }.value
            working = false; enrolled = Voiceprint.shared.enrolled
            switch r {
            case .success(let f): note = f > 0.62 ? "记住了，很清楚" : "记住了，但录音有点杂，换个安静的地方再录一段会更准"
            case .failure(let e): note = (e as? Voiceprint.Lesson)?.text ?? "\(e.localizedDescription)"
            }
        }
    }
    func cancel() { watch?.cancel(); close(); box.clear(); note = "" }
    func forget() { Voiceprint.shared.forget(); enrolled = false; note = "已删除" }

    nonisolated static func convert(_ b: AVAudioPCMBuffer, _ conv: AVAudioConverter) -> AVAudioPCMBuffer? {
        guard let o = AVAudioPCMBuffer(pcmFormat: conv.outputFormat, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * conv.outputFormat.sampleRate / b.format.sampleRate) + 64) else { return nil }
        var used = false
        conv.convert(to: o, error: nil) { _, s in if used { s.pointee = .noDataNow; return nil }; used = true; s.pointee = .haveData; return b }
        return o.frameLength > 0 ? o : nil
    }
    /// Tests only: a recording from a file.
    nonisolated static func read(_ u: URL) -> [Float]? {
        guard let f = try? AVAudioFile(forReading: u), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil,
              let want = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false), let c = AVAudioConverter(from: f.processingFormat, to: want), let o = convert(b, c), let p = o.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: p, count: Int(o.frameLength)))
    }
}

import Foundation

/// Test channel. Exists only when launched with --dev; the socket is readable by this user alone.
final class Control: @unchecked Sendable {
    private weak var host: Delegate?
    private var fd: Int32 = -1
    let path: String
    init(_ h: Delegate) {
        host = h
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dive")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        path = dir.appendingPathComponent(Prefs.headless ? "test\(Prefs.lane).sock" : "dev.sock").path
    }
    func start() {
        unlink(path)
        signal(SIGPIPE, SIG_IGN)  // A test that gave up waiting must not take the instance down with it.
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let ok = withUnsafeMutablePointer(to: &a.sun_path) { p in p.withMemoryRebound(to: CChar.self, capacity: 104) { strlcpy($0, path, 104) < 104 } }
        guard ok, fd >= 0 else { return }
        let old = umask(0o177)
        let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        umask(old)
        guard r == 0, listen(fd, 4) == 0 else { return }
        Thread.detachNewThread { [weak self] in
            while let self, self.fd >= 0 {
                let c = accept(self.fd, nil, nil)
                if c < 0 { break }
                Thread.detachNewThread { self.serve(c) }
            }
        }
    }
    func stop() { let f = fd; fd = -1; if f >= 0 { close(f) }; unlink(path) }
    private func serve(_ c: Int32) {
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        while !data.contains(10), data.count < 1_000_000 { let n = read(c, &buf, buf.count); if n <= 0 { break }; data.append(contentsOf: buf[0..<n]) }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { close(c); return }
        Task { @MainActor [weak self] in
            let r = await self?.host?.handle(o) ?? ["error": "gone"]
            var d = (try? JSONSerialization.data(withJSONObject: r, options: [.withoutEscapingSlashes])) ?? Data("{}".utf8)
            d.append(10)
            d.withUnsafeBytes { p in var off = 0; while off < p.count { let n = write(c, p.baseAddress! + off, p.count - off); if n <= 0 { break }; off += n } }
            close(c)
        }
    }
}

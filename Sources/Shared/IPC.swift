import Foundation

enum IPC {
    static func address(_ path: String) -> sockaddr_un? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
        return a
    }
    static func withAddr<T>(_ a: inout sockaddr_un, _ f: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &a) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
    static func prepare(_ fd: Int32) {
        var tv = timeval(tv_sec: 2, tv_usec: 0), one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }
    /// One message per line of JSON, 16 KB at most.
    static func readLine(_ fd: Int32) -> Data? {
        var out = Data(), buf = [UInt8](repeating: 0, count: 2048)
        while out.count < 16384 {
            let n = Darwin.read(fd, &buf, buf.count)
            if n <= 0 { return nil }
            out.append(contentsOf: buf[0..<n])
            if let i = out.firstIndex(of: 10) { return out.prefix(upTo: i) }
        }
        return nil
    }
    static func writeLine(_ fd: Int32, _ d: Data) {
        let all = [UInt8](d) + [10]
        var off = 0
        while off < all.count {
            let n = all[off...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if n <= 0 { return }
            off += n
        }
    }
    static func request(_ r: Request, socket path: String) -> DaemonStatus? {
        guard var a = address(path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        prepare(fd)
        guard withAddr(&a, { connect(fd, $0, $1) }) == 0, let d = try? JSONEncoder().encode(r) else { return nil }
        writeLine(fd, d)
        return readLine(fd).flatMap { try? JSONDecoder().decode(DaemonStatus.self, from: $0) }
    }
}

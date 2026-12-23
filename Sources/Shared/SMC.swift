import Foundation
import IOKit

// User-space interface to AppleSMC. Reading needs no privileges; writing works only as root.
private struct SMCVersion { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
private struct SMCPLimit { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
private struct SMCKeyInfo { var dataSize: UInt32 = 0, dataType: UInt32 = 0; var attr: UInt8 = 0 }
private typealias Bytes32 = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                             UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
private struct SMCParam {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimit = SMCPLimit()
    var keyInfo = SMCKeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0, status: UInt8 = 0, data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: Bytes32 = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

struct SMCValue {
    let type: String
    let bytes: [UInt8]
    var number: Double? {
        switch type {
        case "flt ":
            guard bytes.count == 4 else { return nil }
            let v = Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
            return v.isFinite ? v : nil
        case "ui8 ", "flag": return bytes.first.map(Double.init)
        case "ui16": return bytes.count >= 2 ? Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) : nil
        case "ui32": return bytes.count >= 4 ? Double(bytes.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }) : nil
        default: return nil
        }
    }
}

final class SMC {
    private var conn: io_connect_t = 0
    private var infoCache: [UInt32: SMCKeyInfo] = [:]
    /// Reason for the last failure, for the log. kr is the system call result, smc is the firmware result.
    private(set) var lastFailure = "无"

    init?() {
        // The struct must be exactly 80 bytes, or the kernel rejects it or reads misaligned fields.
        guard MemoryLayout<SMCParam>.stride == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return nil }
    }
    deinit { if conn != 0 { IOServiceClose(conn) } }

    private static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    private static func name(_ v: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8(v >> $0 & 255) }, encoding: .ascii) ?? "????"
    }

    private func call(_ input: inout SMCParam) -> SMCParam? {
        var out = SMCParam()
        var size = MemoryLayout<SMCParam>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<SMCParam>.stride, &out, &size)
        if r == KERN_SUCCESS && out.result == 0 { return out }
        lastFailure = String(format: "kr=0x%x smc=0x%02x", UInt32(bitPattern: r), out.result)
        return nil
    }

    private func info(_ key: UInt32) -> SMCKeyInfo? {
        if let c = infoCache[key] { return c }
        var p = SMCParam(); p.key = key; p.data8 = 9
        guard let o = call(&p), o.keyInfo.dataSize > 0, o.keyInfo.dataSize <= 32 else { return nil }
        infoCache[key] = o.keyInfo
        return o.keyInfo
    }

    func read(_ key: String) -> SMCValue? {
        let k = Self.code(key)
        guard let i = info(k) else { return nil }
        var p = SMCParam(); p.key = k; p.keyInfo.dataSize = i.dataSize; p.data8 = 5
        guard let o = call(&p) else { return nil }
        return SMCValue(type: Self.name(i.dataType), bytes: withUnsafeBytes(of: o.bytes) { Array($0.prefix(Int(i.dataSize))) })
    }

    func number(_ key: String) -> Double? { read(key)?.number }

    @discardableResult
    func write(_ key: String, _ value: Double) -> Bool {
        let k = Self.code(key)
        guard value.isFinite, let i = info(k) else { return false }
        var bytes: [UInt8]
        switch Self.name(i.dataType) {
        case "flt ": bytes = withUnsafeBytes(of: Float(value)) { Array($0) }
        case "ui8 ": bytes = [UInt8(max(0, min(255, value)))]
        default: return false
        }
        guard bytes.count == Int(i.dataSize) else { return false }
        var p = SMCParam(); p.key = k; p.keyInfo.dataSize = i.dataSize; p.data8 = 6
        withUnsafeMutableBytes(of: &p.bytes) { $0.copyBytes(from: bytes) }
        return call(&p) != nil
    }

    /// Lists all keys with the given prefix. Takes about 0.5 seconds, so it runs only once at startup.
    func keys(prefixes: [String]) -> [String] {
        guard let count = number("#KEY") else { return [] }
        var out: [String] = []
        for idx in 0..<UInt32(count) {
            var p = SMCParam(); p.data8 = 8; p.data32 = idx
            guard let o = call(&p) else { continue }
            let n = Self.name(o.key)
            if prefixes.contains(where: n.hasPrefix) { out.append(n) }
        }
        return out
    }
}

struct TempReading: Codable, Equatable {
    var cpuHot: Double
    var gpuHot: Double?
    var battery: Double?
    var ssd: Double?
    /// Temperature used for control: the hottest point on the CPU or GPU.
    var hottest: Double { max(cpuHot, gpuHot ?? 0) }
}

/// Picks the CPU (Tp performance cores, Te efficiency cores) and GPU (Tg) die temperatures from the SMC.
final class TempSensors {
    private let smc: SMC
    private let cpuKeys: [String], gpuKeys: [String]
    init(_ smc: SMC) {
        self.smc = smc
        let all = smc.keys(prefixes: ["Tp", "Te", "Tg"])
        cpuKeys = all.filter { !$0.hasPrefix("Tg") }
        gpuKeys = all.filter { $0.hasPrefix("Tg") }
    }
    // The same prefixes include calibration values (such as -4, 2.2 and 9.1) and zeros from powered-down cores, so filter by range.
    private func hottest(_ keys: [String]) -> Double? {
        keys.compactMap { smc.number($0) }.filter { $0 > 15 && $0 < 125 }.max()
    }
    func read() -> TempReading? {
        guard let c = hottest(cpuKeys) else { return nil }
        return TempReading(cpuHot: c, gpuHot: hottest(gpuKeys), battery: hottest(["TB0T", "TB1T", "TB2T"]), ssd: hottest(["TH0a", "TH0b", "TH0x"]))
    }
}

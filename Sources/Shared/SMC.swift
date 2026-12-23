import Foundation
import IOKit

// AppleSMC 用户态接口。读取不需要特权；写入只有 root 能成功。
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
    /// 最近一次失败的原因，写日志用：kr 是系统接口的返回值，smc 是芯片固件的返回值。
    private(set) var lastFailure = "无"

    init?() {
        // 结构体必须正好 80 字节，否则内核会拒绝或读错位。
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

    /// 枚举所有以指定前缀开头的键。约 0.5 秒，只在启动时做一次。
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
    /// 控制用的热点温度：CPU 和 GPU 里最烫的一处。
    var hottest: Double { max(cpuHot, gpuHot ?? 0) }
}

/// 从 SMC 里挑出 CPU（Tp 性能核、Te 能效核）和 GPU（Tg）的芯片温度。
final class TempSensors {
    private let smc: SMC
    private let cpuKeys: [String], gpuKeys: [String]
    init(_ smc: SMC) {
        self.smc = smc
        let all = smc.keys(prefixes: ["Tp", "Te", "Tg"])
        cpuKeys = all.filter { !$0.hasPrefix("Tg") }
        gpuKeys = all.filter { $0.hasPrefix("Tg") }
    }
    // 同前缀里混着校准用的虚拟值（-4、2.2、9.1 之类）和断电时的 0，用范围滤掉。
    private func hottest(_ keys: [String]) -> Double? {
        keys.compactMap { smc.number($0) }.filter { $0 > 15 && $0 < 125 }.max()
    }
    func read() -> TempReading? {
        guard let c = hottest(cpuKeys) else { return nil }
        return TempReading(cpuHot: c, gpuHot: hottest(gpuKeys), battery: hottest(["TB0T", "TB1T", "TB2T"]), ssd: hottest(["TH0a", "TH0b", "TH0x"]))
    }
}

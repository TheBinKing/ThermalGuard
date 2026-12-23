import AppKit
import Foundation

/// 一个程序的全部进程合在一起。
struct AppLoad: Identifiable {
    let id: String          // 最外层 .app 的路径；没有 .app 的就是可执行文件路径
    let name: String
    let system: Bool        // macOS 自带或别的用户的，不提供降速
    var cpu = 0.0           // 100 = 占满一个核
    var watts: Double?      // 只有自己名下的进程读得到
    var cpuSeconds = 0.0    // 现存进程启动以来的累计
    var pids: [pid_t] = []
}

enum Processes {
    private struct Previous { var at: Date; var cpu: [pid_t: Double]; var energy: [pid_t: Double] }
    private static var previous: Previous?
    private static var names: [String: String] = [:]

    static func sample() -> [AppLoad] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,uid=,pcpu=,time=,comm="]
        p.environment = ["LC_ALL": "en_US.UTF-8"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        let now = Date(), me = getuid()
        let gap = previous.map { now.timeIntervalSince($0.at) } ?? 0
        let usable = gap > 1 && gap < 120
        var next = Previous(at: now, cpu: [:], energy: [:]), apps: [String: AppLoad] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard f.count == 5, let pid = pid_t(f[0]), pid != p.processIdentifier, let uid = UInt32(f[1]), let pc = Double(f[2]) else { continue }
            let secs = f[3].split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            let path = f[4].trimmingCharacters(in: .whitespaces), key = appKey(path)
            next.cpu[pid] = secs
            let joules = energy(pid)
            if let j = joules { next.energy[pid] = j }
            let system = uid != me || ["/System/", "/usr/", "/sbin/", "/Library/Apple/"].contains(where: path.hasPrefix)
            var a = apps[key] ?? AppLoad(id: key, name: displayName(key), system: system)
            // 上次没见过的进程就是这段时间新起的，累计值全部算进来，短命进程才不会漏。
            if usable, let prev = previous {
                a.cpu += max(0, secs - (prev.cpu[pid] ?? 0)) / gap * 100
                if let j = joules { a.watts = (a.watts ?? 0) + max(0, j - (prev.energy[pid] ?? (prev.cpu[pid] == nil ? 0 : j))) / gap }
            } else { a.cpu += pc }
            a.cpuSeconds += secs; a.pids.append(pid)
            apps[key] = a
        }
        previous = next
        return Array(apps.values)
    }

    static func appKey(_ path: String) -> String {
        if let r = path.range(of: ".app/") { return String(path[..<r.lowerBound]) + ".app" }
        return path
    }
    static func displayName(_ key: String) -> String {
        if let n = names[key] { return n }
        var n = (key as NSString).lastPathComponent
        if let plain = plainNames[n] { n = "\(plain)（\(n)）" }
        if key.hasSuffix(".app") {
            n = FileManager.default.displayName(atPath: key)
            if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        }
        names[key] = n
        return n
    }
    /// 常见的系统进程给个看得懂的名字。
    private static let plainNames = [
        "WindowServer": "屏幕显示", "mds_stores": "聚焦搜索索引", "mds": "聚焦搜索索引", "mdworker_shared": "聚焦搜索索引", "mdbulkimport": "聚焦搜索索引",
        "mediaanalysisd": "照片分析", "photoanalysisd": "照片分析", "fileproviderd": "网盘文件同步", "bird": "iCloud 同步", "cloudd": "iCloud 同步",
        "airportd": "无线网络", "sysmond": "系统监视", "coreaudiod": "声音", "com.apple.WebKit.WebContent": "网页内容", "backupd": "时间机器备份", "launchd": "系统总管",
    ]
    static func icon(_ key: String) -> NSImage { NSWorkspace.shared.icon(forFile: key) }

    /// 进程累计耗电（焦耳），只含 CPU 部分。
    private static func energy(_ pid: pid_t) -> Double? {
        var info = rusage_info_v6()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return r == 0 ? Double(info.ri_energy_nj) / 1e9 : nil
    }

    // 与 `taskpolicy -b/-B -p <pid>` 同一机制：放到后台档，主要跑在能效核上，随时可以恢复。
    // getpriority 查别的进程永远返回 0，看不出是否已降速，所以上层直接重复设置（无副作用）。
    private static let prioProcess: Int32 = 4, background: Int32 = 0x1000
    static func throttle(_ pids: [pid_t], _ on: Bool) {
        for p in pids where p != getpid() { setpriority(prioProcess, id_t(p), on ? background : 0) }
    }
}

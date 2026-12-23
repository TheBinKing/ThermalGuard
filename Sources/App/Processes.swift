import Foundation

struct HeatSource: Identifiable {
    let id: pid_t
    let name: String, path: String
    let mine: Bool          // 能降速：自己名下、且不是 macOS 自带的
    var cpu: Double         // 100 = 占满一个核
    let cpuSeconds: Double  // 启动以来累计
}

enum Processes {
    private static var previous: (at: Date, time: [pid_t: Double])?

    static func sample() -> [HeatSource] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,uid=,pcpu=,time=,comm="]
        p.environment = ["LC_ALL": "en_US.UTF-8"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        let now = Date(), me = getuid()
        var times: [pid_t: Double] = [:], out: [HeatSource] = []
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard f.count == 5, let pid = pid_t(f[0]), pid != p.processIdentifier, let uid = UInt32(f[1]), let pc = Double(f[2]) else { continue }
            let secs = f[3].split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            let path = f[4].trimmingCharacters(in: .whitespaces)
            times[pid] = secs
            var cpu = pc
            // 两次采样的累计时间之差，比 ps 自带的衰减平均更准。
            if let prev = previous, let old = prev.time[pid], now.timeIntervalSince(prev.at) > 1 {
                cpu = max(0, secs - old) / now.timeIntervalSince(prev.at) * 100
            }
            out.append(HeatSource(id: pid, name: (path as NSString).lastPathComponent, path: path, mine: uid == me && pid != getpid() && !path.hasPrefix("/System/") && !path.hasPrefix("/usr/"), cpu: cpu, cpuSeconds: secs))
        }
        previous = (now, times)
        return out
    }

    // 与 `taskpolicy -b/-B -p <pid>` 同一机制：放到后台档，主要跑在能效核上，随时可以恢复。
    private static let prioProcess: Int32 = 4, background: Int32 = 0x1000
    // getpriority 查别的进程永远返回 0，看不出是否已降速，所以上层直接重复设置（无副作用）。
    @discardableResult
    static func throttle(_ pid: pid_t, _ on: Bool) -> Bool { setpriority(prioProcess, id_t(pid), on ? background : 0) == 0 }
}

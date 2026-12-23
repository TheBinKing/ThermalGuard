import Foundation
import IOKit
import IOKit.pwr_mgt

setvbuf(stdout, nil, _IOLBF, 0)
func log(_ s: String) { print("\(ISO8601DateFormatter().string(from: Date())) \(s)") }

// MARK: Hardware layer (real / dry run)

protocol FanHardware: AnyObject {
    var limits: [FanLimits] { get }
    func isManual(_ i: Int) -> Bool
    func target(_ i: Int) -> Double?
    func actual(_ i: Int) -> Double?
    func setManual(_ i: Int, _ on: Bool) -> Bool
    func setTarget(_ i: Int, _ rpm: Double) -> Bool
    /// On M1–M4 the system thermal service holds the fans and rejects a direct switch to manual. yield(true) asks it to let go, which takes a few seconds; yield(false) withdraws the request.
    func yield(_ on: Bool) -> Bool
    /// Current state, for the log.
    var detail: String { get }
}

final class SMCFans: FanHardware {
    private let smc: SMC
    private let modeKeys: [String]
    let limits: [FanLimits]
    init?(_ smc: SMC) {
        self.smc = smc
        let n = Int(smc.number("FNum") ?? 0)
        guard (1...8).contains(n) else { return nil }
        var l: [FanLimits] = [], m: [String] = []
        for i in 0..<n {
            guard let lo = smc.number("F\(i)Mn"), let hi = smc.number("F\(i)Mx"), lo > 0, hi > lo, hi < 10000,
                  let key = ["F\(i)Md", "F\(i)md"].first(where: { smc.read($0) != nil }) else { return nil }
            l.append(.init(min: lo, max: hi)); m.append(key)
        }
        limits = l; modeKeys = m
    }
    func isManual(_ i: Int) -> Bool { smc.number(modeKeys[i]) == 1 }
    func target(_ i: Int) -> Double? { smc.number("F\(i)Tg") }
    func actual(_ i: Int) -> Double? { smc.number("F\(i)Ac") }
    func setManual(_ i: Int, _ on: Bool) -> Bool {
        if !on, smc.number(modeKeys[i]) == 0 { return true }
        // The firmware is sometimes busy, so retry briefly. The value may also read back late after a successful write, so allow for that.
        guard attempt({ smc.write(modeKeys[i], on ? 1 : 0) }) else { return false }
        return attempt { isManual(i) == on }
    }
    func setTarget(_ i: Int, _ rpm: Double) -> Bool { attempt { smc.write("F\(i)Tg", rpm) } }
    func yield(_ on: Bool) -> Bool {
        guard let v = smc.number("Ftst") else { return !on }   // Macs without this key do not need the request
        return v == (on ? 1 : 0) || attempt { smc.write("Ftst", on ? 1 : 0) }
    }
    private func attempt(_ f: () -> Bool) -> Bool {
        for i in 0..<5 { if f() { return true }; if i < 4 { usleep(40_000) } }
        return false
    }
    var detail: String {
        let v = (modeKeys + ["Ftst"] + limits.indices.map { "F\($0)Tg" }).map { "\($0)=\(smc.number($0).map { String(Int($0)) } ?? "无")" }.joined(separator: " ")
        return "\(v)，最近失败 \(smc.lastFailure)"
    }
}

/// For dry runs: keeps everything in memory and never writes to hardware. Faults that can be simulated: always reject (refuse), yield before takeover (locked),
/// promise to yield but never let go (stuck), taken back once after takeover (retake), changed by another app (override).
final class DryFans: FanHardware {
    let limits: [FanLimits]
    private var man: [Bool], tgt: [Double]
    private let fault: String?
    private var yielded: Date?, tookAt: Date?, stolen = false
    init(_ l: [FanLimits], fault: String?) { self.fault = fault; limits = l; man = l.map { _ in false }; tgt = l.map(\.min) }
    func isManual(_ i: Int) -> Bool {
        // retake: macOS takes the fans back once, about 8 seconds after takeover, so the yield sequence must run again.
        if fault == "retake", !stolen, let t = tookAt, t.timeIntervalSinceNow < -8 { stolen = true; man = man.map { _ in false }; yielded = nil }
        return man[i]
    }
    func target(_ i: Int) -> Double? { tgt[i] }
    func actual(_ i: Int) -> Double? { tgt[i] }
    func setManual(_ i: Int, _ on: Bool) -> Bool {
        if on, fault == "refuse" || fault == "stuck" { return false }
        if on, fault == "locked" || fault == "retake", yielded.map({ $0.timeIntervalSinceNow > -3 }) ?? true { return false }
        if on, tookAt == nil { tookAt = Date() }
        man[i] = on; return true
    }
    func yield(_ on: Bool) -> Bool { if on, fault == "refuse" { return false }; yielded = on ? (yielded ?? Date()) : nil; return true }
    var detail: String { "演练 \(fault ?? "正常") 让出=\(yielded != nil)" }
    func setTarget(_ i: Int, _ rpm: Double) -> Bool { tgt[i] = fault == "override" ? rpm * 0.9 : rpm; return true }
}

// MARK: Daemon

final class Daemon {
    static let tick = 2.0
    let queue = DispatchQueue(label: "thermalguard.control")
    private let fans: FanHardware, sensors: TempSensors
    private let configURL: URL, markerURL: URL
    private let dry: Bool
    private var config = FanConfig(), governor = Governor()
    private var holding = false, asleep = false
    private var touched = false          // Hardware was touched (yield requested or fans taken over), so it must be released on stop
    private var yieldedAt: Date?, retryAfter: Date?
    private let patience: TimeInterval   // How long to wait for macOS to yield
    private var written: [Double?]
    private var overrides: [Date] = []   // Times when another app changed our settings
    private var error: String?
    private var last = DispatchTime.now()
    private var timer: DispatchSourceTimer?

    init(fans: FanHardware, sensors: TempSensors, stateDir: String, dry: Bool) {
        self.fans = fans; self.sensors = sensors; self.dry = dry; patience = dry ? 6 : 40
        let dir = URL(fileURLWithPath: stateDir)
        configURL = dir.appendingPathComponent("config.json")
        markerURL = dir.appendingPathComponent("holding")
        written = fans.limits.map { _ in nil }
        if let d = try? Data(contentsOf: configURL), let c = try? JSONDecoder().decode(FanConfig.self, from: d), c.problem() == nil { config = c }
        // If the last run was killed, the fans may still be in manual mode, so release them first.
        if FileManager.default.fileExists(atPath: markerURL.path) { log("上次未正常退出，先交还风扇"); touched = true; release() }
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: Self.tick, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.step() }
        t.resume(); timer = t
        log("启动，模式 \(config.mode.rawValue)，风扇 \(fans.limits.map { "\(Int($0.min))-\(Int($0.max))" })")
    }

    private func step() {
        let now = DispatchTime.now()
        let dt = min(10, Double(now.uptimeNanoseconds - last.uptimeNanoseconds) / 1e9)
        last = now
        guard !asleep else { return }
        var current: Double?
        if !holding, let l = fans.limits.first, let a = fans.actual(0) { current = max(0, min(100, (a - l.min) / (l.max - l.min) * 100)) }
        switch governor.step(temp: sensors.read()?.hottest, dt: dt, config: config, current: current) {
        case .release: if touched { release() }
        case .hold(let pct): apply(pct)
        }
    }

    private func apply(_ pct: Double) {
        if let t = retryAfter { if t > Date() { return }; retryAfter = nil }
        if !touched {
            // Write the marker before touching hardware, so the next start knows to release the fans if we are killed midway.
            guard FileManager.default.createFile(atPath: markerURL.path, contents: nil) else { error = "无法写入状态目录"; return }
            touched = true
        }
        guard takeOver() else { return }
        var overridden = false
        for (i, l) in fans.limits.enumerated() {
            let rpm = ((l.min + (l.max - l.min) * pct / 100) / 10).rounded() * 10
            let goal = min(l.max, max(l.min, rpm))
            if let w = written[i], abs((fans.target(i) ?? w) - w) > 30 { overridden = true }
            guard fans.setTarget(i, goal) else { return fail("写第 \(i + 1) 个风扇的转速被拒") }
            written[i] = goal
        }
        note(overridden)
        if !holding { holding = true; log("已接管风扇\(yieldedAt.map { String(format: "，等系统让出用了 %.0f 秒", -$0.timeIntervalSinceNow) } ?? "")，\(fans.detail)") }
        error = nil
    }

    /// Switches all fans to manual. If that is rejected, asks macOS to yield and retries every 2 seconds until it works or times out.
    private func takeOver() -> Bool {
        let auto = fans.limits.indices.filter { !fans.isManual($0) }
        if auto.isEmpty { return true }
        if holding { log("风扇被改回自动，重新接管"); note(true); holding = false; yieldedAt = nil }
        if auto.allSatisfy({ fans.setManual($0, true) }) { return true }
        if let t = yieldedAt {
            if -t.timeIntervalSinceNow > patience { fail("等了 \(Int(patience)) 秒系统仍没让出风扇") }
        } else {
            log("直接接管被拒，请系统让出风扇，\(fans.detail)")
            if fans.yield(true) { yieldedAt = Date() } else { fail("系统不肯让出风扇") }
        }
        return false
    }
    private func note(_ overridden: Bool) {
        if overridden { overrides.append(Date()) }
        overrides.removeAll { $0.timeIntervalSinceNow < -30 }
    }
    private func fail(_ why: String) {
        log("\(why)，交还系统，一分钟后再试。\(fans.detail)")
        release(); error = "\(why)，风扇已交还系统。一分钟后自动再试。"; retryAfter = Date().addingTimeInterval(60)
    }

    /// Returns the fans to automatic control by macOS.
    func release() {
        var ok = true
        for i in fans.limits.indices where !fans.setManual(i, false) { ok = false }
        if !fans.yield(false) { ok = false }
        written = fans.limits.map { _ in nil }
        overrides = []; yieldedAt = nil; holding = false
        if ok { touched = false; error = nil; try? FileManager.default.removeItem(at: markerURL) }
        else { log("交还风扇失败，\(fans.detail)"); error = "交还风扇失败，会继续重试" }
    }

    func willSleep() { queue.sync { asleep = true; if touched { release() } } }
    func didWake() { queue.async { self.asleep = false; self.retryAfter = nil; self.last = .now(); self.governor.reset() } }

    func handle(_ r: Request) -> DaemonStatus {
        queue.sync {
            var rejected: String?
            if r.cmd == "set", let c = r.config {
                rejected = c.problem()
                if rejected == nil {
                    config = c; error = nil; retryAfter = nil
                    if let d = try? JSONEncoder().encode(c) { try? d.write(to: configURL, options: .atomic) }
                    log("切换到 \(c.mode.rawValue) \(c.preset)")
                    step()
                }
            } else if r.cmd == "lowpower", let on = r.lowPower {
                if !setLowPower(on) { rejected = "切换低功耗模式失败" }
            } else if r.cmd != "status" { rejected = "未知命令" }
            return DaemonStatus(config: config, holding: holding, emergency: governor.emergency, resting: governor.resting, limits: fans.limits, controlTemp: governor.smoothed,
                                targetRPM: fans.limits.indices.map { fans.target($0) ?? 0 }, conflict: overrides.count >= 3, error: rejected ?? error, taking: touched && !holding && yieldedAt != nil)
        }
    }

    /// The same switch as System Settings → Battery → Low Power Mode. The command is fixed and takes no outside arguments.
    private func setLowPower(_ on: Bool) -> Bool {
        log("低功耗模式 \(on ? "开" : "关")")
        if dry { return true }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["-a", "lowpowermode", on ? "1" : "0"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }

    func serve(path: String, allowed: uid_t) {
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var a = IPC.address(path), IPC.withAddr(&a, { bind(fd, $0, $1) }) == 0,
              chmod(path, 0o666) == 0, listen(fd, 8) == 0 else { log("无法监听 \(path)"); exit(1) }
        // The directory is open to local connections. The real gate is the check of the caller's user ID.
        Thread.detachNewThread { [self] in
            while true {
                let c = accept(fd, nil, nil)
                if c < 0 { usleep(100_000); continue }
                defer { close(c) }
                IPC.prepare(c)
                var u: uid_t = 0, g: gid_t = 0
                guard getpeereid(c, &u, &g) == 0, u == 0 || u == allowed, let line = IPC.readLine(c),
                      let r = try? JSONDecoder().decode(Request.self, from: line), let d = try? JSONEncoder().encode(handle(r)) else { continue }
                IPC.writeLine(c, d)
            }
        }
    }
}

// MARK: Entry point

var args = Array(CommandLine.arguments.dropFirst())
func option(_ n: String) -> String? {
    guard let i = args.firstIndex(of: n), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v
}
let socketPath = option("--socket") ?? Paths.socket
let stateDir = option("--state") ?? Paths.stateDir
let fault = option("--fault")

if args.first == "status" || args.first == "set" {
    var req = Request(cmd: "status")
    if args[0] == "set" {
        guard args.count >= 2, let m = FanMode(rawValue: args[1]) else { print("用法: set auto|curve|full [quiet|balanced|cool]"); exit(2) }
        guard var c = IPC.request(req, socket: socketPath)?.config else { print("连不上守护进程"); exit(1) }
        c.mode = m
        if args.count > 2 {
            guard let p = Preset.all.first(where: { $0.id == args[2] }) else { print("没有这个预设"); exit(2) }
            c.preset = p.id; c.curve = p.curve
        }
        req = Request(cmd: "set", config: c)
    }
    guard let s = IPC.request(req, socket: socketPath) else { print("连不上守护进程"); exit(1) }
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try! e.encode(s), as: UTF8.self)); exit(0)
}

let dry = args.contains("--dry-run")
guard dry || geteuid() == 0 else { print("需要 root，或加 --dry-run"); exit(1) }
guard let smc = SMC(), let real = SMCFans(smc) else { log("读不到 SMC 或风扇"); exit(1) }
let owner: uid_t
if dry { owner = getuid() } else {
    guard let s = try? String(contentsOfFile: stateDir + "/owner", encoding: .utf8), let u = UInt32(s.trimmingCharacters(in: .whitespacesAndNewlines)) else { log("缺少 owner 文件"); exit(1) }
    owner = u
}
let daemon = Daemon(fans: dry ? DryFans(real.limits, fault: fault) : real, sensors: TempSensors(smc), stateDir: stateDir, dry: dry)

var signalSources: [DispatchSourceSignal] = []
for s in [SIGTERM, SIGINT, SIGHUP] {
    signal(s, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: s, queue: daemon.queue)
    src.setEventHandler { daemon.release(); log("收到信号 \(s)，已交还风扇，退出"); unlink(socketPath); exit(0) }
    src.resume(); signalSources.append(src)
}

// Release before sleep, take over again after wake. The IOMessage constants are C macros that Swift cannot see, so their values are written out.
let msgCanSleep: UInt32 = 0xE000_0270, msgWillSleep: UInt32 = 0xE000_0280, msgPoweredOn: UInt32 = 0xE000_0300
var rootPort: io_connect_t = 0, notifyPort: IONotificationPortRef?, notifier: io_object_t = 0
rootPort = IORegisterForSystemPower(nil, &notifyPort, { _, _, msg, arg in
    switch msg {
    case msgWillSleep: daemon.willSleep(); IOAllowPowerChange(rootPort, Int(bitPattern: arg))
    case msgCanSleep: IOAllowPowerChange(rootPort, Int(bitPattern: arg))
    case msgPoweredOn: daemon.didWake()
    default: break
    }
}, &notifier)
if let p = notifyPort { IONotificationPortSetDispatchQueue(p, DispatchQueue(label: "thermalguard.power")) }

daemon.serve(path: socketPath, allowed: owner)
daemon.start()
dispatchMain()

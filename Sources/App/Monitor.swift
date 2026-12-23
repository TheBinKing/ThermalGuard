import AppKit
import SwiftUI

struct HistoryPoint: Identifiable { let id: Date; let temp: Double }

@MainActor
final class Monitor: ObservableObject {
    @Published var temp: Double?
    @Published var cpuHot: Double?
    @Published var gpuHot: Double?
    @Published var watts: Double?
    @Published var rpm: [Double] = []
    @Published var history: [HistoryPoint] = []
    @Published var daemon: DaemonStatus?
    @Published var sources: [HeatSource] = []
    @Published var throttled: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "throttledPaths") ?? [])
    @Published var iFanRunning = false
    @Published var installed = false
    @Published var busy = false
    @Published var message: String?
    var visible = false { didSet { if visible { refreshProcesses() } } }
    var onUpdate: (() -> Void)?

    private let worker = DispatchQueue(label: "thermalguard.app", qos: .utility)
    private let socketPath = ProcessInfo.processInfo.environment["TG_SOCKET"] ?? Paths.socket
    private var smooth = Governor()
    private var lastTick = Date(), tickCount = 0
    private var timer: Timer?
    private var generation = 0   // 丢弃用户点击之前发出的旧状态

    func start() {
        let socketPath = self.socketPath
        worker.async {
            guard let smc = SMC() else { Task { @MainActor in self.message = "读不到温度传感器" }; return }
            let sensors = TempSensors(smc)
            let fans = Int(smc.number("FNum") ?? 0)
            Task { @MainActor in
                self.schedule(smc, sensors, fans, socketPath)
            }
        }
    }

    private func schedule(_ smc: SMC, _ sensors: TempSensors, _ fans: Int, _ socketPath: String) {
        let fire = { [weak self] in
            guard let self else { return }
            let gen = self.generation
            self.worker.async {
                let t = sensors.read(), w = smc.number("PSTR")
                let r = (0..<fans).map { smc.number("F\($0)Ac") ?? 0 }
                let d = IPC.request(Request(cmd: "status"), socket: socketPath)
                Task { @MainActor in self.apply(t, w, r, d, gen) }
            }
        }
        fire()
        let t = Timer(timeInterval: 2, repeats: true) { _ in Task { @MainActor in fire() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common); timer = t
        refreshProcesses()
    }

    private func apply(_ t: TempReading?, _ w: Double?, _ r: [Double], _ d: DaemonStatus?, _ gen: Int) {
        let now = Date()
        _ = smooth.step(temp: t?.hottest, dt: min(10, now.timeIntervalSince(lastTick)), config: FanConfig())
        lastTick = now
        temp = smooth.smoothed; cpuHot = t?.cpuHot; gpuHot = t?.gpuHot; watts = w; rpm = r
        if gen == generation { daemon = d }
        if let s = smooth.smoothed {
            history.append(HistoryPoint(id: now, temp: s))
            history.removeAll { now.timeIntervalSince($0.id) > 600 }
        }
        iFanRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.better365.iFanOffline").isEmpty
        installed = FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/\(Paths.label).plist")
        tickCount += 1
        // 面板关着时少采样；有“保持降速”的程序时才每 30 秒补一次。
        if (visible && tickCount % 2 == 0) || (!throttled.isEmpty && tickCount % 15 == 0) { refreshProcesses() }
        onUpdate?()
    }

    func refreshProcesses() {
        let paths = throttled
        worker.async {
            let all = Processes.sample()
            for s in all where s.mine && paths.contains(s.path) { Processes.throttle(s.id, true) }
            // 已降速的占用会变低，也要留在列表里，否则找不到“恢复”按钮。
            let sorted = all.sorted { $0.cpu > $1.cpu }
            let top = sorted.prefix(6) + sorted.dropFirst(6).filter { $0.mine && paths.contains($0.path) }.prefix(6)
            Task { @MainActor in self.sources = Array(top) }
        }
    }

    func setThrottle(_ path: String, _ on: Bool) {
        if on { throttled.insert(path) } else { throttled.remove(path) }
        UserDefaults.standard.set(Array(throttled), forKey: "throttledPaths")
        worker.async {
            for p in Processes.sample() where p.mine && p.path == path { Processes.throttle(p.id, on) }
        }
    }

    func setFan(_ change: (inout FanConfig) -> Void) {
        guard var d = daemon else { return }
        change(&d.config)
        daemon = d; generation += 1
        let req = Request(cmd: "set", config: d.config), path = socketPath, gen = generation
        worker.async {
            let s = IPC.request(req, socket: path)
            Task { @MainActor in if gen == self.generation { self.daemon = s; self.onUpdate?() } }
        }
    }

    /// 弹出系统的管理员密码框，密码只交给 macOS，本程序看不到。
    func helper(_ action: String) {
        guard let script = Bundle.main.path(forResource: "helper", ofType: "sh") else { message = "程序包不完整"; return }
        busy = true; message = nil
        let uid = String(getuid())
        DispatchQueue.global().async {
            let p = Process(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "on run a", "-e",
                "do shell script \"/bin/bash \" & quoted form of item 1 of a & \" \" & item 2 of a & \" \" & item 3 of a with administrator privileges with prompt (item 4 of a)",
                "-e", "end run", script, action, uid, action == "install" ? "散热管家要安装风扇控制组件。" : "散热管家要卸载风扇控制组件。"]
            p.standardError = err; p.standardOutput = FileHandle.nullDevice
            var text = ""
            if (try? p.run()) != nil {
                text = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
            }
            let ok = p.terminationStatus == 0
            Task { @MainActor in
                self.busy = false
                if !ok { self.message = text.contains("-128") ? "已取消" : "操作失败：\(text.trimmingCharacters(in: .whitespacesAndNewlines))" }
            }
        }
    }
}

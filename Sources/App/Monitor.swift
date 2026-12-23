import AppKit
import SwiftUI
import UserNotifications

enum Policy: String, CaseIterable, Identifiable {
    case none, whenHot, always
    var id: String { rawValue }
    var title: String { [.none: L("不限制", "No Limit"), .whenHot: L("过热时降速", "Throttle When Hot"), .always: L("一直降速", "Always Throttle")][self]! }
}
enum MenuBarStyle: String, CaseIterable, Identifiable {
    case temp = "温度", tempFan = "温度和转速", tempPower = "温度和功耗", icon = "只有图标"
    var id: String { rawValue }   // Raw values are saved in settings and must not change
    var title: String { L(rawValue, [.temp: "Temperature", .tempFan: "Temperature and Fan Speed", .tempPower: "Temperature and Power", .icon: "Icon Only"][self]!) }
}

struct Advice: Identifiable {
    enum Action { case install, slow(String), curve, none }
    let id: String, text: String, button: String?, action: Action
}

@MainActor
final class Monitor: ObservableObject {
    // Samples every 2 seconds while the interface is visible. When hidden, every 5 seconds without notifying SwiftUI, to avoid pointless redraws.
    private(set) var temp: Double?
    private(set) var reading: TempReading?
    private(set) var watts: Double?
    private(set) var rpm: [Double] = []
    private(set) var limits: [FanLimits] = []
    private(set) var daemon: DaemonStatus?
    private(set) var apps: [AppLoad] = []
    private(set) var events: [HeatEvent] = []
    private(set) var now = Date()
    /// Fine-grained readings from the last few minutes, for the small bar charts.
    struct Trail { var cpu: Double, gpu: Double, ssd: Double, battery: Double, watts: Double, rpm: Double }
    private(set) var trail: [Trail] = []
    private(set) var look: Look
    private(set) var lang: Lang
    private(set) var otherControls = false   // The fans are in manual mode, but not set by us
    private(set) var iFanRunning = false, installed = false, busy = false
    private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var message: String?
    let history: HistoryStore
    var onUpdate: (() -> Void)?, onLanguage: (() -> Void)?

    // Settings
    private let store: UserDefaults
    private(set) var policies: [String: Policy] = [:]
    private(set) var hotLine: Double
    private(set) var notify: Bool
    private(set) var style: MenuBarStyle
    private(set) var custom: [CurvePoint]
    private var draft = FanConfig(mode: .curve)

    private let worker = DispatchQueue(label: "thermalguard.app", qos: .utility)
    private let socketPath = ProcessInfo.processInfo.environment["TG_SOCKET"] ?? Paths.socket
    private let dataDir: URL?
    private var smooth = Governor(), lastTick = Date(), tickCount = 0
    private var timer: Timer?, generation = 0
    private var viewers = 0, appsAt = Date.distantPast, iFanAt = Date.distantPast
    private var sampler: (() -> Void)?
    private var slowed: Set<String> = []          // Apps currently throttled because of overheating
    private var culpritLoad: [String: Double] = [:]
    private var pushAfterInstall = false
    var fakeApps = false   // Use a demo app list and demo readings for snapshots

    init(demo: Bool = false) {
        // Demos and self-tests use separate settings and never touch the user's.
        if demo { UserDefaults.standard.removePersistentDomain(forName: "local.thermalguard.demo") }
        store = demo ? UserDefaults(suiteName: "local.thermalguard.demo")! : .standard
        dataDir = demo ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ThermalGuard")
        if let d = dataDir { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        history = HistoryStore(file: dataDir?.appendingPathComponent("history.csv"))
        hotLine = store.object(forKey: "hotLine") as? Double ?? 95
        notify = store.bool(forKey: "notify")
        style = MenuBarStyle(rawValue: store.string(forKey: "menuStyle") ?? "") ?? .temp
        look = Look(rawValue: store.string(forKey: "look") ?? "") ?? .dark
        lang = Lang(rawValue: store.string(forKey: "language") ?? "") ?? .system; lang.apply()
        policies = (store.dictionary(forKey: "policies") as? [String: String] ?? [:]).compactMapValues(Policy.init)
        custom = Preset.balanced.curve
        if let d = store.data(forKey: "customCurve"), let c = try? JSONDecoder().decode([CurvePoint].self, from: d),
           FanConfig(mode: .curve, preset: Preset.customID, curve: c).problem() == nil { custom = c }
        if let f = dataDir?.appendingPathComponent("events.json"), let d = try? Data(contentsOf: f), let e = try? JSONDecoder().decode([HeatEvent].self, from: d) {
            events = e
            // An event still open from the last run has an unknown end time, so close it at its start time.
            for i in events.indices where events[i].end == nil { events[i].end = events[i].start }
        }
    }

    // MARK: Sampling

    var visible: Bool { viewers > 0 }
    func appear() { viewers += 1; if viewers == 1 { retime(); sampler?(); refreshApps() }; objectWillChange.send() }
    func disappear() { viewers = max(0, viewers - 1); if viewers == 0 { retime() } }
    private func retime() {
        guard let fire = sampler else { return }
        timer?.invalidate()
        let t = Timer(timeInterval: visible ? 2 : 5, repeats: true) { _ in Task { @MainActor in fire() } }
        t.tolerance = visible ? 0.3 : 1; RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func publish() { if visible { objectWillChange.send() } }

    func start() {
        let path = socketPath
        worker.async {
            guard let smc = SMC() else { Task { @MainActor in self.message = L("读不到温度传感器", "Cannot read the temperature sensors"); self.publish() }; return }
            let sensors = TempSensors(smc), n = Int(smc.number("FNum") ?? 0)
            let limits = (0..<n).map { FanLimits(min: smc.number("F\($0)Mn") ?? 0, max: smc.number("F\($0)Mx") ?? 0) }
            Task { @MainActor in self.limits = limits; self.schedule(smc, sensors, n, path) }
        }
    }

    private func schedule(_ smc: SMC, _ sensors: TempSensors, _ fans: Int, _ path: String) {
        let fire = { [weak self] in
            guard let self else { return }
            let gen = self.generation
            self.worker.async {
                let t = sensors.read(), w = smc.number("PSTR"), r = (0..<fans).map { smc.number("F\($0)Ac") ?? 0 }
                let d = IPC.request(Request(cmd: "status"), socket: path)
                let manual = (smc.number("F0Md") ?? smc.number("F0md")) == 1
                Task { @MainActor in self.otherControls = manual && d?.holding != true; self.apply(t, w, r, d, gen) }
            }
        }
        sampler = fire; fire(); retime(); refreshApps()
    }

    private func apply(_ t: TempReading?, _ w: Double?, _ r: [Double], _ d: DaemonStatus?, _ gen: Int) {
        let time = Date(), dt = time.timeIntervalSince(lastTick)
        var t = t, w = w, r = r
        if fakeApps {   // Snapshots use demo readings too, with fan speed taken from the curve, so all figures agree
            let v = 71 + 2 * sin(time.timeIntervalSince1970 / 9)
            t = TempReading(cpuHot: v, gpuHot: v - 7, battery: 31, ssd: 38); w = 34
            r = limits.map { $0.min + ($0.max - $0.min) * curvePercent(config.curve, at: smooth.smoothed ?? v) / 100 }
        }
        if dt > 30 { smooth = Governor(); finishEvent(at: lastTick) }   // After waking from sleep, the old state is no longer valid
        _ = smooth.step(temp: t?.hottest, dt: min(10, dt), config: FanConfig())
        lastTick = time; now = time
        temp = smooth.smoothed; reading = t; watts = w; rpm = r
        if gen == generation { daemon = d }
        if let s = smooth.smoothed, let t { history.add(Sample(time: time, temp: s, peak: t.hottest, rpm: meanRPM, watts: w ?? 0)); track(s, t) }
        if let t { trail.append(Trail(cpu: t.cpuHot, gpu: t.gpuHot ?? 0, ssd: t.ssd ?? 0, battery: t.battery ?? 0, watts: w ?? 0, rpm: meanRPM)); if trail.count > 120 { trail.removeFirst(trail.count - 120) } }
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        installed = daemon != nil || FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/\(Paths.label).plist")
        if visible, time.timeIntervalSince(iFanAt) > 9 { iFanAt = time; iFanRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.better365.iFanOffline").isEmpty }
        if pushAfterInstall, daemon != nil { pushAfterInstall = false; send(draft) }
        tickCount += 1
        // App load is measured every 4 seconds while visible, every 10 while overheating, every 30 when a throttling policy exists, and otherwise not at all.
        let every = visible ? 4.0 : hot ? 10 : policies.isEmpty ? .infinity : 30
        if time.timeIntervalSince(appsAt) >= every - 0.6 { refreshApps() }
        publish(); onUpdate?()
    }

    var meanRPM: Double { rpm.isEmpty ? 0 : rpm.reduce(0, +) / Double(rpm.count) }
    /// Converts actual fan speed to a percentage: 0% = minimum speed, 100% = maximum. Returns nil when stopped.
    var fanPct: Double? {
        guard let l = limits.first, l.max > l.min, meanRPM > 100 else { return nil }
        return max(0, min(100, (meanRPM - l.min) / (l.max - l.min) * 100))
    }
    func rpmAt(_ pct: Double) -> Double { limits.first.map { $0.min + ($0.max - $0.min) * pct / 100 } ?? 0 }

    // MARK: Overheating log

    var hot: Bool { events.last?.end == nil && !events.isEmpty }
    private func track(_ s: Double, _ t: TempReading) {
        if hot {
            let i = events.count - 1
            events[i].peak = max(events[i].peak, t.hottest); events[i].maxRPM = max(events[i].maxRPM, meanRPM); events[i].maxWatts = max(events[i].maxWatts, watts ?? 0)
            if s < hotLine - 10 { finishEvent(at: now) }
        } else if s >= hotLine {
            events.append(HeatEvent(start: now, end: nil, peak: t.hottest, startRPM: meanRPM, maxRPM: meanRPM, maxWatts: watts ?? 0, culprits: []))
            if events.count > 200 { events.removeFirst(events.count - 200) }
            culpritLoad = [:]; refreshApps(); saveEvents()
            if notify { alert(t.hottest) }
        }
    }
    private func finishEvent(at: Date) {
        guard hot else { return }
        events[events.count - 1].end = at
        saveEvents()
        let back = apps.filter { slowed.contains($0.id) && policies[$0.id] != .always }.flatMap(\.pids)
        slowed = []
        worker.async { Processes.throttle(back, false) }
    }
    private func saveEvents() {
        guard let f = dataDir?.appendingPathComponent("events.json"), let d = try? JSONEncoder().encode(events) else { return }
        try? d.write(to: f, options: .atomic)
    }
    private func alert(_ t: Double) {
        let c = UNMutableNotificationContent()
        c.title = L("电脑过热：\(Int(t))°C", "Your Mac is overheating: \(Int(t))°C")
        c.body = fanPct.map { $0 < 60 } ?? true ? L("风扇现在 \(Int(meanRPM)) 转，还没全力转起来。", "The fans are at \(Int(meanRPM)) RPM and not yet at full power.") : L("风扇已经在全力散热。", "The fans are already working hard.")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "hot", content: c, trigger: nil))
    }

    // MARK: Apps

    func refreshApps() {
        appsAt = Date(); let fake = fakeApps
        worker.async {
            let all = (fake ? Processes.demo() : Processes.sample()).sorted { $0.cpu > $1.cpu }
            if !all.isEmpty { Task { @MainActor in self.received(all) } }
        }
    }
    private func received(_ all: [AppLoad]) {
        apps = all
        if hot {
            for a in all.prefix(8) where a.cpu > 10 { culpritLoad[a.id, default: 0] += a.cpu }
            events[events.count - 1].culprits = culpritLoad.sorted { $0.value > $1.value }.prefix(3).map(\.key)
        }
        var pids: [pid_t] = []
        for a in all where !a.system {
            if policies[a.id] == .always { pids += a.pids }
            else if policies[a.id] == .whenHot, hot { pids += a.pids; slowed.insert(a.id) }
        }
        if !pids.isEmpty { let targets = pids; worker.async { Processes.throttle(targets, true) } }
        publish()
    }
    func policy(_ id: String) -> Policy { policies[id] ?? .none }
    func setPolicy(_ id: String, _ p: Policy) {
        let was = isSlowed(id)
        policies[id] = p == .none ? nil : p
        store.set(policies.mapValues(\.rawValue), forKey: "policies")
        let on = p == .always || (p == .whenHot && hot)
        if p == .whenHot, hot { slowed.insert(id) } else { slowed.remove(id) }
        if on || was, let a = apps.first(where: { $0.id == id }) { let pids = a.pids; worker.async { Processes.throttle(pids, on) } }
        objectWillChange.send()
    }
    func isSlowed(_ id: String) -> Bool { policies[id] == .always || slowed.contains(id) }

    // MARK: Fans

    var config: FanConfig { daemon?.config ?? draft }
    func setMode(_ m: FanMode) { change { $0.mode = m } }
    func setPreset(_ id: String) {
        let curve = Preset.all.first { $0.id == id }?.curve ?? custom
        change { $0.preset = id; $0.curve = curve; $0.mode = .curve }
    }
    func setCustom(_ c: [CurvePoint]) {
        guard FanConfig(mode: .curve, preset: Preset.customID, curve: c).problem() == nil else { return }
        custom = c; store.set(try? JSONEncoder().encode(c), forKey: "customCurve")
        change { $0.preset = Preset.customID; $0.curve = c; $0.mode = .curve }
    }
    private func change(_ f: (inout FanConfig) -> Void) {
        var c = config; f(&c)
        if daemon == nil { draft = c; objectWillChange.send() } else { send(c) }
    }
    private func send(_ c: FanConfig) {
        daemon?.config = c; generation += 1; objectWillChange.send()
        request(Request(cmd: "set", config: c))
    }
    func setLowPower(_ on: Bool) { generation += 1; request(Request(cmd: "lowpower", lowPower: on)) }
    private func request(_ r: Request) {
        let path = socketPath, gen = generation
        worker.async {
            let s = IPC.request(r, socket: path)
            Task { @MainActor in if gen == self.generation { self.daemon = s; self.publish(); self.onUpdate?() } }
        }
    }
    /// The app is newer than the fan control component, which must be reinstalled before new features work.
    var outdated: Bool { installed && !busy && daemon == nil ? tickCount > 5 : (daemon.map { $0.version < DaemonStatus.current } ?? false) }

    // MARK: Advice

    var advice: [Advice] {
        var out: [Advice] = []
        if daemon == nil, !installed { 
            let text = otherControls ? L("风扇正被\(iFanRunning ? " iFan " : "别的程序")锁在固定转速。退出它，再装上控制组件，就能按温度自动调速。", "\(iFanRunning ? "iFan" : "Another app") is holding the fans at a fixed speed. Quit it and install fan control to have the speed follow temperature.")
                : L("风扇由系统控制，热起来才慢慢加速。装上控制组件，就能按温度提前加速。", "macOS controls the fans and speeds them up only once the chip is hot. Install fan control to start cooling earlier.")
            out.append(.init(id: "install", text: text, button: L("安装…", "Install…"), action: .install))
        }
        else if outdated { out.append(.init(id: "update", text: L("控制组件没有响应或版本较旧，请重新安装。", "The fan control component is not responding or is out of date. Please reinstall it."), button: L("重新安装…", "Reinstall…"), action: .install)) }
        if let d = daemon {
            if let e = d.error { out.append(.init(id: "error", text: componentError(e), button: nil, action: .none)) }
            if d.conflict { out.append(.init(id: "conflict", text: L("有别的程序正在改风扇转速\(iFanRunning ? "，多半是 iFan，请退出它。" : "。")", "Another app is changing the fan speed\(iFanRunning ? ", most likely iFan. Please quit it." : ".")"), button: nil, action: .none)) }
            else if iFanRunning, d.config.mode != .auto { out.append(.init(id: "ifan", text: L("iFan 也开着，两边会抢风扇，建议退出 iFan。", "iFan is running too and will compete for the fans. Consider quitting it."), button: nil, action: .none)) }
            if d.emergency { out.append(.init(id: "emergency", text: L("芯片过热，已强制全速，降到 88°C 以下恢复。", "The chip is overheating. The fans run at full speed until it is below 88°C."), button: nil, action: .none)) }
            else if d.config.mode == .auto, hot { out.append(.init(id: "curve", text: L("正在过热，系统自动加速偏慢。", "The chip is overheating and macOS is slow to speed up the fans."), button: L("换成温控曲线", "Use Curve"), action: .curve)) }
        }
        let up = ProcessInfo.processInfo.systemUptime
        if let a = apps.filter({ !$0.system && policies[$0.id] == nil && $0.cpuSeconds > 7200 && $0.cpuSeconds > up * 0.25 }).max(by: { $0.cpuSeconds < $1.cpuSeconds }) {
            out.append(.init(id: "slow", text: L("\(a.name) 累计用了 \(duration(a.cpuSeconds)) CPU，是长期发热源。", "\(a.name) has used \(duration(a.cpuSeconds)) of CPU time and is a long-running heat source."), button: L("给它降速", "Throttle"), action: .slow(a.id)))
        }
        return out
    }
    func perform(_ a: Advice.Action) {
        switch a {
        case .install: helper("install")
        case .slow(let id): setPolicy(id, .always)
        case .curve: setMode(.curve)
        case .none: break
        }
    }

    // MARK: Settings

    func setHotLine(_ v: Double) { hotLine = v; store.set(v, forKey: "hotLine"); objectWillChange.send() }
    func setLook(_ l: Look) { look = l; store.set(l.rawValue, forKey: "look"); NSApp.appearance = l.appearance; objectWillChange.send() }
    func setLang(_ l: Lang) {
        lang = l; store.set(l.rawValue, forKey: "language"); l.apply(); Processes.forgetNames(); message = nil
        // Text that macOS itself provides, such as standard menu items, follows from the next launch.
        if l == .system { store.removeObject(forKey: "AppleLanguages") } else { store.set([l == .en ? "en" : "zh-Hans"], forKey: "AppleLanguages") }
        objectWillChange.send(); onLanguage?()
    }
    func setStyle(_ s: MenuBarStyle) { style = s; store.set(s.rawValue, forKey: "menuStyle"); objectWillChange.send(); onUpdate?() }
    func setNotify(_ on: Bool) {
        guard on else { notify = false; store.set(false, forKey: "notify"); objectWillChange.send(); return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { ok, _ in
            Task { @MainActor in
                self.notify = ok; self.store.set(ok, forKey: "notify")
                self.message = ok ? nil : L("系统没有允许通知。可以在“系统设置 → 通知”里打开散热管家。", "Notifications are not allowed. Turn on ThermalGuard in System Settings → Notifications.")
                self.objectWillChange.send()
            }
        }
    }
    func clearHistory() { history.clear(); events = []; saveEvents(); objectWillChange.send() }
    func say(_ s: String?) { message = s; objectWillChange.send() }

    /// Before quitting: save the last minute and restore every throttled app.
    func shutdown() {
        history.flush()
        let back = apps.filter { isSlowed($0.id) }.flatMap(\.pids)
        finishEvent(at: now)
        worker.sync { Processes.throttle(back, false) }
    }

    /// Shows the macOS administrator password prompt. The password goes only to macOS; this app never sees it.
    func helper(_ action: String) {
        guard let script = Bundle.main.path(forResource: "helper", ofType: "sh") else { say(L("程序包不完整", "The app is incomplete. Please download it again.")); return }
        busy = true; message = nil; objectWillChange.send()
        let uid = String(getuid()), fresh = !installed
        DispatchQueue.global().async {
            let p = Process(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "on run a", "-e",
                "do shell script \"/bin/bash \" & quoted form of item 1 of a & \" \" & item 2 of a & \" \" & item 3 of a with administrator privileges with prompt (item 4 of a)",
                "-e", "end run", script, action, uid, action == "install" ? L("散热管家要安装风扇控制组件。", "ThermalGuard wants to install the fan control component.") : L("散热管家要卸载风扇控制组件。", "ThermalGuard wants to remove the fan control component.")]
            p.standardError = err; p.standardOutput = FileHandle.nullDevice
            var text = "", ok = false
            if (try? p.run()) != nil {
                text = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
                ok = p.terminationStatus == 0
            }
            Task { @MainActor in
                self.busy = false; self.tickCount = 0
                if ok, action == "install", fresh { self.pushAfterInstall = true }   // On first install, apply the mode already chosen in the app
                if !ok { self.message = text.contains("-128") ? L("已取消", "Canceled") : L("操作失败：", "Something went wrong: ") + text.trimmingCharacters(in: .whitespacesAndNewlines) }
                self.objectWillChange.send()
            }
        }
    }

    // MARK: Snapshot demo

    func seedDemo() {
        var s: [Sample] = [], r = SystemRandomNumberGenerator()
        let start = Date().addingTimeInterval(-7 * 86400 + 600)
        for i in 0..<(7 * 1440 - 10) {
            let t = start.addingTimeInterval(Double(i) * 60), h = Calendar.current.component(.hour, from: t)
            if (2..<8).contains(h) { continue }
            let burst = sin(Double(i) / 47) + sin(Double(i) / 13) > 1.5
            let v = (burst ? 90 : 66) + 6 * sin(Double(i) / 90) + Double.random(in: -3...3, using: &r)
            s.append(Sample(time: t, temp: v, peak: v + Double.random(in: 2...14, using: &r), rpm: max(0, (v - 55) * 95), watts: 18 + (v - 55) * 1.2))
        }
        history.seed(s)
        trail = (0..<60).map { i in let v = 64 + 9 * sin(Double(i) / 7) + Double.random(in: -3...3, using: &r); return Trail(cpu: v, gpu: v - 7, ssd: 36 + Double(i) / 30, battery: 31, watts: 20 + (v - 55) * 1.1, rpm: max(0, (v - 50) * 95)) }
        let terminal = "/System/Applications/Utilities/Terminal.app", safari = "/System/Cryptexes/App/System/Applications/Safari.app", photos = "/System/Library/PrivateFrameworks/MediaAnalysis.framework/mediaanalysisd"
        events = [(-52.0, 95.0, 106.0, 1356.0, 2730.0, 85.0, [terminal, photos]), (-20.0, 41.0, 101.0, 1810.0, 3455.0, 71.0, [safari, terminal]), (-1.2, 140.0, 110.0, 1350.0, 3731.0, 86.0, [terminal])]
            .map { HeatEvent(start: Date().addingTimeInterval($0.0 * 3600), end: Date().addingTimeInterval($0.0 * 3600 + $0.1), peak: $0.2, startRPM: $0.3, maxRPM: $0.4, maxWatts: $0.5, culprits: $0.6) }
    }
}

func duration(_ s: Double) -> String {
    if s >= 3600 { return String(format: s >= 36000 ? "%.0f" : "%.1f", s / 3600) + L(" 小时", " h") }
    return s >= 60 ? "\(Int(s / 60))" + L(" 分钟", " min") : "\(Int(s))" + L(" 秒", " s")
}

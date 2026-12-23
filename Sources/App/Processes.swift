import AppKit
import Foundation

/// All processes of one app, combined.
struct AppLoad: Identifiable {
    let id: String          // Path of the outermost .app, or the executable path when there is none
    var name: String { Processes.displayName(id) }   // Looked up when shown, so it follows the interface language
    let system: Bool        // Part of macOS or owned by another user; throttling is not offered
    var cpu = 0.0           // 100 = one full core
    var watts: Double?      // Readable only for the user's own processes
    var cpuSeconds = 0.0    // Total since the current processes started
    var pids: [pid_t] = []
}

enum Processes {
    // The user's own processes are read straight from the kernel, which is cheap. Other users' (system) processes are visible only through ps, which means launching a process, so they are read less often.
    private struct Mark { var at: Date; var cpu: [pid_t: Double]; var energy: [pid_t: Double] }
    private static var mine: Mark?, others: Mark?
    private static var othersCache: [String: AppLoad] = [:]
    private static var paths: [pid_t: (start: UInt64, path: String)] = [:]
    private static var names: [String: String] = [:]
    static let othersEvery = 12.0
    private static let tick: Double = { var b = mach_timebase_info(); mach_timebase_info(&b); return Double(b.numer) / Double(b.denom) / 1e9 }()

    static func sample() -> [AppLoad] {
        let now = Date(), gap = mine.map { now.timeIntervalSince($0.at) } ?? 0, usable = gap > 1 && gap < 120
        if gap > 0, gap <= 1 { return [] }   // Just sampled; the interval is too short to be accurate
        var next = Mark(at: now, cpu: [:], energy: [:]), apps: [String: AppLoad] = [:], alive: [pid_t: (start: UInt64, path: String)] = [:]
        for pid in ownPids() {
            guard let u = usage(pid), u.info.ri_proc_exit_abstime == 0 else { continue }
            let path: String
            if let c = paths[pid], c.start == u.info.ri_proc_start_abstime { path = c.path } else { guard let p = pathOf(pid) else { continue }; path = p }
            alive[pid] = (u.info.ri_proc_start_abstime, path)
            next.cpu[pid] = u.secs; next.energy[pid] = u.joules
            let key = appKey(path)
            var a = apps[key] ?? AppLoad(id: key, system: isSystem(path))
            // A process not seen last time started during this interval. Count its full total, or short-lived processes would be missed.
            if usable, let prev = mine {
                a.cpu += max(0, u.secs - (prev.cpu[pid] ?? 0)) / gap * 100
                a.watts = (a.watts ?? 0) + max(0, u.joules - (prev.energy[pid] ?? 0)) / gap
            }
            a.cpuSeconds += u.secs; a.pids.append(pid)
            apps[key] = a
        }
        paths = alive; mine = next
        if !usable || now.timeIntervalSince(others?.at ?? .distantPast) >= othersEvery - 0.5 { sampleOthers(now, &apps, first: !usable) }
        for (k, o) in othersCache {
            guard var a = apps[k] else { apps[k] = o; continue }
            a.cpu += o.cpu; a.cpuSeconds += o.cpuSeconds; a.pids += o.pids; apps[k] = a
        }
        return Array(apps.values)
    }
    /// first: sampling has just started and there is nothing to compare with, so use the approximate load from ps to avoid an empty list.
    private static func sampleOthers(_ now: Date, _ apps: inout [String: AppLoad], first: Bool) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,uid=,pcpu=,time=,comm="]
        p.environment = ["LC_ALL": "en_US.UTF-8"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        let me = getuid(), gap = others.map { now.timeIntervalSince($0.at) } ?? 0, usable = gap > 1 && gap < 120
        var next = Mark(at: now, cpu: [:], energy: [:]), out: [String: AppLoad] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard f.count == 5, let pid = pid_t(f[0]), pid != p.processIdentifier, let uid = UInt32(f[1]) else { continue }
            if uid == me {
                if first, let c = paths[pid] { apps[appKey(c.path)]?.cpu += Double(f[2]) ?? 0 }
                continue
            }
            let secs = f[3].split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            let key = appKey(f[4].trimmingCharacters(in: .whitespaces))
            next.cpu[pid] = secs
            var a = out[key] ?? AppLoad(id: key, system: true)
            if usable, let prev = others { a.cpu += max(0, secs - (prev.cpu[pid] ?? 0)) / gap * 100 } else { a.cpu += Double(f[2]) ?? 0 }
            a.cpuSeconds += secs; a.pids.append(pid)
            out[key] = a
        }
        others = next; othersCache = out
    }
    /// Demo list for snapshots. It contains only apps that ship with macOS, so screenshots never reveal what is installed.
    /// Every entry uses this app's own process ID. Throttling skips the app itself, so no other process can be affected.
    static func demo() -> [AppLoad] {
        func app(_ path: String, _ cpu: Double, _ watts: Double?, _ hours: Double, _ n: Int, system: Bool = false) -> AppLoad {
            AppLoad(id: path, system: system, cpu: cpu, watts: watts, cpuSeconds: hours * 3600, pids: Array(repeating: getpid(), count: n))
        }
        return [app("/System/Applications/Utilities/Terminal.app", 146, 6.8, 1.6, 9), app("/System/Cryptexes/App/System/Applications/Safari.app", 58, 2.4, 3.2, 14),
                app("/System/Library/PrivateFrameworks/MediaAnalysis.framework/mediaanalysisd", 41, 1.7, 0.9, 1, system: true), app("/System/Applications/Photos.app", 23, 1.0, 0.5, 3),
                app("/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", 17, nil, 2.1, 1, system: true), app("/System/Applications/Music.app", 9, 0.3, 0.7, 2),
                app("/System/Applications/Mail.app", 6, 0.2, 0.3, 4), app("/System/Library/Frameworks/CoreServices.framework/mds_stores", 4, nil, 0.4, 1, system: true),
                app("/System/Applications/Notes.app", 2, 0.1, 0.1, 1), app("/System/Applications/Calendar.app", 1, 0.1, 0.1, 2)]
    }
    private static func isSystem(_ path: String) -> Bool { ["/System/", "/usr/", "/sbin/", "/bin/", "/Library/Apple/"].contains(where: path.hasPrefix) }
    private static func ownPids() -> [pid_t] {
        let type = UInt32(PROC_UID_ONLY), bytes = proc_listpids(type, getuid(), nil, 0)
        guard bytes > 0 else { return [] }
        var a = [pid_t](repeating: 0, count: Int(bytes) / MemoryLayout<pid_t>.size + 64)
        let n = proc_listpids(type, getuid(), &a, Int32(a.count * MemoryLayout<pid_t>.size))
        return a.prefix(max(0, Int(n)) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
    }
    private static func pathOf(_ pid: pid_t) -> String? {
        var b = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &b, UInt32(b.count)) > 0 ? String(cString: b) : nil
    }
    /// Accumulated CPU seconds and energy (joules, CPU part only).
    private static func usage(_ pid: pid_t) -> (info: rusage_info_v6, secs: Double, joules: Double)? {
        var info = rusage_info_v6()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return r == 0 ? (info, Double(info.ri_user_time + info.ri_system_time) * tick, Double(info.ri_energy_nj) / 1e9) : nil
    }

    static func appKey(_ path: String) -> String {
        if let r = path.range(of: ".app/") { return String(path[..<r.lowerBound]) + ".app" }
        return path
    }
    private static let namesLock = NSLock()   // Both the background sampler and the interface look up names; without the lock this occasionally crashed
    static func displayName(_ key: String) -> String {
        namesLock.lock(); defer { namesLock.unlock() }
        if let n = names[key] { return n }
        var n = (key as NSString).lastPathComponent
        // Overheating events saved before 3.3 hold a name instead of a path, such as "照片分析（mediaanalysisd）".
        if !key.hasPrefix("/"), n.hasSuffix("）"), let i = n.lastIndex(of: "（") { n = String(n[n.index(after: i)...].dropLast()) }
        if let plain = plainNames[n] { n = L("\(plain.zh)（\(n)）", "\(plain.en) (\(n))") }
        if key.hasSuffix(".app") {
            // The file name is the app's own, untranslated name.
            if !Lang.english { n = FileManager.default.displayName(atPath: key) }
            if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        }
        names[key] = n
        return n
    }
    static func forgetNames() { namesLock.lock(); names = [:]; namesLock.unlock() }
    /// Readable names for common system processes.
    private static let plainNames: [String: (zh: String, en: String)] = [
        "WindowServer": ("屏幕显示", "Display"), "mds_stores": ("聚焦搜索索引", "Spotlight indexing"), "mds": ("聚焦搜索索引", "Spotlight indexing"), "mdworker_shared": ("聚焦搜索索引", "Spotlight indexing"), "mdbulkimport": ("聚焦搜索索引", "Spotlight indexing"),
        "mediaanalysisd": ("照片分析", "Photo analysis"), "photoanalysisd": ("照片分析", "Photo analysis"), "fileproviderd": ("网盘文件同步", "Cloud file sync"), "bird": ("iCloud 同步", "iCloud sync"), "cloudd": ("iCloud 同步", "iCloud sync"),
        "airportd": ("无线网络", "Wi-Fi"), "sysmond": ("系统监视", "System monitoring"), "coreaudiod": ("声音", "Audio"), "com.apple.WebKit.WebContent": ("网页内容", "Web content"), "backupd": ("时间机器备份", "Time Machine backup"), "launchd": ("系统总管", "System launcher"),
    ]
    /// Icons are scaled to the 64 pixels needed and cached. System icons carry several sizes; fetching them every time is slow and uses more memory.
    @MainActor private static var icons: [String: NSImage] = [:]
    @MainActor static func icon(_ key: String) -> NSImage {
        if let i = icons[key] { return i }
        let px = 64, src = key == Bundle.main.bundlePath ? NSApp.applicationIconImage! : NSWorkspace.shared.icon(forFile: key)
        guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let c = NSGraphicsContext(bitmapImageRep: r) else { return src }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = c; c.imageInterpolation = .high
        src.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: 32, height: 32)); out.addRepresentation(r)
        icons[key] = out; return out
    }

    // Same mechanism as `taskpolicy -b/-B -p <pid>`: background priority, mainly on the efficiency cores, reversible at any time.
    // getpriority always returns 0 for other processes, so throttling cannot be detected. Callers simply set it again, which has no side effects.
    private static let prioProcess: Int32 = 4, background: Int32 = 0x1000
    static func throttle(_ pids: [pid_t], _ on: Bool) {
        for p in pids where p != getpid() { setpriority(prioProcess, id_t(p), on ? background : 0) }
    }
}

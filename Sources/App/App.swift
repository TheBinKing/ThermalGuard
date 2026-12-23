import AppKit
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let d = AppDelegate()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var monitor: Monitor!
    private let nav = Nav(), popover = NSPopover()
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var signals: [DispatchSourceSignal] = []
    private var shownIcon = "", windowSeen = false

    func applicationDidFinishLaunching(_ n: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Snapshot.run(to: CommandLine.arguments[i + 1], dark: CommandLine.arguments.contains("--dark")); return
        }
        if let i = CommandLine.arguments.firstIndex(of: "--bench"), i + 1 < CommandLine.arguments.count { Bench.run(CommandLine.arguments[i + 1]); return }
        // If a copy is already running, let it take over so the menu bar never shows two icons.
        let id = Bundle.main.bundleIdentifier ?? "local.thermalguard"
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != getpid() }) { other.activate(); exit(0) }

        // When ended by a signal (for example during a reinstall), still quit normally so throttled apps are restored.
        for s in [SIGTERM, SIGINT, SIGHUP] {
            signal(s, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: s, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume(); signals.append(src)
        }
        monitor = Monitor()
        NSApp.appearance = monitor.look.appearance
        NSApp.mainMenu = menu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        popover.behavior = .transient; popover.delegate = self
        monitor.onUpdate = { [weak self] in self?.updateTitle() }
        updateTitle(); monitor.start()
        if !UserDefaults.standard.bool(forKey: "opened") { UserDefaults.standard.set(true, forKey: "opened"); showWindow() }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return false }
    func applicationWillTerminate(_ n: Notification) { monitor?.shutdown() }

    private func updateTitle() {
        guard let b = item?.button else { return }
        let t = monitor.temp, icon = t.map { HeatLevel($0).icon } ?? "thermometer.medium"
        if icon != shownIcon { shownIcon = icon; b.image = NSImage(systemSymbolName: icon, accessibilityDescription: "芯片温度") }
        let temp = t.map { "\(Int($0.rounded()))°" } ?? "--"
        let text: String
        switch monitor.style {
        case .temp: text = " " + temp
        case .tempFan: text = " \(temp)  " + (monitor.meanRPM < 100 ? "停转" : "\(Int(monitor.meanRPM / 10) * 10) 转")
        case .tempPower: text = " \(temp)  \(Int((monitor.watts ?? 0).rounded())) W"
        case .icon: text = ""
        }
        if b.title != text { b.title = text }   // Skip the menu bar redraw when nothing changed
    }
    @objc private func toggle() {
        guard let b = item.button else { return }
        if popover.isShown { popover.performClose(nil) } else {
            // Build the popover content on demand and drop it on close, so it uses no memory and does no updates while hidden.
            let host = NSHostingController(rootView: PanelView(m: monitor, open: { [weak self] in self?.showWindow() }))
            host.sizingOptions = .preferredContentSize; popover.contentViewController = host
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        }
    }
    func popoverWillShow(_ n: Notification) { monitor.appear() }
    func popoverDidClose(_ n: Notification) { monitor.disappear(); popover.contentViewController = nil; tidy() }

    @objc private func openTab(_ i: NSMenuItem) { nav.tab = Tab.allCases[i.tag]; showWindow() }

    // Show the Dock icon while the main window is open; keep only the menu bar item after it closes.
    @objc func showWindow() {
        popover.performClose(nil)
        if window == nil {
            let w = Self.makeWindow(monitor, nav)
            w.delegate = self; w.isReleasedWhenClosed = false; w.center(); w.setFrameAutosaveName("main3")
            window = w; seen(true)
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func windowWillClose(_ n: Notification) { seen(false); window = nil; NSApp.setActivationPolicy(.accessory); tidy() }
    // Fully covered, minimized, on another desktop or with the display off all count as "nobody is watching".
    func windowDidChangeOcclusionState(_ n: Notification) { if let w = window { seen(w.occlusionState.contains(.visible)) } }
    private func seen(_ on: Bool) {
        guard on != windowSeen else { return }
        windowSeen = on; if on { monitor.appear() } else { monitor.disappear() }
    }
    /// Returns freed memory to the system after the interface closes.
    private func tidy() { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { malloc_zone_pressure_relief(nil, 0) } }

    static func makeWindow(_ m: Monitor, _ nav: Nav, _ type: NSWindow.Type = NSWindow.self) -> NSWindow {
        let host = NSHostingController(rootView: MainView(m: m, nav: nav))
        host.sceneBridgingOptions = [.toolbars, .title]; host.sizingOptions = .minSize
        let w = type.init(contentViewController: host)
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]; w.toolbarStyle = .unified
        w.title = nav.tab.rawValue; w.titlebarAppearsTransparent = true; w.titlebarSeparatorStyle = .none
        w.setContentSize(NSSize(width: 1120, height: 760))
        return w
    }

    private func menu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector?, String)]) {
            let i = NSMenuItem(), sub = NSMenu(title: title)
            for (t, a, k) in items { if t == "-" { sub.addItem(.separator()) } else { sub.addItem(withTitle: t, action: a, keyEquivalent: k) } }
            i.submenu = sub; main.addItem(i)
        }
        add("散热管家", [("隐藏散热管家", #selector(NSApplication.hide(_:)), "h"), ("-", nil, ""), ("退出散热管家", #selector(NSApplication.terminate(_:)), "q")])
        let view = NSMenuItem(), sub = NSMenu(title: "显示")
        for (i, t) in Tab.allCases.enumerated() {
            let m = sub.addItem(withTitle: t.rawValue, action: #selector(openTab(_:)), keyEquivalent: t == .settings ? "," : "\(i + 1)"); m.tag = i; m.target = self
        }
        sub.addItem(.separator())
        let side = sub.addItem(withTitle: "显示或隐藏侧栏", action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s"); side.keyEquivalentModifierMask = [.command, .control]
        view.submenu = sub; main.addItem(view)
        add("窗口", [("打开主窗口", #selector(showWindow), "0"), ("最小化", #selector(NSWindow.performMiniaturize(_:)), "m"), ("关闭", #selector(NSWindow.performClose(_:)), "w")])
        return main
    }
}

/// For snapshots and self-tests: does not take focus, but draws and handles the mouse like a front window.
private final class FrontWindow: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }

/// Developer tool: keeps one page open for a while, then reports the CPU used by the app and its child processes, plus memory. Uses demo data and never touches user settings.
@MainActor
enum Bench {
    static func run(_ page: String) {
        let m = Monitor(demo: true); m.seedDemo(); m.start()
        var window: NSWindow?
        let names = ["overview", "apps", "history", "curve", "settings"]
        if let i = names.firstIndex(of: page) {
            let nav = Nav(); nav.tab = Tab.allCases[i]
            let w = AppDelegate.makeWindow(m, nav, FrontWindow.self); w.setFrameOrigin(NSPoint(x: -6000, y: 200)); w.orderBack(nil); window = w; m.appear()
        }
        func cpu(_ who: Int32) -> Double { var r = rusage(); getrusage(who, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        func footprint() -> Int { var i = rusage_info_v4(); withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { _ = proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }; return Int(i.ri_phys_footprint >> 20) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            let a = cpu(RUSAGE_SELF), b = cpu(RUSAGE_CHILDREN), t = 24.0
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                print(String(format: "%@\t程序 %.2f%%\t子进程 %.2f%%\t内存 %d MB\t可见 %@", page, (cpu(RUSAGE_SELF) - a) / t * 100, (cpu(RUSAGE_CHILDREN) - b) / t * 100, footprint(), window.map { $0.occlusionState.contains(.visible) ? "是" : "否" } ?? "无窗口"))
                guard let w = window else { m.shutdown(); exit(0) }
                w.close(); window = nil; m.disappear(); DispatchQueue.main.asyncAfter(deadline: .now() + 2) { malloc_zone_pressure_relief(nil, 0) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { print("\(page)\t关窗后内存 \(footprint()) MB"); m.shutdown(); exit(0) }
            }
        }
    }
}

/// Developer tool: renders every page to an image for layout checks. History is demo data; real records are never read or written.
@MainActor
enum Snapshot {
    static func run(to dir: String, dark: Bool) {
        // Draw controls as if the app were in front, without actually taking focus from the user.
        let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
        class_replaceMethod(NSApplication.self, #selector(getter: NSApplication.isActive), imp_implementationWithBlock(yes), "B@:")
        let m = Monitor(demo: true); m.fakeApps = true; m.seedDemo(); m.appear(); m.start()
        m.setPolicy("/System/Applications/Photos.app", .whenHot)
        var windows: [(String, NSWindow)] = []
        for (i, t) in Tab.allCases.enumerated() {
            let nav = Nav(); nav.tab = t
            windows.append((["overview", "apps", "history", "curve", "settings"][i], AppDelegate.makeWindow(m, nav, FrontWindow.self)))
        }
        let panel = NSWindow(contentViewController: NSHostingController(rootView: PanelView(m: m).background(Ink.stageTop)))
        panel.styleMask = .borderless; windows.append(("panel", panel))
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for (_, w) in windows { w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.setFrameOrigin(NSPoint(x: -6000, y: 200)); w.orderBack(nil) }
        // Self-test: on the curve page, simulate dragging point 2 from 72°/20% to about 78°/49%.
        // macOS lets clicks but not drags through to titled windows in the background, so a borderless window is used here.
        func drag(_ m: Monitor) {
            let host = NSHostingController(rootView: CurvePage(m: m)); host.sizingOptions = []
            let w = FrontWindow(contentViewController: host); w.styleMask = .borderless; w.setContentSize(NSSize(width: 900, height: 700))
            w.setFrameOrigin(NSPoint(x: -6000, y: 200)); w.orderBack(nil); RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            let p = CurveEditor.lastPlot
            func at(_ t: CGFloat, _ pct: CGFloat) -> CGPoint { .init(x: p.minX + p.width * (t - 40) / 60, y: p.maxY - p.height * pct / 100) }
            let a = at(72, 20), b = at(78, 49)
            func send(_ t: NSEvent.EventType, _ q: CGPoint) {
                if let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: q.x, y: w.frame.height - q.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) }
            }
            print("拖动前", m.config.preset, m.config.curve.map { "\(Int($0.temp))/\(Int($0.pct))" })
            send(.leftMouseDown, a)
            for i in 1...10 { let f = CGFloat(i) / 10; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(i)) { send(.leftMouseDragged, .init(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { send(.leftMouseUp, b) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                print("拖动后", m.config.preset, m.config.curve.map { "\(Int($0.temp))/\(Int($0.pct))" }); m.shutdown(); exit(0)
            }
        }
        if CommandLine.arguments.contains("--small") { for (n, w) in windows where n != "panel" { w.setContentSize(NSSize(width: 1020, height: 752)) } }
        let wait = Double(ProcessInfo.processInfo.environment["TG_SNAPSHOT_DELAY"] ?? "") ?? 12
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            for (name, w) in windows {
                NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: w)
                if let img = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber), [.boundsIgnoreFraming, .bestResolution]) {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)\(dark ? "-dark" : "").png"))
                } else { print("截图失败 \(name)") }
            }
            if CommandLine.arguments.contains("--drag") { drag(m) } else { m.shutdown(); exit(0) }
        }
    }
}

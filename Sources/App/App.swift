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
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private let popover = NSPopover()
    private var item: NSStatusItem!

    func applicationDidFinishLaunching(_ n: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(CommandLine.arguments[i + 1], dark: CommandLine.arguments.contains("--dark")); return
        }
        // 已有一份在运行就让位，避免菜单栏出现两个图标。
        let id = Bundle.main.bundleIdentifier ?? "local.thermalguard"
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) { NSApp.terminate(nil); return }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        popover.behavior = .transient; popover.delegate = self
        let host = NSHostingController(rootView: PanelView(m: monitor))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        monitor.onUpdate = { [weak self] in self?.updateTitle() }
        updateTitle(); monitor.start()
    }

    private func updateTitle() {
        guard let b = item?.button else { return }
        let t = monitor.temp
        b.image = NSImage(systemSymbolName: t.map { HeatLevel($0).icon } ?? "thermometer.medium", accessibilityDescription: "芯片温度")
        b.title = t.map { " \(Int($0.rounded()))°" } ?? " --"
    }
    @objc private func toggle() {
        guard let b = item.button else { return }
        if popover.isShown { popover.performClose(nil) } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        }
    }
    func popoverWillShow(_ n: Notification) { monitor.visible = true }
    func popoverDidClose(_ n: Notification) { monitor.visible = false }

    /// 开发用：把面板渲染成图片，检查排版。
    private func snapshot(_ path: String, dark: Bool) {
        monitor.visible = true; monitor.start()
        let v = NSHostingView(rootView: PanelView(m: monitor).background(Color(nsColor: .windowBackgroundColor)))
        let w = NSWindow(contentRect: .init(x: -3000, y: -3000, width: 360, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = v; w.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(ProcessInfo.processInfo.environment["TG_SNAPSHOT_DELAY"] ?? "") ?? 10)) {
            v.setFrameSize(v.fittingSize); v.layoutSubtreeIfNeeded()
            if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: r)
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
    }
}

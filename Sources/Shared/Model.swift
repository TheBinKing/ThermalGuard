import Foundation

enum FanMode: String, Codable, CaseIterable { case auto, curve, full }

struct CurvePoint: Codable, Equatable { var temp: Double; var pct: Double }

struct FanConfig: Codable, Equatable {
    var mode: FanMode = .auto
    var preset: String = "balanced"
    var curve: [CurvePoint] = Preset.balanced.curve

    /// Returns nil when valid. The daemon runs as root, so every curve it receives is checked here first.
    func problem() -> String? {
        guard (2...8).contains(curve.count) else { return "曲线要有 2 到 8 个点" }
        for p in curve {
            guard p.temp.isFinite, p.pct.isFinite, (30...100).contains(p.temp), (0...100).contains(p.pct) else { return "曲线点超出范围" }
        }
        for (a, b) in zip(curve, curve.dropFirst()) where b.temp <= a.temp || b.pct < a.pct {
            return "温度必须递增，转速不能随温度下降"
        }
        guard curve.last!.pct == 100, curve.last!.temp <= 95 else { return "最迟 95°C 必须全速" }
        guard preset.count <= 32 else { return "预设名过长" }
        return nil
    }
}

struct Preset: Identifiable {
    let id: String, name: String, note: String, curve: [CurvePoint]
    static let quiet = Preset(id: "quiet", name: "安静", note: "80°C 以下基本听不到，热了再加速",
        curve: [.init(temp: 70, pct: 0), .init(temp: 80, pct: 15), .init(temp: 88, pct: 45), .init(temp: 95, pct: 100)])
    static let balanced = Preset(id: "balanced", name: "均衡", note: "提前起转，日常推荐",
        curve: [.init(temp: 60, pct: 0), .init(temp: 72, pct: 20), .init(temp: 82, pct: 50), .init(temp: 92, pct: 100)])
    static let cool = Preset(id: "cool", name: "强冷", note: "跑重活时用，风声明显",
        curve: [.init(temp: 50, pct: 20), .init(temp: 65, pct: 45), .init(temp: 78, pct: 80), .init(temp: 85, pct: 100)])
    static let all = [quiet, balanced, cool]
    static let customID = "custom"
}

func curvePercent(_ curve: [CurvePoint], at t: Double) -> Double {
    guard let first = curve.first, let last = curve.last else { return 100 }
    if t <= first.temp { return first.pct }
    if t >= last.temp { return last.pct }
    for (a, b) in zip(curve, curve.dropFirst()) where t <= b.temp {
        return a.pct + (b.pct - a.pct) * (t - a.temp) / (b.temp - a.temp)
    }
    return last.pct
}

let curveTempRange = 40.0...100.0
/// Keeps point i between its neighbors, so the curve stays valid wherever it is dragged.
func fitCurve(_ curve: [CurvePoint], _ i: Int) -> [CurvePoint] {
    var c = curve
    let last = c.count - 1
    let lo = i == 0 ? curveTempRange.lowerBound : c[i - 1].temp + 2, hi = i == last ? 95 : c[i + 1].temp - 2
    c[i].temp = max(lo, min(hi, c[i].temp.rounded()))
    c[i].pct = i == last ? 100 : max(i == 0 ? 0 : c[i - 1].pct, min(c[i + 1].pct, c[i].pct.rounded()))
    return c
}

struct FanLimits: Codable, Equatable { var min: Double; var max: Double }

enum FanDecision: Equatable {
    case release            // Return the fans to macOS
    case hold(pct: Double)  // Manual control: 0% = minimum speed, 100% = maximum speed
}

/// A purely computational controller that never touches hardware, which makes it easy to test.
struct Governor {
    static let emergencyOn = 97.0, emergencyOff = 88.0
    static let maxMissedReads = 3
    // The hottest point can jump 20°C in a second or two, and following it directly would make the fans surge. So rises are followed quickly and falls slowly.
    static let riseTau = 4.0, fallTau = 25.0
    static let risePerSec = 25.0, fallPerSec = 2.5   // Maximum change in percentage points per second
    // With a curve that starts at 0%, release the fans after a minute of cool running so they can stop completely (manual mode cannot go below 1350 RPM).
    static let restAfter = 60.0, restMargin = 3.0

    private(set) var smoothed: Double?
    private(set) var emergency = false
    private(set) var pct: Double?
    private(set) var resting = false
    private var missed = 0, coolFor = 0.0

    mutating func reset() { pct = nil; missed = 0; resting = false; coolFor = 0 }

    /// current: actual fan percentage before takeover, for a smooth start without a sudden drop or surge.
    mutating func step(temp: Double?, dt: Double, config: FanConfig, current: Double? = nil) -> FanDecision {
        guard let temp else {
            missed += 1
            if missed >= Self.maxMissedReads { reset(); smoothed = nil; emergency = false; return .release }
            if config.mode == .auto || resting { return .release }
            return pct.map { .hold(pct: $0) } ?? .release
        }
        missed = 0
        if let s = smoothed {
            let tau = temp > s ? Self.riseTau : Self.fallTau
            smoothed = s + (temp - s) * (1 - exp(-dt / tau))
        } else { smoothed = temp }
        let t = smoothed!
        if t >= Self.emergencyOn { emergency = true } else if t < Self.emergencyOff { emergency = false }

        switch config.mode {
        case .auto: reset(); return .release
        case .full: resting = false; coolFor = 0; pct = 100
        case .curve:
            if emergency { resting = false; coolFor = 0; pct = 100; break }
            let start = config.curve[0]
            if start.pct == 0 {
                if t >= start.temp { resting = false; coolFor = 0 }
                else if t < start.temp - Self.restMargin, resting || pct == 0 { coolFor += dt }
                if resting || coolFor >= Self.restAfter { resting = true; pct = nil; return .release }
            } else { resting = false; coolFor = 0 }
            let want = curvePercent(config.curve, at: t)
            let now = pct ?? current ?? want
            pct = want > now ? min(want, now + Self.risePerSec * dt) : max(want, now - Self.fallPerSec * dt)
        }
        return .hold(pct: pct!)
    }
}

struct DaemonStatus: Codable {
    static let current = 3
    var version = DaemonStatus.current
    var config: FanConfig
    var holding: Bool        // Whether this component is controlling the fans now
    var emergency: Bool
    var resting: Bool        // Cool enough: macOS has control for now and the fans can stop
    var limits: [FanLimits]
    var controlTemp: Double?
    var targetRPM: [Double]
    var conflict: Bool       // Another app is changing the fans
    var error: String?
    var taking: Bool? = nil  // Waiting for macOS to yield the fans
}

struct Request: Codable { var cmd: String; var config: FanConfig?; var lowPower: Bool? }

enum Paths {
    static let label = "local.thermalguard.daemon"
    static let socket = "/var/run/thermalguard.sock"
    static let stateDir = "/Library/Application Support/ThermalGuard"
}

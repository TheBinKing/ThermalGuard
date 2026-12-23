import Foundation

enum FanMode: String, Codable, CaseIterable { case auto, curve, full }

struct CurvePoint: Codable, Equatable { var temp: Double; var pct: Double }

struct FanConfig: Codable, Equatable {
    var mode: FanMode = .auto
    var preset: String = "balanced"
    var curve: [CurvePoint] = Preset.balanced.curve

    /// 返回 nil 表示合法。守护进程以 root 运行，收到的曲线一律先过这里。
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
/// 把第 i 个点限制在相邻两点之间，拖到哪里曲线都合法。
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
    case release            // 交还系统
    case hold(pct: Double)  // 手动控制，0% = 最低转速，100% = 最高转速
}

/// 纯计算的控制器，不碰硬件，方便测试。
struct Governor {
    static let emergencyOn = 97.0, emergencyOff = 88.0
    static let maxMissedReads = 3
    // 热点会在一两秒内跳 20°C，直接跟着走风扇会忽快忽慢，所以升温快跟、降温慢放。
    static let riseTau = 4.0, fallTau = 25.0
    static let risePerSec = 25.0, fallPerSec = 2.5   // 每秒最多变化的百分点
    // 曲线起点是 0% 时，凉透一分钟就交还系统，这样风扇能完全停转（手动模式最低只能到 1350 转）。
    static let restAfter = 60.0, restMargin = 3.0

    private(set) var smoothed: Double?
    private(set) var emergency = false
    private(set) var pct: Double?
    private(set) var resting = false
    private var missed = 0, coolFor = 0.0

    mutating func reset() { pct = nil; missed = 0; resting = false; coolFor = 0 }

    /// current：接管前风扇的实际百分比，用来平滑接手，不突然掉速或猛冲。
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
    var holding: Bool        // 当前是否由本程序控制风扇
    var emergency: Bool
    var resting: Bool        // 够凉，暂时交给系统，风扇可以停转
    var limits: [FanLimits]
    var controlTemp: Double?
    var targetRPM: [Double]
    var conflict: Bool       // 有别的程序在改风扇
    var error: String?
    var taking: Bool? = nil  // 正在等系统让出风扇
}

struct Request: Codable { var cmd: String; var config: FanConfig?; var lowPower: Bool? }

enum Paths {
    static let label = "local.thermalguard.daemon"
    static let socket = "/var/run/thermalguard.sock"
    static let stateDir = "/Library/Application Support/ThermalGuard"
}

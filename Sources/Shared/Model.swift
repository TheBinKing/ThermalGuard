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
    static let risePerSec = 15.0, fallPerSec = 2.5   // 每秒最多变化的百分点

    private(set) var smoothed: Double?
    private(set) var emergency = false
    private(set) var pct: Double?
    private var missed = 0

    mutating func reset(startPct: Double?) { pct = startPct; missed = 0 }

    mutating func step(temp: Double?, dt: Double, config: FanConfig) -> FanDecision {
        guard let temp else {
            missed += 1
            if missed >= Self.maxMissedReads { pct = nil; smoothed = nil; emergency = false; return .release }
            if config.mode == .auto { return .release }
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
        case .auto: pct = nil; return .release
        case .full: pct = 100
        case .curve:
            if emergency { pct = 100; break }
            let want = curvePercent(config.curve, at: t)
            let now = pct ?? want
            pct = want > now ? min(want, now + Self.risePerSec * dt) : max(want, now - Self.fallPerSec * dt)
        }
        return .hold(pct: pct!)
    }
}

struct DaemonStatus: Codable {
    var version = 1
    var config: FanConfig
    var holding: Bool        // 当前是否由本程序控制风扇
    var emergency: Bool
    var controlTemp: Double?
    var targetRPM: [Double]
    var conflict: Bool       // 有别的程序在改风扇
    var error: String?
}

struct Request: Codable { var cmd: String; var config: FanConfig? }

enum Paths {
    static let label = "local.thermalguard.daemon"
    static let socket = "/var/run/thermalguard.sock"
    static let stateDir = "/Library/Application Support/ThermalGuard"
}

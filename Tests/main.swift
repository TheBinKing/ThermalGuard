import Foundation
var failures = 0
func check(_ ok: Bool, _ name: String) { print((ok ? "通过  " : "失败  ") + name); if !ok { failures += 1 } }
func cfg(_ m: FanMode, _ p: Preset = .balanced) -> FanConfig { FanConfig(mode: m, preset: p.id, curve: p.curve) }
func pct(_ d: FanDecision) -> Double? { if case .hold(let p) = d { return p }; return nil }

// 曲线与校验
check(curvePercent(Preset.balanced.curve, at: 40) == 0 && curvePercent(Preset.balanced.curve, at: 99) == 100, "曲线两端取端点值")
check(abs(curvePercent(Preset.balanced.curve, at: 77) - 35) < 1e-9, "曲线中间线性插值")
check(Preset.all.allSatisfy { cfg(.curve, $0).problem() == nil }, "三个预设都合法")
for (n, c) in [("空曲线", []), ("温度乱序", [CurvePoint(temp: 80, pct: 0), .init(temp: 60, pct: 100)]),
               ("越热越慢", [.init(temp: 60, pct: 50), .init(temp: 70, pct: 20), .init(temp: 90, pct: 100)]),
               ("最后不到全速", [.init(temp: 60, pct: 0), .init(temp: 90, pct: 80)]),
               ("全速点太晚", [.init(temp: 60, pct: 0), .init(temp: 99, pct: 100)]),
               ("NaN", [.init(temp: .nan, pct: 0), .init(temp: 90, pct: 100)])] as [(String, [CurvePoint])] {
    check(FanConfig(mode: .curve, preset: "x", curve: c).problem() != nil, "拒绝非法曲线：\(n)")
}
// 模式
var g = Governor()
check(g.step(temp: 90, dt: 2, config: cfg(.auto)) == .release, "自动模式不接管")
check(g.step(temp: 40, dt: 2, config: cfg(.full)) == .hold(pct: 100), "全速模式直接 100%")
// 传感器失灵
g = Governor(); _ = g.step(temp: 70, dt: 2, config: cfg(.curve))
check(pct(g.step(temp: nil, dt: 2, config: cfg(.curve))) != nil, "偶尔漏读一次保持原转速")
_ = g.step(temp: nil, dt: 2, config: cfg(.curve))
check(g.step(temp: nil, dt: 2, config: cfg(.curve)) == .release, "连续三次读不到就交还系统")
// 紧急全速
g = Governor(); g.reset(startPct: 0)
for _ in 0..<20 { _ = g.step(temp: 104, dt: 2, config: cfg(.curve, .quiet)) }
check(g.emergency && g.pct == 100, "持续过热触发紧急全速")
var n = 0; while g.emergency && n < 100 { _ = g.step(temp: 60, dt: 2, config: cfg(.curve, .quiet)); n += 1 }
check(!g.emergency && g.smoothed! < 88, "降到 88°C 以下才解除紧急")
// 实测那种 60/80 来回跳的热点，转速不能跟着抖
g = Governor(); var seen: [Double] = []
for i in 0..<120 { let p = pct(g.step(temp: i % 4 == 0 ? 60 : 79, dt: 2, config: cfg(.curve)))!; if i > 60 { seen.append(p) } }
print(String(format: "      跳动输入下转速百分比 %.0f–%.0f", seen.min()!, seen.max()!))
check(seen.max()! - seen.min()! < 12, "温度跳动时转速波动小于 12 个百分点")
// 变速限制
g = Governor(); g.reset(startPct: 0); var prev = 0.0, worst = 0.0
for _ in 0..<30 { let p = pct(g.step(temp: 95, dt: 2, config: cfg(.curve, .cool)))!; worst = max(worst, p - prev); prev = p }
check(worst <= 30.001 && prev == 100, "升速有上限且能到全速")
print(failures == 0 ? "全部通过" : "\(failures) 项失败"); exit(failures == 0 ? 0 : 1)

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
var c = Preset.balanced.curve, bad = 0
for _ in 0..<20000 {
    let i = Int.random(in: 0..<c.count)
    c[i] = CurvePoint(temp: .random(in: -50...200), pct: .random(in: -50...200)); c = fitCurve(c, i)
    if FanConfig(mode: .curve, preset: "custom", curve: c).problem() != nil { bad += 1 }
}
check(bad == 0, "随便拖 2 万次，曲线始终合法")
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
g = Governor()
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
g = Governor(); var prev = 0.0, worst = 0.0
for _ in 0..<30 { let p = pct(g.step(temp: 95, dt: 2, config: cfg(.curve, .cool), current: 0))!; worst = max(worst, p - prev); prev = p }
check(worst <= 50.001 && prev == 100, "升速有上限且能到全速")
// 实测场景：80°C 时突然冲到 105°C，风扇 1350 转起步
g = Governor(); _ = g.step(temp: 80, dt: 2, config: cfg(.curve), current: 0); var secs = 0
while (g.pct ?? 0) < 100 && secs < 60 { _ = g.step(temp: 105, dt: 2, config: cfg(.curve)); secs += 2 }
print("      突然升到 105°C 后 \(secs) 秒到全速"); check(secs <= 8, "突发高温 8 秒内到全速")
// 凉透交还，热了再接管
g = Governor(); var restAt = 0
for i in 1...200 { if g.step(temp: 45, dt: 2, config: cfg(.curve), current: 0) == .release { restAt = i * 2; break } }
check(g.resting && restAt >= 58 && restAt <= 80, "凉透约一分钟后交还系统（\(restAt) 秒）")
check(g.step(temp: 58, dt: 2, config: cfg(.curve)) == .release, "交还后小幅回温不会来回切换")
var back = false; for _ in 0..<10 { if pct(g.step(temp: 80, dt: 2, config: cfg(.curve), current: 5)) != nil { back = true } }
check(back && !g.resting, "再热起来会重新接管")
g = Governor(); for _ in 0..<100 { _ = g.step(temp: 40, dt: 2, config: cfg(.curve, .cool)) }
check(!g.resting && g.pct == 20, "强冷曲线起点不是 0%，不会交还")
// 历史存储
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tg-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let file = dir.appendingPathComponent("h.csv"), base = Date(timeIntervalSince1970: 1_700_000_040)
var h = HistoryStore(file: file, now: base)
for i in 0..<300 { h.add(Sample(time: base.addingTimeInterval(Double(i) * 2), temp: 70, peak: i == 100 ? 106 : 75, rpm: 2000, watts: 30)) }
h.flush()
let end = base.addingTimeInterval(600)
h = HistoryStore(file: file, now: end)
check(h.minutes.count == 10 && h.minutes.map(\.peak).max() == 106, "10 分钟压成 10 条，峰值没丢，重开能读回")
h.add(Sample(time: end.addingTimeInterval(1800), temp: 50, peak: 50, rpm: 0, watts: 10))
let ser = h.series(.hour, now: end.addingTimeInterval(1800))
check(Set(ser.map(\.seg)).count == 2, "中间停过半小时，曲线分两段")
check(abs(h.distribution(now: end).reduce(0) { $0 + $1.share } - 1) < 1e-9, "温度分布合计为 1")
try! "坏行\n1,2\n\(Int(base.timeIntervalSince1970)),70,80,1000,20\nnan,1,1,1,1\n".write(to: file, atomically: true, encoding: .utf8)
check(HistoryStore(file: file, now: end).minutes.count == 1, "历史文件有坏行也能打开")
check(HistoryStore(file: file, now: end.addingTimeInterval(8 * 86400)).minutes.isEmpty, "超过 7 天的自动清掉")
try? FileManager.default.removeItem(at: dir)
print(failures == 0 ? "全部通过" : "\(failures) 项失败"); exit(failures == 0 ? 0 : 1)

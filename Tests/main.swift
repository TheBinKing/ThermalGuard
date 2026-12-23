import Foundation
var failures = 0
func check(_ ok: Bool, _ name: String) { print((ok ? "PASS  " : "FAIL  ") + name); if !ok { failures += 1 } }
func cfg(_ m: FanMode, _ p: Preset = .balanced) -> FanConfig { FanConfig(mode: m, preset: p.id, curve: p.curve) }
func pct(_ d: FanDecision) -> Double? { if case .hold(let p) = d { return p }; return nil }

// Curves and validation
check(curvePercent(Preset.balanced.curve, at: 40) == 0 && curvePercent(Preset.balanced.curve, at: 99) == 100, "curve ends use the end point values")
check(abs(curvePercent(Preset.balanced.curve, at: 77) - 35) < 1e-9, "curve interpolates linearly")
check(Preset.all.allSatisfy { cfg(.curve, $0).problem() == nil }, "all three presets are valid")
for (n, c) in [("empty curve", []), ("temperatures out of order", [CurvePoint(temp: 80, pct: 0), .init(temp: 60, pct: 100)]),
               ("slower when hotter", [.init(temp: 60, pct: 50), .init(temp: 70, pct: 20), .init(temp: 90, pct: 100)]),
               ("never reaches full speed", [.init(temp: 60, pct: 0), .init(temp: 90, pct: 80)]),
               ("full speed too late", [.init(temp: 60, pct: 0), .init(temp: 99, pct: 100)]),
               ("NaN", [.init(temp: .nan, pct: 0), .init(temp: 90, pct: 100)])] as [(String, [CurvePoint])] {
    check(FanConfig(mode: .curve, preset: "x", curve: c).problem() != nil, "rejects invalid curve: \(n)")
}
var c = Preset.balanced.curve, bad = 0
for _ in 0..<20000 {
    let i = Int.random(in: 0..<c.count)
    c[i] = CurvePoint(temp: .random(in: -50...200), pct: .random(in: -50...200)); c = fitCurve(c, i)
    if FanConfig(mode: .curve, preset: "custom", curve: c).problem() != nil { bad += 1 }
}
check(bad == 0, "curve stays valid after 20,000 random drags")
// Modes
var g = Governor()
check(g.step(temp: 90, dt: 2, config: cfg(.auto)) == .release, "auto mode does not take over")
check(g.step(temp: 40, dt: 2, config: cfg(.full)) == .hold(pct: 100), "full speed mode goes straight to 100%")
// Sensor failure
g = Governor(); _ = g.step(temp: 70, dt: 2, config: cfg(.curve))
check(pct(g.step(temp: nil, dt: 2, config: cfg(.curve))) != nil, "one missed reading keeps the current speed")
_ = g.step(temp: nil, dt: 2, config: cfg(.curve))
check(g.step(temp: nil, dt: 2, config: cfg(.curve)) == .release, "three missed readings in a row release the fans")
// Emergency full speed
g = Governor()
for _ in 0..<20 { _ = g.step(temp: 104, dt: 2, config: cfg(.curve, .quiet)) }
check(g.emergency && g.pct == 100, "sustained overheating triggers emergency full speed")
var n = 0; while g.emergency && n < 100 { _ = g.step(temp: 60, dt: 2, config: cfg(.curve, .quiet)); n += 1 }
check(!g.emergency && g.smoothed! < 88, "emergency ends only below 88°C")
// Measured pattern: the hottest point jumps between 60 and 80. Fan speed must not follow it
g = Governor(); var seen: [Double] = []
for i in 0..<120 { let p = pct(g.step(temp: i % 4 == 0 ? 60 : 79, dt: 2, config: cfg(.curve)))!; if i > 60 { seen.append(p) } }
print(String(format: "      fan percentage with jumping input: %.0f–%.0f", seen.min()!, seen.max()!))
check(seen.max()! - seen.min()! < 12, "speed varies by less than 12 points when temperature jumps")
// Rate limits
g = Governor(); var prev = 0.0, worst = 0.0
for _ in 0..<30 { let p = pct(g.step(temp: 95, dt: 2, config: cfg(.curve, .cool), current: 0))!; worst = max(worst, p - prev); prev = p }
check(worst <= 50.001 && prev == 100, "ramp-up is limited and reaches full speed")
// Measured case: a sudden jump from 80°C to 105°C with the fans starting at 1350 RPM
g = Governor(); _ = g.step(temp: 80, dt: 2, config: cfg(.curve), current: 0); var secs = 0
while (g.pct ?? 0) < 100 && secs < 60 { _ = g.step(temp: 105, dt: 2, config: cfg(.curve)); secs += 2 }
print("      full speed \(secs) s after a jump to 105°C"); check(secs <= 8, "sudden heat reaches full speed within 8 s")
// Release after cooling down, take over again when hot
g = Governor(); var restAt = 0
for i in 1...200 { if g.step(temp: 45, dt: 2, config: cfg(.curve), current: 0) == .release { restAt = i * 2; break } }
check(g.resting && restAt >= 58 && restAt <= 80, "releases after about a minute of cool running (\(restAt) s)")
check(g.step(temp: 58, dt: 2, config: cfg(.curve)) == .release, "small rise after release does not cause switching")
var back = false; for _ in 0..<10 { if pct(g.step(temp: 80, dt: 2, config: cfg(.curve), current: 5)) != nil { back = true } }
check(back && !g.resting, "takes over again when hot")
g = Governor(); for _ in 0..<100 { _ = g.step(temp: 40, dt: 2, config: cfg(.curve, .cool)) }
check(!g.resting && g.pct == 20, "Cool does not start at 0%, so it never releases")
// History storage
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tg-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let file = dir.appendingPathComponent("h.csv"), base = Date(timeIntervalSince1970: 1_700_000_040)
var h = HistoryStore(file: file, now: base)
for i in 0..<300 { h.add(Sample(time: base.addingTimeInterval(Double(i) * 2), temp: 70, peak: i == 100 ? 106 : 75, rpm: 2000, watts: 30)) }
h.flush()
let end = base.addingTimeInterval(600)
h = HistoryStore(file: file, now: end)
check(h.minutes.count == 10 && h.minutes.map(\.peak).max() == 106, "10 minutes become 10 records, peak kept, readable after reopening")
h.add(Sample(time: end.addingTimeInterval(1800), temp: 50, peak: 50, rpm: 0, watts: 10))
let ser = h.series(.hour, now: end.addingTimeInterval(1800))
check(Set(ser.map(\.seg)).count == 2, "a 30-minute gap splits the chart into two segments")
check(abs(h.distribution(now: end).reduce(0) { $0 + $1.share } - 1) < 1e-9, "temperature distribution adds up to 1")
try! "bad line\n1,2\n\(Int(base.timeIntervalSince1970)),70,80,1000,20\nnan,1,1,1,1\n".write(to: file, atomically: true, encoding: .utf8)
check(HistoryStore(file: file, now: end).minutes.count == 1, "history with bad lines still opens")
check(HistoryStore(file: file, now: end.addingTimeInterval(8 * 86400)).minutes.isEmpty, "records older than 7 days are removed")
try? FileManager.default.removeItem(at: dir)
// Interface language
func chinese(_ s: String) -> Bool { s.unicodeScalars.contains { (0x3000...0x9fff).contains($0.value) || (0xff00...0xffef).contains($0.value) } }
let retry = "，风扇已交还系统。一分钟后自动再试。"
let badCurves: [[CurvePoint]] = [[], [.init(temp: 200, pct: 0), .init(temp: 90, pct: 100)], [.init(temp: 80, pct: 0), .init(temp: 60, pct: 100)], [.init(temp: 60, pct: 0), .init(temp: 99, pct: 100)]]
let errors = ["无法写入状态目录", "交还风扇失败，会继续重试", "切换低功耗模式失败", "未知命令", "等了 40 秒系统仍没让出风扇" + retry, "系统不肯让出风扇" + retry, "写第 2 个风扇的转速被拒" + retry]
    + badCurves.compactMap { FanConfig(mode: .curve, preset: "x", curve: $0).problem() }
Lang.en.apply()
check(L("中", "en") == "en" && !errors.map(componentError).contains(where: chinese) && errors.count == 11, "every component error has an English version")
check(componentError(errors[4]).contains("40 seconds") && componentError(errors[6]).contains("fan 2"), "numbers in component errors are kept")
check(!(Preset.all.flatMap { [$0.title, $0.summary] } + Span.allCases.map(\.title)).contains(where: chinese), "presets and time spans have English names")
let day = Date(timeIntervalSince1970: 1_700_000_000), english = day.text(.dateTime.month().day())
Lang.zh.apply()
check(!chinese(english) && chinese(day.text(.dateTime.month().day())), "dates follow the interface language")
check(errors.allSatisfy { componentError($0) == $0 } && Preset.quiet.title == "安静", "Chinese text is unchanged")
UserDefaults.standard.set(["en"], forKey: "AppleLanguages"); Lang.system.apply(); let followsEn = Lang.english
UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages"); Lang.system.apply(); let followsZh = !Lang.english
UserDefaults.standard.removeObject(forKey: "AppleLanguages")
check(followsEn && followsZh, "Match System follows the preferred language")
print(failures == 0 ? "All tests passed" : "\(failures) failed"); exit(failures == 0 ? 0 : 1)

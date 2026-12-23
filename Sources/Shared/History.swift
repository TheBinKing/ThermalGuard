import Foundation

struct Sample: Identifiable, Equatable {
    var id: Date { time }
    var time: Date
    var temp: Double   // Smoothed hottest temperature
    var peak: Double   // Highest instantaneous value in this period
    var rpm: Double    // Average of both fans
    var watts: Double
    var seg = 0        // A new segment starts after a gap (app not running, sleep), so charts do not draw across it
}

enum Span: String, CaseIterable, Identifiable {
    case tenMin = "10 分钟", hour = "1 小时", day = "24 小时", week = "7 天"
    var id: String { rawValue }
    var seconds: Double { [.tenMin: 600, .hour: 3600, .day: 86400, .week: 604800][self]! }
    var bucket: Double { [.tenMin: 4, .hour: 20, .day: 360, .week: 2520][self]! }
}

/// Keeps 2-second points for the last hour. Older data is reduced to one record per minute and kept for 7 days, about 400 KB.
final class HistoryStore {
    static let keep = 7 * 86400.0
    private(set) var recent: [Sample] = [], minutes: [Sample] = []
    private var pending: [Sample] = []
    private let file: URL?

    init(file: URL?, now: Date = Date()) {
        self.file = file
        guard let file, let text = try? String(contentsOf: file, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n")
        minutes = lines.compactMap(Self.parse).filter { now.timeIntervalSince($0.time) < Self.keep && $0.time <= now }.sorted { $0.time < $1.time }
        if lines.count > minutes.count { try? minutes.map(Self.line).joined().write(to: file, atomically: true, encoding: .utf8) }
    }
    private static func parse(_ l: Substring) -> Sample? {
        let f = l.split(separator: ",").compactMap { Double($0) }
        guard f.count == 5, f.allSatisfy(\.isFinite) else { return nil }
        return Sample(time: Date(timeIntervalSince1970: f[0]), temp: f[1], peak: f[2], rpm: f[3], watts: f[4])
    }
    private static func line(_ s: Sample) -> String {
        String(format: "%.0f,%.1f,%.1f,%.0f,%.1f\n", s.time.timeIntervalSince1970, s.temp, s.peak, s.rpm, s.watts)
    }

    func add(_ s: Sample) {
        recent.append(s)
        if let f = recent.first, s.time.timeIntervalSince(f.time) > 3700 { recent.removeAll { s.time.timeIntervalSince($0.time) > 3600 } }
        if let p = pending.first, Int(p.time.timeIntervalSince1970 / 60) != Int(s.time.timeIntervalSince1970 / 60) { flush() }
        pending.append(s)
    }
    func flush() {
        guard let m = Self.merge(pending) else { return }
        pending = []; minutes.append(m)
        if let f = minutes.first, m.time.timeIntervalSince(f.time) > Self.keep + 3600 { minutes.removeAll { m.time.timeIntervalSince($0.time) > Self.keep } }
        guard let file else { return }
        let data = Data(Self.line(m).utf8)
        if let h = try? FileHandle(forWritingTo: file) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: data) }
        else { try? data.write(to: file) }
    }
    func clear() { recent = []; minutes = []; pending = []; hours = [:]; hoursUpTo = .distantPast; shares = nil; if let file { try? FileManager.default.removeItem(at: file) } }
    func seed(_ s: [Sample]) { minutes = s; hours = [:]; hoursUpTo = .distantPast; shares = nil }   // For snapshot demos only

    static func merge(_ a: [Sample]) -> Sample? {
        guard let l = a.last else { return nil }
        let n = Double(a.count)
        return Sample(time: l.time, temp: a.reduce(0) { $0 + $1.temp } / n, peak: a.map(\.peak).max()!,
                      rpm: a.reduce(0) { $0 + $1.rpm } / n, watts: a.reduce(0) { $0 + $1.watts } / n)
    }
    var isEmpty: Bool { minutes.isEmpty && recent.isEmpty }
    /// In a time-sorted array, the index of the first item not earlier than t.
    private static func index(_ a: [Sample], _ t: Date) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m].time < t { lo = m + 1 } else { hi = m } }
        return lo
    }
    /// Data after `from`: fine points for recent times and minute records for older ones, without overlap.
    private func since(_ from: Date) -> [Sample] {
        let fine = recent[Self.index(recent, from)...]
        guard let f = recent.first else { return Array(minutes[Self.index(minutes, from)...]) }
        let a = Self.index(minutes, from), b = Self.index(minutes, f.time)
        return (a < b ? Array(minutes[a..<b]) : []) + fine
    }
    func series(_ span: Span, now: Date) -> [Sample] {
        let from = now.addingTimeInterval(-span.seconds)
        var out: [Sample] = [], group: [Sample] = [], key = 0, seg = 0
        func close() {
            guard var m = Self.merge(group) else { return }
            if let p = out.last, m.time.timeIntervalSince(p.time) > max(3 * span.bucket, 180) { seg += 1 }
            m.seg = seg; out.append(m); group = []
        }
        for s in since(from) where s.time <= now {
            let k = Int(s.time.timeIntervalSince1970 / span.bucket)
            if k != key { close(); key = k }
            group.append(s)
        }
        close()
        return out
    }
    /// Share of the last 24 hours spent in each 5°C band (adds up to 1).
    func distribution(now: Date) -> [(low: Double, share: Double)] {
        // One record is added per minute, so reuse the last result until there is a new one.
        if let s = shares, s.key == minutes.last?.time, now.timeIntervalSince(s.at) < 120 { return s.value }
        let v = computeShares(now); shares = (minutes.last?.time, now, v); return v
    }
    private var shares: (key: Date?, at: Date, value: [(low: Double, share: Double)])?
    private func computeShares(_ now: Date) -> [(low: Double, share: Double)] {
        let src = Array(minutes[Self.index(minutes, now.addingTimeInterval(-86400))...]) + pending
        var c: [Int: Double] = [:]
        for s in src { c[Int(max(40, min(104, s.temp)) / 5), default: 0] += 1 }
        let total = max(1, c.values.reduce(0, +))
        return (8...20).map { (Double($0) * 5, (c[$0] ?? 0) / total) }
    }
    /// Highest temperature for each hour of each day. Cells without data are left out.
    func hourly(calendar: Calendar = .current) -> [Date: Double] {
        func put(_ s: Sample, _ out: inout [Date: Double]) {
            if let h = calendar.dateInterval(of: .hour, for: s.time)?.start { out[h] = max(out[h] ?? 0, s.peak) }
        }
        // Finished hours are cached and only new minutes are added; 7 days is about 10,000 records, too many to recompute each time.
        for s in minutes[Self.index(minutes, hoursUpTo.addingTimeInterval(0.001))...] { put(s, &hours); hoursUpTo = s.time }
        if let first = minutes.first?.time, hours.count > 24 * 8 { hours = hours.filter { $0.key > first.addingTimeInterval(-3600) } }
        var out = hours
        for s in pending { put(s, &out) }
        return out
    }
    private var hours: [Date: Double] = [:], hoursUpTo = Date.distantPast
}

struct HeatEvent: Codable, Identifiable, Equatable {
    var id: Date { start }
    var start: Date
    var end: Date?
    var peak: Double
    var startRPM: Double
    var maxRPM: Double
    var maxWatts: Double
    var culprits: [String]
}

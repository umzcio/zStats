import Foundation

public struct HistoryPoint: Codable, Equatable, Sendable {
    public var date: Date
    public var cpu: Double?
    public var memory: Double?
    public var diskRead: Double?
    public var diskWrite: Double?
    public var download: Double?
    public var upload: Double?
    public var gpu: Double?
    /// The GPU's highest within the minute, which its average hides.
    public var gpuPeak: Double?
    public var battery: Double?
    public init(date: Date, cpu: Double?, memory: Double?, diskRead: Double? = nil, diskWrite: Double? = nil, download: Double? = nil, upload: Double? = nil, gpu: Double? = nil, battery: Double? = nil) {
        self.date = date; self.cpu = cpu; self.memory = memory; self.diskRead = diskRead; self.diskWrite = diskWrite; self.download = download; self.upload = upload; self.gpu = gpu; self.battery = battery
    }
    public init(_ snapshot: SystemSnapshot) {
        self.init(date: snapshot.date, cpu: snapshot.cpu, memory: snapshot.memoryUsed, diskRead: snapshot.diskRead, diskWrite: snapshot.diskWrite, download: snapshot.download, upload: snapshot.upload, gpu: snapshot.gpu, battery: snapshot.battery)
    }
    /// One point for a minute's samples, of which there is at least one.
    fileprivate init(averaging samples: [HistoryPoint]) {
        func average(_ key: KeyPath<HistoryPoint, Double?>) -> Double? {
            let values = samples.compactMap { $0[keyPath: key] }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        self.init(date: samples[samples.count - 1].date, cpu: average(\.cpu), memory: average(\.memory), diskRead: average(\.diskRead), diskWrite: average(\.diskWrite), download: average(\.download), upload: average(\.upload), gpu: average(\.gpu), battery: average(\.battery))
        gpuPeak = samples.compactMap(\.gpu).max()
    }
    fileprivate var minute: Int { Int(date.timeIntervalSince1970 / 60) }
}

public struct HistoryArchive: Codable, Sendable {
    public private(set) var points: [HistoryPoint] = []
    /// The samples behind the newest point.
    private var minute: [HistoryPoint] = []
    private enum CodingKeys: CodingKey { case points }
    public init() {}
    /// Points from several files. Where two share a minute, the newer one counts.
    init(merging stored: [HistoryPoint], now: Date) {
        for point in stored.sorted(by: { $0.date < $1.date }) where Self.isKept(point, now: now) {
            if points.last?.minute == point.minute { points[points.count - 1] = point } else { points.append(point) }
        }
    }
    /// Adds a sample to its minute, which keeps their average. The first sample of a minute returns the finished one before it.
    @discardableResult
    public mutating func record(_ sample: HistoryPoint, now: Date = Date()) -> HistoryPoint? {
        var finished: HistoryPoint?
        if let last = minute.last, last.minute != sample.minute { finished = HistoryPoint(averaging: minute); minute = [] }
        points.removeAll { !Self.isKept($0, now: now) }
        guard Self.isKept(sample, now: now) else { return finished }
        minute.append(sample)
        let point = HistoryPoint(averaging: minute)
        if points.last?.minute == point.minute {
            points[points.count - 1] = point
        } else {
            points.append(point)
            points.sort { $0.date < $1.date }
        }
        return finished
    }
    private static func isKept(_ point: HistoryPoint, now: Date) -> Bool {
        point.date >= now.addingTimeInterval(-30 * 86400) && point.date <= now.addingTimeInterval(60)
    }
    public func since(_ date: Date) -> [HistoryPoint] { points.filter { $0.date >= date } }
}

public struct HistorySummary: Equatable, Sendable {
    public var average: Double
    public var maximum: Double

    public init?(values: [Double?]) {
        let finiteValues = values.compactMap { value in
            value.flatMap { $0.isFinite ? $0 : nil }
        }
        guard let maximum = finiteValues.max() else { return nil }
        self.average = finiteValues.reduce(0, +) / Double(finiteValues.count)
        self.maximum = maximum
    }
}

public enum HistoryTimeline {
    /// Fixed time buckets preserve missing intervals instead of joining disjoint recording sessions.
    public static func buckets(_ points: [(Date, Double?)], start: Date, end: Date, count: Int) -> [Double?] {
        guard count > 0, end > start else { return [] }
        let duration = end.timeIntervalSince(start)
        var sums = [Double](repeating: 0, count: count), counts = [Int](repeating: 0, count: count)
        for (date, value) in points {
            guard date >= start, date <= end, let value, value.isFinite else { continue }
            let index = min(count - 1, Int(date.timeIntervalSince(start) / duration * Double(count)))
            sums[index] += value; counts[index] += 1
        }
        return (0..<count).map { counts[$0] == 0 ? nil : sums[$0] / Double(counts[$0]) }
    }

    /// Live charts plot consecutive samples. Real cadence is the refresh interval plus sampling time, so time buckets
    /// sized to the interval alone left empty bars. Only a pause well past the interval (such as sleep) is shown as a gap.
    public static func recent(_ points: [(Date, Double?)], count: Int, interval: TimeInterval) -> [Double?] {
        var result: [Double?] = []
        var previous: Date?
        for (date, value) in points.suffix(count) {
            if let previous, date.timeIntervalSince(previous) > interval * 3 { result.append(nil) }
            result.append(value); previous = date
        }
        // Just after launch there are fewer samples than the chart has room for. The rest stays empty, or its time scale would be wrong.
        return Array(repeating: nil, count: max(0, count - result.count)) + result.suffix(count)
    }

    public static func summary(_ points: [(Date, Double?)], start: Date, end: Date) -> HistorySummary? {
        guard end >= start else { return nil }
        return HistorySummary(values: points.compactMap { date, value in
            guard date >= start, date <= end else { return nil }
            return value
        })
    }
}

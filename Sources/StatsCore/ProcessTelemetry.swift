import Foundation

public enum NettopParser {
    /// What each process sent and received per second between the two samples of one run. A run also counts the connections
    /// that opened and closed in between, which most web requests do. Nil without two samples.
    public static func rates(_ text: String, seconds: Double) -> [Int32: ProcessNetworkRates]? {
        let samples = parse(text)
        guard samples.count == 2 else { return nil }
        return samples[1].reduce(into: [:]) { rates, row in
            let before = samples[0][row.key] ?? NetworkCounters(received: 0, sent: 0)
            rates[row.key] = .init(download: CounterRate.rate(current: row.value.received, previous: before.received, seconds: seconds),
                                   upload: CounterRate.rate(current: row.value.sent, previous: before.sent, seconds: seconds))
        }
    }
    /// Header-driven process-only CSV, one table per sample. No addresses or connection details are collected.
    static func parse(_ text: String) -> [[Int32: NetworkCounters]] {
        var input: Int?, output: Int?
        var result: [[Int32: NetworkCounters]] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = csv(String(line))
            if fields.first == "" {
                guard let i = fields.firstIndex(of: "bytes_in"), let o = fields.firstIndex(of: "bytes_out") else { continue }
                input = i; output = o; result.append([:])
                continue
            }
            guard let input, let output, fields.count > max(input, output),
                  let name = fields.first, let suffix = name.split(separator: ".").last,
                  let pid = Int32(suffix), pid > 0,
                  let received = UInt64(fields[input]), let sent = UInt64(fields[output]) else { continue }
            result[result.count - 1][pid] = NetworkCounters(received: received, sent: sent)
        }
        return result
    }
    private static func csv(_ line: String) -> [String] {
        var fields: [String] = [], field = "", quoted = false
        var index = line.startIndex
        while index < line.endIndex {
            let c = line[index], next = line.index(after: index)
            if c == "\"" {
                if quoted, next < line.endIndex, line[next] == "\"" { field.append(c); index = line.index(after: next); continue }
                quoted.toggle()
            } else if c == ",", !quoted { fields.append(field); field = "" }
            else { field.append(c) }
            index = next
        }
        fields.append(field); return fields
    }
}

public struct ProcessNetworkRates: Sendable {
    public var download: Double?
    public var upload: Double?
    public init(download: Double?, upload: Double?) { self.download = download; self.upload = upload }
}

public struct GPUClientIdentity: Hashable, Sendable {
    public var process: ProcessIdentity
    public var registryID: UInt64
    public init(process: ProcessIdentity, registryID: UInt64) { self.process = process; self.registryID = registryID }
}

public struct GPUTimeTracker: Sendable {
    private var previous: [GPUClientIdentity: UInt64] = [:]
    private var newestID: UInt64?
    private var time: Double?
    public init() {}
    public mutating func sample(_ counters: [GPUClientIdentity: UInt64], time: Double) -> [ProcessIdentity: Double] {
        let seconds = self.time.map { time - $0 } ?? 0
        var result: [ProcessIdentity: Double] = [:]
        for (client, counter) in counters {
            // Registry IDs only go up, so a client with a higher one than any before is new, and its time started at zero.
            let isNew = newestID.map { client.registryID > $0 } ?? false
            guard let rate = CounterRate.rate(current: counter, previous: previous[client] ?? (isNew ? 0 : nil), seconds: seconds) else { continue }
            result[client.process, default: 0] += rate / 1e9 * 100
        }
        previous = counters; self.time = time
        newestID = max(newestID ?? 0, counters.keys.map(\.registryID).max() ?? 0)
        return result
    }
}

import Foundation

/// macOS counts memory in steps of 1,024, and disk space and traffic in steps of 1,000. A Mac sold with 128 GB of memory
/// has 137 billion bytes of it.
public enum ByteUnits: Double, Sendable {
    case memory = 1024, storage = 1000

    public func format(_ value: Double?, decimals: Int = 2) -> (String, String) {
        guard var value, value.isFinite, value >= 0 else { return ("—", "") }
        let units = ["B", "kB", "MB", "GB", "TB"]
        var unit = 0
        while value >= rawValue, unit < units.count - 1 { value /= rawValue; unit += 1 }
        return (String(format: "%.*f", unit < 2 ? 0 : decimals, value), units[unit])
    }
}

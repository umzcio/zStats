import Foundation
import IOKit.ps

public enum PowerSource {
    /// Minutes until the battery is empty, or until it is full while it charges. macOS keeps publishing both numbers,
    /// but only the one that applies means anything, and neither does when the Mac is plugged in without charging.
    public static func minutes(_ battery: [String: Any]) -> Double? {
        let onBattery = battery[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
        let charging = battery[kIOPSIsChargingKey] as? Bool == true
        guard onBattery || charging,
              let minutes = battery[onBattery ? kIOPSTimeToEmptyKey : kIOPSTimeToFullChargeKey] as? Int,
              minutes >= 0 else { return nil } // -1 while macOS works it out.
        return Double(minutes)
    }

    /// What macOS says about the Mac's own battery.
    public static func battery() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return sources.lazy.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
    }
}

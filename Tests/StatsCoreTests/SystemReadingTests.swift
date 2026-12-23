import CStats
import Foundation
import IOKit
import IOKit.ps
import Testing
@testable import StatsCore

// These compare readings of the Mac running the tests with what macOS itself says.

private func text<T>(_ value: T) -> String {
    withUnsafeBytes(of: value) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
}

@Test func uptimeCountsTheTimeTheMacWasAsleep() {
    var boot = timeval(), size = MemoryLayout<timeval>.size
    #expect(sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0)
    #expect(abs(SystemSnapshot().uptime - (Date().timeIntervalSince1970 - Double(boot.tv_sec))) < 60)
}

@Test func aBatteryReportsItsHealth() {
    var system = ZSSystem()
    zs_system(&system)
    guard system.battery.isFinite else { return }
    #expect(system.battery_health > 0 && system.battery_health <= 100)
}

@Test func diskImagesAreNotCountedAsDisks() {
    var pointer: UnsafeMutablePointer<ZSDisk>?
    let count = Int(zs_disks(&pointer))
    #expect(count >= 0)
    guard let pointer else { return }
    defer { zs_free(pointer) }
    for index in 0..<count {
        let driver = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(pointer[index].registry_id))
        defer { IOObjectRelease(driver) }
        let about = IORegistryEntrySearchCFProperty(driver, kIOServicePlane, "Device Characteristics" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
        #expect(about?["Product Name"] as? String != "Disk Image")
    }
}

@Test func longProcessNamesAreNotCutOff() {
    var pointer: UnsafeMutablePointer<ZSProcess>?
    let count = Int(zs_processes(&pointer))
    guard let pointer else { return }
    defer { zs_free(pointer) }
    let cut = (0..<count).map { (text(pointer[$0].name), URL(fileURLWithPath: text(pointer[$0].path)).lastPathComponent) }
        .filter { name, file in name.utf8.count == 31 && file != name && file.hasPrefix(name) }
    #expect(cut.isEmpty, "\(cut.count) names cut off, such as \(cut.first?.0 ?? "")")
}

@Test func batteryTimeIsOnlyGivenWhenItApplies() {
    func minutes(_ state: String, charging: Bool, toEmpty: Int, toFull: Int) -> Double? {
        PowerSource.minutes([kIOPSPowerSourceStateKey: state, kIOPSIsChargingKey: charging, kIOPSTimeToEmptyKey: toEmpty, kIOPSTimeToFullChargeKey: toFull])
    }
    #expect(minutes(kIOPSBatteryPowerValue, charging: false, toEmpty: 340, toFull: 0) == 340)
    #expect(minutes(kIOPSBatteryPowerValue, charging: false, toEmpty: -1, toFull: -1) == nil)
    #expect(minutes(kIOPSACPowerValue, charging: true, toEmpty: 0, toFull: 75) == 75)
    #expect(minutes(kIOPSACPowerValue, charging: true, toEmpty: 0, toFull: -1) == nil)
    #expect(minutes(kIOPSACPowerValue, charging: false, toEmpty: 0, toFull: 0) == nil)
    #expect(PowerSource.minutes([:]) == nil)
}

@Test func memoryAndStorageAreCountedTheWayMacOSDoes() {
    func text(_ units: ByteUnits, _ value: Double?, _ decimals: Int = 2) -> String {
        let (number, unit) = units.format(value, decimals: decimals); return number + " " + unit
    }
    #expect(text(.memory, 137_438_953_472, 0) == "128 GB")
    #expect(text(.memory, 1_073_741_824) == "1.00 GB")
    #expect(text(.memory, 1_073_741_823, 0) == "1024 MB")
    #expect(text(.storage, 994_662_584_320) == "994.66 GB")
    #expect(text(.storage, 1_500_000) == "1.50 MB")
    #expect(text(.storage, 999) == "999 B")
    #expect(text(.storage, 0) == "0 B")
    #expect(ByteUnits.memory.format(nil) == ("—", ""))
    #expect(ByteUnits.memory.format(.nan) == ("—", ""))
}

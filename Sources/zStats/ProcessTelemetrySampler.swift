import Foundation
import IOKit
import StatsCore
import CStats

/// One run of nettop, started at a refresh and read at the next.
private final class NetworkRun: @unchecked Sendable {
    let interval: Double
    private let seconds: Int // nettop takes whole seconds only.
    private let finished = DispatchGroup()
    private var result: BoundedProcessResult? // Written before `finished`, read after it.

    init(interval: Double) {
        self.interval = interval
        seconds = max(1, Int(interval))
        DispatchQueue.global(qos: .utility).async(group: finished) { [self] in
            result = BoundedProcessRunner(maxOutputBytes: 4 * 1024 * 1024).run(
                executable: "/usr/bin/nettop",
                arguments: ["-P", "-L", "2", "-s", String(seconds), "-n", "-x", "-t", "external", "-J", "bytes_in,bytes_out"],
                timeout: interval + 2
            )
        }
    }

    func rates() -> [Int32: ProcessNetworkRates]? {
        finished.wait()
        guard case .success(let data) = result else { return nil }
        return NettopParser.rates(String(decoding: data, as: UTF8.self), seconds: Double(seconds))
    }
}

/// Called only by SystemSampler's serial sampling task.
final class ProcessTelemetrySampler {
    private var network: NetworkRun?
    private var gpu = GPUTimeTracker()
    private var gpuWarmed = false

    func sample(_ processes: inout [ProcessReading], interval: Double, networkEnabled: Bool = true, gpuEnabled: Bool = true) -> (network: Bool, gpu: Bool) {
        let identities = Dictionary(processes.map { ($0.pid, $0.identity) }, uniquingKeysWith: { a, _ in a })
        // A run left over from another refresh interval could take a while to finish, so skip it.
        let traffic = networkEnabled && network?.interval == interval ? network?.rates() : nil
        network = networkEnabled ? NetworkRun(interval: interval) : nil
        if let traffic {
            for index in processes.indices {
                // nettop lists the processes with external connections. The others have no traffic.
                let rates = traffic[processes[index].pid] ?? .init(download: 0, upload: 0)
                processes[index].download = rates.download
                processes[index].upload = rates.upload
            }
        }
        var gpuAvailable = false
        if gpuEnabled, let counters = gpuCounters(identities: identities) {
            let rates = gpu.sample(counters, time: ProcessInfo.processInfo.systemUptime)
            let owners = Set(counters.keys.map(\.process))
            gpuAvailable = gpuWarmed
            for index in processes.indices {
                let identity = processes[index].identity
                processes[index].gpu = owners.contains(identity) ? rates[identity] : gpuWarmed ? 0 : nil
            }
            gpuWarmed = true
        } else {
            gpu = GPUTimeTracker(); gpuWarmed = false
        }
        return (traffic != nil, gpuAvailable)
    }

    private func gpuCounters(identities: [Int32: ProcessIdentity]) -> [GPUClientIdentity: UInt64]? {
        var devices: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &devices) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(devices) }
        var counters: [GPUClientIdentity: UInt64] = [:]
        var supported = false
        while case let device = IOIteratorNext(devices), device != 0 {
            defer { IOObjectRelease(device) }
            var children: io_iterator_t = 0
            guard IORegistryEntryCreateIterator(device, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &children) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(children) }
            while case let client = IOIteratorNext(children), client != 0 {
                defer { IOObjectRelease(client) }
                guard IOObjectConformsTo(client, "AGXDeviceUserClient") != 0 else { continue }
                guard let usage = IORegistryEntryCreateCFProperty(client, "AppUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] else { continue }
                // Empty until the client first uses the GPU. That still counts as zero, or its first use would have no baseline.
                let values = usage.compactMap { ($0["accumulatedGPUTime"] as? NSNumber)?.uint64Value }
                if !values.isEmpty { supported = true }
                guard let creator = IORegistryEntryCreateCFProperty(client, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                      let first = creator.split(separator: ",").first,
                      let pid = first.split(separator: " ").last.flatMap({ Int32($0) }),
                      let identity = identities[pid], identity.started > 0,
                      zs_process_start(pid) == identity.started else { continue }
                var registryID: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(client, &registryID) == KERN_SUCCESS else { continue }
                var total: UInt64 = 0
                var overflow = false
                for value in values { let sum = total.addingReportingOverflow(value); total = sum.partialValue; overflow = overflow || sum.overflow }
                if !overflow { counters[GPUClientIdentity(process: identity, registryID: registryID)] = total }
            }
        }
        return supported ? counters : nil
    }
}

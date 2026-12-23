import CStats
import Foundation
import Testing

private func kernelPath(_ pid: Int32) -> String {
    var path = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &path, UInt32(path.count)) > 0 ? String(cString: path) : ""
}

private func reading(_ pid: Int32) -> ZSProcess? {
    var pointer: UnsafeMutablePointer<ZSProcess>?
    let count = Int(zs_processes(&pointer))
    guard let pointer else { return nil }
    defer { zs_free(pointer) }
    return (0..<count).map { pointer[$0] }.first { $0.pid == pid }
}

private func reportedPath(_ pid: Int32) -> String? {
    reading(pid).map { withUnsafeBytes(of: $0.path) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) } }
}

@Test func processCPUTimeMatchesTheKernelsOwnCount() throws {
    func secondsUsed() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }
    let start = secondsUsed()
    while secondsUsed() - start < 0.1 {}
    let before = secondsUsed(), reported = Double(try #require(reading(getpid())).cpu_ns) / 1e9, after = secondsUsed()
    #expect(reported > before - 0.01 && reported < after + 0.01)
}

@Test func runningAppReportsThePathItWasLaunchedFrom() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent("zstats-path-\(UUID().uuidString)")
    defer { try? files.removeItem(at: folder) }
    func executable(in bundle: String) throws -> URL {
        let macOS = folder.appendingPathComponent(bundle + "/Contents/MacOS")
        try files.createDirectory(at: macOS, withIntermediateDirectories: true)
        return macOS.appendingPathComponent("Demo")
    }
    // macOS won't run a copy of a system binary, so build one.
    let launched = try executable(in: "Demo.app"), source = folder.appendingPathComponent("demo.c")
    try "#include <unistd.h>\nint main(void) { return sleep(60); }\n".write(to: source, atomically: true, encoding: .utf8)
    try Process.run(URL(fileURLWithPath: "/usr/bin/cc"), arguments: [source.path, "-o", launched.path]).waitUntilExit()
    let app = try Process.run(launched, arguments: [])
    defer { app.terminate() }
    let pid = app.processIdentifier, expected = "/\(folder.lastPathComponent)/Demo.app/Contents/MacOS/Demo"
    #expect(reportedPath(pid)?.hasSuffix(expected) == true)

    // Chromium browsers and Zoom hard-link themselves like this. The kernel reports whichever name was used last.
    let clone = try executable(in: "com.example.Demo.code_sign_clone/code_sign_clone.a1b2c3/Demo.app.bundle")
    try files.linkItem(at: launched, to: clone)
    _ = try files.attributesOfItem(atPath: clone.path)
    #expect(kernelPath(pid).contains(".code_sign_clone/"))
    #expect(reportedPath(pid)?.hasSuffix(expected) == true)

    // An update replaces the file, which leaves the kernel no name to report.
    try files.removeItem(at: clone)
    try files.removeItem(at: launched)
    #expect(kernelPath(pid).isEmpty)
    #expect(reportedPath(pid)?.hasSuffix(expected) == true)
}

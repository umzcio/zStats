import Foundation
import Testing
@testable import StatsCore

@Test func ratesHandleFirstSampleAndCounterReset() {
    #expect(CounterRate.rate(current: 500, previous: nil, seconds: 2) == nil)
    #expect(CounterRate.rate(current: 500, previous: 100, seconds: 2) == 200)
    #expect(CounterRate.rate(current: 50, previous: 100, seconds: 2) == nil)
    #expect(CounterRate.rate(current: 500, previous: 100, seconds: 0) == nil)
}

@Test func helpersGroupUnderOuterAppAndChildrenFollowAncestor() {
    let rows = [
        ProcessReading(pid: 10, parentPID: 1, name: "Editor", path: "/Applications/Editor.app/Contents/MacOS/Editor", memory: 100, cpu: 10),
        ProcessReading(pid: 11, parentPID: 10, name: "Helper", path: "/Applications/Editor.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", memory: 50, cpu: 20),
        ProcessReading(pid: 12, parentPID: 11, name: "node", path: "/usr/local/bin/node", memory: 25, cpu: 5),
        ProcessReading(pid: 20, parentPID: 1, name: "other", path: "/usr/bin/other", memory: 10, cpu: 1)
    ]
    let grouped = ProcessGrouper.group(rows)
    let editor = grouped.first { $0.bundlePath == "/Applications/Editor.app" }
    #expect(grouped.count == 2)
    #expect(editor?.memory == 175)
    #expect(editor?.cpu == 35)
    #expect(editor?.processes.count == 3)
}

@Test func servicesGroupUnderTheAppTheyWorkFor() {
    func webContent(_ pid: Int32, for app: Int32) -> ProcessReading {
        ProcessReading(pid: pid, parentPID: 1, responsiblePID: app, name: "com.apple.WebKit.WebContent", path: "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", memory: 1000, cpu: 5)
    }
    let rows = [
        ProcessReading(pid: 10, parentPID: 1, responsiblePID: 10, name: "Browser", path: "/Applications/Browser.app/Contents/MacOS/Browser", memory: 100, cpu: 1),
        ProcessReading(pid: 11, parentPID: 1, responsiblePID: 11, name: "Mail", path: "/Applications/Mail.app/Contents/MacOS/Mail", memory: 50, cpu: 1),
        webContent(20, for: 10), webContent(21, for: 10), webContent(22, for: 11), webContent(23, for: 23), webContent(24, for: 0),
        // left running by a terminal, so macOS ties it to that app, but it has a life of its own
        ProcessReading(pid: 30, parentPID: 1, responsiblePID: 10, name: "server", path: "/usr/local/bin/server", memory: 10, cpu: 1)
    ]
    let grouped = ProcessGrouper.group(rows)
    #expect(grouped.first { $0.name == "Browser" }?.memory == 2100)
    #expect(grouped.first { $0.name == "Mail" }?.memory == 1050)
    #expect(grouped.first(where: \.isMacOS)?.processes.map(\.pid) == [23, 24])
    #expect(grouped.first { $0.name == "server" }?.memory == 10)
    #expect(grouped.count == 4)
}

@Test func versionedToolsGroupAcrossVersionsWithReadableName() {
    let rows = [
        ProcessReading(pid: 30, parentPID: 1, name: "2.1.301", path: "/Users/me/.local/share/claude/versions/2.1.301", memory: 300, cpu: 3),
        ProcessReading(pid: 31, parentPID: 1, name: "2.1.302", path: "/Users/me/.local/share/claude/versions/2.1.302", memory: 200, cpu: 2),
        ProcessReading(pid: 32, parentPID: 31, name: "node", path: "/usr/local/bin/node", memory: 50, cpu: 1),
        ProcessReading(pid: 40, parentPID: 1, name: "1.4.0", path: "/opt/tools/widget/versions/1.4.0", memory: 10, cpu: 1),
        ProcessReading(pid: 50, parentPID: 1, name: "3.12", path: "/usr/local/bin/3.12", memory: 5, cpu: 1)
    ]
    let grouped = ProcessGrouper.group(rows)
    let claude = grouped.first { $0.name == "Claude Code" }
    #expect(grouped.count == 3)
    #expect(claude?.processes.count == 3)
    #expect(claude?.memory == 550)
    #expect(claude?.bundlePath == nil)
    #expect(grouped.contains { $0.name == "widget" })
    #expect(grouped.contains { $0.name == "3.12" })
}

@Test func versionedToolsShippedAsBundlesShareOneRow() {
    let versions = "/Users/me/.local/share/claude/versions"
    let rows = [
        ProcessReading(pid: 30, parentPID: 1, name: "2.1.352", path: "\(versions)/2.1.352", memory: 300, cpu: 3),
        ProcessReading(pid: 31, parentPID: 1, name: "claude", path: "\(versions)/bundles/2.1.356@ba0af4e8fa90.323e6907/claude.app/Contents/MacOS/claude", memory: 200, cpu: 2),
        ProcessReading(pid: 32, parentPID: 1, name: "claude", path: "\(versions)/bundles/2.1.357@72a7498efce8.8dbba0e2/claude.app/Contents/MacOS/claude", memory: 100, cpu: 1),
        ProcessReading(pid: 33, parentPID: 32, name: "node", path: "/usr/local/bin/node", memory: 50, cpu: 1),
        // a versioned file inside an app still belongs to the app
        ProcessReading(pid: 40, parentPID: 1, name: "1.4.0", path: "/Applications/Editor.app/Contents/widget/versions/1.4.0", memory: 10, cpu: 1),
        // other apps kept in a folder called "versions" stay apart
        ProcessReading(pid: 50, parentPID: 1, name: "Game", path: "/Users/me/versions/Game 1.app/Contents/MacOS/Game", memory: 5, cpu: 1),
        ProcessReading(pid: 51, parentPID: 1, name: "Game", path: "/Users/me/versions/Game 2.app/Contents/MacOS/Game", memory: 5, cpu: 1)
    ]
    let grouped = ProcessGrouper.group(rows)
    let claude = grouped.first { $0.name == "Claude Code" }
    #expect(claude?.id == "tool:/Users/me/.local/share/claude")
    #expect(claude?.bundlePath == nil)
    #expect(claude?.memory == 650)
    #expect(claude?.processes.count == 4)
    #expect(Set(grouped.compactMap(\.bundlePath)) == ["/Applications/Editor.app", "/Users/me/versions/Game 1.app", "/Users/me/versions/Game 2.app"])
    #expect(grouped.count == 4)
}

@Test func macOSBackgroundProcessesShareOneRow() {
    let services = "/System/Library/CoreServices", cryptex = "/System/Volumes/Preboot/Cryptexes"
    let rows = [
        ProcessReading(pid: 10, parentPID: 1, name: "fileproviderd", path: "/System/Library/Frameworks/FileProvider.framework/Support/fileproviderd", memory: 40, cpu: 1),
        ProcessReading(pid: 11, parentPID: 1, name: "loginwindow", path: "\(services)/loginwindow.app/Contents/MacOS/loginwindow", memory: 70, cpu: 1),
        ProcessReading(pid: 12, parentPID: 1, name: "linkd", path: "/usr/libexec/linkd", memory: 30, cpu: 1),
        ProcessReading(pid: 13, parentPID: 1, responsiblePID: 13, name: "com.apple.WebKit.GPU", path: "\(cryptex)/OS/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU", memory: 20, cpu: 1),
        // Finder and the apps macOS comes with keep their own rows, with whatever works for them
        ProcessReading(pid: 20, parentPID: 1, name: "Finder", path: "\(services)/Finder.app/Contents/MacOS/Finder", memory: 1, cpu: 1),
        ProcessReading(pid: 21, parentPID: 1, responsiblePID: 20, name: "QuickLookUIService", path: "/System/Library/Frameworks/QuickLookUI.framework/XPCServices/QuickLookUIService.xpc/Contents/MacOS/QuickLookUIService", memory: 1, cpu: 1),
        ProcessReading(pid: 22, parentPID: 1, name: "Safari", path: "\(cryptex)/App/System/Applications/Safari.app/Contents/MacOS/Safari", memory: 1, cpu: 1),
        ProcessReading(pid: 23, parentPID: 1, name: "WeatherWidget", path: "/System/Applications/Weather.app/Contents/PlugIns/WeatherWidget.appex/Contents/MacOS/WeatherWidget", memory: 1, cpu: 1),
        ProcessReading(pid: 24, parentPID: 1, name: "Archive Utility", path: "\(services)/Applications/Archive Utility.app/Contents/MacOS/Archive Utility", memory: 1, cpu: 1),
        // other people's software is never macOS, even when macOS started it or its tools run it
        ProcessReading(pid: 30, parentPID: 1, name: "bash", path: "/bin/bash", memory: 1, cpu: 1),
        ProcessReading(pid: 31, parentPID: 11, name: "node", path: "/usr/local/bin/node", memory: 1, cpu: 1)
    ]
    let grouped = ProcessGrouper.group(rows)
    let macOS = grouped.first { $0.isMacOS }
    #expect(macOS?.name == "macOS")
    #expect(macOS?.bundlePath == nil)
    #expect(Set(macOS?.processes.map(\.pid) ?? []) == [10, 11, 12, 13])
    #expect(grouped.first { $0.name == "Finder" }?.processes.count == 2)
    #expect(Set(grouped.map(\.name)) == ["macOS", "Finder", "Safari", "Weather", "Archive Utility", "bash", "node"])
}

@Test func cyclesAndMissingParentsDoNotLoseProcesses() {
    let rows = [ProcessReading(pid: 2, parentPID: 3, name: "a", path: "/a"), ProcessReading(pid: 3, parentPID: 2, name: "b", path: "/b"), ProcessReading(pid: 4, parentPID: 900, name: "c", path: "/c")]
    #expect(ProcessGrouper.group(rows).flatMap(\.processes).count == 3)
}

@Test func historyExpiresOldDataAndAveragesEachMinute() throws {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    var archive = HistoryArchive()
    archive.record(HistoryPoint(date: now.addingTimeInterval(-31 * 86400), cpu: 10, memory: 20), now: now)
    archive.record(HistoryPoint(date: now.addingTimeInterval(-1), cpu: 20, memory: 30), now: now)
    archive.record(HistoryPoint(date: now, cpu: 30, memory: 40), now: now)
    #expect(archive.points.count == 1)
    #expect(archive.points.last?.cpu == 25)
    #expect(archive.points.last?.memory == 35)
    let decoded = try JSONDecoder().decode(HistoryArchive.self, from: JSONEncoder().encode(archive))
    #expect(decoded.points == archive.points)
}

@Test func aMinuteKeepsTheGPUPeakAndIgnoresMissingSamples() {
    let start = Date(timeIntervalSince1970: 2_000_000_040)
    var archive = HistoryArchive()
    for (second, gpu) in [(0, nil), (10, 5), (20, 90), (30, 10)] as [(Double, Double?)] {
        #expect(archive.record(HistoryPoint(date: start.addingTimeInterval(second), cpu: 1, memory: 1, gpu: gpu), now: start) == nil)
    }
    #expect(archive.points.count == 1)
    #expect(archive.points.last?.gpu == 35)
    #expect(archive.points.last?.gpuPeak == 90)
    // The next minute hands back the finished one.
    let next = HistoryPoint(date: start.addingTimeInterval(60), cpu: 3, memory: 1)
    #expect(archive.record(next, now: start.addingTimeInterval(60)) == archive.points.first)
    #expect(archive.points.last == next)
}

@Test func projectParserHandlesIPv6DuplicatePortsAndPathsWithSpaces() {
    let input = "p42\ncnode\nfcwd\nn/Users/me/My Project\nf12\nn*:3000\nf13\nn[::1]:3000\np55\ncpython\nf9\nn127.0.0.1:8000\npnope\nninvalid"
    let rows = ProjectParser.parse(input)
    #expect(rows.count == 2)
    #expect(rows.first { $0.pid == 42 }?.directory == "/Users/me/My Project")
    #expect(rows.first { $0.pid == 42 }?.ports == [3000])
    #expect(rows.first { $0.pid == 55 }?.ports == [8000])
}

@Test func terminationRejectsStaleOrProtectedIdentity() {
    let original = ProcessIdentity(pid: 100, started: 12345)
    #expect(original.canTerminate(current: ProcessIdentity(pid: 100, started: 12345), ownPID: 999))
    #expect(!original.canTerminate(current: ProcessIdentity(pid: 100, started: 12346), ownPID: 999))
    #expect(!original.canTerminate(current: original, ownPID: 100))
    #expect(!ProcessIdentity(pid: 1, started: 123).canTerminate(current: ProcessIdentity(pid: 1, started: 123), ownPID: 999))
}

@Test func runtimeDetectionRejectsUnrelatedDesktopApps() {
    for name in ["Google Drive", "Google Chrome", "Discord", "Cargo Helper", "node-helper", "Python Launcher"] {
        #expect(!ProjectParser.isDevelopmentRuntime(name))
    }
    for name in ["go", "node", "Python", "python3.13", "ruby3.3", "php8.4", "beam.smp", "uvicorn", "dotnet", "bun"] {
        #expect(ProjectParser.isDevelopmentRuntime(name))
    }
}

@Test func networkTotalsSurviveFourGiBAndInterfaceChanges() {
    var tracker = NetworkTracker()
    let first = tracker.sample(["en0": .init(received: 4_294_967_000, sent: 100)], time: 1)
    #expect(first.download == nil)
    let second = tracker.sample(["en0": .init(received: 4_294_969_000, sent: 300)], time: 3)
    #expect(second.download == 1000)
    #expect(second.received == 2000)
    let added = tracker.sample(["en0": .init(received: 4_294_971_000, sent: 500), "en7": .init(received: 9_000_000, sent: 1000)], time: 5)
    #expect(added.download == 1000)
    #expect(added.received == 4000)
    let reset = tracker.sample(["en0": .init(received: 20, sent: 10)], time: 7)
    #expect(reset.received == 4000)
    #expect(reset.download == nil)
}

@Test func missingProcessReadingsStayUnavailableWhenGrouped() {
    let rows = [ProcessReading(pid: 10, parentPID: 1, name: "unreadable", path: "/unreadable", memory: nil, cpu: nil)]
    #expect(ProcessGrouper.group(rows).first?.memory == nil)
    #expect(ProcessGrouper.group(rows).first?.cpu == nil)
}

@Test func historyKeepsCollectionGapsInTheirTimePositions() {
    let values: [(Date, Double?)] = [(.init(timeIntervalSince1970: 100), 20), (.init(timeIntervalSince1970: 110), 30), (.init(timeIntervalSince1970: 180), 40)]
    let buckets = HistoryTimeline.buckets(values, start: .init(timeIntervalSince1970: 100), end: .init(timeIntervalSince1970: 200), count: 10)
    #expect(buckets.count == 10)
    #expect(buckets[0] == 20)
    #expect(buckets[1] == 30)
    #expect(buckets[2] == nil)
    #expect(buckets[7] == nil)
    #expect(buckets[8] == 40)
    #expect(buckets[9] == nil)
}

@Test func nettopParsesHeadersQuotedNamesAnd64BitCounters() {
    let samples = NettopParser.parse(",bytes_out,bytes_in,\n\"An app, with dots.name.42\",200,5000000000,\nGoogle Chrome H.53,15,72,\ninvalid,nope,2,\n,bytes_out,bytes_in,\n")
    #expect(samples.count == 2)
    #expect(samples.first?[42]?.received == 5_000_000_000)
    #expect(samples.first?[42]?.sent == 200)
    #expect(samples.first?[53]?.received == 72)
    #expect(samples.first?.count == 2)
    #expect(samples.last?.isEmpty == true)
    #expect(NettopParser.parse("nettop: NStatManagerCreate failed").isEmpty)
}

@Test func appNetworkRatesCompareTheTwoSamplesOfARun() {
    let rates = NettopParser.rates(",bytes_in,bytes_out,\nBrowser.42,1000,200,\nReset.43,9000,10,\nClosed.44,7,7,\n,bytes_in,bytes_out,\nBrowser.42,5000,800,\nReset.43,20,30,\nNew.45,600,40,\n", seconds: 2)
    #expect(rates?[42]?.download == 2000)
    #expect(rates?[42]?.upload == 300)
    #expect(rates?[43]?.download == nil)
    #expect(rates?[43]?.upload == 10)
    #expect(rates?[44] == nil)
    // Everything a process without earlier connections received came in during the run.
    #expect(rates?[45]?.download == 300)
    #expect(NettopParser.rates(",bytes_in,bytes_out,\nBrowser.42,1000,200,\n", seconds: 2) == nil)
}

@Test func gpuRatesKeepClientLifetimesSeparate() {
    var tracker = GPUTimeTracker()
    let process = ProcessIdentity(pid: 42, started: 100)
    let a = GPUClientIdentity(process: process, registryID: 1)
    let b = GPUClientIdentity(process: process, registryID: 2)
    #expect(tracker.sample([a: 1_000_000_000, b: 10_000_000_000], time: 1).isEmpty)
    #expect(tracker.sample([a: 1_200_000_000, b: 10_400_000_000], time: 3)[process] == 30)
    // A disappearing client must not turn the surviving client's delta negative.
    #expect(tracker.sample([a: 1_400_000_000], time: 5)[process] == 10)
    // One that opened since the last sample started from zero. The numbers only go up, so an unseen lower one is older.
    let c = GPUClientIdentity(process: process, registryID: 3)
    #expect(tracker.sample([a: 1_600_000_000, c: 100_000_000], time: 7)[process] == 15)
    #expect(tracker.sample([a: 1_800_000_000, b: 20_000_000_000, c: 100_000_000], time: 9)[process] == 10)
    #expect(tracker.sample([a: 0], time: 11).isEmpty)
}

@Test func aNewGPUConnectionDoesNotBlankItsApp() {
    var tracker = GPUTimeTracker()
    let process = ProcessIdentity(pid: 42, started: 100)
    _ = tracker.sample([:], time: 1)
    #expect(tracker.sample([GPUClientIdentity(process: process, registryID: 9): 500_000_000], time: 3)[process] == 25)
}

@Test func appTelemetryAggregatesHelpersAndPreservesMissingReadings() {
    let rows = [
        ProcessReading(pid: 10, parentPID: 1, name: "App", path: "/App.app/Contents/MacOS/App", download: 100, upload: 20, gpu: 4, cpuWatts: 0.2),
        ProcessReading(pid: 11, parentPID: 10, name: "Helper", path: "/helper", download: 300, upload: 10, gpu: 2, cpuWatts: 0.3)
    ]
    let app = ProcessGrouper.group(rows).first
    #expect(app?.download == 400)
    #expect(app?.upload == 30)
    #expect(app?.gpu == 6)
    #expect(app?.cpuWatts == 0.5)
    var missing = rows; missing[1].gpu = nil
    #expect(ProcessGrouper.group(missing).first?.gpu == nil)
}

@Test func disabledMonitorsCannotRemainDefaultSelections() {
    var preferences = MonitorPreferences()
    preferences.statusMetric = "GPU"
    preferences.menuDefault = "GPU"
    preferences.dashboardDefault = "GPU"
    preferences.enabledMonitors.remove("GPU")
    preferences.normalize()
    #expect(preferences.statusMetric == "CPU")
    #expect(preferences.menuDefault == "Overview")
    #expect(preferences.dashboardDefault == "My Machine")
    preferences.enabledMonitors = ["Projects", "Unknown"]
    preferences.refreshInterval = -1
    preferences.normalize()
    #expect(preferences.enabledMonitors == ["Projects"])
    #expect(preferences.statusMetric == "Overview")
    #expect(preferences.refreshInterval == 2)
    preferences.enabledMonitors = []
    preferences.normalize()
    #expect(preferences.menuDefault == "Overview")
    #expect(preferences.dashboardDefault == "My Machine")
}

@Test func monitorPreferencesPreserveChoicesAcrossSerialization() throws {
    var original = MonitorPreferences()
    original.enabledMonitors = ["Memory", "Network"]
    original.statusMetric = "Memory"
    original.menuDefault = "Network"
    original.dashboardDefault = "Memory"
    original.statusStyle = .stacked
    original.refreshInterval = 5
    original.showDockIcon = false
    original.showSystemProcesses = false
    original.preciseNumbers = false
    original.normalize()
    var restored = try JSONDecoder().decode(MonitorPreferences.self, from: JSONEncoder().encode(original))
    restored.normalize()
    #expect(restored == original)
}

@Test func legacySettingsMigrateWithoutLosingUserChoices() throws {
    let data = Data("""
    {"enabledMonitors":["Memory","CPU"],"statusMetric":"Memory","statusStyle":"Stacked","menuDefault":"Memory","refreshInterval":5,"preciseNumbers":false}
    """.utf8)
    var preferences = try JSONDecoder().decode(MonitorPreferences.self, from: data)
    preferences.normalize()
    #expect(preferences.resolvedWidgets.count == 1)
    #expect(preferences.resolvedWidgets[0].metric == "Memory")
    #expect(preferences.resolvedWidgets[0].style == .stacked)
    #expect(preferences.resolvedWidgets[0].id == preferences.resolvedWidgets[0].id)
    #expect(preferences.refreshInterval == 5)
    #expect(!preferences.preciseNumbers)
    #expect(preferences.keepMenuBarPosition)
}

@Test func widgetLayoutsPreserveOrderDuplicatesAndDisabledConfiguration() throws {
    var preferences = MonitorPreferences()
    var first = StatusWidget(metric: "CPU", style: .histogram)
    first.color = .pink
    var second = StatusWidget(metric: "CPU", style: .stacked)
    second.customLabel = "Load"; second.showUnits = false
    preferences.widgets = [first, second, StatusWidget(metric: "Network", style: .stacked, reading: .traffic)]
    preferences.normalize()
    #expect(preferences.visibleWidgets.count == 3)
    preferences.enabledMonitors.remove("CPU"); preferences.normalize()
    #expect(preferences.visibleWidgets.count == 1)
    #expect(preferences.widgets?.count == 3)
    preferences.enabledMonitors.insert("CPU"); preferences.normalize()
    #expect(preferences.visibleWidgets.map(\.id) == [first.id, second.id, preferences.widgets![2].id])
    let copy = try JSONDecoder().decode(MonitorPreferences.self, from: JSONEncoder().encode(preferences))
    #expect(copy == preferences)
    preferences.widgets = []
    #expect(preferences.visibleWidgets.isEmpty)
}

@Test func widgetsRejectInvalidCombinationsAndUnboundedDimensions() {
    var invalid = StatusWidget(metric: "Network", style: .bar, reading: .temperature)
    invalid.width = .infinity; invalid.customLabel = "Much too long\nlabel"
    invalid.normalize()
    #expect(invalid.reading == .value)
    #expect(invalid.style == .figure)
    #expect(invalid.width == 48)
    #expect(invalid.customLabel.count == 8)
    var preferences = MonitorPreferences()
    preferences.widgets = [invalid, invalid, StatusWidget(metric: "Not real")]
    preferences.widgetSpacing = -10
    preferences.normalize()
    #expect(preferences.widgets?.count == 2)
    #expect(Set(preferences.widgets!.map(\.id)).count == 2)
    #expect(preferences.widgetSpacing == 0)
    var battery = StatusWidget(metric: "Battery", style: .graph, reading: .temperature)
    battery.normalize()
    #expect(battery.style == .figure)
}

@Test func temperatureUnitsConvertKnownValues() {
    #expect(TemperatureUnit.fahrenheit.converted(0, systemUsesFahrenheit: false) == 32)
    #expect(TemperatureUnit.celsius.converted(100, systemUsesFahrenheit: true) == 100)
    #expect(TemperatureUnit.system.converted(100, systemUsesFahrenheit: true) == 212)
    #expect(TemperatureUnit.system.converted(35, systemUsesFahrenheit: false) == 35)
}

@Test func widgetsOnlyOfferReadingsThatLookDifferent() {
    #expect(StatusWidget(metric: "Memory").distinctReadings == [.value, .percentage])
    #expect(StatusWidget(metric: "Memory", style: .vertical).distinctReadings == [.value])
    #expect(StatusWidget(metric: "Memory", style: .bar, reading: .percentage).distinctReadings == [.percentage])
    #expect(StatusWidget(metric: "Disk", style: .graph).distinctReadings == [.value, .diskIO])
    #expect(StatusWidget(metric: "CPU", style: .vertical).distinctReadings == [.value, .temperature])
}

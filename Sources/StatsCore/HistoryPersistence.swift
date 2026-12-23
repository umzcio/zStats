import Foundation

public struct HistoryFileOperations {
    public var read: (URL) throws -> Data
    public var isFileNotFoundError: (Error) -> Bool
    public var createDirectory: (URL) throws -> Void
    public var writeAtomically: (Data, URL) throws -> Void
    public var append: (Data, URL) throws -> Void = { data, url in
        guard let file = try? FileHandle(forWritingTo: url) else { return try data.write(to: url) }
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: data)
    }
    public var remove: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }

    public init(
        read: @escaping (URL) throws -> Data,
        isFileNotFoundError: @escaping (Error) -> Bool,
        createDirectory: @escaping (URL) throws -> Void,
        writeAtomically: @escaping (Data, URL) throws -> Void
    ) {
        self.read = read
        self.isFileNotFoundError = isFileNotFoundError
        self.createDirectory = createDirectory
        self.writeAtomically = writeAtomically
    }

    public static let live = HistoryFileOperations(
        read: { try Data(contentsOf: $0) },
        isFileNotFoundError: { error in
            let error = error as NSError
            return (error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code))
                || (error.domain == NSPOSIXErrorDomain && error.code == Int(POSIXErrorCode.ENOENT.rawValue))
        },
        createDirectory: { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true) },
        writeAtomically: { try $0.write(to: $1, options: .atomic) }
    )
}

public final class HistoryPersistence {
    public private(set) var archive: HistoryArchive
    public private(set) var errorMessage: String?

    private let url: URL
    /// One line for each minute since the archive was last written. Rewriting 30 days of history every minute would add up
    /// to more than 10 GB a day.
    private let journalURL: URL
    private let files: HistoryFileOperations
    private let now: () -> Date
    private var needsLoadResolution = false
    private var unsaved: [HistoryPoint] = []
    private var lastRewrite: Date?

    public init(url: URL, files: HistoryFileOperations = .live, now: @escaping () -> Date = Date.init) {
        self.url = url
        journalURL = url.deletingPathExtension().appendingPathExtension("journal")
        self.files = files
        self.now = now
        archive = HistoryArchive()

        do {
            if let data = try read(url) { archive = try JSONDecoder().decode(HistoryArchive.self, from: data) }
            let recent = try readJournal()
            if !recent.isEmpty { archive = HistoryArchive(merging: archive.points + recent, now: now()) }
        } catch {
            needsLoadResolution = true
            errorMessage = "History could not be loaded; the existing file was preserved: \(error.localizedDescription)"
        }
    }

    /// True when the sample is the first of a new minute, so that there is a finished one to save.
    @discardableResult
    public func record(_ sample: HistoryPoint) -> Bool {
        guard let finished = archive.record(sample, now: now()) else { return false }
        unsaved.append(finished)
        return true
    }

    /// Writes everything the first time and once a day, and otherwise only adds the minutes since the last save.
    @discardableResult
    public func save() -> Bool {
        if needsLoadResolution, !resolveLoadBeforeWriting() { return false }

        do {
            try files.createDirectory(url.deletingLastPathComponent())
            if let lastRewrite, now().timeIntervalSince(lastRewrite) < 86400 {
                let lines = try unsaved.map { try JSONEncoder().encode($0) + Data("\n".utf8) }
                try files.append(Data(lines.joined()), journalURL)
            } else {
                try files.writeAtomically(JSONEncoder().encode(archive), url)
                lastRewrite = now()
                // If this fails, loading adds the same minutes again, which changes nothing.
                try? files.remove(journalURL)
            }
            unsaved = []
            errorMessage = nil
            return true
        } catch {
            errorMessage = "History could not be saved: \(error.localizedDescription)"
            return false
        }
    }

    private func resolveLoadBeforeWriting() -> Bool {
        let existingData: Data?
        let recent: [HistoryPoint]
        do {
            existingData = try read(url)
            recent = try readJournal()
        } catch {
            errorMessage = "History could not be loaded; the existing file was preserved: \(error.localizedDescription)"
            return false
        }

        let existing = existingData.flatMap { try? JSONDecoder().decode(HistoryArchive.self, from: $0) }
        if let existingData, existing == nil {
            do {
                try files.createDirectory(url.deletingLastPathComponent())
                try files.writeAtomically(existingData, recoveryURL())
            } catch {
                errorMessage = "History recovery copy could not be created; the existing file was preserved: \(error.localizedDescription)"
                return false
            }
        }
        archive = HistoryArchive(merging: (existing?.points ?? []) + recent + archive.points, now: now())
        needsLoadResolution = false
        return true
    }

    /// Nil when the file doesn't exist yet.
    private func read(_ url: URL) throws -> Data? {
        do { return try files.read(url) } catch {
            if files.isFileNotFoundError(error) { return nil }
            throw error
        }
    }

    /// Skips a line that a crash cut off.
    private func readJournal() throws -> [HistoryPoint] {
        try read(journalURL)?.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(HistoryPoint.self, from: Data($0)) } ?? []
    }

    private func recoveryURL() -> URL {
        let extensionPart = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
        let base = url.deletingPathExtension().lastPathComponent
        return url.deletingLastPathComponent()
            .appendingPathComponent("\(base).recovery-\(UUID().uuidString)\(extensionPart)")
    }
}

import Foundation

/// Persists the latest `StatsSnapshot` as `SnapshotJson` in a single file inside an
/// injected directory. Mirrors Android's `SnapshotFile`.
public struct SnapshotCache: Sendable {
    public static let fileName = "widget-snapshot.json"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL {
        directory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    /// Writes `snapshot` atomically as UTF-8 `SnapshotJson`, or deletes the cached file
    /// when `snapshot` is nil.
    public func write(_ snapshot: StatsSnapshot?) throws {
        if let snapshot {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = Data(SnapshotJson.encode(snapshot).utf8)
            // Class C explicitly: lock-screen widgets read the file while the device is
            // locked (after the first unlock), whatever the App ID's default class is.
            #if os(iOS)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: fileURL, options: .atomic)
            #endif
        } else {
            do {
                try FileManager.default.removeItem(at: fileURL)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                return
            } catch let error as POSIXError where error.code == .ENOENT {
                return
            }
        }
    }

    /// Reads and decodes the cached snapshot, returning nil if the file is absent, not a
    /// regular file, unreadable, or corrupt.
    public func read() -> StatsSnapshot? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false), isDirectory: &isDirectory),
              !isDirectory.boolValue,
              let data = try? Data(contentsOf: fileURL),
              let text = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return SnapshotJson.decode(text)
    }
}

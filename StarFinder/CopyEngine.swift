import CryptoKit
import Foundation

nonisolated struct CopyProgress: Sendable {
    var fraction : Double
    var fileName : String
}

nonisolated struct CopyReport: Sendable {
    var copied       : Int      = 0
    var alreadyThere : Int      = 0
    var failures     : [String] = []
    var cancelled    : Bool     = false
}

nonisolated enum CopyError: LocalizedError {
    case checksumMismatch
    case cannotCreate

    var errorDescription: String? {
        switch self {
            case .checksumMismatch : return "Checksum mismatch: the copy differs from the source"
            case .cannotCreate     : return "The file could not be created in the destination"
        }
    }
}

/// Copies shots and verifies every file. The source is only ever opened for reading.
/// Order per file: hash while reading the source, write to a temporary name, read that back
/// from the destination, compare, then rename. A final file name therefore means "verified".
nonisolated struct CopyEngine {
    let destination   : URL
    let dateFolders   : Bool
    let onProgress    : @Sendable (CopyProgress) -> Void

    private static let chunkSize: Int = 4 * 1024 * 1024

    private var totalUnits : Int64  = 1
    private var doneUnits  : Int64  = 0
    private var fileName   : String = ""
    private var lastReport : Date   = Date.distantPast

    init(destination: URL, dateFolders: Bool, onProgress: @escaping @Sendable (CopyProgress) -> Void) {
        self.destination = destination
        self.dateFolders = dateFolders
        self.onProgress  = onProgress
    }

    static func size(of url: URL) -> Int64 {
        let attributes: [FileAttributeKey: Any] = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }

    mutating func copy(_ shots: [PhotoShot]) -> CopyReport {
        var report: CopyReport = CopyReport()
        let total: Int64 = shots.flatMap { (shot: PhotoShot) -> [URL] in shot.allFiles }
            .reduce(Int64(0)) { (sum: Int64, url: URL) -> Int64 in sum + CopyEngine.size(of: url) }
        // Every byte is read twice: from the source and back from the destination
        totalUnits = max(total * 2, 1)

        if let free: Int64 = freeSpace(), free < total {
            report.failures.append("Not enough space: \(total.formatted(.byteCount(style: .file))) needed, \(free.formatted(.byteCount(style: .file))) free.")
            return report
        }

        for shot in shots {
            do {
                try copyShot(shot, report: &report)
            } catch is CancellationError {
                report.cancelled = true
                break
            } catch {
                report.failures.append("\(shot.name): \(error.localizedDescription)")
            }
        }
        return report
    }

    private func freeSpace() -> Int64? {
        let values: URLResourceValues? = try? destination.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map { (bytes: Int) -> Int64 in Int64(bytes) }
    }

    private mutating func copyShot(_ shot: PhotoShot, report: inout CopyReport) throws {
        try Task.checkCancellation()
        let folder: URL = targetFolder(for: shot)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // One suffix for the whole shot, so RAW, JPEG and sidecar keep matching names
        var number: Int = 1
        while try hasConflict(shot, folder: folder, number: number) { number += 1 }

        for source in shot.allFiles {
            let target: URL = targetURL(for: source, shot: shot, folder: folder, number: number)
            fileName = source.lastPathComponent
            if FileManager.default.fileExists(atPath: target.path) {
                // hasConflict has already proven that the content is identical
                report.alreadyThere += 1
                advance(CopyEngine.size(of: source) * 2)
                continue
            }
            do {
                try copyFile(source, to: target)
                report.copied += 1
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                report.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    private func targetFolder(for shot: PhotoShot) -> URL {
        guard dateFolders else { return destination }
        let formatter: DateFormatter = DateFormatter()
        formatter.locale     = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return destination.appendingPathComponent(formatter.string(from: shot.sortDate), isDirectory: true)
    }

    /// "DSC_1.NEF" becomes "DSC_1 2.NEF" for number 2; "DSC_1.NEF.xmp" becomes "DSC_1 2.NEF.xmp".
    private func targetURL(for source: URL, shot: PhotoShot, folder: URL, number: Int) -> URL {
        let original: String = source.lastPathComponent
        if number == 1 { return folder.appendingPathComponent(original) }
        let stem: String = String(original.prefix(shot.name.count))
        let rest: String = String(original.dropFirst(shot.name.count))
        return folder.appendingPathComponent("\(stem) \(number)\(rest)")
    }

    /// True if any target name of this shot is taken by a file with different content.
    private func hasConflict(_ shot: PhotoShot, folder: URL, number: Int) throws -> Bool {
        for source in shot.allFiles {
            let target: URL = targetURL(for: source, shot: shot, folder: folder, number: number)
            guard FileManager.default.fileExists(atPath: target.path) else { continue }
            if CopyEngine.size(of: source) != CopyEngine.size(of: target) { return true }
            if try hash(source) != hash(target) { return true }
        }
        return false
    }

    private mutating func copyFile(_ source: URL, to target: URL) throws {
        let temporary: URL = target.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).partial")
        defer { try? FileManager.default.removeItem(at: temporary) }    // no-op after a successful rename

        let sourceHash: SHA256.Digest = try write(source, to: temporary)
        let copyHash: SHA256.Digest = try verify(temporary)
        guard sourceHash == copyHash else { throw CopyError.checksumMismatch }

        let attributes: [FileAttributeKey: Any] = try FileManager.default.attributesOfItem(atPath: source.path)
        var dates: [FileAttributeKey: Any] = [:]
        dates[.creationDate]     = attributes[.creationDate]
        dates[.modificationDate] = attributes[.modificationDate]
        try? FileManager.default.setAttributes(dates, ofItemAtPath: temporary.path)

        // Fails instead of overwriting if the name has been taken in the meantime
        try FileManager.default.moveItem(at: temporary, to: target)
    }

    private mutating func write(_ source: URL, to temporary: URL) throws -> SHA256.Digest {
        let input: FileHandle = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else { throw CopyError.cannotCreate }
        let output: FileHandle = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        // Keep the data out of the file cache, so that verifying reads from the disk
        _ = fcntl(output.fileDescriptor, F_NOCACHE, 1)

        var hasher: SHA256 = SHA256()
        var more: Bool = true
        while more {
            try Task.checkCancellation()
            try autoreleasepool {
                let chunk: Data = try input.read(upToCount: CopyEngine.chunkSize) ?? Data()
                if chunk.isEmpty {
                    more = false
                } else {
                    hasher.update(data: chunk)
                    try output.write(contentsOf: chunk)
                    advance(Int64(chunk.count))
                }
            }
        }
        try output.synchronize()
        return hasher.finalize()
    }

    private mutating func verify(_ url: URL) throws -> SHA256.Digest {
        let input: FileHandle = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        _ = fcntl(input.fileDescriptor, F_NOCACHE, 1)

        var hasher: SHA256 = SHA256()
        var more: Bool = true
        while more {
            try Task.checkCancellation()
            try autoreleasepool {
                let chunk: Data = try input.read(upToCount: CopyEngine.chunkSize) ?? Data()
                if chunk.isEmpty {
                    more = false
                } else {
                    hasher.update(data: chunk)
                    advance(Int64(chunk.count))
                }
            }
        }
        return hasher.finalize()
    }

    private func hash(_ url: URL) throws -> SHA256.Digest {
        let input: FileHandle = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var hasher: SHA256 = SHA256()
        var more: Bool = true
        while more {
            try Task.checkCancellation()
            try autoreleasepool {
                let chunk: Data = try input.read(upToCount: CopyEngine.chunkSize) ?? Data()
                if chunk.isEmpty { more = false } else { hasher.update(data: chunk) }
            }
        }
        return hasher.finalize()
    }

    private mutating func advance(_ units: Int64) {
        doneUnits += units
        let now: Date = Date()
        if now.timeIntervalSince(lastReport) > 0.1 || doneUnits >= totalUnits {
            lastReport = now
            onProgress(CopyProgress(fraction: min(Double(doneUnits) / Double(totalUnits), 1), fileName: fileName))
        }
    }
}

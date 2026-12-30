import Foundation

nonisolated struct FolderContent: Sendable {
    var folders : [URL]       = []
    var shots   : [PhotoShot] = []
}

nonisolated enum FolderScanner {
    /// The folders and shots in `folder`. With `recursive`, all shots below it and no folders.
    static func scan(_ folder: URL, recursive: Bool) throws -> FolderContent {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey, .isDirectoryKey,
                                      .isPackageKey, .fileSizeKey]
        let urls: [URL]
        if recursive {
            guard let enumerator: FileManager.DirectoryEnumerator = FileManager.default.enumerator(
                at: folder,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                throw CocoaError(.fileReadUnknown)
            }
            urls = enumerator.allObjects.compactMap { (object: Any) -> URL? in object as? URL }
        } else {
            urls = try FileManager.default.contentsOfDirectory(at: folder,
                                                              includingPropertiesForKeys: keys,
                                                              options: [.skipsHiddenFiles])
        }

        var content  : FolderContent   = FolderContent()
        var photos   : [String: [URL]] = [:]
        var sidecars : [String: [URL]] = [:]
        var dates    : [URL: Date]     = [:]
        var sizes    : [URL: Int64]    = [:]

        for url in urls {
            try Task.checkCancellation()
            let values: URLResourceValues? = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if !recursive && values?.isPackage != true { content.folders.append(url) }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            let key: String = url.deletingPathExtension().path.lowercased()
            sizes[url] = Int64(values?.fileSize ?? 0)
            if url.pathExtension.lowercased() == "xmp" {
                // Both "IMG.xmp" and "IMG.NEF.xmp" belong to the shot "IMG"
                let base: URL = url.deletingPathExtension()
                let sidecarKey: String = PhotoMetadata.isSupported(base) ? base.deletingPathExtension().path.lowercased() : key
                sidecars[sidecarKey, default: []].append(url)
            } else if PhotoMetadata.isSupported(url) {
                photos[key, default: []].append(url)
                dates[url] = values?.contentModificationDate ?? Date.distantPast
            }
        }

        for (key, files) in photos {
            let ordered: [URL] = files.sorted { (a: URL, b: URL) -> Bool in
                let rawA: Bool = PhotoMetadata.isRaw(a)
                let rawB: Bool = PhotoMetadata.isRaw(b)
                if rawA != rawB { return rawA }
                return a.lastPathComponent < b.lastPathComponent
            }
            let related: [URL] = sidecars[key] ?? []
            let size: Int64 = (ordered + related).reduce(Int64(0)) { (sum: Int64, url: URL) -> Int64 in
                sum + (sizes[url] ?? 0)
            }
            content.shots.append(PhotoShot(photos: ordered,
                                           sidecars: related,
                                           modified: dates[ordered[0]] ?? Date.distantPast,
                                           size: size,
                                           captureDate: nil,
                                           rating: nil))
        }
        content.folders.sort { (a: URL, b: URL) -> Bool in
            a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
        }
        sort(&content.shots)
        return content
    }

    static func sort(_ shots: inout [PhotoShot]) {
        shots.sort { (a: PhotoShot, b: PhotoShot) -> Bool in
            if a.sortDate != b.sortDate { return a.sortDate > b.sortDate }
            return a.primary.path > b.primary.path
        }
    }
}

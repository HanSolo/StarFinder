import Foundation

nonisolated struct TrashRequest: Sendable {
    let side  : PaneSide
    let items : [PaneItem]

    var shotCount   : Int { items.filter { (item: PaneItem) -> Bool in item.shot != nil }.count }
    var folderCount : Int { items.count - shotCount }

    /// Every file and folder that goes to the Trash: a shot takes its RAW, JPEG and sidecar files along.
    var urls: [URL] {
        items.flatMap { (item: PaneItem) -> [URL] in item.shot?.allFiles ?? [item.url] }
    }
}

nonisolated enum Trash {
    /// Camera cards are protected: nothing inside (or containing) a DCIM folder on a removable or external drive.
    static func isOnCameraCard(_ url: URL) -> Bool {
        let inDCIM: Bool = url.pathComponents.contains { (part: String) -> Bool in part.uppercased() == "DCIM" }
        let holdsDCIM: Bool = FileManager.default.fileExists(atPath: url.appendingPathComponent("DCIM").path)
        return (inDCIM || holdsDCIM) && isExternal(url)
    }

    static func isExternal(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey]
        let values: URLResourceValues? = try? url.resourceValues(forKeys: keys)
        return values?.volumeIsRemovable == true || values?.volumeIsEjectable == true || values?.volumeIsInternal == false
    }

    /// Moves to the Trash and returns the problems. Never deletes permanently: a drive
    /// without a Trash reports an error and the file stays where it is.
    static func move(_ urls: [URL]) -> [String] {
        var failures: [String] = []
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return failures
    }
}

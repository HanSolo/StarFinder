import AppKit
import Observation

/// The folders and drives the person has given access to. A sandboxed app cannot browse
/// anywhere else: access is granted once per location and remembered with a bookmark.
@MainActor @Observable
final class LocationStore {
    private(set) var roots   : [URL] = []
    private(set) var volumes : [URL] = []

    private let key: String = "locationBookmarks"

    func restore() {
        refreshVolumes()
        let stored: [Data] = UserDefaults.standard.array(forKey: key) as? [Data] ?? []
        for data in stored {
            var stale: Bool = false
            guard let url: URL = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                          relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            _ = url.startAccessingSecurityScopedResource()
            if !roots.contains(url) { roots.append(url) }
        }
    }

    func refreshVolumes() {
        volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey],
                                                        options: [.skipHiddenVolumes]) ?? []
    }

    func isAccessible(_ folder: URL) -> Bool {
        let path: String = folder.standardizedFileURL.path
        return roots.contains { (root: URL) -> Bool in
            let rootPath: String = root.standardizedFileURL.path
            return path == rootPath || path.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/")
        }
    }

    /// Asks for access with the system panel, starting at `suggestion`.
    func grant(suggestion: URL?) -> URL? {
        let panel: NSOpenPanel = NSOpenPanel()
        panel.canChooseDirectories    = true
        panel.canChooseFiles          = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories    = true
        panel.directoryURL            = suggestion
        panel.message                 = "Allow Star-Finder to open this folder or drive"
        panel.prompt                  = "Allow"
        guard panel.runModal() == .OK, let url: URL = panel.url else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        if !roots.contains(url) {
            roots.append(url)
            save()
        }
        return url
    }

    func remove(_ url: URL) {
        url.stopAccessingSecurityScopedResource()
        roots.removeAll { (root: URL) -> Bool in root == url }
        save()
    }

    private func save() {
        // Keep bookmarks of drives that are not connected at the moment
        var stored: [Data] = (UserDefaults.standard.array(forKey: key) as? [Data] ?? []).filter { (data: Data) -> Bool in
            var stale: Bool = false
            return (try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                             relativeTo: nil, bookmarkDataIsStale: &stale)) == nil
        }
        for root in roots {
            if let data: Data = try? root.bookmarkData(options: [.withSecurityScope],
                                                       includingResourceValuesForKeys: nil, relativeTo: nil) {
                stored.append(data)
            }
        }
        UserDefaults.standard.set(stored, forKey: key)
    }
}

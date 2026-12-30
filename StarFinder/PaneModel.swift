import AppKit
import Observation

nonisolated enum PaneSide: String, Sendable {
    case left, right

    var other: PaneSide { self == .left ? .right : .left }
}

/// A row or cell of a pane: a folder or a shot.
nonisolated struct PaneItem: Identifiable, Sendable {
    let url  : URL
    let shot : PhotoShot?

    var id   : URL    { url }
    var name : String { shot?.name ?? url.lastPathComponent }
}

/// One of the two browser panes.
@MainActor @Observable
final class PaneModel {
    let side: PaneSide

    private(set) var folder  : URL?
    private(set) var folders : [URL]       = []
    private(set) var shots   : [PhotoShot] = []
    private(set) var loading : Bool        = false
    private(set) var reading : Bool        = false
    var errorText  : String?

    var selection  : Set<URL> = []
    var minStars   : Int      = 0
    var gridMode   : Bool     = false
    var recursive  : Bool     = false

    private var anchor    : URL?
    private var back      : [URL] = []
    private var forward   : [URL] = []
    private var loadTask  : Task<Void, Never>?

    init(side: PaneSide) {
        self.side = side
    }

    var canGoBack    : Bool { !back.isEmpty }
    var canGoForward : Bool { !forward.isEmpty }

    var visibleShots: [PhotoShot] {
        if minStars == 0 { return shots }
        return shots.filter { (shot: PhotoShot) -> Bool in (shot.rating ?? 0) >= minStars }
    }

    var items: [PaneItem] {
        let folderItems: [PaneItem] = folders.map { (url: URL) -> PaneItem in PaneItem(url: url, shot: nil) }
        let shotItems: [PaneItem] = visibleShots.map { (shot: PhotoShot) -> PaneItem in PaneItem(url: shot.id, shot: shot) }
        return folderItems + shotItems
    }

    /// The selected shots, or all shown shots if nothing is selected. Folders are not copied.
    var toCopy: [PhotoShot] {
        let shown: [PhotoShot] = visibleShots
        if selection.isEmpty { return shown }
        return shown.filter { (shot: PhotoShot) -> Bool in selection.contains(shot.id) }
    }

    /// The selected folders and shots that are currently shown.
    var selectedItems: [PaneItem] {
        items.filter { (item: PaneItem) -> Bool in selection.contains(item.id) }
    }

    var focusedShot: PhotoShot? {
        visibleShots.first { (shot: PhotoShot) -> Bool in selection.contains(shot.id) }
    }

    // MARK: - Navigation

    func open(_ url: URL) {
        if let current: URL = folder, current != url {
            back.append(current)
            forward = []
        }
        load(url)
    }

    func goBack() {
        guard let previous: URL = back.popLast() else { return }
        if let current: URL = folder { forward.append(current) }
        load(previous)
    }

    func goForward() {
        guard let next: URL = forward.popLast() else { return }
        if let current: URL = folder { back.append(current) }
        load(next)
    }

    func reload() {
        if let url: URL = folder { load(url) }
    }

    func clear() {
        loadTask?.cancel()
        folder    = nil
        folders   = []
        shots     = []
        selection = []
        back      = []
        forward   = []
        loading   = false
        reading   = false
        errorText = nil
    }

    // MARK: - Selection in the grid (the list handles its own)

    func click(_ item: PaneItem, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
            anchor = item.id
        } else if modifiers.contains(.shift), let start: URL = anchor {
            let ids: [URL] = items.map { (entry: PaneItem) -> URL in entry.id }
            if let a: Int = ids.firstIndex(of: start), let b: Int = ids.firstIndex(of: item.id) {
                selection.formUnion(ids[min(a, b)...max(a, b)])
            }
        } else {
            selection = [item.id]
            anchor = item.id
        }
    }

    func selectAll() {
        selection = Set(visibleShots.map { (shot: PhotoShot) -> URL in shot.id })
    }

    // MARK: - Loading

    private func load(_ url: URL) {
        loadTask?.cancel()
        folder    = url
        folders   = []
        shots     = []
        selection = []
        anchor    = nil
        errorText = nil
        loading   = true
        reading   = false
        UserDefaults.standard.set(url.path, forKey: "pane.\(side.rawValue)")
        let deep: Bool = recursive
        loadTask = Task { [weak self] in
            let scan: Task<FolderContent, Error> = Task.detached(priority: .userInitiated) {
                try FolderScanner.scan(url, recursive: deep)
            }
            do {
                let found: FolderContent = try await withTaskCancellationHandler {
                    try await scan.value
                } onCancel: {
                    scan.cancel()
                }
                guard !Task.isCancelled else { return }
                self?.folders = found.folders
                self?.shots   = found.shots
                self?.loading = false
                await self?.readDetails(found.shots)
            } catch {
                guard !Task.isCancelled else { return }
                self?.loading   = false
                self?.errorText = error.localizedDescription
            }
        }
    }

    /// Capture time and star rating of every shot, in batches (a card reader is slow).
    private func readDetails(_ found: [PhotoShot]) async {
        reading = true
        var start: Int = 0
        while start < found.count {
            let batch: [PhotoShot] = Array(found[start..<min(start + 25, found.count)])
            let worker: Task<[PhotoShot], Never> = Task.detached(priority: .utility) {
                batch.map { (shot: PhotoShot) -> PhotoShot in
                    var result: PhotoShot = shot
                    result.captureDate = PhotoMetadata.captureDate(url: shot.primary)
                    result.rating      = PhotoMetadata.rating(of: shot)?.value
                    return result
                }
            }
            let done: [PhotoShot] = await worker.value
            if Task.isCancelled { return }
            // The order does not change until all are read, so positions still match
            shots.replaceSubrange(start..<(start + done.count), with: done)
            start += done.count
        }
        var sorted: [PhotoShot] = shots
        FolderScanner.sort(&sorted)
        shots   = sorted
        reading = false
    }
}

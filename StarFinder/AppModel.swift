import AppKit
import Observation

@MainActor @Observable
final class AppModel {
    let locations : LocationStore = LocationStore()
    let left      : PaneModel     = PaneModel(side: .left)
    let right     : PaneModel     = PaneModel(side: .right)

    var activeSide : PaneSide = .left
    var progress   : CopyProgress?
    var report     : CopyReport?
    var errorText  : String?
    /// Waiting for the person to confirm.
    var pendingTrash : TrashRequest?
    private(set) var isTrashing : Bool = false

    private var copyTask : Task<Void, Never>?
    private var restored : Bool = false

    var isCopying : Bool      { copyTask != nil }
    var active    : PaneModel { pane(activeSide) }

    func pane(_ side: PaneSide) -> PaneModel {
        side == .left ? left : right
    }

    func restore() {
        guard !restored else { return }
        restored = true
        locations.restore()
        for pane in [left, right] {
            guard let path: String = UserDefaults.standard.string(forKey: "pane.\(pane.side.rawValue)") else { continue }
            let url: URL = URL(fileURLWithPath: path, isDirectory: true)
            if locations.isAccessible(url) && FileManager.default.fileExists(atPath: path) { pane.open(url) }
        }
    }

    /// Opens a folder in a pane and asks for access first if needed.
    func open(_ url: URL, in side: PaneSide) {
        activeSide = side
        if locations.isAccessible(url) {
            pane(side).open(url)
        } else if let granted: URL = locations.grant(suggestion: url) {
            pane(side).open(granted)
        }
    }

    func chooseFolder(for side: PaneSide) {
        activeSide = side
        if let url: URL = locations.grant(suggestion: pane(side).folder) { pane(side).open(url) }
    }

    func goUp(_ side: PaneSide) {
        guard let folder: URL = pane(side).folder, folder.path != "/" else { return }
        open(folder.deletingLastPathComponent(), in: side)
    }

    func volumesChanged() {
        locations.refreshVolumes()
        for pane in [left, right] {
            if let folder: URL = pane.folder, !FileManager.default.fileExists(atPath: folder.path) { pane.clear() }
        }
    }

    func newFolder(in side: PaneSide, name: String) {
        let clean: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parent: URL = pane(side).folder, !clean.isEmpty, !clean.contains("/") else { return }
        do {
            try FileManager.default.createDirectory(at: parent.appendingPathComponent(clean, isDirectory: true),
                                                    withIntermediateDirectories: false)
            pane(side).reload()
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - Trash

    /// Only selected items can be trashed, never "everything shown".
    func canTrash(from side: PaneSide) -> Bool {
        let source: PaneModel = pane(side)
        return !isCopying && !isTrashing && !source.loading && !source.selectedItems.isEmpty
    }

    func requestTrash(from side: PaneSide) {
        guard canTrash(from: side) else { return }
        activeSide = side
        let request: TrashRequest = TrashRequest(side: side, items: pane(side).selectedItems)
        if request.urls.contains(where: { (url: URL) -> Bool in Trash.isOnCameraCard(url) }) {
            errorText = "Photos on a camera card (DCIM) can't be moved to the Trash in Star-Finder."
            return
        }
        errorText    = nil
        pendingTrash = request
    }

    func moveToTrash(_ request: TrashRequest) {
        guard !isCopying && !isTrashing else { return }
        isTrashing = true
        report     = nil
        let urls: [URL] = request.urls
        Task { [weak self] in
            let failures: [String] = await Task.detached(priority: .userInitiated) {
                Trash.move(urls)
            }.value
            self?.isTrashing = false
            if !failures.isEmpty {
                self?.errorText = "Not moved to the Trash:\n" + failures.prefix(10).joined(separator: "\n")
            }
            self?.reloadPanes()
        }
    }

    private func reloadPanes() {
        for pane in [left, right] {
            guard let folder: URL = pane.folder else { continue }
            if FileManager.default.fileExists(atPath: folder.path) { pane.reload() } else { pane.clear() }
        }
    }

    // MARK: - Copy

    func canCopy(from side: PaneSide) -> Bool {
        let source: PaneModel = pane(side)
        return !isCopying && !isTrashing && !source.loading && !source.reading && !source.toCopy.isEmpty
            && pane(side.other).folder != nil
    }

    /// Copies from the pane `side` into the folder shown in the other pane.
    func copy(from side: PaneSide, dateFolders: Bool) {
        guard canCopy(from: side), let target: URL = pane(side.other).folder else { return }
        let items: [PhotoShot] = pane(side).toCopy
        let targetPath: String = target.resolvingSymlinksInPath().path
        let samePlace: Bool = items.contains { (shot: PhotoShot) -> Bool in
            shot.primary.deletingLastPathComponent().resolvingSymlinksInPath().path == targetPath
        }
        if samePlace {
            errorText = "Source and destination are the same folder."
            return
        }
        report    = nil
        errorText = nil
        progress  = CopyProgress(fraction: 0, fileName: "")

        copyTask = Task { [weak self] in
            let activity: NSObjectProtocol = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Copying photos")
            defer { ProcessInfo.processInfo.endActivity(activity) }

            let (stream, continuation): (AsyncStream<CopyProgress>, AsyncStream<CopyProgress>.Continuation) =
                AsyncStream<CopyProgress>.makeStream()
            let worker: Task<CopyReport, Never> = Task.detached(priority: .userInitiated) {
                var engine: CopyEngine = CopyEngine(destination: target, dateFolders: dateFolders) { (value: CopyProgress) in
                    continuation.yield(value)
                }
                let result: CopyReport = engine.copy(items)
                continuation.finish()
                return result
            }
            // Ends when the worker has finished the stream, also after Cancel (it cleans up first)
            let updates: Task<Void, Never> = Task { @MainActor [weak self] in
                for await value: CopyProgress in stream { self?.progress = value }
            }
            let result: CopyReport = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            await updates.value
            self?.report   = result
            self?.progress = nil
            self?.copyTask = nil
            self?.pane(side.other).reload()
        }
    }

    func cancelCopy() {
        copyTask?.cancel()
    }
}

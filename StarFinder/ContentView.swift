import AppKit
import SwiftUI

struct ContentView: View {
    @State private var model         : AppModel = AppModel()
    @State private var showInspector : Bool = false
    @AppStorage("dateFolders") private var dateFolders : Bool = false

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 280)
        } detail: {
            VStack(spacing: 0) {
                HSplitView {
                    PaneView(model: model, pane: model.left, dateFolders: dateFolders)
                    PaneView(model: model, pane: model.right, dateFolders: dateFolders)
                }
                Divider()
                CopyBar(model: model, dateFolders: $dateFolders)
            }
            .toolbar {
                Button("Info", systemImage: "info.circle") { showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: .command)
            }
            .inspector(isPresented: $showInspector) {
                InspectorView(shot: model.active.focusedShot)
                    .inspectorColumnWidth(min: 240, ideal: 300, max: 480)
            }
        }
        .onAppear { model.restore() }
        .alert("Move to Trash?", isPresented: trashAsked, presenting: model.pendingTrash) { (request: TrashRequest) in
            Button("Move to Trash", role: .destructive) { model.moveToTrash(request) }
            Button("Cancel", role: .cancel) {}
        } message: { (request: TrashRequest) in
            Text(trashMessage(request))
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { (_: Notification) in
            model.volumesChanged()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { (_: Notification) in
            model.volumesChanged()
        }
    }

    private var trashAsked: Binding<Bool> {
        Binding<Bool>(get: { () -> Bool in model.pendingTrash != nil },
                      set: { (shown: Bool) in if !shown { model.pendingTrash = nil } })
    }

    private func trashMessage(_ request: TrashRequest) -> String {
        let folder: String = model.pane(request.side).folder?.path ?? ""
        var lines: [String] = []
        if request.shotCount > 0 {
            let files: Int = request.urls.count - request.folderCount
            lines.append("Photos: \(request.shotCount) (\(files) files, including RAW, JPEG and XMP)")
        }
        if request.folderCount > 0 {
            lines.append("Folders: \(request.folderCount), with everything inside, also files that are not shown")
        }
        lines.append("From: \(folder)")
        if let first: URL = request.urls.first, Trash.isExternal(first) {
            lines.append("This is an external or removable drive.")
        }
        return lines.joined(separator: "\n")
    }
}

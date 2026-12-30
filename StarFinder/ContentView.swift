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
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { (_: Notification) in
            model.volumesChanged()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { (_: Notification) in
            model.volumesChanged()
        }
    }
}

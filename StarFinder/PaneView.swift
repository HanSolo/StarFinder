import AppKit
import SwiftUI
import UniformTypeIdentifiers

nonisolated private let dragPrefix: String = "starfinder-pane:"

struct PaneView: View {
    let model       : AppModel
    @Bindable var pane : PaneModel
    let dateFolders : Bool

    @State private var askName    : Bool = false
    @State private var folderName : String = ""
    @State private var targeted   : Bool = false
    @FocusState private var gridFocused: Bool

    init(model: AppModel, pane: PaneModel, dateFolders: Bool) {
        self.model       = model
        self.pane        = pane
        self.dateFolders = dateFolders
    }

    private var isActive: Bool { model.activeSide == pane.side }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [UTType.plainText], isTargeted: $targeted) { (providers: [NSItemProvider]) -> Bool in
                    drop(providers)
                }
            Divider()
            footer
        }
        .frame(minWidth: 320)
        .border(targeted ? Color.accentColor : Color.clear, width: 2)
        .onChange(of: pane.selection) { (_: Set<URL>, new: Set<URL>) in
            if !new.isEmpty { model.activeSide = pane.side }
        }
        .alert("New Folder", isPresented: $askName) {
            TextField("Name", text: $folderName).autocorrectionDisabled()
            Button("Create") { model.newFolder(in: pane.side, name: folderName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Header and footer

    private var header: some View {
        HStack(spacing: 6) {
            Button("Back", systemImage: "chevron.left") { pane.goBack() }
                .disabled(!pane.canGoBack)
            Button("Forward", systemImage: "chevron.right") { pane.goForward() }
                .disabled(!pane.canGoForward)
            Button("Enclosing Folder", systemImage: "arrow.up") { model.goUp(pane.side) }
                .disabled(pane.folder == nil)
            Text(pane.folder.map { (url: URL) -> String in FileManager.default.displayName(atPath: url.path) } ?? "No folder")
                .font(.headline)
                .lineLimit(1)
                .help(pane.folder?.path ?? "")
            Spacer()
            Button("Choose Folder", systemImage: "folder") { model.chooseFolder(for: pane.side) }
            Button("New Folder", systemImage: "folder.badge.plus") {
                folderName = ""
                askName = true
            }
            .disabled(pane.folder == nil)
            Button("Reload", systemImage: "arrow.clockwise") { pane.reload() }
                .disabled(pane.folder == nil)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(6)
        .background(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { model.activeSide = pane.side }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Picker("Stars", selection: $pane.minStars) {
                Text("All").tag(0)
                Text("Rated").tag(1)
                ForEach(2..<6, id: \.self) { (stars: Int) in
                    Text("\(stars) ★+").tag(stars)
                }
            }
            .labelsHidden()
            .fixedSize()
            Picker("View", selection: $pane.gridMode) {
                Image(systemName: "list.bullet").tag(false)
                Image(systemName: "square.grid.2x2").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
            Toggle("Subfolders", isOn: $pane.recursive)
                .onChange(of: pane.recursive) { pane.reload() }
            Spacer()
            if pane.reading { ProgressView().controlSize(.small) }
            Text("\(pane.visibleShots.count) photos").foregroundStyle(.secondary)
        }
        .padding(6)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if pane.folder == nil {
            ContentUnavailableView {
                Label("No folder", systemImage: "folder")
            } description: {
                Text("Pick a drive in the sidebar or choose a folder.")
            } actions: {
                Button("Choose Folder…") { model.chooseFolder(for: pane.side) }
            }
        } else if let error: String = pane.errorText {
            Text(error).foregroundStyle(.red).padding()
        } else if pane.loading {
            ProgressView("Reading folder…")
        } else if pane.gridMode {
            grid
        } else {
            list
        }
    }

    private var list: some View {
        Table(of: PaneItem.self, selection: $pane.selection) {
            TableColumn("Name") { (item: PaneItem) in
                Label(item.name, systemImage: item.shot == nil ? "folder.fill" : "photo")
                    .lineLimit(1)
            }
            .width(min: 120, ideal: 180)
            TableColumn("Stars") { (item: PaneItem) in
                Text(String(repeating: "★", count: item.shot?.rating ?? 0))
                    .foregroundStyle(.orange)
            }
            .width(70)
            TableColumn("Type") { (item: PaneItem) in
                Text(item.shot?.badge ?? "")
            }
            .width(min: 40, ideal: 70)
            TableColumn("Date") { (item: PaneItem) in
                Text(item.shot.map { (shot: PhotoShot) -> String in shot.sortDate.formatted(date: .numeric, time: .standard) } ?? "")
            }
            .width(min: 90, ideal: 140)
            TableColumn("Size") { (item: PaneItem) in
                Text(item.shot.map { (shot: PhotoShot) -> String in shot.size.formatted(.byteCount(style: .file)) } ?? "")
            }
            .width(min: 50, ideal: 70)
        } rows: {
            ForEach(pane.items) { (item: PaneItem) in
                TableRow(item)
                    .itemProvider { () -> NSItemProvider? in dragProvider(for: item) }
            }
        }
        .contextMenu(forSelectionType: URL.self) { (ids: Set<URL>) in
            Button("Copy to Other Pane") {
                pane.selection = ids
                model.copy(from: pane.side, dateFolders: dateFolders)
            }
            .disabled(ids.isEmpty)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(Array(ids))
            }
            .disabled(ids.isEmpty)
            Divider()
            Button("Move to Trash", role: .destructive) {
                pane.selection = ids
                model.requestTrash(from: pane.side)
            }
            .disabled(ids.isEmpty)
        } primaryAction: { (ids: Set<URL>) in
            if ids.count == 1, let url: URL = ids.first, pane.folders.contains(url) {
                model.open(url, in: pane.side)
            }
        }
    }

    private var grid: some View {
        let columns: [GridItem] = [GridItem(.adaptive(minimum: 170), spacing: 8)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(pane.items) { (item: PaneItem) in
                    cell(item)
                        .onTapGesture { tap(item) }
                        .onDrag { () -> NSItemProvider in dragProvider(for: item) ?? NSItemProvider() }
                        .contextMenu {
                            Button("Move to Trash", role: .destructive) {
                                if !pane.selection.contains(item.id) { pane.selection = [item.id] }
                                model.requestTrash(from: pane.side)
                            }
                        }
                }
            }
            .padding(8)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($gridFocused)
        .onCommand(#selector(NSResponder.selectAll(_:))) { pane.selectAll() }
        .onExitCommand { pane.selection = [] }
    }

    @ViewBuilder
    private func cell(_ item: PaneItem) -> some View {
        let selected: Bool = pane.selection.contains(item.id)
        if let shot: PhotoShot = item.shot {
            ShotCell(shot: shot, selected: selected, pixels: 440)
        } else {
            VStack(spacing: 4) {
                Image(systemName: "folder.fill").font(.system(size: 48)).foregroundStyle(.tint)
                Text(item.name).font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            .background(selected ? Color.accentColor.opacity(0.3) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
    }

    private func tap(_ item: PaneItem) {
        gridFocused = true
        model.activeSide = pane.side
        if item.shot == nil && NSApp.currentEvent?.clickCount == 2 {
            model.open(item.url, in: pane.side)
        } else {
            pane.click(item, modifiers: NSEvent.modifierFlags)
        }
    }

    // MARK: - Drag and drop

    private func dragProvider(for item: PaneItem) -> NSItemProvider? {
        guard item.shot != nil else { return nil }
        let text: NSString = (dragPrefix + pane.side.rawValue) as NSString
        // Dragging an unselected item drags just that item
        if !pane.selection.contains(item.id) {
            Task { @MainActor in pane.selection = [item.id] }
        }
        return NSItemProvider(object: text)
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider: NSItemProvider = providers.first else { return false }
        let target: PaneSide = pane.side
        let app: AppModel = model
        let byDate: Bool = dateFolders
        _ = provider.loadObject(ofClass: NSString.self) { (object: (any NSItemProviderReading)?, _: (any Error)?) in
            guard let text: String = (object as? NSString) as String?, text == dragPrefix + target.other.rawValue else { return }
            Task { @MainActor in app.copy(from: target.other, dateFolders: byDate) }
        }
        return true
    }
}

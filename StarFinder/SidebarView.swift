import SwiftUI

struct SidebarView: View {
    let model: AppModel

    var body: some View {
        List {
            Section("Drives") {
                ForEach(model.locations.volumes, id: \.self) { (url: URL) in
                    row(url, symbol: "externaldrive")
                }
            }
            Section("Folders") {
                ForEach(model.locations.roots, id: \.self) { (url: URL) in
                    row(url, symbol: "folder")
                        .contextMenu {
                            Button("Remove from Sidebar") { model.locations.remove(url) }
                                .disabled(model.isCopying)
                        }
                }
                Button("Add Folder…", systemImage: "plus") { model.chooseFolder(for: model.activeSide) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func row(_ url: URL, symbol: String) -> some View {
        let name: String = FileManager.default.displayName(atPath: url.path)
        return Button {
            model.open(url, in: model.activeSide)
        } label: {
            Label(name, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

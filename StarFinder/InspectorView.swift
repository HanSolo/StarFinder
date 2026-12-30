import SwiftUI

struct InspectorView: View {
    let shot: PhotoShot?

    @State private var details : PhotoDetails = PhotoDetails()
    @State private var search  : String = ""

    init(shot: PhotoShot?) {
        self.shot = shot
    }

    var body: some View {
        Group {
            if let current: PhotoShot = shot {
                list(current)
            } else {
                Text("Select a photo").foregroundStyle(.secondary)
            }
        }
        .task(id: shot) {
            details = PhotoDetails()
            guard let current: PhotoShot = shot else { return }
            let loaded: PhotoDetails = await Task.detached(priority: .userInitiated) {
                PhotoMetadata.details(of: current)
            }.value
            if !Task.isCancelled { details = loaded }
        }
    }

    private var matches: [MetadataEntry] {
        if search.isEmpty { return details.all }
        return details.all.filter { (entry: MetadataEntry) -> Bool in
            entry.key.localizedCaseInsensitiveContains(search)
                || entry.value.localizedCaseInsensitiveContains(search)
                || entry.group.localizedCaseInsensitiveContains(search)
        }
    }

    private var groups: [String] {
        var seen: [String] = []
        for entry in matches where !seen.contains(entry.group) { seen.append(entry.group) }
        return seen
    }

    private func list(_ current: PhotoShot) -> some View {
        VStack(spacing: 0) {
            TextField("Search all properties", text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .padding(8)
            List {
                Section(current.primary.lastPathComponent) {
                    ForEach(details.summary) { (entry: MetadataEntry) in row(entry) }
                }
                ForEach(groups, id: \.self) { (group: String) in
                    Section(group) {
                        ForEach(matches.filter { (entry: MetadataEntry) -> Bool in entry.group == group }) { (entry: MetadataEntry) in
                            row(entry)
                        }
                    }
                }
            }
        }
    }

    private func row(_ entry: MetadataEntry) -> some View {
        LabeledContent(entry.key) {
            Text(entry.value).textSelection(.enabled)
        }
        .font(.caption)
    }
}

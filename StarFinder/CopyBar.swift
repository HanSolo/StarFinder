import AppKit
import SwiftUI

struct CopyBar: View {
    let model: AppModel
    @Binding var dateFolders: Bool

    private static let f5: KeyEquivalent = KeyEquivalent(Character(UnicodeScalar(UInt16(NSF5FunctionKey))!))

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error: String = model.errorText {
                Text(error).foregroundStyle(.red)
            }
            if let report: CopyReport = model.report {
                ReportView(report: report) { model.report = nil }
            }
            if let progress: CopyProgress = model.progress {
                HStack {
                    ProgressView(value: progress.fraction) {
                        Text("Copying and verifying \(progress.fileName)").lineLimit(1)
                    }
                    Button("Cancel") { model.cancelCopy() }
                }
            } else {
                controls
            }
        }
        .padding(10)
    }

    private var controls: some View {
        let side: PaneSide = model.activeSide
        let pane: PaneModel = model.active
        let count: Int = pane.toCopy.count
        let what: String = pane.selection.isEmpty ? "All \(count) Shown" : "\(count) Selected"
        let title: String = side == .left ? "Copy \(what)  →" : "←  Copy \(what)"
        return HStack(spacing: 12) {
            Toggle("Subfolders by date", isOn: $dateFolders)
            Spacer()
            Button(title) { model.copy(from: side, dateFolders: dateFolders) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(CopyBar.f5, modifiers: [])
                .disabled(!model.canCopy(from: side))
                .help("F5")
            Spacer()
            Button("Move to Trash", systemImage: "trash") { model.requestTrash(from: side) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!model.canTrash(from: side))
                .help("Command-Delete")
        }
    }
}

private struct ReportView: View {
    let report: CopyReport
    let onClose: () -> Void

    private var ok: Bool { report.failures.isEmpty && !report.cancelled }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? Color.green : Color.orange)
                Text(summary).bold()
                Spacer()
                Button("Close", action: onClose)
            }
            if !report.failures.isEmpty {
                ScrollView {
                    Text(report.failures.joined(separator: "\n"))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
            }
        }
    }

    private var summary: String {
        var text: String = "\(report.copied) files copied and verified"
        if report.alreadyThere > 0 { text += ", \(report.alreadyThere) already there" }
        if !report.failures.isEmpty { text += ", \(report.failures.count) problems" }
        if report.cancelled { text += " (cancelled, not complete)" }
        return text
    }
}

#if os(macOS)
import AppKit
import OmanCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings › General › Data: a backup file to keep or to take to another Mac (board 11).
struct DataBackupSection: View {
    let model: SettingsViewModel

    @State private var isExporting = false
    @State private var importing: ImportingBackup?
    @State private var done: String?
    @State private var problem: String?

    var body: some View {
        Section("Data") {
            LabeledContent {
                Button("Export…") {
                    done = nil
                    problem = nil
                    isExporting = true
                }
            } label: {
                Text("Export Data")
                Text("Saves what you choose into one file, for a backup or another Mac.")
            }
            LabeledContent {
                Button("Import…") { chooseFile() }
            } label: {
                Text("Import Data")
                Text("Adds what a file holds and this Mac doesn't have.")
            }
            if let done {
                Label(done, systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let problem {
                SettingsError(text: problem)
            }
        }
        .sheet(isPresented: $isExporting) {
            ExportDataSheet(model: model) { outcome in
                isExporting = false
                switch outcome {
                case .saved(let url): done = "Saved \(url.lastPathComponent)."
                case .failed(let text): problem = text
                case .cancelled: break
                }
            }
        }
        .sheet(item: $importing) { file in
            ImportDataSheet(model: model, file: file) { outcome in
                importing = nil
                switch outcome {
                case .imported(let text): done = text
                case .failed(let text): problem = text
                case .cancelled: break
                }
            }
        }
    }

    /// What Export Data… writes and Import Data… opens. OmanAI declares no type for its extension, so the Mac gives a
    /// backup file a type that is only data, and the open panel greyed the file out while this was a type said to be
    /// JSON.
    static var fileType: UTType {
        UTType(filenameExtension: DataBackup.fileExtension) ?? .data
    }

    private func chooseFile() {
        done = nil
        problem = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.fileType, .json]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an OmanAI backup file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let data = try Data(contentsOf: url)
                let info = try await model.readBackup(data)
                importing = ImportingBackup(name: url.lastPathComponent, data: data, info: info)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

struct ImportingBackup: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
    let info: BackupFileInfo
}

/// One checkbox row of either sheet: the part, then what it holds.
private struct BackupPartRow: View {
    let part: BackupPart
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack {
                Text(part.title)
                Spacer(minLength: 12)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 4)
    }
}

private struct ExportDataSheet: View {
    enum Outcome {
        case saved(URL)
        case failed(String)
        case cancelled
    }

    let model: SettingsViewModel
    let finish: (Outcome) -> Void

    @State private var chosen = Set(BackupPart.allCases.filter(\.isExportedByDefault))
    @State private var summary: [BackupPart: String] = [:]
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Export Data").font(.headline)
                Text("Pick what goes into the file. Any Mac with OmanAI can import it.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(BackupPart.allCases) { part in
                    BackupPartRow(part: part, detail: summary[part] ?? "", isOn: binding(part))
                    if part != BackupPart.allCases.last { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            Label("Your API key never goes in. It stays in this Mac's Keychain.", systemImage: "key")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { finish(.cancelled) }
                    .keyboardShortcut(.cancelAction)
                Button("Export…") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty || isWorking)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { summary = model.backupSummary() }
    }

    private func binding(_ part: BackupPart) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(part) },
            set: { isOn in
                if isOn { chosen.insert(part) } else { chosen.remove(part) }
            }
        )
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [DataBackupSection.fileType]
        panel.nameFieldStringValue = DataBackup.fileName(at: Date())
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isWorking = true
        let parts = chosen
        Task {
            do {
                let data = try await model.exportBackup(parts, device: Host.current().localizedName)
                try data.write(to: url, options: .atomic)
                finish(.saved(url))
            } catch {
                finish(.failed("OmanAI couldn't save the file: \(error.localizedDescription)"))
            }
        }
    }
}

private struct ImportDataSheet: View {
    enum Outcome {
        case imported(String)
        case failed(String)
        case cancelled
    }

    let model: SettingsViewModel
    let file: ImportingBackup
    let finish: (Outcome) -> Void

    @State private var chosen: Set<BackupPart> = []
    @State private var isWorking = false

    private var parts: [BackupPart] {
        BackupPart.allCases.filter { file.info.counts[$0] != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Import Data").font(.headline)
                Text(origin).foregroundStyle(.secondary)
            }
            if parts.isEmpty {
                Text("This file holds nothing to import.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(parts) { part in
                        BackupPartRow(part: part, detail: detail(part), isOn: binding(part))
                        if part != parts.last { Divider() }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
            }
            Label("What's already here is skipped, and nothing here is deleted.", systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { finish(.cancelled) }
                    .keyboardShortcut(.cancelAction)
                Button("Import") { run() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty || isWorking)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            // Settings would replace this Mac's, so they wait to be ticked; the rest is ticked when it adds something.
            chosen = Set(parts.filter { $0 != .settings && (file.info.counts[$0]?.new ?? 0) > 0 })
        }
    }

    private var origin: String {
        let date = file.info.createdAt.formatted(.dateTime.day().month(.wide))
        if let device = file.info.device, !device.isEmpty {
            return "\(file.name), made on \(device) on \(date)."
        }
        return "\(file.name), made on \(date)."
    }

    private func detail(_ part: BackupPart) -> String {
        guard let count = file.info.counts[part] else { return "" }
        if part == .settings { return "Would replace yours" }
        return "\(count.total.formatted()), \(count.new.formatted()) new"
    }

    private func binding(_ part: BackupPart) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(part) },
            set: { isOn in
                if isOn { chosen.insert(part) } else { chosen.remove(part) }
            }
        )
    }

    private func run() {
        isWorking = true
        let parts = chosen
        Task {
            do {
                let counts = try await model.importBackup(file.data, parts: parts)
                finish(.imported(Self.report(counts)))
            } catch {
                finish(.failed("OmanAI couldn't import the file: \(error.localizedDescription)"))
            }
        }
    }

    private static func noun(_ part: BackupPart, _ count: Int) -> String {
        let one = count == 1
        switch part {
        case .settings: return "settings"
        case .styles: return one ? "style" : "styles"
        case .actions: return one ? "action" : "actions"
        case .dictations: return one ? "dictation" : "dictations"
        case .meetings: return one ? "meeting" : "meetings"
        case .chats: return one ? "chat" : "chats"
        case .pictures: return one ? "screen picture" : "screen pictures"
        case .spending: return one ? "spending entry" : "spending entries"
        }
    }

    /// "Imported 32 dictations and 5 meetings." Settings count as one line.
    static func report(_ counts: [BackupPart: BackupCount]) -> String {
        var added: [String] = []
        for part in BackupPart.allCases {
            guard let count = counts[part] else { continue }
            if part == .settings {
                if count.new > 0 { added.append("your settings") }
            } else if count.new > 0 {
                added.append("\(count.new.formatted()) \(noun(part, count.new))")
            }
        }
        guard !added.isEmpty else { return "Nothing was new: this Mac already had all of it." }
        let list = added.count == 1
            ? added[0]
            : added.dropLast().joined(separator: ", ") + " and " + (added.last ?? "")
        return "Imported \(list)."
    }
}
#endif

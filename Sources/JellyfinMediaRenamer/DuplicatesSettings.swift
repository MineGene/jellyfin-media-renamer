import RenamerCore
import SwiftUI

/// Settings > Duplicates: how the best copy is picked and what happens to the others.
struct DuplicatesSettings: View {
    @Environment(Library.self) private var library
    @AppStorage(CopyPreferences.key) private var saved = Data()
    @State private var choosingFolder = false

    var body: some View {
        let preferences = Binding {
            CopyPreferences(saved: saved)
        } set: {
            saved = (try? JSONEncoder().encode($0)) ?? Data()
        }
        Form {
            Section {
                ForEach(preferences.rules) { $entry in
                    Toggle(entry.rule.title, isOn: $entry.enabled)
                        .toggleStyle(.checkbox)
                }
                .onMove { preferences.wrappedValue.rules.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("Keep the Best Copy")
            } footer: {
                Text("Drag to reorder. The first rule that tells copies apart decides.")
                    .foregroundStyle(.secondary)
            }
            Section("Device Limits") {
                Picker("Maximum resolution", selection: preferences.maxHeight) {
                    Text("No Limit").tag(Int?.none)
                    ForEach([2160, 1080, 720], id: \.self) { height in
                        Text(verbatim: "\(height)p").tag(Int?.some(height))
                    }
                }
                Toggle("Avoid HEVC and AV1", isOn: preferences.avoidModernCodecs)
                Toggle("Avoid HDR", isOn: preferences.avoidHDR)
            }
            Section {
                Picker("Losing copies", selection: preferences.losers) {
                    Text("Leave in Place").tag(CopyPreferences.Losers.leave)
                    Text("Move to Folder").tag(CopyPreferences.Losers.moveToFolder)
                    Text("Move to Trash").tag(CopyPreferences.Losers.trash)
                }
                .pickerStyle(.radioGroup)
                if preferences.wrappedValue.losers == .moveToFolder {
                    LabeledContent("Folder") {
                        HStack {
                            Text(library.folders[.duplicates]?.lastPathComponent ?? "Not set")
                                .foregroundStyle(.secondary)
                            Button("Choose…") { choosingFolder = true }
                        }
                    }
                }
            } footer: {
                Text("Happens when you apply. Nothing is ever deleted.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) {
            if case .success(let url) = $0 { library.set(.duplicates, to: url) }
        }
    }
}

extension CopyPreferences {
    static let key = "duplicates"

    /// The saved settings, or the defaults.
    init(saved: Data) {
        self = (try? JSONDecoder().decode(Self.self, from: saved)) ?? Self()
    }
}

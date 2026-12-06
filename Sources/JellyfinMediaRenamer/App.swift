import SwiftUI

@main
struct JellyfinMediaRenamerApp: App {
    @State private var spike = SandboxSpike()

    var body: some Scene {
        Window("Jellyfin Media Renamer", id: "main") {
            MainView()
                .environment(spike)
        }
        .defaultSize(width: 900, height: 600)

        Window("Activity Log", id: "log") {
            LogView()
                .environment(spike)
        }
        .defaultSize(width: 640, height: 400)
        .keyboardShortcut("l", modifiers: [.command, .option])

        Settings {
            SettingsView()
                .environment(spike)
        }
    }
}

/// Settings > Library: where movies and shows are filed.
struct SettingsView: View {
    @Environment(SandboxSpike.self) private var spike
    @State private var choosing = LibraryFolder.movies
    @State private var showingPicker = false

    var body: some View {
        Form {
            Section {
                ForEach(LibraryFolder.allCases) { folder in
                    LabeledContent(folder.rawValue) {
                        HStack {
                            if let url = spike.folders[folder] {
                                Label(url.lastPathComponent, systemImage: "folder")
                                    .help(url.path)
                            } else {
                                Text("Not set")
                                    .foregroundStyle(.secondary)
                            }
                            Button("Choose…") {
                                choosing = folder
                                showingPicker = true
                            }
                        }
                    }
                }
            } header: {
                Text("Library Folders")
            } footer: {
                Text("Renamed files move into these folders.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.folder]) {
            if case .success(let url) = $0 { spike.set(choosing, to: url) }
        }
    }
}

/// Window > Activity Log: what the app did this session.
struct LogView: View {
    @Environment(SandboxSpike.self) private var spike

    var body: some View {
        if spike.log.isEmpty {
            ContentUnavailableView("No Activity", systemImage: "list.bullet.rectangle")
        } else {
            ScrollView {
                Text(spike.log.joined(separator: "\n"))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
    }
}

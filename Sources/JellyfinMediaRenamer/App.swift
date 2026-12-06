import RenamerCore
import SwiftUI

@main
struct JellyfinMediaRenamerApp: App {
    var body: some Scene {
        Window("Jellyfin Media Renamer", id: "main") {
            ContentView()
        }
        Settings {
            Text("Settings")
                .padding()
        }
    }
}

struct ContentView: View {
    @State private var spike = SandboxSpike()
    @State private var choosingLibrary = false
    @State private var choosingFiles = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Library folder") {
                HStack {
                    Text(spike.library?.path ?? "None")
                        .foregroundStyle(.secondary)
                    Button("Choose…") { choosingLibrary = true }
                }
            }
            .fileImporter(isPresented: $choosingLibrary, allowedContentTypes: [.folder]) {
                if case .success(let url) = $0 { spike.setLibrary(url) }
            }

            GroupBox {
                if spike.dropped.isEmpty {
                    ContentUnavailableView(
                        "Drop files or a folder",
                        systemImage: "film.stack",
                        description: Text("Videos and their subtitles move into the library.")
                    )
                } else {
                    List(spike.dropped, id: \.self) { Text($0.path) }
                }
            }
            .frame(maxHeight: .infinity)
            .dropDestination(for: URL.self) { urls, _ in
                spike.add(urls)
                return true
            }

            HStack {
                Button("Add Files…") { choosingFiles = true }
                Button("Clear") { spike.clear() }
                    .disabled(spike.dropped.isEmpty)
                Spacer()
                Button("Move Back") { spike.undo() }
                    .disabled(!spike.canUndo)
                Button("Move into Library") { spike.moveIntoLibrary() }
                    .disabled(spike.dropped.isEmpty || spike.library == nil)
                    .keyboardShortcut(.defaultAction)
            }
            .fileImporter(
                isPresented: $choosingFiles, allowedContentTypes: [.folder, .item],
                allowsMultipleSelection: true
            ) {
                if case .success(let urls) = $0 { spike.add(urls) }
            }

            GroupBox("Log") {
                ScrollView {
                    Text(spike.log.joined(separator: "\n"))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 140)
            }
        }
        .padding()
        .frame(minWidth: 720, minHeight: 520)
    }
}

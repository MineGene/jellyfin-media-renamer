import SwiftUI

/// The whole window is the drop target; actions live in the toolbar.
struct MainView: View {
    @Environment(SandboxSpike.self) private var spike
    @State private var choosingFiles = false
    @State private var dropTargeted = false

    var body: some View {
        content
            .frame(minWidth: 560, maxWidth: .infinity, minHeight: 360, maxHeight: .infinity)
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(.tint, lineWidth: 3)
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                spike.add(urls)
                return true
            } isTargeted: {
                dropTargeted = $0
            }
            .fileImporter(
                isPresented: $choosingFiles, allowedContentTypes: [.folder, .item],
                allowsMultipleSelection: true
            ) {
                if case .success(let urls) = $0 { spike.add(urls) }
            }
            .toolbar { toolbar }
    }

    @ViewBuilder private var content: some View {
        if spike.folders[.shows] == nil {
            ContentUnavailableView {
                Label("Choose Library Folders", systemImage: "folder.badge.gearshape")
            } description: {
                Text("Set your Movies and Shows folders in Settings.")
            } actions: {
                SettingsLink { Text("Open Settings…") }
            }
        } else if spike.dropped.isEmpty {
            ContentUnavailableView {
                Label("Drop Files or a Folder", systemImage: "film.stack")
            } description: {
                Text("Videos and their subtitles move into your library.")
            } actions: {
                Button("Add Files…") { choosingFiles = true }
            }
        } else {
            List(spike.dropped, id: \.self) { url in
                Label(url.lastPathComponent, systemImage: "film")
                    .help(url.path)
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button("Add Files…", systemImage: "plus") { choosingFiles = true }
            Button("Clear", systemImage: "xmark.circle") { spike.clear() }
                .disabled(spike.dropped.isEmpty)
            Button("Move Back", systemImage: "arrow.uturn.backward") { spike.undo() }
                .disabled(!spike.canUndo)
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Move into Library") { spike.moveIntoLibrary() }
                .disabled(spike.dropped.isEmpty || spike.folders[.shows] == nil)
                .keyboardShortcut(.defaultAction)
        }
    }
}

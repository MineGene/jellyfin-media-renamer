import RenamerCore
import SwiftUI

/// The whole window is the drop target; actions live in the toolbar.
struct MainView: View {
    @Environment(SandboxSpike.self) private var spike
    @State private var list = MediaList()
    @State private var selection = Set<MediaItem.ID>()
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
                add(urls)
                return true
            } isTargeted: {
                dropTargeted = $0
            }
            .fileImporter(
                isPresented: $choosingFiles, allowedContentTypes: [.folder, .item],
                allowsMultipleSelection: true
            ) {
                if case .success(let urls) = $0 { add(urls) }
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
        } else if list.isEmpty && list.scanning == 0 {
            ContentUnavailableView {
                Label("Drop Files or a Folder", systemImage: "film.stack")
            } description: {
                Text("Videos and their subtitles move into your library.")
            } actions: {
                Button("Add Files…") { choosingFiles = true }
            }
        } else {
            table
                .overlay {
                    if list.scanning > 0 && list.rows.isEmpty {
                        ProgressView("Listing Files…")
                    } else if list.rows.isEmpty {
                        ContentUnavailableView(
                            "No Changes Needed", systemImage: "checkmark.circle",
                            description: Text("Every file is already named for Jellyfin."))
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
        }
    }

    private var table: some View {
        Table(list.rows, selection: $selection, sortOrder: $list.sortOrder) {
            TableColumn("Current Name", value: \.name, comparator: .localizedStandard) { item in
                Text(item.name).help(item.video.path)
            }
            TableColumn("Detected", value: \.detected, comparator: .localizedStandard) { item in
                Text(item.detected)
            }
            TableColumn("Subtitles", value: \.subtitleCount) { item in
                Text(item.subtitles.count, format: .number)
                    .help(item.subtitles.map(\.lastPathComponent).joined(separator: "\n"))
            }
            .width(min: 60, ideal: 70, max: 90)
            TableColumn("New Name") { _ in
                Text("Not matched yet").foregroundStyle(.secondary)
            }
        }
        .onDeleteCommand {
            list.remove(selection)
            selection.removeAll()
        }
    }

    private var statusBar: some View {
        HStack {
            Text("\(list.rows.count) to rename, \(list.unchanged.count) No change (hidden)")
            if !selection.isEmpty {
                Text("· \(selection.count) selected")
            }
            Spacer()
            if list.scanning > 0 {
                ProgressView().controlSize(.small)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func add(_ urls: [URL]) {
        list.add(urls, movies: spike.folders[.movies], shows: spike.folders[.shows]) {
            spike.note($0)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button("Add Files…", systemImage: "plus") { choosingFiles = true }
                .help("Add files or folders")
            Button("Clear", systemImage: "xmark.circle") {
                list.clear()
                selection.removeAll()
            }
            .help("Remove all files from the list")
            .disabled(list.isEmpty)
        }
    }
}

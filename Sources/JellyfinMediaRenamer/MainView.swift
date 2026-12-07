import RenamerCore
import SwiftUI

/// The whole window is the drop target; actions live in the toolbar.
struct MainView: View {
    @Environment(SandboxSpike.self) private var spike
    @State private var list = MediaList(client: Fixture.current?.client)
    @State private var selection = Set<MediaItem.ID>()
    @State private var choosingFiles = false
    @State private var dropTargeted = false
    @State private var query = ""
    @State private var fixing = false
    @State private var autosize: Any?
    /// Hidden, reordered and resized columns, kept across launches.
    @AppStorage("tableColumns") private var savedColumns = Data()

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
            .inspector(isPresented: $fixing) {
                FixMatchView(
                    list: list, selection: selection, movies: spike.folders[.movies],
                    shows: spike.folders[.shows]
                )
                .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("fixMatch")
            }
            .toolbar { toolbar }
            .onAppear {
                if let fixture = Fixture.current {
                    add([fixture.downloads])
                }
                autosize = ColumnAutosize.install { [list] title in
                    MainView.contentWidth(of: title, in: list)
                }
            }
            .onDisappear { ColumnAutosize.remove(autosize) }
            .onReceive(NotificationCenter.default.publisher(for: .tmdbTokenChanged)) { _ in
                list.tokenChanged(movies: spike.folders[.movies], shows: spike.folders[.shows])
            }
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
            let rows = list.rows(matching: query)
            table(rows)
                .overlay {
                    if list.scanning > 0 && list.rows.isEmpty {
                        ProgressView("Listing Files…")
                    } else if list.rows.isEmpty {
                        ContentUnavailableView(
                            "No Changes Needed", systemImage: "checkmark.circle",
                            description: Text("Every file is already named for Jellyfin."))
                    } else if rows.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { statusBar(shown: rows.count) }
                .searchable(text: $query, placement: .toolbar)
        }
    }

    /// Full-width style so the last column reaches the window edge, like Activity Monitor.
    private func table(_ rows: [Row]) -> some View {
        Table(
            rows, selection: $selection, sortOrder: $list.sortOrder, columnCustomization: columns
        ) {
            TableColumn("Current Name", value: \.name, comparator: .localizedStandard) { row in
                Text(row.name).help(row.item.video.path)
            }
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)
            TableColumn("Detected", value: \.detected, comparator: .localizedStandard) { row in
                Text(row.detected)
            }
            .customizationID("detected")
            TableColumn("Subtitles", value: \.subtitleCount) { row in
                Text(row.subtitleCount, format: .number)
                    .help(row.item.subtitles.map(\.lastPathComponent).joined(separator: "\n"))
            }
            .width(min: 60, ideal: 70, max: 90)
            .customizationID("subtitles")
            TableColumn("New Name", value: \.newName, comparator: .localizedStandard) { row in
                newName(row)
            }
            .customizationID("newName")
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: true))
        .accessibilityIdentifier("mediaTable")
        .contextMenu(forSelectionType: Row.ID.self) { ids in
            Button("Fix Match…") { fix(ids) }
                .disabled(ids.isEmpty)
            Divider()
            Button("Keep Both as Versions") { list.keepBoth(ids) }
                .disabled(!list.canKeepBoth(ids))
            Button("Keep This One") {
                if let id = ids.first { list.keepOnly(id) }
            }
            .disabled(ids.count != 1 || !isDuplicate(ids.first))
        } primaryAction: { ids in
            fix(ids)
        }
        .onDeleteCommand {
            list.remove(selection)
            selection.removeAll()
        }
    }

    /// Selects the clicked rows and shows the inspector. Presenting while the context menu is
    /// still closing was dropped, so it waits for the next run loop turn.
    private func fix(_ ids: Set<Row.ID>) {
        selection = ids
        Task { @MainActor in fixing = true }
    }

    /// Column layout from AppStorage; the header's context menu shows and hides columns.
    private var columns: Binding<TableColumnCustomization<Row>> {
        Binding {
            (try? JSONDecoder().decode(TableColumnCustomization<Row>.self, from: savedColumns))
                ?? TableColumnCustomization()
        } set: {
            savedColumns = (try? JSONEncoder().encode($0)) ?? Data()
        }
    }

    /// Widest text of a column, for double-click autosize on the header divider.
    private static func contentWidth(of title: String, in list: MediaList) -> CGFloat? {
        let width = ColumnAutosize.textWidth
        let rows = list.rows
        switch title {
        case "Current Name": return rows.map { width($0.name) }.max()
        case "Detected": return rows.map { width($0.detected) }.max()
        case "Subtitles": return rows.map { width(String($0.subtitleCount)) }.max()
        case "New Name":
            // Conflicts show a warning symbol before the name.
            return rows.map { row in
                let text = row.newName.isEmpty ? "Not matched yet" : row.newName
                return width(text) + (list.conflicts[row.id] == nil ? 0 : 22)
            }.max()
        default: return nil
        }
    }

    @ViewBuilder private func newName(_ row: Row) -> some View {
        switch list.matches[row.id] {
        case .matched(let match):
            let folder = match.isEpisode ? LibraryFolder.shows : .movies
            let path = list.plannedPath(row.id) ?? match.path
            if let conflict = list.conflicts[row.id] {
                Label(row.newName, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .help(describe(conflict))
            } else {
                Text(row.newName).help("\(folder.rawValue)/\(path)")
            }
        case .notFound:
            Text("No match found").foregroundStyle(.secondary)
        case .unauthorized:
            Text("Token rejected").foregroundStyle(.secondary)
        case .failed(let reason):
            Text("Lookup failed").foregroundStyle(.secondary).help(reason)
        case nil:
            Text(list.matching > 0 ? "Matching…" : "Not matched yet").foregroundStyle(.secondary)
        }
    }

    private func isDuplicate(_ id: URL?) -> Bool {
        guard let id, case .duplicate = list.conflicts[id] else { return false }
        return true
    }

    private func describe(_ conflict: Collision) -> String {
        switch conflict {
        case .duplicate(let others):
            let names = others.map(\.lastPathComponent).joined(separator: "\n")
            return "Will not be applied. Also the new name of:\n\(names)"
        case .inLibrary(let name):
            return "Will not be applied. Already in the library as:\n\(name)"
        }
    }

    private func statusBar(shown: Int) -> some View {
        HStack {
            if let problem = list.tokenProblem {
                Label(
                    problem == .missing
                        ? "Add your TMDB token in Settings to match files."
                        : "TMDB rejected the token. Check it in Settings.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.primary)
                SettingsLink { Text("Open Settings…") }
                Divider().frame(height: 12)
            }
            Text("\(list.rows.count) to rename, \(list.unchanged.count) No change (hidden)")
                .accessibilityIdentifier("summary")
            if !list.conflicts.isEmpty {
                Text("· \(list.conflicts.count) in conflict")
                    .accessibilityIdentifier("conflicts")
            }
            if shown < list.rows.count {
                Text("· \(shown) shown")
            }
            if !selection.isEmpty {
                Text("· \(selection.count) selected")
            }
            Spacer()
            if list.scanning > 0 || list.matching > 0 {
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
        ToolbarItem {
            Button("Fix Match", systemImage: "sidebar.trailing") { fixing.toggle() }
                .help("Show or hide the match inspector")
        }
    }
}

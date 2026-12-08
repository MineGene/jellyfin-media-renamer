import RenamerCore
import SwiftUI

/// The whole window is the drop target; actions live in the toolbar. With an empty list the
/// window shrinks to a small drop zone and grows again to fit the files dropped in.
struct MainView: View {
    @Environment(Library.self) private var library
    @State private var list = MediaList(client: Fixture.current?.client)
    @State private var selection = Set<MediaItem.ID>()
    @State private var choosingFiles = false
    @State private var dropTargeted = false
    @State private var query = ""
    @State private var fixing = false
    @State private var autosize: Any?
    /// Rows waiting for Apply while the folder access panel is open; nil means all.
    @State private var applying: Set<URL>?
    @State private var accessFolder: URL?
    @State private var askingAccess = false
    @State private var window: NSWindow?
    @Environment(\.undoManager) private var undoManager
    /// Hidden, reordered and resized columns, kept across launches.
    @AppStorage("tableColumns") private var savedColumns = Data()
    @AppStorage(CopyPreferences.key) private var duplicateSettings = Data()

    var body: some View {
        content
            .overlay {
                if dropTargeted && !showsDropZone {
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
            .inspector(isPresented: showsDropZone ? .constant(false) : $fixing) {
                FixMatchView(
                    list: list, selection: selection, movies: library.folders[.movies],
                    shows: library.folders[.shows]
                )
                .inspectorColumnWidth(min: 260, ideal: 320, max: 520)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("fixMatch")
            }
            .toolbar { toolbar }
            .background(
                WindowReader {
                    window = $0
                    fitWindow()
                }
            )
            .onChange(of: list.rows(matching: "").count) { fitWindow() }
            .focusedSceneValue(\.apply, applyAction)
            .onChange(of: list.restored) { selection = list.restored }
            .onChange(of: library.autoLoad) { old, new in
                let added = new.filter { !old.contains($0) }
                if !added.isEmpty { add(added) }
            }
            .onChange(of: duplicateSettings, initial: true) {
                list.preferences = CopyPreferences(saved: duplicateSettings)
            }
            .onAppear {
                list.note = { library.note($0) }
                if !library.autoLoad.isEmpty { add(library.autoLoad) }
                autosize = ColumnAutosize.install { [list] title in
                    MainView.contentWidth(of: title, in: list)
                }
            }
            .onDisappear { ColumnAutosize.remove(autosize) }
            .onReceive(NotificationCenter.default.publisher(for: .tmdbTokenChanged)) { _ in
                list.tokenChanged(movies: library.folders[.movies], shows: library.folders[.shows])
            }
    }

    @ViewBuilder private var content: some View {
        if library.folders[.shows] == nil {
            ContentUnavailableView {
                Label("Choose Library Folders", systemImage: "folder.badge.gearshape")
            } description: {
                Text("Set your Movies and Shows folders in Settings.")
            } actions: {
                SettingsLink { Text("Open Settings…") }
            }
            .frame(width: DropZone.size.width, height: DropZone.size.height)
        } else if showsDropZone {
            DropZone(list: list, targeted: dropTargeted) { choosingFiles = true }
        } else {
            let rows = list.rows(matching: query)
            table(rows)
                .overlay {
                    if rows.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                }
                .frame(minWidth: 640, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { summary }
                .safeAreaInset(edge: .bottom, spacing: 0) { statusBar(shown: rows.count) }
                .searchable(text: $query, placement: .toolbar)
                // Single dropped files: the sandbox needs their folder to find subtitles.
                .fileImporter(
                    isPresented: $askingAccess, allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    for url in (try? result.get()) ?? [] {
                        _ = url.startAccessingSecurityScopedResource()
                    }
                    finishApply()
                } onCancellation: {
                    finishApply()
                }
                .fileDialogDefaultDirectory(accessFolder)
                .fileDialogMessage("Allow access so subtitles next to your videos move with them.")
                .fileDialogConfirmationLabel("Allow")
        }
    }

    /// Nothing listed (set-aside copies don't count): the window is the small drop zone.
    private var showsDropZone: Bool {
        library.folders[.shows] != nil && list.rows(matching: "").isEmpty
    }

    /// The drop zone's size, or the list grown to show every row, up to most of the screen.
    private func fitWindow() {
        let window = window
        guard !showsDropZone else {
            Task { @MainActor in WindowFit.compact(window, to: DropZone.size) }
            return
        }
        let rows = list.rows(matching: "")
        let sections = rows.contains { list.status($0.id).needsAttention } ? 2 : 1
        let height = 28 + 44 + 16 + CGFloat(sections * 32 + rows.count * 24)
        // After the layout switches from the drop zone, so its fixed size no longer applies.
        Task { @MainActor in WindowFit.grow(window, contentHeight: height, minWidth: 900) }
    }

    /// Moves the ticked rows; selection only drives the inspector.
    private var applyAction: ApplyAction {
        ApplyAction(enabled: !list.applicable(nil).isEmpty) { apply(nil) }
    }

    private func ticked(_ id: URL) -> Binding<Bool> {
        Binding {
            list.isTicked(id)
        } set: {
            list.tick([id], $0)
        }
    }

    /// Asks once for the folder of single dropped files, then moves.
    private func apply(_ ids: Set<URL>?) {
        applying = ids
        accessFolder = list.folderNeedingAccess(list.applicable(ids))
        if accessFolder == nil {
            finishApply()
        } else {
            askingAccess = true
        }
    }

    private func finishApply() {
        list.apply(applying, duplicates: library.folders[.duplicates], undoManager: undoManager)
        selection.removeAll()
    }

    /// Needs Attention (only when non-empty) above Ready; set-aside duplicates leave the table.
    /// Full-width style so the last column reaches the window edge, like Activity Monitor.
    private func table(_ rows: [Row]) -> some View {
        let attention = rows.filter { list.status($0.id).needsAttention }
        let ready = rows.filter { list.status($0.id) == .ready }
        return Table(
            of: Row.self, selection: $selection, sortOrder: $list.sortOrder,
            columnCustomization: columns
        ) {
            TableColumn("") { row in
                Toggle("Apply", isOn: ticked(row.id))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(list.status(row.id) != .ready)
                    .accessibilityIdentifier("tick")
            }
            .width(20)
            .customizationID("tick")
            .disabledCustomizationBehavior(.visibility)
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
        } rows: {
            if !attention.isEmpty {
                Section("Needs Attention (\(attention.count))") {
                    ForEach(attention) { TableRow($0) }
                }
            }
            Section {
                ForEach(ready) { TableRow($0) }
            } header: {
                Toggle(sources: ready.map { ticked($0.id) }, isOn: \.self) {
                    Text("Ready (\(ready.count))")
                }
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("tickReady")
            }
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: true))
        .accessibilityIdentifier("mediaTable")
        .contextMenu(forSelectionType: Row.ID.self) { ids in
            Button("Fix Match…") { fix(ids) }
                .disabled(ids.isEmpty)
            Divider()
            Button("Keep Both as Versions") { list.keepBoth(ids) }
                .disabled(!list.canKeepBoth(ids))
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
            // Needs Attention rows show a warning symbol and the reason.
            return rows.map { row in
                if case .attention(let reason) = list.status(row.id) { return width(reason) + 22 }
                return width(row.newName.isEmpty ? "Not matched yet" : row.newName)
            }.max()
        default: return nil
        }
    }

    /// Ready rows show the Jellyfin name (full library path on hover); Needs Attention rows
    /// show why.
    @ViewBuilder private func newName(_ row: Row) -> some View {
        switch (list.status(row.id), list.matches[row.id]) {
        case (.attention(let reason), let outcome):
            let failed = if case .failed(let failure) = outcome { failure } else { row.newName }
            let detail = list.failures[row.id] ?? failed
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .help(detail)
        case (_, .matched(let match)):
            let folder = match.isEpisode ? LibraryFolder.shows : .movies
            Text(row.newName).help("\(folder.rawValue)/\(list.plannedPath(row.id) ?? match.path)")
        default:
            Text(list.matching > 0 ? "Matching…" : "Not matched yet").foregroundStyle(.secondary)
        }
    }

    /// What Apply will do, above the list, like AppCleaner's "10 files were found · 24.8 MB".
    private var summary: some View {
        let ticked = list.applicable(nil)
        let statuses = list.rows.map { list.status($0.id) }
        let attention = statuses.count(where: \.needsAttention)
        return HStack(spacing: 6) {
            if let result = list.result {
                Text(result)
                    .accessibilityIdentifier("result")
                Divider().frame(height: 14)
            }
            Text("\(ticked.count) \(ticked.count == 1 ? "file" : "files") ready")
                .foregroundStyle(.primary)
                .accessibilityIdentifier("summary")
            Text("·")
            Text(ticked.reduce(0) { $0 + $1.size }, format: .byteCount(style: .file))
                .foregroundStyle(.tint)
            if attention > 0 {
                Text("· \(attention) need attention")
                    .accessibilityIdentifier("attention")
            }
            if !list.unchanged.isEmpty {
                Text("· \(list.unchanged.count) already in place")
            }
            Spacer()
        }
        .font(.title3)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// Progress and problems only; hidden when there is nothing to say (docs/UX.md §4).
    @ViewBuilder private func statusBar(shown: Int) -> some View {
        let busy = list.scanning > 0 || list.matching > 0
        let filtered = shown < list.rows(matching: "").count
        if busy || filtered || list.tokenProblem != nil {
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
                }
                if filtered {
                    Text("\(shown) shown")
                }
                Spacer()
                if busy {
                    ProgressView().controlSize(.small)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }

    private func add(_ urls: [URL]) {
        list.add(urls, movies: library.folders[.movies], shows: library.folders[.shows]) {
            library.note($0)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Button("Add Files…", systemImage: "plus") { choosingFiles = true }
                .help("Add files or folders")
        }
        if !showsDropZone {
            listToolbar
        }
    }

    /// Shown once files are listed; the drop zone is too small for more than Add.
    @ToolbarContentBuilder private var listToolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button("Clear", systemImage: "xmark.circle") {
                list.clear()
                selection.removeAll()
            }
            .help("Remove all files from the list")
            .disabled(list.isEmpty)
        }
        ToolbarItem {
            Button("Fix Match", systemImage: "sidebar.trailing") { fixing.toggle() }
                .help("Show or hide the inspector")
        }
        ToolbarItem {
            let action = applyAction
            Button(action.title, action: action.perform)
                .buttonStyle(.borderedProminent)
                .disabled(!action.enabled)
                .help("Move the Ready files into your library (⌘Return)")
                .accessibilityIdentifier("apply")
        }
    }
}

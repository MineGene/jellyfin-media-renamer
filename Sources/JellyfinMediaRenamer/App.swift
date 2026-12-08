import RenamerCore
import Security
import SwiftUI

@main
struct JellyfinMediaRenamerApp: App {
    @State private var library = Library()

    init() {
        // Poster thumbnails are cached in memory only: no disk caches (.claude/CLAUDE.md scope).
        URLCache.shared = URLCache(memoryCapacity: 32 << 20, diskCapacity: 0)
    }

    var body: some Scene {
        Window("Jellyfin Media Renamer", id: "main") {
            MainView()
                .environment(library)
        }
        // The drop zone has a fixed size; the list sets only a minimum (docs/UX.md §1).
        .windowResizability(.contentSize)
        .commands {
            AboutCommand()
            ApplyCommands()
        }

        Window("Activity Log", id: "log") {
            LogView()
                .environment(library)
        }
        .defaultSize(width: 640, height: 400)
        .keyboardShortcut("l", modifiers: [.command, .option])

        Settings {
            SettingsPanes()
                .environment(library)
        }
    }
}

/// App menu > About: the system About panel (name, version, copyright) plus TMDB attribution.
struct AboutCommand: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Jellyfin Media Renamer") {
                NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: Self.credits])
            }
            .accessibilityIdentifier("about")
        }
    }

    static var credits: NSAttributedString {
        let text = NSMutableAttributedString(
            string:
                "This product uses the TMDB API but is not endorsed or certified by TMDB.\n"
                + "themoviedb.org",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.labelColor,
            ])
        let link = (text.string as NSString).range(of: "themoviedb.org")
        text.addAttribute(.link, value: URL(string: "https://www.themoviedb.org")!, range: link)
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let whole = NSRange(location: 0, length: text.length)
        text.addAttribute(.paragraphStyle, value: centred, range: whole)
        return text
    }
}

/// File > Apply All / Apply Selected (⌘Return), for the main window's Apply button.
struct ApplyCommands: Commands {
    @FocusedValue(\.apply) private var apply

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Button(apply?.title ?? "Apply All") { apply?.perform() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(apply?.enabled != true)
        }
    }
}

struct ApplyAction {
    var title: String
    var enabled: Bool
    var perform: @MainActor () -> Void
}

extension FocusedValues {
    @Entry var apply: ApplyAction?
}

/// Settings panes in a toolbar; opens on the pane used last.
struct SettingsPanes: View {
    @AppStorage("settingsPane") private var pane = "general"

    var body: some View {
        TabView(selection: $pane) {
            Tab("General", systemImage: "gearshape", value: "general") { SettingsView() }
            Tab("TMDB", systemImage: "key", value: "tmdb") {
                Form { TokenSection() }.formStyle(.grouped).frame(width: 520)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Tab("Duplicates", systemImage: "square.on.square", value: "duplicates") {
                DuplicatesSettings()
            }
        }
    }
}

/// Settings > General: the library folders and the folders listed at launch.
struct SettingsView: View {
    @Environment(Library.self) private var library
    /// The folder being chosen; nil means a new auto-load folder.
    @State private var choosing: LibraryFolder?
    @State private var showingPicker = false

    var body: some View {
        Form {
            Section {
                ForEach([LibraryFolder.movies, .shows]) { folder in
                    LabeledContent(folder.rawValue) {
                        HStack {
                            if let url = library.folders[folder] {
                                Label(url.lastPathComponent, systemImage: "folder")
                                    .help(url.path)
                            } else {
                                Text("Not set")
                                    .foregroundStyle(.secondary)
                            }
                            Button("Choose…") { choose(folder) }
                        }
                    }
                }
            } header: {
                Text("Library Folders")
            } footer: {
                Text("Renamed files move into these folders.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(library.autoLoad, id: \.self) { url in
                    LabeledContent {
                        Button("Remove", systemImage: "minus") { library.removeAutoLoad(url) }
                            .labelStyle(.iconOnly)
                            .help("Stop listing this folder when the app opens")
                            .accessibilityIdentifier("removeAutoLoad")
                    } label: {
                        Label(url.lastPathComponent, systemImage: "folder")
                            .help(url.path)
                    }
                }
                Button("Add Folder…", systemImage: "plus") { choose(nil) }
                    .accessibilityIdentifier("addAutoLoad")
            } header: {
                Text("Auto-Load Folders")
            } footer: {
                Text("Listed when the app opens, so you don't have to drop them in.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.folder]) {
            guard case .success(let url) = $0 else { return }
            if let choosing {
                library.set(choosing, to: url)
            } else {
                library.addAutoLoad(url)
            }
        }
    }

    private func choose(_ folder: LibraryFolder?) {
        choosing = folder
        showingPicker = true
    }
}

/// Settings > TMDB: the read access token, kept only in the Keychain.
struct TokenSection: View {
    private let store = TokenStore()
    @State private var draft = ""
    @State private var saved = false
    @State private var failure: String?

    var body: some View {
        Section {
            LabeledContent("Read Access Token") {
                if saved {
                    HStack {
                        Label("Saved in Keychain", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        Button("Remove", action: remove)
                    }
                } else {
                    HStack {
                        SecureField("Read Access Token", text: $draft, prompt: Text("Paste token"))
                            .labelsHidden()
                            .onSubmit(save)
                        Button("Save", action: save)
                            .disabled(TokenStore.normalized(draft) == nil)
                    }
                }
            }
        } header: {
            Text("TMDB")
        } footer: {
            if let failure {
                Text(failure).foregroundStyle(.red)
            } else {
                Text("Find it at themoviedb.org under Settings > API.")
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { saved = store.hasToken }
    }

    private func save() {
        do {
            try store.save(draft)
            draft = ""
            failure = nil
            saved = true
            NotificationCenter.default.post(name: .tmdbTokenChanged, object: nil)
        } catch {
            failure = message(for: error)
        }
    }

    private func remove() {
        do {
            try store.remove()
            failure = nil
            saved = false
            NotificationCenter.default.post(name: .tmdbTokenChanged, object: nil)
        } catch {
            failure = message(for: error)
        }
    }

    private func message(for error: any Error) -> String {
        switch error as? TokenStore.Failure {
        case .empty: "Paste a token first."
        case .keychain(let status):
            "Keychain error: \(SecCopyErrorMessageString(status, nil) as String? ?? "\(status)")"
        case nil: error.localizedDescription
        }
    }
}

extension Notification.Name {
    /// Posted by Settings when the TMDB token is saved or removed.
    static let tmdbTokenChanged = Notification.Name("TMDBTokenChanged")
}

/// Window > Activity Log: what the app did this session.
struct LogView: View {
    @Environment(Library.self) private var library

    var body: some View {
        if library.log.isEmpty {
            ContentUnavailableView("No Activity", systemImage: "list.bullet.rectangle")
        } else {
            ScrollView {
                Text(library.log.joined(separator: "\n"))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
    }
}

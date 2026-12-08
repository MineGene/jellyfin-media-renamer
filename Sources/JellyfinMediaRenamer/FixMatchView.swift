import RenamerCore
import SwiftUI

/// Inspector for the selected show or movie: file details, ranked suggestions and a manual
/// TMDB search.
/// Choosing a title re-points every listed file of that show or movie.
struct FixMatchView: View {
    let list: MediaList
    let selection: Set<URL>
    let movies: URL?
    let shows: URL?
    @State private var query = ""
    @State private var results: [LibraryTitle] = []
    @State private var searching = false
    @State private var searchFailure: String?

    var body: some View {
        if let group = list.group(of: selection) {
            form(group)
                .task(id: group.key) {
                    query = group.title
                    results = []
                    searchFailure = nil
                }
        } else {
            ContentUnavailableView(
                selection.isEmpty ? "No Selection" : "Several Titles Selected",
                systemImage: "film",
                description: Text(
                    selection.isEmpty
                        ? "Select a row to fix its match."
                        : "Select files of one show or movie."))
        }
    }

    private func form(_ group: MatchGroup) -> some View {
        Form {
            Section("Detected") {
                LabeledContent("Title", value: group.title.isEmpty ? "Unknown" : group.title)
                LabeledContent("Files", value: group.items.count, format: .number)
                let picked = group.items.filter { selection.contains($0.id) }
                if picked.count == 1, let item = picked.first {
                    LabeledContent("From Name", value: item.detected)
                    LabeledContent("Subtitles") {
                        let names = item.subtitles.map(\.lastPathComponent)
                        Text(names.isEmpty ? "None" : names.joined(separator: "\n"))
                            .textSelection(.enabled)
                    }
                }
            }
            if selection.count == 1, let id = selection.first {
                FileDetailsSection(list: list, id: id)
            }
            Section("Matched To") {
                if let current = group.current {
                    candidate(current.title, tv: group.isEpisode)
                } else {
                    Text("No match").foregroundStyle(.secondary)
                }
            }
            if let current = group.current, !current.alternatives.isEmpty {
                Section("Suggestions") {
                    ForEach(current.alternatives, id: \.tmdbID) { title in
                        candidate(title, tv: group.isEpisode, use: group)
                    }
                }
            }
            Section {
                TextField(
                    "Search", text: $query,
                    prompt: Text(group.isEpisode ? "Show title and year" : "Movie title and year")
                )
                .labelsHidden()
                .onSubmit { search(group) }
                if searching {
                    ProgressView().controlSize(.small)
                } else if let searchFailure {
                    Text(searchFailure).foregroundStyle(.secondary)
                }
                ForEach(results, id: \.tmdbID) { title in
                    candidate(title, tv: group.isEpisode, use: group)
                }
            } header: {
                Text(group.isEpisode ? "Search TMDB Shows" : "Search TMDB Movies")
            } footer: {
                Text("Choosing a title updates all \(group.items.count) files of this group.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// A TMDB title with poster, year and a link to its TMDB page, and a Use button unless it
    /// is the current match.
    private func candidate(
        _ title: LibraryTitle, tv: Bool, use group: MatchGroup? = nil
    ) -> some View {
        let page = title.pageURL(tv: tv)
        return HStack {
            Poster(url: title.posterURL)
            VStack(alignment: .leading) {
                Text(title.name)
                HStack(spacing: 4) {
                    Text(title.year.map(String.init) ?? "No year")
                    Text(verbatim: "·")
                    if let page {
                        Link("tmdbid-\(String(title.tmdbID))", destination: page)
                            .help("Open on TMDB")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let group {
                Button("Use") {
                    list.repoint(group, to: title, movies: movies, shows: shows)
                }
                .disabled(group.current?.title.tmdbID == title.tmdbID)
            }
        }
        .contextMenu {
            if let page {
                Link("Open on TMDB", destination: page)
            }
        }
    }

    private func search(_ group: MatchGroup) {
        searching = true
        searchFailure = nil
        Task {
            defer { searching = false }
            do {
                results = try await list.search(query, tv: group.isEpisode)
                if results.isEmpty {
                    searchFailure = "No results"
                }
            } catch {
                searchFailure = "Search failed: \(error.localizedDescription)"
            }
        }
    }
}

/// Small poster thumbnail from TMDB, with a placeholder while loading or when there is none.
struct Poster: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
                .overlay {
                    Image(systemName: "film").foregroundStyle(.secondary).imageScale(.small)
                }
        }
        .frame(width: 27, height: 40)
        .clipShape(.rect(cornerRadius: 3))
        .accessibilityHidden(true)
    }
}

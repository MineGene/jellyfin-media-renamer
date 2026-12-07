import RenamerCore
import SwiftUI

/// Inspector for the selected show or movie: ranked suggestions and a manual TMDB search.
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
            }
            Section("Matched To") {
                if let current = group.current {
                    candidate(current.title)
                } else {
                    Text("No match").foregroundStyle(.secondary)
                }
            }
            if let current = group.current, !current.alternatives.isEmpty {
                Section("Suggestions") {
                    ForEach(current.alternatives, id: \.tmdbID) { title in
                        candidate(title, use: group)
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
                    candidate(title, use: group)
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

    /// A TMDB title with its year and id, and a Use button unless it is the current match.
    private func candidate(_ title: LibraryTitle, use group: MatchGroup? = nil) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title.name)
                Text("\(title.year.map(String.init) ?? "No year") · tmdbid-\(title.tmdbID)")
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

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
    var body: some View {
        ContentUnavailableView(
            "Drop files or a folder",
            systemImage: "film.stack",
            description: Text("Videos are renamed to Jellyfin conventions using TMDB.")
        )
        .frame(minWidth: 720, minHeight: 420)
    }
}

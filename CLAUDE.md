# Jellyfin Media Renamer

One job: rename and file TV and movie videos (plus subtitle sidecars) into the project owner's Jellyfin library using TMDB data. Personal use only. Nothing else.

## Scope
In: load files/folders (picker, drag), filter to allowlist, parse names, match via TMDB, table of current vs new path, fix matches (ranked alternatives + manual search), duplicate/collision handling, apply selected, undo until quit, clear list, Settings (TMDB token, Movies folder, Shows folder).
Out (needs the project owner's explicit yes, log in DECISIONS.md): any host but api.themoviedb.org (and image.tmdb.org thumbnails, see DECISIONS), saved artwork/NFO, extras, splitting files, folder watching, disk caches or databases, third-party packages, extra windows, iOS.

## Rules
- Apple frameworks only. Native SwiftUI controls, follow macOS HIG. macOS 27, Apple Silicon.
- UI follows docs/UX.md. A UI change cites the current HIG page it follows (read live, not from memory) in its DECISIONS.md row and as a `HIG: <url>` line in the PR description (CI fails without it); anything UX.md doesn't cover is proposed to the project owner first.
- App Sandbox on. Token in Keychain only. Never commit secrets; tests use JSON fixtures, never the network.
- Never overwrite a file. Conflicts are flagged and resolved by the project owner.
- One ROADMAP.md item per PR, under ~300 changed lines. Tick the item in the same PR.
- Decisions go in DECISIONS.md (date, decision, reason). Keep this file under 60 lines.
- PRs merge by squash via auto-merge once CI is green. Never push to main.
- Nothing from outside the repo goes in files, commits or PRs: no personal names (refer to "the project owner"), no Co-Authored-By or Claude-Session trailers, no claude.ai links. Commit messages are one plain line.

## Naming (Jellyfin)
- Movie: `Movies/Title (Year) [tmdbid-N]/Title (Year) [tmdbid-N].ext`
- Episode: `Shows/Series (Year) [tmdbid-N]/Season 01/Series (Year) S01E02 Episode Title.ext`
- Specials: `Season 00`. Multi-episode: `S01E01-E02`. Multi-part: ` - part1`.
- Versions on duplicate: `... - 1080p.ext`. Subtitles: `<video base>.<lang>[.forced|.sdh|.default].ext`.
- Strip `< > : " / \ | ? *` from titles (`:` becomes ` -`). TMDB language `en-AU`.

## Layout
- `Sources/RenamerCore`: pure logic (parser, path builder, TMDB models). Fully unit tested.
- `Sources/JellyfinMediaRenamer`: SwiftUI app. Thin.
- `App/`: Info.plist and entitlements. `scripts/bundle.sh` builds the .app.

## Commands (macOS 27, Xcode 27)
- `swift format lint --strict -r Sources Tests`
- `swift build -Xswiftc -warnings-as-errors`
- `swift test`
- After bundling: `xcodebuild test -project Tests/AppUITests/AppUITests.xcodeproj -scheme AppUITests -destination platform=macOS` (UI smoke tests)
- `scripts/bundle.sh` makes `build/Jellyfin Media Renamer.app` (ad-hoc signed)

## Stop and ask the project owner
Scope changes, new dependencies, network hosts, anything that deletes user files.

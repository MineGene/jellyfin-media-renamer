# Roadmap

One item per PR. Done when its "done when" is true and CI is green.

- [x] Repo foundation: guides, SwiftPM skeleton, CI, release. Done when: a release with a launchable .app exists.
- [x] Sandbox spike: pick a library folder (bookmark), drop a file, move it into the library and back. Done when: works on the project owner's Mac from a release build.
- [x] Window layout per HIG: Settings window with Movies and Shows folders, whole window is the drop target, log in Window > Activity Log. Done when: the project owner signs off on a release build.
- [x] Filename parser: title, year, SxxEyy, multi-episode, part, quality, tmdbid tag. Done when: 50+ fixture names pass.
- [x] Jellyfin path builder: movie, episode, special, multi-episode, part, version, subtitle paths, character stripping. Done when: unit tests cover every row in CLAUDE.md Naming.
- [x] Settings: TMDB token (Keychain) next to the library folders. Done when: the token survives relaunch.
- [x] TMDB client: search movie/tv, season details, en-AU, 429 backoff, ~20 concurrent. Done when: decoding tests pass on recorded fixtures.
- [x] Main window: load via picker and drag, allowlist filter, table current vs new, No change hidden, clear. Done when: a 3,000-file folder lists in about a second.
- [x] Matching: one search per show, progressive fill, ranked alternatives. Done when: a real sample folder matches.
- [x] Fix matches: inspector with alternatives and manual search. Done when: the project owner can re-point a wrong match.
- [x] Duplicates and collisions: same target, existing in library, existing untagged show folder. Done when: no path is ever overwritten in tests.
- [x] Automated app tests: Swift Testing unit tests for the list model (sorting, search, collisions, re-matching), moving logic into testable code where needed; a few XCUITest smoke tests on the macOS CI runner that launch with arguments pointing at a fixture folder of dummy files and stored TMDB responses (no network, no token), find controls by accessibility identifier, click through sort, search, column menu, Fix Match and collisions (Apply and undo once built), and attach screenshots to the result bundle uploaded as a CI artifact. Done when: UI smoke tests run on every PR and a broken menu action (like the Fix Match no-op) fails CI.
- [x] File details in inspector: read locally with AVFoundation (no network): resolution, codec, HDR or SDR, audio channels and language, runtime, size, bitrate, subtitle languages; duplicates side by side. Done when: a duplicate's copies can be compared in the inspector.
- [x] Auto-resolve duplicates and Needs Attention: per docs/UX.md §4 and §6. Table sections Needs Attention (only when non-empty) and Ready; the app picks the best copy automatically (no command), rules in order: higher resolution, HDR over SDR, HEVC/AV1 over H.264, higher bitrate, more audio channels, has subtitles, larger file; inspector shows the kept copy and why, Keep This Copy overrides; a better copy than the library one goes to Needs Attention (Replace or Keep Both). Settings > Duplicates: reorderable rules with a checkbox each; device limits (max resolution, Avoid HEVC/AV1, Avoid HDR); losing copies: Leave in place (default), Move to folder…, Move to Trash. Done when: tests pick the expected copy for default and limited settings.
- [x] Apply and undo: per docs/UX.md §7 and §8. Prominent Apply All / Apply Selected toolbar button (⌘Return), no confirmation; subtitles move too; losing copies handled per Settings; failures go to Needs Attention; Edit > Undo Apply N Files until quit; empty created folders removed. Done when: apply then undo restores the original tree exactly.
- [ ] Auto-load folders: pick folders in Settings (e.g. Downloads) that load into the list when the app opens. Done when: opening the app lists those folders without a drop.
- [ ] About window with TMDB attribution.

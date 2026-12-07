# Decisions

Newest first.

| Date | Decision | Reason |
| --- | --- | --- |
| 2026-12-07 | Apply moves Ready rows (all, or the selected ones) with their subtitles, no confirmation; prominent toolbar button and File > Apply (⌘Return); failures go to Needs Attention with the system's reason; set-aside copies follow Settings > Duplicates when their kept copy moves (Apply All also handles those kept by the library) | docs/UX.md §7; HIG https://developer.apple.com/design/human-interface-guidelines/toolbars ("prominent style for key actions… on the trailing side", "every toolbar item available as a command in the menu bar") |
| 2026-12-07 | One undo step per Apply ("Undo Apply N Files", redo too): files move back, trashed ones come out of the Trash, empty folders the app made are removed; files moved or replaced since are skipped and listed in the Activity Log; restored rows are selected | docs/UX.md §8; HIG https://developer.apple.com/design/human-interface-guidelines/undo-and-redo ("describe the result", "show the results of an undo", "let people undo multiple times") |
| 2026-12-07 | Single dropped files: if the sandbox can't list their folder, Apply opens one Open panel at that folder (Allow) so sibling subtitles move too; Cancel moves the videos only. Replaces the sandbox spike and its related-items fallback | Project owner's decision 2026-12-06; related items only reach `Film.srt`, not `Film.en.srt` |
| 2026-12-07 | Replace always moves the old library copy and its subtitles out of the way, whatever Losing copies says: to the Duplicates folder if one is set, else the Trash; Undo puts it back | Project owner's choice: Leave in Place blocked same-name moves and left two versions otherwise; HIG https://developer.apple.com/design/human-interface-guidelines/undo-and-redo (undoable instead of confirmed); Finder's Replace works the same way |
| 2026-12-07 | Moves run at once on the main thread; the "Moving 12 of 48" bar with Stop waits until a real batch takes over a second | Library is on the same volume, where moves are instant; less code |
| 2026-12-07 | Auto-resolve: copies within the device limits win first, then the first enabled rule where every copy's value is known and they differ; unknown values never decide. Ties stay in Needs Attention; an incoming copy no better than the library copy is set aside, a better one waits for Replace or Keep Both. Keep This Copy (inspector) replaces Keep This One and survives settings changes | Follows docs/UX.md §6; HIG https://developer.apple.com/design/human-interface-guidelines/settings ("default settings that give the best experience") |
| 2026-12-07 | Set-aside copies leave the table at once; Leave in Place / Move to Folder / Move to Trash runs with Apply (next item). Settings has General, TMDB and Duplicates panes and reopens on the last one | HIG https://developer.apple.com/design/human-interface-guidelines/settings (panes in a toolbar, restore the last pane); https://developer.apple.com/design/human-interface-guidelines/lists-and-tables (grouped rows, reorderable lists) |
| 2026-12-07 | Dependabot GitHub Actions PRs (all update types) squash auto-merge once `ci` is green; 7-day cooldown, 14 for majors | Project owner won't review them; CI gates them and the cooldown guards against compromised releases. Their merges cut no release (GITHUB_TOKEN pushes start no workflows) |
| 2026-12-07 | docs/UX.md is the UX plan; preview sheet dropped (Undo is the safety net); duplicates auto-resolve without a command; Needs Attention and Ready sections | Project owner's sign-off on a HIG-based plan; HIG says not to confirm undoable actions |
| 2026-12-07 | UI PRs need a `HIG: <url>` line in the description; the ci job checks it | Keeps every UI decision tied to the current HIG without a manual step |
| 2026-12-07 | File details: AVFoundation for MP4/MOV and other formats it opens; a small built-in reader for MKV/WebM track headers (first 2 MB, Foundation only); size from the file system, bitrate = size / runtime; sidecar languages from file names; details read on demand, memory only | AVFoundation can't open Matroska and most downloads are MKV (project owner chose the built-in reader) |
| 2026-12-07 | UI smoke tests live in a small Xcode project (`Tests/AppUITests`, one UI-testing target, no app target) that launches the bundled app by path; the package stays SwiftPM | SwiftPM has no UI test targets; Apple's advice is an Xcode project for UI tests |
| 2026-12-07 | Test mode: env `JMR_FIXTURE` gives dummy files in the app's temp folder and stored TMDB responses by path; no Keychain, no network | UI tests run on CI without a token or TMDB |
| 2026-12-07 | File details for the inspector read locally with AVFoundation | No extra network use; helps pick the right duplicate |
| 2026-12-07 | Auto-resolve only marks copies; default rules resolution > HDR > HEVC/AV1 > bitrate > audio channels > subtitles > size, reorderable and toggleable in Settings > Duplicates with device limits | One rule set for bulk duplicates; older playback devices may need different picks |
| 2026-12-07 | Losing copies: Leave in place (default), Move to a chosen Duplicates folder, or Move to Trash (FileManager.trashItem, undoable); never permanent delete | Delete can't be undone and one wrong rule could lose a good copy; default leaves leftovers for manual handling |
| 2026-12-07 | Apply and Auto-resolve show a preview sheet; nothing changes until Apply in it | Bulk actions must be reviewed first |
| 2026-12-07 | A collision is the same episode (season, episode, part) or movie (part) in the same library folder, whatever the title or extension, either twice in the list or already on disk; flagged rows show a warning and Apply skips them | Never overwrite, and never two copies of one episode by accident |
| 2026-12-07 | Keep Both adds the file's resolution as a Jellyfin version (` - 1080p`); without one, or with the same one, the project owner keeps one (Keep This One takes the others off the list, files untouched) or renames by hand | No invented labels; nothing is deleted |
| 2026-12-07 | Matching ranks TMDB results by exact title (or original title), then same year (±1 counts half), else TMDB order; the next 9 are kept as alternatives | Simple and predictable; Fix matches picks from the alternatives |
| 2026-12-07 | Files with `[tmdbid-N]` in name or folder skip search and use that title; a year-filtered search with no results retries without the year | Fewer requests; release years often differ by region |
| 2026-12-07 | Multi-episode files take the first episode's title; a missing season keeps the name without a title | Short names; never blocks a match |
| 2026-12-07 | No change episodes are matched too and return to the list when their episode title differs | Completes the No change rule above |
| 2026-12-07 | Token read from the Keychain once per launch, on the first match | One prompt per update at most |
| 2026-12-06 | No change = file already at its Jellyfin path inside the library, `[tmdbid-N]` on its folder, tidy subtitle names; episode titles checked later by Matching | Decidable instantly from names, no TMDB call |
| 2026-12-06 | Videos in Jellyfin extras folders (Extras, Trailers, Sample…) and `-trailer`/`-sample` files are not listed | Extras are out of scope; they must not be renamed as movies |
| 2026-12-06 | Spike's test move buttons removed from the window; Apply and undo brings real ones | The list is now the real UI |
| 2026-12-06 | TMDB client is one actor: at most 20 requests at once, 429 waits for Retry-After (else 1, 2, 4, 8 s) and retries 4 times; results keep TMDB order | Stays under TMDB's ~40 req/s; ranking belongs to Matching |
| 2026-12-06 | TMDB token saved as a generic password in the login Keychain; Settings only checks it exists, never shows it | Token stays out of files and defaults; reading it later prompts once per update (ad-hoc signed) |
| 2026-12-06 | Path builder reuses an existing library folder with the same title and year (untagged or same tmdbid) | Never two folders for one title |
| 2026-12-06 | Subtitle names keep language then flags (default, forced, sdh, cc, foreign), lowercased | Jellyfin reads them in that form |
| 2026-12-06 | Library folders live in Settings; main window is one drop target; log only in Window > Activity Log | Project owner's feedback, macOS HIG |
| 2026-12-06 | SwiftPM package + bundle script instead of an Xcode project | Plain text files Claude can edit and review; no pbxproj churn |
| 2026-12-06 | Squash merge only, commit message = PR title | Claude attribution stays on PRs, main stays clean |
| 2026-12-06 | No database; memory only per session | Privacy and size; disk cache only if re-scans prove slow |
| 2026-12-06 | Workflow: drop downloads folder or whole library; correct files show No change | One flow for intake and cleanup |
| 2026-12-06 | Undo every apply until quit | Project owner's request |
| 2026-12-06 | Never overwrite; duplicates resolved as keep one / keep both as versions / skip | Project owner's request |
| 2026-12-06 | Episode title in filename; `[tmdbid-N]` on show folders | Matches Jellyfin docs |
| 2026-12-06 | TMDB language en-AU | Matches the project owner's Jellyfin language |
| 2026-12-06 | Separate Movies and Shows library folders chosen in Settings | Project owner's request |
| 2026-12-06 | App Sandbox on, ad-hoc signed, launched after xattr | No developer key |
| 2026-12-06 | Subtitles move and rename with their video | Project owner's request |
| 2026-12-06 | Backlog in ROADMAP.md, no GitHub issues | Only Claude uses GitHub |
| 2026-12-07 | CI runs on pull requests only; push to main just bundles and releases | Main only gets squash merges of green PRs, so re-testing wasted runner minutes |
| 2026-12-07 | Main window: sortable New Name, full-width table, toolbar search; auto-load folders added to the roadmap | Project owner's feedback on real data |
| 2026-12-07 | tmdbid tag on movie names and show folders only, not on episode files | Jellyfin convention |
| 2026-12-07 | Fix matches in an inspector; a choice re-points every listed file of that show or movie | One wrong show match usually means every episode is wrong |
| 2026-12-07 | Fix matches shows small TMDB posters (image.tmdb.org, w92, memory cache only) and links to themoviedb.org pages | Project owner approved: easier to pick the right title; nothing is saved to the library |
| 2026-12-07 | Table columns: hide/show from the header menu, layout saved in user defaults; divider double-click autosizes via an AppKit event monitor | Project owner's feedback; SwiftUI Table has no autosize API |
| 2026-12-07 | Automated app tests next: many Swift Testing unit tests, a few XCUITest smoke tests with fixtures and screenshots on CI; look, Keychain prompts, xattr launch, Finder drag and the real library stay manual | Catch broken actions before release with Apple tools only |
| 2026-12-07 | Docs-only PRs (top-level `*.md`, `docs/`, `.claude/`, LICENSE, .gitignore, dependabot.yml) skip build and tests but still pass `ci`; their merges cut no release. Workflows, scripts and code always run in full. CodeQL default setup can't skip by path | Project owner's request: docs edits shouldn't burn runner time or ship identical apps |
| 2026-12-07 | CI: changed-files and HIG checks run on Linux; the required `ci` job runs on Linux for docs-only PRs and on the Mac (lint, build, tests, bundle) otherwise | Docs PRs no longer queue for the Mac runner; swift format and codesign must match Xcode 27, so they stay on the Mac |

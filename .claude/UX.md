# UX rules

Follow the current macOS HIG (https://developer.apple.com/design/human-interface-guidelines/) with an Apple app as precedent. System controls only. Anything not covered here goes to the project owner first.

1. **Decide for the user.** Matching, duplicate picks and folders are automatic; only what the app can't decide reaches the project owner. No filters or modes.
2. **Undo, not confirm.** No preview sheet or confirmation for moves; Edit > Undo Apply N Files (⌘Z, redo too), one step per Apply, until quit. Alerts only for data loss with no undo (none today).
3. **Launch:** straight to the window. Empty list = small fixed drop zone ("Drop Downloads Here", Add Files…). It grows to fit listed files, then resizes freely; back to the drop zone after Apply or Clear ("Moved N files" + Undo, or "Nothing to Rename").
4. **List:** two sections, Needs Attention (only when non-empty) and Ready, with counts. Two-line rows: checkbox, poster, new name in bold, current name grey (reason for Needs Attention rows). Ready rows start ticked; Apply moves ticked rows. Summary line above the list ("43 files ready · 12.4 GB", "3 need attention", "312 already in place"). Files already in place never appear.
5. **Needs Attention:** no match, lookup failed, better copy already in library (Replace or Keep Both), copies can't be told apart, move failed (system's reason).
6. **Inspector** (trailing, ⌥⌘I): match with ranked alternatives and search, copies side by side with Keep This Copy, file details. Changes apply at once.
7. **Duplicates:** auto-resolved by the rules in Settings > Duplicates (resolution, HDR, HEVC/AV1, bitrate, audio, subtitles, size) and device limits. Losing copies: Leave in Place, Move to Folder…, or Trash; never permanent delete. The app never replaces a library file on its own.
8. **Apply:** the one prominent toolbar button (⌘Return). Failures go to Needs Attention.
9. **Progress and problems:** the bottom bar only, no buttons except Open Settings…. Token missing: a line there, not an alert.
10. **Settings (⌘,):** General (Movies, Shows, Auto-load folders), TMDB (token), Duplicates. Applies at once, nothing else in Settings.
11. **Menus:** every toolbar item is also a menu command. Window > Activity Log (⌥⌘L) is read-only, this session only. About is the system panel with the TMDB credit.

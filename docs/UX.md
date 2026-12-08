# UX plan

The design for the whole app, front to back. Every choice cites the macOS Human Interface Guidelines (HIG) and, where one exists, an Apple app that solves the same design problem. New UI follows this file; changing it needs the project owner's sign-off and a DECISIONS.md row.

HIG pages are at `https://developer.apple.com/design/human-interface-guidelines/<page>`; the page name is given in brackets, e.g. [alerts].

## Principles

1. **The app decides where it's safe.** Matching, duplicate picks and folder choice happen without asking. Only things the app can't decide reach the project owner. [settings] "provide default settings that give the best experience", "avoid using settings to ask for setup information you can get in other ways".
2. **Problems come to you; nothing else asks for attention.** No filters, scopes or modes to learn. [feedback] "integrate status feedback into your interface".
3. **Undo instead of confirm.** Moves are undoable, so they run without a confirmation. [alerts] "avoid displaying alerts for common, undoable actions, even when they're destructive"; [feedback] Finder doesn't warn every time you throw a file away.
4. **System controls only.** Table, inspector, toolbar, Settings scene, ContentUnavailableView, standard menus. Less code, and it looks right in every macOS release.

## 1. Launch

- Opens straight to the main window, no splash, no alert. [launching] "launch instantly", "restore the previous state"; [alerts] "avoid showing an alert when your app starts".
- **Drop zone first.** With an empty list the window is small, about 420 × 320 pt, and holds one dashed drop target: "Drop Downloads Here", with Add Files…. It isn't resizable in this state. Once files are listed it animates larger to fit them (up to most of the screen) and becomes freely resizable; it never shrinks under the pointer while files are listed. Back to the drop zone when the list empties (Apply, Clear). Precedent: Calculator resizes its window when its content changes (Basic, Scientific, Programmer); AppCleaner opens as a small drop target. [windows] "make sure that your windows adapt fluidly to different sizes"; [drag-and-drop] "show people whether a destination can accept dragged content".
- Inspector state is restored.
- **Auto-load folders** (Settings > General) are scanned at once, so the list is filling as the window appears. Nothing happens if none are set.
- **First run:** library folders not set → the existing empty state "Choose Library Folders" with Open Settings…. No setup assistant: two folders and a token don't justify one.
- **Token missing or rejected:** not an alert. A line in the bottom bar with Open Settings…, as today. Precedent: Mail shows an offline indicator rather than an alert ([alerts]).

## 2. Add files

- Drop anywhere on the window (the drop zone's dashed border, or the whole list, highlights while a valid drag is over it), toolbar **+** (Add Files…, ⌘O), or auto-load. [drag-and-drop] "show people whether a destination can accept dragged content", "offer alternative ways".
- Files that aren't videos or subtitles are ignored quietly; the count goes in the Activity Log, not an alert. [alerts] "avoid using an alert merely to provide information".
- Files already at their Jellyfin path never appear; the summary line says "312 already in place". Precedent: Photos Import keeps "Already Imported Photos" apart from new ones so you only act on new items.

## 3. Scanning and matching

- Rows appear as files are listed; new names fill in as TMDB answers (progressive, as today).
- One progress indicator, always in the same place: the bottom bar. A small spinner while listing; while matching, "Matching 120 of 480" with the spinner. [progress-indicators] "display a progress indicator in a consistent location", "prefer an activity indicator for background operations", "when possible, use a determinate progress indicator".
- Adding more files while matching just extends the work; no Stop button is needed because nothing on disk changes.

## 4. Main window

One full-width list, two sections. Precedent: Xcode's Issue navigator lists only what needs fixing; Software Update reduces to one line when nothing needs you.

**Needs Attention** (first, only shown when non-empty). A row lands here when the app cannot decide:

| Reason (shown on the row's second line) | How it's fixed |
| --- | --- |
| No match found | Inspector: search |
| Lookup failed (offline, server) | Match Again (⌘R) or wait; retried on next match |
| Copy in your library is worse | Inspector: Replace or Keep Both (see §6) |
| Copies can't be told apart | Inspector: Keep This Copy |
| Couldn't move (after Apply) | Shows the system's reason; fix and Apply again |

**Ready** (below). Everything matched and safe to move, sorted by new path.

- **Rows** (two lines, like Mail's message list): checkbox, small poster, the new name in bold, the current name in grey below (Needs Attention rows: the reason in place of the new name). Hovering the new name shows the full library path. Detected and Subtitles move to the inspector; no columns, so no column headers, sorting or column menu. [lists-and-tables] "display a small image in the leading end of a row, followed by a brief explanatory label", "keep item text succinct".
- **Checkboxes** decide what Apply moves. Ready rows start ticked; untick to leave a file out. Needs Attention rows show a dimmed, unticked box until fixed, then tick themselves. Each section header has a checkbox for all its rows (mixed when some are ticked). Selection only drives the inspector. [toggles] "in an editable checklist, a checkbox can appear without a title"; "show a mixed state when the subordinate checkboxes have different states".
- **Summary line** above the list, in the content (not the frame): "43 files ready · 12.4 GB", plus "3 need attention" and "312 already in place" when non-zero. Precedent: AppCleaner's "10 files were found · 24.8 MB"; Finder's item count. [layout] "place the most important items near the top".
- Section headers carry counts: "Needs Attention (3)", "Ready (48)". [lists-and-tables] sections for grouping; alternating row backgrounds.
- Search in the toolbar stays, for finding one title. [search-fields]
- **When nothing needs you**, Needs Attention disappears and the window is just the Ready list and Apply.
- Ready stays expanded. With no preview sheet (§7) this list *is* the preview, and Finder's own rename and move commands show the result in place rather than in a dialog. See open question 2.
- **Bottom bar** (status only, never buttons except Open Settings…): the progress from §3 and the token line from §1; hidden when it has nothing to say. [windows] "avoid putting critical information or actions in a bottom bar".
- Context menu on rows: Show in Inspector, Match Again, Show in Finder, Remove from List.

## 5. Inspector

One trailing inspector, shown with the toolbar button (sidebar.trailing) or View > Show Inspector (⌥⌘I, as Finder), double-click or Return on a row. [split-views] "provide multiple ways to reveal hidden panes"; [toolbars] trailing edge holds "buttons that open nearby inspectors". The toolbar button is named Inspector, not Fix Match.

Content for the selected row, top to bottom, only the parts that apply:

1. **Match:** poster, title, year, TMDB link; ranked alternatives; search field. Choosing re-points the whole show or movie (as today).
2. **Copies** (duplicates only): one column per copy, kept copy marked with a checkmark and the deciding rule ("Higher resolution"). Button: Keep This Copy. Precedent: Photos Duplicates shows the copies in a row and keeps one original on Merge.
3. **File details:** what was detected from the name, subtitle files, resolution, HDR, codec, audio, runtime, size.

Multiple selection: shows only what the rows share (e.g. Match when all are one show). Nothing in the inspector is modal; changes apply at once and are undoable.

## 6. Duplicates (auto-resolve)

- Runs automatically once a duplicate's file details are read. No Auto-resolve command and no button: the app picks, the inspector explains, Keep This Copy overrides. Precedent: Photos Merge keeps one original without asking which.
- Rules (Settings > Duplicates, reorderable, each with a checkbox): resolution, HDR, HEVC/AV1, bitrate, audio channels, subtitles, size. Device limits: max resolution, Avoid HEVC/AV1, Avoid HDR.
- **Losing copies** follow Settings > Duplicates: Leave in Place (default; the row leaves the list, file untouched), Move to Folder…, Move to Trash. Never permanent delete. Trash is undoable and recoverable (Finder Put Back).
- Equal copies with different resolutions: Keep Both as Versions stays a context-menu command, not automatic.
- **Copy already in the library** (inLibrary collision): if the incoming copy is not better, it becomes the losing copy automatically. If it is better, the row goes to Needs Attention with Replace (the library copy and its subtitles always make way: to the Duplicates folder if one is set, else the Trash; undoable) or Keep Both. The app never touches a library file on its own.

## 7. Apply

- **Apply** is the one prominent toolbar button, trailing edge. [toolbars] "use the prominent style for key actions… only one primary action, on the trailing side".
- One label, **Apply**: moves the ticked Ready rows (§4). Disabled when none are ticked. File > Apply, ⌘Return. Needs Attention rows are never applied. Clear sits next to it.
- No preview sheet, no confirmation: the action is undoable. [alerts], [feedback]. Decided, see open question 1.
- Moves on one volume are instant; if a batch takes over a second, the bottom bar shows "Moving 12 of 48" with a determinate bar and Stop. [progress-indicators] "let people halt processing". Moves already done stay and are undoable.
- Applied rows leave the list; unticked and Needs Attention rows stay. When nothing is left the window returns to the drop zone, which says "Moved 48 files" with an **Undo** button (same as Edit > Undo) until the next drop. [feedback] confirm significant actions, briefly; [undo-and-redo].
- A file that fails stays, moved to Needs Attention with the system's reason. No alert unless nothing could move. [feedback] "show people when a command can't be carried out and help them understand why".
- Single-file drop with sibling subtitles: one Open panel pre-pointed at the parent folder, as already decided.

## 8. Undo

- Edit > Undo Apply 48 Files (⌘Z), Redo (⇧⌘Z), one step per Apply, unlimited until quit. [undo-and-redo] "place undo and redo in the Edit menu", "describe the result", "let people undo multiple times".
- Undo puts the rows back in the list in Ready and selects them. [undo-and-redo] "show the results of an undo".
- Quitting with undo history: no warning (Finder doesn't warn either).

## 9. Errors and empty states

All empty states are ContentUnavailableView with one action; with an empty list it sits in the drop zone's dashed border (§1). Nothing is ever drawn over an empty list. [feedback]

| State | Shows |
| --- | --- |
| Library folders not set or not found | Choose Library Folders, Open Settings… |
| Empty list | Drop zone: Drop Downloads Here, Add Files… |
| After Apply | Drop zone: Moved 48 files, Undo |
| Everything already in place | Drop zone: Nothing to Rename, "6 files already in place" |
| Search finds nothing | System search empty state |
| Token missing or rejected | Bottom bar line, Open Settings… |
| TMDB unreachable | Rows in Needs Attention, "Lookup failed"; Match Again |

Alerts are reserved for an action that would lose data with no undo. Currently there is none.

## 10. Settings

Standard Settings window (⌘,), toolbar panes, title follows the pane, opens on the last pane. [settings]

- **General:** Movies folder, Shows folder, Auto-load folders (list with + and −).
- **TMDB:** token (Keychain, as today).
- **Duplicates:** rules list (drag to reorder, checkbox each), device limits, losing copies (Leave in Place / Move to Folder… / Move to Trash).

Changes apply at once; no Save button. Nothing else goes in Settings. [settings] "minimize the number of settings".

## 11. Menus and shortcuts

Every toolbar item is also in the menu bar. [toolbars], [the-menu-bar], [keyboards]

| Menu | Command | Shortcut |
| --- | --- | --- |
| App | Settings… | ⌘, |
| File | Add Files… | ⌘O |
| File | Apply | ⌘Return |
| File | Clear List | ⇧⌘⌫ |
| Edit | Undo / Redo Apply… | ⌘Z / ⇧⌘Z |
| Edit | Remove from List | ⌫ |
| Edit | Select All, Find | ⌘A, ⌘F |
| View | Show/Hide Inspector | ⌥⌘I |
| View | Match Again | ⌘R |
| Window | Activity Log | ⌥⌘L |
| App | About Jellyfin Media Renamer (system panel, TMDB attribution) | |

⌥⌘L follows Safari's Downloads window; ⌥⌘I follows Finder's inspector.

## 12. Activity Log

Separate window (Window > Activity Log), read-only, selectable text, this session only: what was added, skipped, moved, trashed and undone. It's the record for leftovers handled by hand; the main window never shows log lines.

## Changes to the roadmap this implies

- **Auto-resolve duplicates:** automatic, no command; Needs Attention and Ready sections ship with it.
- **Preview before bulk actions:** dropped (decided, open question 1).
- **Apply and undo:** Apply All / Apply Selected, bottom-bar progress, failures to Needs Attention.
- Toolbar button renamed Inspector; Detected and Subtitles columns hidden by default.

## Open questions (recommendation first)

1. **Drop the preview sheet?** Decided 2026-12-07 by the project owner: dropped; Undo is the safety net.
2. **Ready collapsed to one line?** No, keep it expanded. Without a preview sheet it is the preview, and SwiftUI Table sections may not collapse natively (would need custom code). Revisit after using it.
3. **Uncertain matches in Needs Attention?** No for now. Only matches without an exact title would qualify; showing them all would bring back the review work the design removes. Revisit after the real-folder test.
4. **Better copy already in the library:** ask (Needs Attention), as in §6. The app never replaces a library file on its own.

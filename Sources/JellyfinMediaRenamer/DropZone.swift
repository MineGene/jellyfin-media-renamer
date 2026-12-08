import AppKit
import SwiftUI

/// The small window shown while the list is empty: one dashed drop target, like AppCleaner.
/// After Apply it confirms the move and offers Undo (docs/UX.md §1, §7, §9).
struct DropZone: View {
    let list: MediaList
    var targeted: Bool
    var addFiles: () -> Void
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        content
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary),
                        style: StrokeStyle(lineWidth: targeted ? 3 : 2, dash: [10, 6]))
            }
            .padding(20)
            .frame(width: Self.size.width, height: Self.size.height)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dropZone")
    }

    static let size = CGSize(width: 420, height: 320)

    @ViewBuilder private var content: some View {
        if list.scanning > 0 {
            ProgressView("Listing Files…")
        } else if let result = list.result {
            ContentUnavailableView {
                Label(result, systemImage: "checkmark.circle")
            } description: {
                Text("Drop more files to keep going.")
            } actions: {
                if undoManager?.canUndo == true {
                    Button("Undo") { undoManager?.undo() }
                        .accessibilityIdentifier("undo")
                }
            }
        } else if !list.unchanged.isEmpty {
            let count = list.unchanged.count
            ContentUnavailableView {
                Label("Nothing to Rename", systemImage: "checkmark.circle")
            } description: {
                Text("\(count) \(count == 1 ? "file is" : "files are") already in place.")
            } actions: {
                Button("Add Files…", action: addFiles)
            }
        } else {
            ContentUnavailableView {
                Label("Drop Downloads Here", systemImage: "square.and.arrow.down")
            } description: {
                Text("Videos and their subtitles move into your library.")
            } actions: {
                Button("Add Files…", action: addFiles)
            }
        }
    }
}

/// Sizes the window to its content, like Calculator resizing per mode: the drop zone exactly,
/// the list grown to fit its rows. Keeps the top edge, stays on screen and never shrinks the
/// list under the pointer.
@MainActor enum WindowFit {
    static func grow(_ window: NSWindow?, contentHeight: CGFloat, minWidth: CGFloat) {
        guard let window, let screen = window.screen?.visibleFrame else { return }
        let width = min(max(window.frame.width, minWidth), screen.width)
        let wanted = contentHeight + chrome(window)
        let height = min(max(window.frame.height, wanted), screen.height * 0.85)
        set(window, CGSize(width: width, height: height), within: screen)
    }

    static func compact(_ window: NSWindow?, to size: CGSize) {
        guard let window, let screen = window.screen?.visibleFrame else { return }
        set(window, CGSize(width: size.width, height: size.height + chrome(window)), within: screen)
    }

    /// Title bar and toolbar, which sit over the content in a SwiftUI window.
    private static func chrome(_ window: NSWindow) -> CGFloat {
        window.frame.height - window.contentLayoutRect.height
    }

    private static func set(_ window: NSWindow, _ size: CGSize, within screen: CGRect) {
        var frame = window.frame
        guard frame.size != size else { return }
        frame.origin.y -= size.height - frame.height
        frame.size = size
        frame.origin.x = max(screen.minX, min(frame.origin.x, screen.maxX - size.width))
        frame.origin.y = max(screen.minY, frame.origin.y)
        window.setFrame(frame, display: true, animate: true)
    }
}

/// Hands the view's window to `found` once it is in one.
struct WindowReader: NSViewRepresentable {
    var found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { found(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

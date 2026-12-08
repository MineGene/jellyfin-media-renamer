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

/// Grows the window to fit the list, like Calculator resizing per mode. Keeps the top edge,
/// stays on screen and never shrinks the window under the pointer.
@MainActor enum WindowFit {
    static func grow(_ window: NSWindow?, contentHeight: CGFloat, minWidth: CGFloat) {
        guard let window, let screen = window.screen?.visibleFrame else { return }
        let content = CGRect(x: 0, y: 0, width: minWidth, height: contentHeight)
        let wanted = window.frameRect(forContentRect: content)
        var frame = window.frame
        let width = min(max(frame.width, wanted.width), screen.width)
        let height = min(max(frame.height, wanted.height), screen.height * 0.85)
        guard width > frame.width || height > frame.height else { return }
        frame.origin.y -= height - frame.height
        frame.size = CGSize(width: width, height: height)
        frame.origin.x = max(screen.minX, min(frame.origin.x, screen.maxX - width))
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

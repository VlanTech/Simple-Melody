import AppKit
import SwiftUI
import Foundation

private final class CountingTextLayout: NSLayoutManager {
    private(set) var measurementCalls = 0

    override func ensureLayout(for container: NSTextContainer) {
        measurementCalls += 1
        super.ensureLayout(for: container)
    }
}

private final class LayoutFixture: ObservableObject {
    @Published var text = "光の中で夢を見た"
    @Published var fontSize: CGFloat = 16
    @Published var minimum: CGFloat = 120
    @Published var locked = false
}

private struct LayoutFixtureView: View {
    @ObservedObject var fixture: LayoutFixture

    var body: some View {
        PassthroughScrollTextEditor(
            text: $fixture.text, isFocused: .constant(false),
            fontSize: fixture.fontSize, minHeight: fixture.minimum
        )
        .disabled(fixture.locked)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

#if SMELODY_XCTEST
import XCTest
#endif
enum EditorLayoutTests {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        var passed = 0
        func expect(_ value: @autoclosure () -> Bool, _ message: String) {
            guard value() else { fflush(stdout); fatalError("FAIL \(message)") }
            passed += 1
            print("PASS \(message)")
        }

        let storage = NSTextStorage()
        let layout = CountingTextLayout()
        let container = NSTextContainer(size: NSSize(width: 800, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let editor = PassthroughTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 120), textContainer: container)
        container.widthTracksTextView = false
        editor.font = .systemFont(ofSize: 16)
        editor.textContainerInset = NSSize(width: 8, height: 6)
        editor.minEditorHeight = 10
        editor.string = Array(repeating: "光の中で夢を見た 星を追いかける", count: 16).joined(separator: "\n")
        let initial = editor.fittedHeight(forWidth: 800)
        let measured = layout.measurementCalls
        var stableHeight = true
        for _ in 0..<200 {
            if editor.fittedHeight(forWidth: 800) != initial { stableHeight = false }
        }
        expect(stableHeight, "unchanged layout keeps its measured height")
        expect(layout.measurementCalls == measured, "repeated layout proposals do not remeasure unchanged text")

        let narrow = editor.fittedHeight(forWidth: 130)
        expect(narrow > initial, "a narrower viewport reflows the actual text")
        expect(editor.fittedHeight(forWidth: 800) == initial, "returning to the original width restores the height")

        editor.string = "短い詞"
        let short = editor.fittedHeight(forWidth: 800)
        expect(short < initial, "external shorter text invalidates the old measurement")
        editor.string = "あいうえお"
        let singleLine = editor.fittedHeight(forWidth: 800)
        storage.replaceCharacters(in: NSRange(location: 2, length: 1), with: "\n")
        expect(editor.fittedHeight(forWidth: 800) > singleLine, "equal-length replacements can change the measured line count")

        editor.string = "光\n夢\n星"
        let smallFont = editor.fittedHeight(forWidth: 800)
        editor.font = .systemFont(ofSize: 30)
        let largeFont = editor.fittedHeight(forWidth: 800)
        expect(largeFont > smallFont, "font changes invalidate text metrics")
        storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 44), range: NSRange(location: 0, length: storage.length))
        expect(editor.fittedHeight(forWidth: 800) > largeFont, "attribute-only changes invalidate text metrics")
        let beforeInset = editor.fittedHeight(forWidth: 800)
        editor.textContainerInset.height += 12
        expect(editor.fittedHeight(forWidth: 800) >= beforeInset + 23, "inset changes update the content height")
        editor.minEditorHeight = 600
        expect(editor.fittedHeight(forWidth: 800) >= 600, "a changed minimum height is honored")
        expect(editor.fittedHeight(forWidth: .infinity).isFinite, "unbounded proposals do not poison the measured height")
        editor.minEditorHeight = 10
        editor.setInteractionLocked(true)
        expect(!editor.shouldChangeText(in: NSRange(location: 0, length: 0), replacementString: "x"), "measurement caching preserves the Imagine edit lock")
        editor.setInteractionLocked(false)

        let fixture = LayoutFixture()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 920), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: LayoutFixtureView(fixture: fixture))
        window.contentView = host
        func settle() async {
            // Wait for the existing 0.2-second height animation as well as the deferred layout report.
            for _ in 0..<24 {
                host.layoutSubtreeIfNeeded()
                try? await Task.sleep(nanoseconds: 15_000_000)
            }
        }
        func scrollView(in root: NSView) -> PassthroughScrollView? {
            if let value = root as? PassthroughScrollView { return value }
            return root.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }
        await settle()
        guard let scroll = scrollView(in: host), let native = scroll.documentView as? PassthroughTextView else {
            fatalError("FAIL the production SwiftUI editor must be mounted")
        }
        expect(scroll.frame.height >= 119, "the hosted editor retains its initial minimum height")
        fixture.text = Array(repeating: "光の中で夢を見た 星を追いかける", count: 20).joined(separator: "\n")
        await settle()
        expect(native.string == fixture.text, "the production bridge receives external text changes")
        let fullHeight = native.fittedHeight(forWidth: scroll.contentSize.width)
        expect(abs(scroll.frame.height - fullHeight) <= 2, "height reporting still fits long text without clipping: frame=\(scroll.frame) native=\(native.frame) expected=\(fullHeight) width=\(scroll.contentSize.width) container=\(native.textContainer!.containerSize)")
        window.setContentSize(NSSize(width: 180, height: 920))
        await settle()
        let wrappedHeight = native.fittedHeight(forWidth: scroll.contentSize.width)
        expect(wrappedHeight > fullHeight, "the real viewport width drives reflow")
        expect(abs(scroll.frame.height - wrappedHeight) <= 2, "the hosting layout adopts the wrapped height")
        fixture.text = "短い詞"
        await settle()
        expect(abs(scroll.frame.height - 120) <= 2, "deleting text shrinks the editor back to its minimum")
        fixture.minimum = 180
        await settle()
        expect(abs(scroll.frame.height - 180) <= 2, "minimum-height changes reach the hosted editor")
        fixture.locked = true
        await settle()
        expect(!native.isEditable, "the hosted editor becomes read-only while locked")
        fixture.locked = false
        await settle()
        expect(native.isEditable, "the hosted editor unlocks without being rebuilt")
        let retainedUndo = native.undoManager
        retainedUndo?.registerUndo(withTarget: native) { $0.string = "unreachable stale undo" }
        expect(retainedUndo?.canUndo == true, "fixture has a real undo action before teardown")
        _ = window.makeFirstResponder(native)
        window.contentView = nil
        await Task.yield()
        expect(native.window == nil, "removing the hosting view detaches the actual native editor")
        expect(retainedUndo?.canUndo == false, "actual teardown clears retained undo actions")
        expect(window.firstResponder !== native, "actual teardown releases the first responder")
        window.close()
        print("Editor layout passed=\(passed) failed=0")
    }
}

#if !SMELODY_XCTEST
@main
enum EditorLayoutTestsCommand {
    @MainActor static func main() async throws { try await EditorLayoutTests.main() }
}
#endif

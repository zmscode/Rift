import AppKit
import RiftCore
import Testing

@testable import Rift

@MainActor
@Suite struct RiftViewTests {
	/// Counts how often it gets another size, and can have the keyboard.
	private final class Content: NSView {
		var sizes = 0
		override var acceptsFirstResponder: Bool { true }
		override func setFrameSize(_ newSize: NSSize) {
			if newSize != frame.size { sizes += 1 }
			super.setFrameSize(newSize)
		}
	}

	private let window = NSWindow(
		contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled],
		backing: .buffered, defer: false)
	private let view = RiftView<String>(configuration: RiftConfiguration()) { _ in Content() }

	init() {
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(view)
		view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
		view.setLayout(.split(RiftSplit(axis: .horizontal, first: .pane("a"), second: .pane("b"))))
		view.focusedPane = "a"
	}

	private func content(_ pane: String) throws -> Content {
		try #require(view.contentView(for: pane) as? Content)
	}

	@Test func aHiddenLayoutWaitsWithResizing() throws {
		let content = try content("a")
		let before = (content.sizes, content.frame.width)
		view.isHidden = true
		for width in stride(from: 780, through: 500, by: -20) {
			view.setFrameSize(NSSize(width: CGFloat(width), height: 600))
		}
		#expect(content.sizes == before.0)
		view.isHidden = false
		#expect(content.sizes > before.0)
		#expect(content.frame.width < before.1 * 0.7)
	}

	@Test func aLayoutInAHiddenViewWaitsToo() throws {
		let content = try content("a")
		let before = content.sizes
		window.contentView?.isHidden = true
		view.setFrameSize(NSSize(width: 500, height: 600))
		#expect(content.sizes == before)
		window.contentView?.isHidden = false
		#expect(content.sizes > before)
	}

	@Test func theFocusFollowsTheKeyboard() throws {
		var changes: [String?] = []
		view.onFocusChange = { changes.append($0) }
		window.makeFirstResponder(try content("b"))
		#expect(view.focusedPane == "b")
		#expect(changes == ["b"])
		// The window itself, or anything outside the panes, leaves it where it is.
		window.makeFirstResponder(nil)
		#expect(view.focusedPane == "b")
	}

	@Test func itemsAreTakenAtTheEdgesAndInTheMiddle() throws {
		var drops: [String] = []
		view.onItemDrop = { _, pane, zone in
			drops.append("\(pane ?? "-") \(zone.rawValue)")
			return true
		}
		let middle = NSPoint(x: 200, y: 300)
		#expect(view.hitTest(middle) === (try content("a")))
		RiftItemDrag.begin()
		// Nothing in the content gets it first.
		let cover = try #require(view.hitTest(middle) as? RiftItemDropView)
		let items = NSPasteboard.withUniqueName()
		defer { items.releaseGlobally() }
		for point in [
			middle, NSPoint(x: 8, y: 300), NSPoint(x: 40, y: 300), NSPoint(x: 600, y: 40),
			NSPoint(x: 600, y: 300),
		] {
			#expect(cover.onMove(point))
			#expect(cover.onDrop(point, items))
		}
		#expect(drops == ["a center", "- left", "a left", "b top", "b center"])
		#expect(!cover.onMove(NSPoint(x: 900, y: 300)))
		RiftItemDrag.end()
		#expect(view.hitTest(middle) === (try content("a")))
	}
}

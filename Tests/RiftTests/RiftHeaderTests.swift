import AppKit
import RiftCore
import Testing

@testable import Rift

/// What presses above a pane do.
@MainActor
@Suite struct RiftHeaderTests {
	private let window = QueueWindow(
		contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled],
		backing: .buffered, defer: false)
	private let view: RiftView<String>

	init() {
		var configuration = RiftConfiguration()
		configuration.showsPaneHeaders = true
		configuration.headerStyle = .plain
		configuration.headerDragBehavior = .movePaneOrWindow
		configuration.topBarHeight = 38
		view = RiftView(configuration: configuration) { _ in NSView() }
		view.makePaneTopBar = { _, _ in
			let bar = RiftTabBarView<Int>()
			bar.tabs = [RiftTab(id: 1, title: "One")]
			return bar
		}
		view.paneTitle = { "Pane \($0)" }
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(view)
		view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
		view.setLayout(.split(RiftSplit(axis: .horizontal, first: .pane("a"), second: .pane("b"))))
		view.focusedPane = "a"
		view.layoutSubtreeIfNeeded()
	}

	private func event(_ type: NSEvent.EventType, _ place: NSPoint, clicks: Int = 1) -> NSEvent {
		NSEvent.mouseEvent(
			with: type, location: place, modifierFlags: [], timestamp: 0,
			windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks,
			pressure: 1)!
	}

	/// Presses, moves and lets go, and says which pane was dragged by that.
	private func drag(from point: NSPoint) throws -> String? {
		var dragged: String?
		view.onStructuralActivityChange = { [view] in
			if $0.contains(.paneDrag) { dragged = view.draggingPane }
		}
		let start = view.convert(point, to: nil)
		let end = NSPoint(x: start.x + 60, y: start.y - 60)
		window.queue(event(.leftMouseDragged, end))
		window.queue(event(.leftMouseUp, end))
		let hit = try #require(window.contentView?.hitTest(start))
		hit.mouseDown(with: event(.leftMouseDown, start))
		return dragged
	}

	private func header(_ pane: Int) throws -> RiftPaneHeaderView {
		let headers = view.subviews.compactMap { ($0 as? RiftPaneContainerView)?.header }
		return try #require(headers.first { $0.title == (pane == 0 ? "Pane a" : "Pane b") })
	}

	@Test func aPaneIsDraggedByAnyEmptyPartAboveIt() throws {
		// The title, the empty end of the header, and the bar beside its only tab.
		let title = try header(0)
		title.layoutSubtreeIfNeeded()
		for x in stride(from: CGFloat(12), to: 390, by: 60) {
			#expect(try drag(from: NSPoint(x: x, y: 52)) == "a", "\(x)")
			#expect(try drag(from: NSPoint(x: x + 400, y: 52)) == "b", "\(x)")
		}
		#expect(try drag(from: NSPoint(x: 372, y: 12)) == "a")
		#expect(try drag(from: NSPoint(x: 772, y: 12)) == "b")
		// Let go outside every window, they are still there.
		#expect(view.paneLayout?.paneIDs == ["a", "b"])
	}

	@Test func theOnlyPaneMovesTheWindow() {
		#expect(!view.headerMovesWindow(withOption: false))
		#expect(view.headerMovesWindow(withOption: true))
		view.setZoom("a")
		#expect(view.headerMovesWindow(withOption: false))
		view.setZoom(nil)
		view.setLayout(.pane("a"))
		#expect(view.headerMovesWindow(withOption: false))
	}

	@Test func onlyADoubleClickOnTheTitleEditsIt() throws {
		var names: [String] = []
		view.onRenamePane = { names.append("\($0) \($1)") }
		let header = try header(1)
		header.layoutSubtreeIfNeeded()
		func editor() -> NSTextField? {
			header.subviews.lazy.compactMap { $0 as? NSTextField }.first { $0.isEditable }
		}
		let place = try #require(
			header.subviews.lazy.compactMap { $0 as? NSTextField }.first { $0.stringValue == "Pane b" })
		let title = place.convert(NSPoint(x: place.bounds.midX, y: place.bounds.midY), to: nil)
		window.queue(event(.leftMouseUp, title))
		header.mouseDown(with: event(.leftMouseDown, title))
		#expect(editor() == nil)
		header.mouseDown(with: event(.leftMouseDown, title, clicks: 2))
		let field = try #require(editor())
		field.stringValue = "New"
		window.makeFirstResponder(nil)
		#expect(names == ["b New"])
		#expect(editor() == nil)
		view.paneRenamer = { _ in nil }
		window.queue(event(.leftMouseUp, title))
		header.mouseDown(with: event(.leftMouseDown, title, clicks: 2))
		#expect(editor() == nil)
	}

	@Test func aNewNameIsForWhatThePaneShowedWhenEditingStarted() throws {
		var shown = "First"
		var names: [String] = []
		view.paneRenamer = { _ in
			let edited = shown
			return { names.append("\(edited) to \($0)") }
		}
		let header = try header(1)
		header.layoutSubtreeIfNeeded()
		func edit(_ name: String?) throws {
			shown = "First"
			header.title = shown
			header.layoutSubtreeIfNeeded()
			let fields = { header.subviews.compactMap { $0 as? NSTextField } }
			let place = try #require(fields().first { $0.stringValue == "First" })
			let title = place.convert(NSPoint(x: place.bounds.midX, y: place.bounds.midY), to: nil)
			header.mouseDown(with: event(.leftMouseDown, title, clicks: 2))
			let field = try #require(fields().first { $0.isEditable })
			if let name { field.stringValue = name }
			shown = "Second"
			header.title = shown
			window.makeFirstResponder(nil)
		}
		try edit("New")
		#expect(names == ["First to New"])
		try edit(nil)
		#expect(names == ["First to New"])
	}
}

/// Hands out the events it was given when a drag is followed. The real thing stops the run loop
/// that the tests run in, which ends them all early and without a failure.
private final class QueueWindow: NSWindow {
	private var events: [NSEvent] = []

	func queue(_ event: NSEvent) { events.append(event) }

	override func trackEvents(
		matching mask: NSEvent.EventTypeMask, timeout: TimeInterval, mode: RunLoop.Mode,
		handler: (NSEvent?, UnsafeMutablePointer<ObjCBool>) -> Void
	) {
		var stop = ObjCBool(false)
		while !stop.boolValue { handler(events.isEmpty ? nil : events.removeFirst(), &stop) }
	}
}

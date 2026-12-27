import AppKit
import RiftCore
import Testing

@testable import Rift

@MainActor
@Suite struct RiftItemDropTests {
	private let window = NSWindow(
		contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
		backing: .buffered, defer: false)

	init() { window.isReleasedWhenClosed = false }

	@Test func aTabBarTakesItemsBetweenItsTabs() throws {
		let bar = RiftTabBarView<Int>(frame: NSRect(x: 0, y: 360, width: 600, height: 38))
		window.contentView?.addSubview(bar)
		bar.tabs = (0..<3).map { RiftTab(id: $0, title: "\($0)") }
		bar.selectedTab = 0
		#expect(bar.registeredDraggedTypes.isEmpty)
		var places: [Int] = []
		bar.onItemDrop = {
			places.append($1)
			return true
		}
		#expect(!bar.registeredDraggedTypes.isEmpty)
		bar.layoutSubtreeIfNeeded()
		for x in [4.0, 560] {
			let drag = Drag(at: NSPoint(x: x, y: 379))
			#expect(bar.draggingEntered(drag) == .copy)
			#expect(bar.performDragOperation(drag))
		}
		#expect(places == [0, 3])
		#expect(bar.draggingUpdated(Drag(at: NSPoint(x: 300, y: 100))) == [])
	}

	@Test func aPaneTakesItemsWhereThePointerIs() throws {
		let view = RiftView<String>(configuration: RiftConfiguration()) { _ in NSView() }
		window.contentView?.addSubview(view)
		view.frame = NSRect(x: 0, y: 0, width: 600, height: 360)
		view.setLayout(.pane("a"))
		var zones: [RiftDropZone] = []
		view.onItemDrop = { _, _, zone in
			zones.append(zone)
			return true
		}
		RiftItemDrag.begin()
		defer { RiftItemDrag.end() }
		let cover = try #require(view.hitTest(NSPoint(x: 300, y: 180)) as? RiftItemDropView)
		// In the window, up is up.
		for place in [
			NSPoint(x: 300, y: 180), NSPoint(x: 300, y: 355), NSPoint(x: 300, y: 5),
			NSPoint(x: 595, y: 180),
		] {
			let drag = Drag(at: place)
			#expect(cover.draggingUpdated(drag) == .copy)
			#expect(cover.performDragOperation(drag))
		}
		#expect(zones == [.center, .top, .bottom, .right])
	}

	@Test func theOuterEdgesAreForAllPanes() throws {
		let view = RiftView<String>(configuration: RiftConfiguration()) { _ in NSView() }
		window.contentView?.addSubview(view)
		view.frame = NSRect(x: 0, y: 0, width: 600, height: 360)
		view.setLayout(.pane("a").splitting("a", with: "b", edge: .right)!)
		#expect(view.itemDropTarget(at: CGPoint(x: 150, y: 10))?.pane == nil)
		#expect(view.itemDropTarget(at: CGPoint(x: 150, y: 10))?.zone == .top)
		#expect(view.itemDropTarget(at: CGPoint(x: 150, y: 10))?.indicator.width ?? 0 > 580)
		#expect(view.itemDropTarget(at: CGPoint(x: 150, y: 45))?.pane == "a")
		#expect(view.itemDropTarget(at: CGPoint(x: 150, y: 45))?.zone == .top)
		// A pane can be dragged there as well.
		let target = try #require(
			view.dropTarget(at: CGPoint(x: 150, y: 355), pane: "a", from: view))
		#expect(target.pane == nil)
		view.performDrop(of: "a", from: view, onto: target)
		#expect(view.paneLayout?.paneIDs == ["b", "a"])
		#expect(view.frame(of: "a")?.width == 600)
	}
}

/// Something on its way across a window.
private final class Drag: NSObject, NSDraggingInfo {
	let draggingLocation: NSPoint
	let draggingPasteboard = NSPasteboard(name: .drag)

	init(at place: NSPoint) { draggingLocation = place }

	let draggingDestinationWindow: NSWindow? = nil
	let draggingSourceOperationMask: NSDragOperation = [.move, .copy]
	let draggedImageLocation = NSPoint.zero
	let draggedImage: NSImage? = nil
	let draggingSource: Any? = nil
	let draggingSequenceNumber = 1
	var draggingFormation = NSDraggingFormation.default
	var animatesToDestination = false
	var numberOfValidItemsForDrop = 1
	let springLoadingHighlight = NSSpringLoadingHighlight.none
	func slideDraggedImage(to screenPoint: NSPoint) {}
	func enumerateDraggingItems(
		options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
		searchOptions: [NSPasteboard.ReadingOptionKey: Any],
		using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
	) {}
	func resetSpringLoading() {}
}

import AppKit
import RiftCore

/// A drag of something of the app's own, such as files in a sidebar.
///
/// Say when one begins and ends, and layouts with an `onItemDrop` take it at the edges and in the
/// middle of their panes, as they do a pane, whatever the content would make of it. Other drags are
/// left to the content.
@MainActor
public enum RiftItemDrag {
	public private(set) static var isActive = false

	public static func begin() { set(true) }
	public static func end() { set(false) }

	private static func set(_ active: Bool) {
		guard isActive != active else { return }
		isActive = active
		for view in RiftViewRegistry.views(of: NSView.self) {
			(view as? any RiftItemDropTarget)?.itemDragChanged()
		}
	}
}

@MainActor
protocol RiftItemDropTarget {
	func itemDragChanged()
}

/// Something above a pane that takes items by itself.
@MainActor
protocol RiftItemBar: NSView {}

/// Lies over the panes for as long as an item is dragged, since the views of their content may take
/// drops of the same types for themselves.
final class RiftItemDropView: NSView {
	/// The pointer has moved to a place in this view. Returns whether a drop there does anything.
	var onMove: (CGPoint) -> Bool = { _ in false }
	var onExit: () -> Void = {}
	var onDrop: (CGPoint, NSPasteboard) -> Bool = { _, _ in false }

	/// What takes items by itself at a place, if anything does.
	var bar: (CGPoint) -> NSView? = { _ in nil }
	/// The one that the pointer is over.
	private weak var currentBar: NSView?

	override var isFlipped: Bool { true }

	private func setBar(_ bar: NSView?, _ sender: (any NSDraggingInfo)?) {
		guard bar !== currentBar else { return }
		currentBar?.draggingExited(sender)
		currentBar = bar
		if bar != nil { onExit() }
	}

	private func place(_ info: any NSDraggingInfo) -> CGPoint {
		convert(info.draggingLocation, from: nil)
	}

	override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
		draggingUpdated(sender)
	}

	override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
		setBar(bar(place(sender)), sender)
		if let currentBar { return currentBar.draggingUpdated(sender) }
		guard onMove(place(sender)) else { return [] }
		return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .move
	}

	override func draggingExited(_ sender: (any NSDraggingInfo)?) {
		setBar(nil, sender)
		onExit()
	}

	override func draggingEnded(_ sender: any NSDraggingInfo) { draggingExited(sender) }

	override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
		if let bar = bar(place(sender)) {
			currentBar = nil
			return bar.performDragOperation(sender)
		}
		onExit()
		return onDrop(place(sender), sender.draggingPasteboard)
	}
}

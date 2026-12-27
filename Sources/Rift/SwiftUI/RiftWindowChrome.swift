import AppKit
import SwiftUI

/// An empty part of a view that moves the window, and does what a titlebar does when it is
/// double-clicked. Put it behind the buttons of a row that takes the place of the titlebar. In a view
/// above a pane (`RiftLayoutView.paneTopBar`), it does what the pane's header does instead.
public struct RiftWindowDragArea: NSViewRepresentable {
	public init() {}

	public func makeNSView(context: Context) -> NSView { RiftSidebarTitleRowView() }
	public func updateNSView(_ view: NSView, context: Context) {}

	public func sizeThatFits(
		_ proposal: ProposedViewSize, nsView: NSView, context: Context
	) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}

extension View {
	/// Takes the titlebar away from the window this is in, but for its buttons, which are centred in a
	/// row at the top (see `RiftHeadlessWindow`).
	///
	/// The content still has to ignore the safe area to be drawn up there.
	public func riftHeadlessWindow(rowHeight: CGFloat) -> some View {
		background { RiftHeadlessWindowMaker(rowHeight: rowHeight) }
	}
}

private struct RiftHeadlessWindowMaker: NSViewRepresentable {
	let rowHeight: CGFloat

	func makeNSView(context: Context) -> RiftHeadlessWindowView {
		RiftHeadlessWindowView(rowHeight: rowHeight)
	}

	func updateNSView(_ view: RiftHeadlessWindowView, context: Context) {
		view.rowHeight = rowHeight
	}
}

private final class RiftHeadlessWindowView: NSView {
	var rowHeight: CGFloat { didSet { headless?.rowHeight = rowHeight } }
	private var headless: RiftHeadlessWindow?

	init(rowHeight: CGFloat) {
		self.rowHeight = rowHeight
		super.init(frame: .zero)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func viewWillMove(toWindow newWindow: NSWindow?) {
		super.viewWillMove(toWindow: newWindow)
		guard newWindow !== window else { return }
		headless?.restore()
		headless = nil
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		guard let window, headless == nil else { return }
		headless = RiftHeadlessWindow(window: window, rowHeight: rowHeight)
	}
}

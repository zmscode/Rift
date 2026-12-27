import CoreGraphics
import RiftCore

/// The finer points of a sidebar and its toggle button.
public struct RiftSidebarConfiguration: Equatable, Sendable {
	/// How narrow and how wide the sidebar can be. A small container allows less.
	public var widthLimits = RiftSidebarMath.minimumWidth...480
	/// What the sidebar leaves for the content at least. `nil` is 40% of the container.
	public var contentMinimumWidth: CGFloat?
	/// Whether the top of the sidebar is a row that moves the window, with the sidebar's buttons in
	/// it. Without one, the sidebar's content gets the clicks there.
	public var showsTitleRow = true
	/// Whether the window can't be made narrower than `RiftSidebarContainerView.windowMinimumWidth`.
	public var managesWindowMinimumWidth = true

	// The toggle button

	/// What it shows and hides, for its label.
	public var name = "Sidebar"
	public var togglePlacement = RiftSidebarTogglePlacement.windowButtons
	/// Where the window buttons and the space after them end, for a toggle at the far edge.
	public var windowButtonRoom: CGFloat = 76
	/// The height of the row a toggle at the far edge is centred in. `nil` goes by the density.
	public var toggleRowHeight: CGFloat?
	/// The size of a toggle at the far edge, and what is between it and the edge.
	public var toggleSize: CGFloat = 28
	public var toggleMargin: CGFloat = 6
	/// The point size of its symbol.
	public var toggleSymbolSize: CGFloat = 13
	/// How round what shows behind it is while the pointer is over it. `nil` makes it a circle.
	public var toggleCornerRadius: CGFloat?

	public init() {}
}

/// What the content of a sidebar has to know to lay out a title row of its own.
public struct RiftSidebarTitleInsets: Equatable, Sendable {
	/// Room to keep clear at each end, for the window buttons and the toggle.
	public var leading: CGFloat = 0
	public var trailing: CGFloat = 0

	public init(leading: CGFloat = 0, trailing: CGFloat = 0) {
		self.leading = leading
		self.trailing = trailing
	}
}

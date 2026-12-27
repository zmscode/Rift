import AppKit
import Observation
import RiftCore
import SwiftUI

/// A sidebar beside your content, for SwiftUI (see `RiftSidebarContainerView`). Put a
/// `RiftLayoutView` in the content and its pane headers keep room for the window buttons and the
/// sidebar's toggle as the sidebar folds.
///
/// ```swift
/// @State var collapsed = false
/// @State var width: CGFloat = 240
/// RiftSidebarSplitView(isCollapsed: $collapsed, width: $width) {
///     MySidebar()
/// } content: {
///     RiftLayoutView(layout: $layout) { pane in MyPane(pane) }
/// }
/// ```
public struct RiftSidebarSplitView<Sidebar: View, Content: View>: NSViewRepresentable {
	@Binding private var isCollapsed: Bool
	@Binding private var width: CGFloat
	private let position: RiftSidebarPosition
	private let density: RiftChromeDensity
	private let preservesWindowWidth: Bool
	private let swipe: RiftSidebarSwipe
	private let animationStyle: RiftAnimationStyle
	private let hidesToggleButton: Bool
	private let onCollapseProgressChange: ((CGFloat) -> Void)?
	private let onPositionChange: ((RiftSidebarPosition) -> Void)?
	private let onDensityChange: ((RiftChromeDensity) -> Void)?
	private let accessories: [RiftSidebarAccessory]
	private let footerAccessories: [RiftSidebarAccessory]
	private let toggleShortcut: String?
	private let theme: RiftThemeSelection?
	private let configuration: RiftSidebarConfiguration
	private let sidebar: Sidebar
	private let content: Content

	/// - Parameters:
	///   - isCollapsed: whether the sidebar is folded away; written when the user folds it.
	///   - width: the sidebar's open width; written when the user resizes it.
	///   - preservesWindowWidth: keep the window's width when folding (the content takes the
	///     space) instead of shrinking and growing the window.
	///   - animationStyle: the fold uses this style's chrome curve.
	///   - accessories: the sidebar's own buttons, in its title row beside the toggle; the ones
	///     that don't fit go into a "more" menu.
	///   - footerAccessories: round icon buttons in a 40pt footer row along the sidebar's bottom,
	///     from its trailing edge inward. The sidebar's content ends above the footer.
	///   - onPositionChange, onDensityChange: the user picked a side or density from the toggle
	///     button's right-click menu. Give either to show the menu.
	///   - configuration: limits to the width, and where the toggle button is.
	public init(
		isCollapsed: Binding<Bool>,
		width: Binding<CGFloat> = .constant(RiftSidebarMath.defaultWidth),
		position: RiftSidebarPosition = .left,
		density: RiftChromeDensity = .comfortable,
		preservesWindowWidth: Bool = true,
		swipe: RiftSidebarSwipe = .swipe,
		animationStyle: RiftAnimationStyle = .snappy,
		hidesToggleButton: Bool = false,
		onCollapseProgressChange: ((CGFloat) -> Void)? = nil,
		onPositionChange: ((RiftSidebarPosition) -> Void)? = nil,
		onDensityChange: ((RiftChromeDensity) -> Void)? = nil,
		accessories: [RiftSidebarAccessory] = [],
		footerAccessories: [RiftSidebarAccessory] = [],
		toggleShortcut: String? = nil,
		theme: RiftThemeSelection? = nil,
		configuration: RiftSidebarConfiguration = RiftSidebarConfiguration(),
		@ViewBuilder sidebar: () -> Sidebar,
		@ViewBuilder content: () -> Content
	) {
		_isCollapsed = isCollapsed
		_width = width
		self.position = position
		self.density = density
		self.preservesWindowWidth = preservesWindowWidth
		self.swipe = swipe
		self.animationStyle = animationStyle
		self.hidesToggleButton = hidesToggleButton
		self.onCollapseProgressChange = onCollapseProgressChange
		self.onPositionChange = onPositionChange
		self.onDensityChange = onDensityChange
		self.accessories = accessories
		self.footerAccessories = footerAccessories
		self.toggleShortcut = toggleShortcut
		self.theme = theme
		self.configuration = configuration
		self.sidebar = sidebar()
		self.content = content()
	}

	public final class Coordinator {
		var parent: RiftSidebarSplitView
		fileprivate let titleInsets = RiftSidebarTitleInsetsModel()

		init(_ parent: RiftSidebarSplitView) { self.parent = parent }
	}

	public func makeCoordinator() -> Coordinator { Coordinator(self) }

	private typealias SidebarHost = NSHostingView<
		RiftSidebarHosted<RiftSidebarTitleRoom<Sidebar>>
	>
	private typealias ContentHost = NSHostingView<RiftSidebarHosted<Content>>

	public func makeNSView(context: Context) -> RiftSidebarContainerView {
		let coordinator = context.coordinator
		let sidebarHost = SidebarHost(rootView: sidebarRoot(context))
		let contentHost = ContentHost(rootView: contentRoot(context))
		// The container sizes both. With the default options every resize measures all of them again.
		sidebarHost.sizingOptions = []
		contentHost.sizingOptions = []
		let view = RiftSidebarContainerView(sidebar: sidebarHost, content: contentHost)
		view.onTitleInsetsChange = { coordinator.titleInsets.value = $0 }
		view.configuration = configuration
		view.width = width
		if isCollapsed { view.setCollapsed(true, animated: false) }
		view.onCollapsedChange = { coordinator.parent.isCollapsed = $0 }
		view.onWidthChange = { coordinator.parent.width = $0 }
		view.onCollapseProgressChange = { coordinator.parent.onCollapseProgressChange?($0) }
		apply(to: view)
		return view
	}

	public func updateNSView(_ view: RiftSidebarContainerView, context: Context) {
		context.coordinator.parent = self
		(view.sidebarView as? SidebarHost)?.rootView = sidebarRoot(context)
		(view.contentView as? ContentHost)?.rootView = contentRoot(context)
		if view.configuration != configuration { view.configuration = configuration }
		apply(to: view)
		if view.width != width { view.width = width }
		if view.isCollapsed != isCollapsed { view.setCollapsed(isCollapsed, animated: true) }
		view.refreshChrome()
	}

	/// The sidebar content, told how tall the title row is and what is in it already.
	private func sidebarRoot(_ context: Context) -> RiftSidebarHosted<RiftSidebarTitleRoom<Sidebar>> {
		var environment = context.environment
		environment.riftSidebarTitleRowHeight = RiftSidebarMath.titleRowHeight(density: density)
		environment.riftThemeSelection = theme
		return RiftSidebarHosted(
			environment: environment,
			content: RiftSidebarTitleRoom(
				insets: context.coordinator.titleInsets, content: sidebar))
	}

	private func contentRoot(_ context: Context) -> RiftSidebarHosted<Content> {
		RiftSidebarHosted(environment: context.environment, content: content)
	}

	/// Fills the space it is offered (see `RiftLayoutView.sizeThatFits`), but is never narrower
	/// than the window minimum: SwiftUI sets the window's minimum size from its content, so this
	/// is what stops the window being dragged narrower than the sidebar allows.
	public func sizeThatFits(
		_ proposal: ProposedViewSize, nsView: RiftSidebarContainerView, context: Context
	) -> CGSize? {
		// Never nil, which would mean measuring after all, as when only one length is asked for.
		let size = proposal.replacingUnspecifiedDimensions()
		let minimum = nsView.managesWindowMinimumWidth ? nsView.windowMinimumWidth : 0
		return CGSize(width: max(size.width, minimum), height: size.height)
	}

	private func apply(to view: RiftSidebarContainerView) {
		view.accessories = accessories
		view.footerAccessories = footerAccessories
		if view.toggleShortcut != toggleShortcut { view.toggleShortcut = toggleShortcut }
		if view.theme != theme { view.theme = theme }
		if view.position != position { view.position = position }
		if view.density != density { view.density = density }
		view.preservesWindowWidth = preservesWindowWidth
		view.swipe = swipe
		view.foldCurve = animationStyle.chromeCurve
		view.onPositionChange = onPositionChange
		view.onDensityChange = onDensityChange
		if view.hidesToggleButton != hidesToggleButton {
			view.hidesToggleButton = hidesToggleButton
		}
	}
}

/// What is on one side of the container. A view hosted by AppKit starts with an environment of its own,
/// so it is given the one around the container.
private struct RiftSidebarHosted<Content: View>: View {
	let environment: EnvironmentValues
	let content: Content

	var body: some View {
		content
			.environment(\.self, environment)
			.ignoresSafeArea()
	}
}

@Observable
private final class RiftSidebarTitleInsetsModel {
	var value = RiftSidebarTitleInsets()
}

/// Tells the sidebar's content of its insets, which change without the views around it.
private struct RiftSidebarTitleRoom<Content: View>: View {
	let insets: RiftSidebarTitleInsetsModel
	let content: Content

	var body: some View { content.environment(\.riftSidebarTitleInsets, insets.value) }
}

private struct RiftSidebarTitleRowHeightKey: EnvironmentKey {
	static let defaultValue: CGFloat = 0
}

private struct RiftSidebarTitleInsetsKey: EnvironmentKey {
	static let defaultValue = RiftSidebarTitleInsets()
}

extension EnvironmentValues {
	/// Inside a `RiftSidebarSplitView` sidebar: the height of its title row (the toggle and the
	/// sidebar's buttons sit in it, and it drags the window). Start your content below it.
	public var riftSidebarTitleRowHeight: CGFloat {
		get { self[RiftSidebarTitleRowHeightKey.self] }
		set { self[RiftSidebarTitleRowHeightKey.self] = newValue }
	}

	/// Inside a `RiftSidebarSplitView` sidebar whose toggle is at the far edge: the room to keep clear
	/// in a title row, for the window buttons and the toggle.
	public var riftSidebarTitleInsets: RiftSidebarTitleInsets {
		get { self[RiftSidebarTitleInsetsKey.self] }
		set { self[RiftSidebarTitleInsetsKey.self] = newValue }
	}
}

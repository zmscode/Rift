import CoreGraphics
import Foundation

/// The numbers behind a tab bar: sizes, tab widths and frames, scrolling, the dragged tab's
/// rubber-banded position, where a dragged tab lands, and each tab's own layout.
public enum RiftTabBarMath {
	/// The widest a tab grows.
	public static let maximumTabWidth: CGFloat = 240
	/// The narrowest a tab shrinks before the bar scrolls.
	public static let minimumTabWidth: CGFloat = 64
	/// The gap between neighbouring tabs.
	public static let tabGap: CGFloat = 1
	/// How far the pointer moves before a press on a tab becomes a drag.
	public static let dragThreshold: CGFloat = 4
	/// How long a dragged pane hovers over a tab before the tab pulses.
	public static let springLoadDelay: TimeInterval = 0.32
	/// The geometry timing's nominal duration (the slide itself is a spring; see
	/// `RiftTabAnimation`).
	public static let geometryDuration: TimeInterval = 0.28
	/// The selected tab's and hover's corner radius (capped at half the tab's height).
	public static let tabCornerRadius: CGFloat = 16.5
	/// How far a dragged tab (and the track that follows it) can travel past the strip's ends.
	public static let trackOvershoot: CGFloat = 60
	/// The track's corner radius.
	public static let trackCornerRadius: CGFloat = 40

	/// The bar's buttons (new tab): 34pt square, 32 in compact density; 2pt less with one tab.
	public static func buttonSize(density: RiftChromeDensity, tabCount: Int = 2) -> CGFloat {
		(density == .compact ? 32 : 34) - (tabCount == 1 ? 2 : 0)
	}

	/// A tab's height: 30pt, 28 in compact density.
	public static func tabHeight(density: RiftChromeDensity) -> CGFloat {
		density == .compact ? 28 : 30
	}

	/// The gap between the bar's buttons and the tab track: 6pt, 4 in compact density.
	public static func spacing(density: RiftChromeDensity) -> CGFloat {
		density == .compact ? 4 : 6
	}

	/// Each tab's width: the available width shared out (less the 1pt gaps), capped at 240 unless
	/// `fills` (and there are at least two tabs), and never under 64.
	public static func tabWidth(available: CGFloat, count: Int, fills: Bool) -> CGFloat {
		guard count > 0 else { return maximumTabWidth }
		let shared = (available - CGFloat(count - 1) * tabGap) / CGFloat(count)
		let width = (fills && count > 1) || shared < maximumTabWidth ? shared : maximumTabWidth
		return max(width, minimumTabWidth)
	}

	/// Tab frames in a row starting at `leading`, 1pt apart, `height` tall and centred on `midY`.
	public static func tabFrames(
		leading: CGFloat, width: CGFloat, count: Int, midY: CGFloat, height: CGFloat
	) -> [CGRect] {
		(0..<max(count, 0)).map { index in
			CGRect(
				x: leading + (width + tabGap) * CGFloat(index), y: (midY - height / 2).rounded(),
				width: width, height: height)
		}
	}

	/// The width of all tabs side by side.
	public static func contentWidth(tabWidth: CGFloat, count: Int) -> CGFloat {
		guard count > 0 else { return 0 }
		return tabWidth * CGFloat(count) + CGFloat(count - 1) * tabGap
	}

	/// How far the tabs can scroll: the overflow beyond the track less 2pt at each end.
	public static func maximumScrollOffset(tabWidth: CGFloat, count: Int, trackWidth: CGFloat)
		-> CGFloat
	{
		max(0, contentWidth(tabWidth: tabWidth, count: count) - (trackWidth - 4))
	}

	/// The scroll offset that brings `tab` (in content coordinates, 0 at the first tab) inside the
	/// track with a 2pt inset, moving as little as possible.
	public static func revealingOffset(
		current: CGFloat, tabMinX: CGFloat, tabMaxX: CGFloat, trackWidth: CGFloat, maximum: CGFloat
	) -> CGFloat {
		var offset = current
		let visibleWidth = trackWidth - 4
		if tabMinX < offset { offset = tabMinX }
		if tabMaxX > offset + visibleWidth { offset = tabMaxX - visibleWidth }
		return min(max(offset, 0), maximum)
	}

	/// A value pulled past `lower...upper` resists: it can travel at most 60pt beyond, easing in
	/// as `1 − e^(−overshoot / 180)`.
	public static func rubberBanded(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
		let upper = max(upper, lower)
		if value < lower { return lower - (1 - exp(-(lower - value) / 180)) * 60 }
		if value > upper { return upper + (1 - exp(-(value - upper) / 180)) * 60 }
		return value
	}

	/// Where a dragged tab sits: its start origin moved with the pointer, kept to the track (with
	/// rubber-banding past either end).
	public static func draggedOrigin(
		pointer: CGPoint, startPointer: CGPoint, startOrigin: CGPoint, size: CGSize, track: CGRect
	) -> CGPoint {
		let x = startOrigin.x + (pointer.x - startPointer.x)
		let y = startOrigin.y + (pointer.y - startPointer.y)
		return CGPoint(
			x: rubberBanded(x, lower: track.minX, upper: track.maxX - size.width),
			y: rubberBanded(y, lower: track.minY, upper: track.maxY - size.height))
	}

	/// The slot a dragged tab moves to, given its centre and the slots' centres. It moves past a
	/// neighbour once its centre is beyond the midpoint between the two slots by a tenth of their
	/// distance (at most 8pt), which keeps it from flickering between two slots.
	public static func reorderedIndex(draggedMidX x: CGFloat, current: Int, slotMidXs: [CGFloat])
		-> Int
	{
		guard slotMidXs.indices.contains(current) else { return current }
		func margin(_ a: CGFloat, _ b: CGFloat) -> CGFloat { min((b - a) * 0.1, 8) }
		var index = current
		while index + 1 < slotMidXs.count {
			let a = slotMidXs[index]
			let b = slotMidXs[index + 1]
			if x <= (a + b) / 2 + margin(a, b) { break }
			index += 1
		}
		if index != current { return index }
		while index > 0 {
			let a = slotMidXs[index - 1]
			let b = slotMidXs[index]
			if x >= (a + b) / 2 - margin(a, b) { break }
			index -= 1
		}
		return index
	}

	/// Whether the divider at a tab's leading edge shows: not before the first tab, nor beside the
	/// selected, hovered or dragged tab (whose surfaces already set them apart).
	public static func showsDivider(atTab index: Int, highlighted: Set<Int>) -> Bool {
		index > 0 && !highlighted.contains(index) && !highlighted.contains(index - 1)
	}
}

/// How the tabs of a bar stand in it.
public enum RiftTabShape: Hashable, Sendable {
	/// Capsules on a track.
	case capsule
	/// Tabs that stand on the bottom edge of the bar. The selected one runs into what is under it.
	case attached(RiftAttachedTabs = RiftAttachedTabs())

	public var attachedTabs: RiftAttachedTabs? {
		if case .attached(let tabs) = self { tabs } else { nil }
	}
}

/// The sizes of tabs that stand on the bottom edge of their bar.
public struct RiftAttachedTabs: Hashable, Sendable {
	/// The widest a tab grows, and the narrowest it shrinks before the bar scrolls.
	public var maximumWidth: CGFloat = 200
	public var minimumWidth: CGFloat = 72
	public var gap: CGFloat = 2
	/// From the top of the bar to the tabs.
	public var topInset: CGFloat = 7
	/// How round the selected tab's upper corners are.
	public var cornerRadius: CGFloat = 8
	/// How far its sides curve out at the foot.
	public var footRadius: CGFloat = 6
	/// The new-tab button, which follows the last tab.
	public var buttonSize: CGFloat = 26
	/// What is left under a tab's title and highlight, which would look too low without it.
	public var lift: CGFloat = 1

	public init() {}

	/// The outline of the selected tab, in a rectangle that is wider by the feet (y down). It starts
	/// at the end of the left foot and ends at that of the right one, `rise` above the lower edge.
	public func outline(in size: CGSize, inset: CGFloat = 0, rise: CGFloat = 0) -> CGPath {
		let foot = min(footRadius, size.height / 2)
		let left = foot + inset
		let right = size.width - foot - inset
		let radius = max(0, min(cornerRadius, (right - left) / 2, size.height / 2) - inset)
		let bottom = size.height - rise
		let path = CGMutablePath()
		path.move(to: CGPoint(x: 0, y: bottom))
		path.addArc(
			tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: inset),
			radius: left)
		path.addArc(
			tangent1End: CGPoint(x: left, y: inset), tangent2End: CGPoint(x: right, y: inset),
			radius: radius)
		path.addArc(
			tangent1End: CGPoint(x: right, y: inset), tangent2End: CGPoint(x: right, y: bottom),
			radius: radius)
		path.addArc(
			tangent1End: CGPoint(x: right, y: bottom),
			tangent2End: CGPoint(x: size.width, y: bottom), radius: left)
		path.addLine(to: CGPoint(x: size.width, y: bottom))
		return path
	}
}

/// Where a tab bar's pieces go.
public struct RiftTabBarLayout: Equatable, Sendable {
	/// The new-tab button, or `nil` when the bar has none.
	public var newTabButtonFrame: CGRect?
	/// The strip the tabs scroll in.
	public var trackFrame: CGRect
	/// What can be seen of the tabs: the strip, and room for what sticks out of them.
	public var clipFrame: CGRect
	public var tabWidth: CGFloat
	/// Each tab's frame in the bar, scrolled.
	public var tabFrames: [CGRect]
	/// The scroll offset applied, kept in range.
	public var scrollOffset: CGFloat
	public var maximumScrollOffset: CGFloat

	/// Lays out `count` tabs in `bounds`.
	///
	/// - Parameters:
	///   - leadingInset: room kept at the leading edge (for the window buttons).
	///   - trailingInset: room kept at the trailing edge.
	///   - showsNewTabButton: a 34pt (32 compact) button after the track.
	///   - fills: tabs share all the room instead of stopping at 240pt.
	///   - heldTabWidth: keep this tab width (while the pointer stays after closing a tab).
	///   - shape: attached tabs have sizes of their own, which `density` and `fills` don't change.
	public static func resolve(
		bounds: CGRect, count: Int, density: RiftChromeDensity, leadingInset: CGFloat = 0,
		trailingInset: CGFloat = 0, showsNewTabButton: Bool = true, fills: Bool = false,
		scrollOffset: CGFloat = 0, heldTabWidth: CGFloat? = nil, shape: RiftTabShape = .capsule
	) -> RiftTabBarLayout {
		if let tabs = shape.attachedTabs {
			return resolve(
				tabs, bounds: bounds, count: count, leadingInset: leadingInset,
				trailingInset: trailingInset, showsNewTabButton: showsNewTabButton,
				scrollOffset: scrollOffset, heldTabWidth: heldTabWidth)
		}
		let button = RiftTabBarMath.buttonSize(density: density, tabCount: count)
		let spacing = RiftTabBarMath.spacing(density: density)
		let midY = bounds.midY
		let trackMinX = bounds.minX + leadingInset + 2
		var trackMaxX = bounds.maxX - trailingInset - 2
		var buttonFrame: CGRect?
		if showsNewTabButton {
			let x = trackMaxX - button
			buttonFrame = CGRect(x: x, y: (midY - button / 2).rounded(), width: button, height: button)
			trackMaxX = x - RiftTabBarMath.trailingSpacing(density: density)
		}
		let height = RiftTabBarMath.tabHeight(density: density)
		let track = CGRect(
			x: trackMinX, y: (midY - height / 2).rounded(), width: max(0, trackMaxX - trackMinX),
			height: height)
		let fitted = RiftTabBarMath.tabWidth(available: track.width, count: count, fills: fills)
		let width = heldTabWidth.map { min($0, max(fitted, RiftTabBarMath.minimumTabWidth)) } ?? fitted
		let maximum = RiftTabBarMath.maximumScrollOffset(
			tabWidth: width, count: count, trackWidth: track.width)
		let offset = min(max(scrollOffset, 0), maximum)
		let frames = RiftTabBarMath.tabFrames(
			leading: track.minX - offset, width: width, count: count,
			midY: midY, height: height)
		return RiftTabBarLayout(
			newTabButtonFrame: buttonFrame, trackFrame: track,
			clipFrame: track.insetBy(dx: -2, dy: -4), tabWidth: width, tabFrames: frames,
			scrollOffset: offset, maximumScrollOffset: maximum)
	}

	private static func resolve(
		_ tabs: RiftAttachedTabs, bounds: CGRect, count: Int, leadingInset: CGFloat,
		trailingInset: CGFloat, showsNewTabButton: Bool, scrollOffset: CGFloat,
		heldTabWidth: CGFloat?
	) -> RiftTabBarLayout {
		let top = min(tabs.topInset, bounds.height)
		let leading = bounds.minX + leadingInset + tabs.footRadius
		let trailing =
			bounds.maxX - trailingInset - tabs.footRadius
			- (showsNewTabButton ? tabs.buttonSize + 2 : 0)
		let track = CGRect(
			x: leading, y: bounds.minY + top, width: max(0, trailing - leading),
			height: bounds.height - top)
		let gaps = CGFloat(max(count - 1, 0)) * tabs.gap
		let shared = count > 0 ? (track.width - gaps) / CGFloat(count) : tabs.maximumWidth
		let fitted = max(tabs.minimumWidth, min(shared, tabs.maximumWidth)).rounded(.down)
		let width = heldTabWidth.map { min($0, fitted) } ?? fitted
		let content = width * CGFloat(count) + gaps
		let maximum = max(0, content - track.width)
		let offset = min(max(scrollOffset, 0), maximum)
		let frames = (0..<max(count, 0)).map { index in
			CGRect(
				x: track.minX - offset + (width + tabs.gap) * CGFloat(index), y: track.minY,
				width: width, height: track.height)
		}
		let end = min(frames.last?.maxX ?? track.minX, track.maxX)
		let middle = track.midY - tabs.lift
		let button = CGRect(
			x: end + tabs.footRadius, y: (middle - tabs.buttonSize / 2).rounded(),
			width: tabs.buttonSize, height: tabs.buttonSize)
		return RiftTabBarLayout(
			newTabButtonFrame: showsNewTabButton ? button : nil, trackFrame: track,
			clipFrame: track.insetBy(dx: -tabs.footRadius, dy: 0), tabWidth: width,
			tabFrames: frames, scrollOffset: offset, maximumScrollOffset: maximum)
	}
}

/// Where a tab's own pieces go.
public struct RiftTabItemLayout: Equatable, Sendable {
	public var hoverFrame: CGRect
	public var cornerRadius: CGFloat
	/// The 1 × 18 line at the tab's leading edge.
	public var dividerFrame: CGRect
	public var closeButtonFrame: CGRect
	/// The 16pt icon before the title, when the tab has one.
	public var iconFrame: CGRect?
	public var titleFrame: CGRect

	/// Lays out a tab of `size`. The close button is 22pt, centred, its glyph 5pt (4pt compact)
	/// from the trailing edge; the title runs from 12pt (3pt after an icon) to 4pt before the close
	/// button, or to 12pt from the end while the button is hidden.
	///
	/// `scale` (sidebar rows: the text size over 13) scales the close button and the corner radius,
	/// each rounded down to whole points; a sidebar row also takes no compact shift.
	///
	/// In an attached tab the highlight stays 2pt clear of the edges, and the close button is 20pt.
	public static func resolve(
		size: CGSize, density: RiftChromeDensity, showsCloseButton: Bool, hasIcon: Bool = false,
		vertical: Bool = false, scale: CGFloat = 1, shape: RiftTabShape = .capsule
	) -> RiftTabItemLayout {
		if let tabs = shape.attachedTabs, !vertical {
			return resolve(tabs, size: size, showsCloseButton: showsCloseButton, hasIcon: hasIcon)
		}
		let bounds = CGRect(origin: .zero, size: size)
		let cap = scale == 1 ? RiftTabBarMath.tabCornerRadius : (RiftTabBarMath.tabCornerRadius * scale).rounded(.down)
		let radius = min(cap, min(size.width, size.height) / 2)
		let compactShift: CGFloat = density == .compact && !vertical ? 1 : 0
		let close: CGFloat = scale == 1 ? 22 : (22 * scale).rounded(.down)
		let closeX = size.width - (12 - compactShift) - close + 7 + compactShift
		let closeFrame = CGRect(
			x: closeX, y: ((size.height - close) / 2).rounded(), width: close, height: close)
		let icon = hasIcon
			? CGRect(
				x: density == .compact ? 8 : 10, y: ((size.height - 16) / 2).rounded(), width: 16,
				height: 16)
			: nil
		let titleMinX: CGFloat = icon.map { $0.maxX + 3 } ?? 12
		let titleMaxX = showsCloseButton ? closeFrame.minX - 4 : size.width - 12
		let titleHeight: CGFloat = 16
		return RiftTabItemLayout(
			hoverFrame: bounds, cornerRadius: radius,
			dividerFrame: CGRect(x: -1, y: ((size.height - 18) / 2).rounded(), width: 1, height: 18),
			closeButtonFrame: closeFrame, iconFrame: icon,
			titleFrame: CGRect(
				x: titleMinX, y: ((size.height - titleHeight) / 2).rounded(),
				width: max(0, titleMaxX - titleMinX), height: titleHeight))
	}

	private static func resolve(
		_ tabs: RiftAttachedTabs, size: CGSize, showsCloseButton: Bool, hasIcon: Bool
	) -> RiftTabItemLayout {
		let middle = size.height / 2 - tabs.lift
		func centred(x: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
			CGRect(x: x, y: (middle - height / 2).rounded(), width: max(0, width), height: height)
		}
		let highlight = max(0, size.height - 2 * (2 + tabs.lift))
		let close = centred(x: size.width - 6 - 20, width: 20, height: 20)
		let icon = hasIcon ? centred(x: 10, width: 16, height: 16) : nil
		let title = icon.map { $0.maxX + 5 } ?? 12
		return RiftTabItemLayout(
			hoverFrame: centred(x: 2, width: size.width - 4, height: highlight),
			cornerRadius: max(0, tabs.cornerRadius - 2),
			dividerFrame: centred(x: -tabs.gap / 2 - 0.5, width: 1, height: 16),
			closeButtonFrame: close, iconFrame: icon,
			titleFrame: centred(
				x: title, width: (showsCloseButton ? close.minX - 4 : size.width - 12) - title,
				height: 16))
	}
}

extension RiftTabBarMath {
	/// The tab selected after closing the one at `index` of `count`: the next tab, or the one
	/// before it when it was last; `nil` when none is left.
	public static func selectionAfterClosing(index: Int, count: Int) -> Int? {
		guard count > 1 else { return nil }
		return index + 1 < count ? index : index - 1
	}
}

/// How a tab animation eases.
public enum RiftTabEasing: String, Sendable, Hashable, CaseIterable {
	/// The cubic curve (0.2, 0.9, 0.3, 1).
	case production
	/// A critically damped spring (mass 1, stiffness 520), lasting its settling time.
	case spring
	case linear, easeIn, easeOut, easeInOut

	/// The production curve's control points.
	public static let productionControlPoints: (Float, Float, Float, Float) = (0.2, 0.9, 0.3, 1)
	public static let springMass: Double = 1
	public static let springStiffness: Double = 520
	/// Critical damping: 2√(stiffness × mass) ≈ 45.6.
	public static let springDamping: Double = 2 * (springStiffness * springMass).squareRoot()
}

/// One tab animation's length and easing.
public struct RiftTabTiming: Sendable, Hashable {
	public var duration: TimeInterval
	public var easing: RiftTabEasing

	public init(_ duration: TimeInterval, _ easing: RiftTabEasing = .production) {
		self.duration = duration
		self.easing = easing
	}
}

/// The tab bar's animation timings.
public struct RiftTabAnimation: Sendable, Hashable {
	/// Tabs sliding to new places (and the selection with them): a spring.
	public var geometry = RiftTabTiming(0.28, .spring)
	/// A tab appearing.
	public var insertion = RiftTabTiming(0.22)
	/// A dropped tab returning to its slot.
	public var tabReturn = RiftTabTiming(0.42, .easeInOut)
	/// The other tabs settling after a drop.
	public var returnLayout = RiftTabTiming(0.4, .spring)
	/// The hover highlight fading in and out.
	public var hover = RiftTabTiming(0.14)
	/// Dividers fading in and out.
	public var divider = RiftTabTiming(0.2)
	/// A title starting to fade at its end.
	public var titleClipping = RiftTabTiming(0.25)

	public init() {}

	public static let standard = RiftTabAnimation()
}

extension RiftTabBarMath {
	/// How long a dragged pane hovers over a tab before the tab pulses; it opens the same time
	/// after that.
	public static let springLoadPulseDuration: TimeInterval = 0.32

	/// The gap between the tabs and the buttons after them: 8pt, 6 compact.
	public static func trailingSpacing(density: RiftChromeDensity) -> CGFloat {
		density == .compact ? 6 : 8
	}

	/// How much of a title that doesn't fit fades out at its end: the last 20pt (or all of it,
	/// when narrower), as a gradient location from 0 to 1. `nil` when it fits (within 4pt).
	public static func titleFadeStart(titleWidth: CGFloat, fieldWidth: CGFloat) -> CGFloat? {
		guard fieldWidth > 0, titleWidth > fieldWidth - 4 else { return nil }
		return max(0, (fieldWidth - min(fieldWidth, 20)) / fieldWidth)
	}

	/// The pane-drop placeholder's corner radius: half its shorter side, at most 16.5.
	public static func placeholderCornerRadius(_ size: CGSize) -> CGFloat {
		min(min(size.width, size.height) / 2, tabCornerRadius)
	}
}

/// The numbers behind a sidebar tab list.
public enum RiftTabListMath {
	/// The sidebar title size for each text size: 11, 13 and 15pt.
	public static func titlePointSize(_ size: RiftSidebarTextSize) -> CGFloat {
		switch size {
		case .small: 11
		case .medium: 13
		case .large: 15
		}
	}

	/// How much sidebar sizes scale: the title size over 13.
	public static func scale(_ size: RiftSidebarTextSize) -> CGFloat { titlePointSize(size) / 13 }

	/// A row's height: 30pt scaled by the text size, rounded down.
	public static func rowHeight(_ size: RiftSidebarTextSize) -> CGFloat {
		size == .medium ? 30 : (30 * scale(size)).rounded(.down)
	}

	/// Rows' side inset (the sidebar title row's margin): 10pt, 6 compact.
	public static func sideInset(density: RiftChromeDensity) -> CGFloat {
		density == .compact ? 6 : 10
	}

	/// Row frames stacked from `top`, each `height` tall, inset `inset` from the sides.
	public static func rowFrames(count: Int, width: CGFloat, top: CGFloat, height: CGFloat, inset: CGFloat)
		-> [CGRect]
	{
		(0..<max(count, 0)).map {
			CGRect(x: inset, y: top + CGFloat($0) * height, width: max(0, width - 2 * inset), height: height)
		}
	}
}

/// The sidebar's text size.
public enum RiftSidebarTextSize: String, Sendable, Hashable, CaseIterable {
	case small, medium, large
}

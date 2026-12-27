import AppKit
import RiftCore

/// A button in a pane header.
public struct RiftPaneHeaderAction: Identifiable {
	/// An end of the header.
	public enum Edge: Sendable, Hashable { case leading, trailing }

	public var id: String
	public var symbolName: String
	public var label: String
	public var edge: Edge
	public var isEnabled: Bool
	/// What it does, or `nil` for a button that brings up the pane's menu (`RiftView.paneMenu`).
	public var perform: (() -> Void)?

	public init(
		id: String? = nil, symbolName: String, label: String, edge: Edge = .trailing,
		isEnabled: Bool = true, perform: @escaping () -> Void
	) {
		self.id = id ?? symbolName
		self.symbolName = symbolName
		self.label = label
		self.edge = edge
		self.isEnabled = isEnabled
		self.perform = perform
	}

	private init(menuWithSymbol symbolName: String, label: String, edge: Edge) {
		id = "rift.paneMenu"
		self.symbolName = symbolName
		self.label = label
		self.edge = edge
		isEnabled = true
	}

	/// A button for the menu that a right-click in the header brings up.
	public static func paneMenu(
		symbolName: String = "ellipsis", label: String = "More", edge: Edge = .trailing
	) -> RiftPaneHeaderAction {
		RiftPaneHeaderAction(menuWithSymbol: symbolName, label: label, edge: edge)
	}

	/// Whether the same button can stand for both.
	fileprivate func looksLike(_ other: RiftPaneHeaderAction) -> Bool {
		id == other.id && symbolName == other.symbolName && edge == other.edge
	}
}

/// How the text and the buttons of a pane header look.
struct RiftPaneHeaderLook: Equatable {
	var style = RiftPaneHeaderStyle.bar
	var titleFont = NSFont.systemFont(ofSize: 11, weight: .medium)
	var buttonSize: CGFloat = 20
	var symbolSize: CGFloat = 11
	var buttonCornerRadius: CGFloat?
	var titleIsCentered = true
	/// Only for a plain header. A bar is in the system's colours.
	var theme: RiftThemeSelection?
}

/// The strip at the top of a pane: its title and buttons. All the rest of it drags the pane, or the
/// window (see `RiftHeaderDragBehavior`), and a double-click on the title edits it.
final class RiftPaneHeaderView: RiftFlippedView, NSTextFieldDelegate {
	private let titleField = NSTextField(labelWithString: "")
	/// What comes before the title, such as the folders something is in.
	private let pathField = NSTextField(labelWithString: "")
	private let closeButton = RiftChromeIconButton()
	private var actionButtons: [RiftChromeIconButton] = []
	private var editor: NSTextField?
	private var renameCommit: ((String) -> Void)?
	/// The title when editing started. The header may be showing another one by the time it ends.
	private var editedTitle = ""

	/// Buttons at either end, inside any insets.
	var actions: [RiftPaneHeaderAction] = [] {
		didSet {
			if !actions.elementsEqual(oldValue, by: { $0.looksLike($1) }) {
				actionButtons.forEach { $0.removeFromSuperview() }
				actionButtons = actions.map { action in
					let button = RiftChromeIconButton()
					button.symbolName = action.symbolName
					button.target = self
					button.action = #selector(actionClicked(_:))
					apply(look, to: button)
					addSubview(button)
					return button
				}
				needsLayout = true
			}
			for (button, action) in zip(actionButtons, actions) {
				if button.isEnabled != action.isEnabled { button.isEnabled = action.isEnabled }
				guard button.toolTip != action.label else { continue }
				button.toolTip = action.label
				button.setAccessibilityLabel(action.label)
			}
		}
	}
	/// The menu shown on a right-click in the header.
	var menuProvider: (() -> NSMenu?)?

	var title: String {
		get { titleField.stringValue }
		set {
			guard titleField.stringValue != newValue else { return }
			titleField.stringValue = newValue
			titleField.toolTip = newValue
			if look.style == .plain { needsLayout = true }
		}
	}
	/// What to put before the title, in a plain header.
	var path = "" {
		didSet {
			guard path != oldValue else { return }
			pathField.stringValue = path
			needsLayout = true
		}
	}
	var look = RiftPaneHeaderLook() {
		didSet {
			guard look != oldValue else { return }
			for field in [titleField, pathField] { field.font = look.titleFont }
			titleField.alignment = look.style == .bar ? .center : .natural
			for button in actionButtons { apply(look, to: button) }
			updateColors()
			updateCloseButton()
			needsLayout = true
			needsDisplay = true
		}
	}

	private func apply(_ look: RiftPaneHeaderLook, to button: RiftChromeIconButton) {
		button.symbolPointSize = look.symbolSize
		button.hoverCornerRadius = look.buttonCornerRadius
		button.foregroundColor = look.theme.map { .rift(.content, in: $0) } ?? .labelColor
	}

	private func updateColors() {
		if look.style == .plain, let theme = look.theme {
			titleField.textColor = .rift(isFocused ? .content : .contentSecondary, in: theme)
			pathField.textColor = .rift(.contentSecondary, in: theme)
		} else {
			titleField.textColor = isFocused ? .labelColor : .secondaryLabelColor
			pathField.textColor = .secondaryLabelColor
		}
	}
	var showsCloseButton = true { didSet { updateVisibility() } }
	/// A bare header is an empty drag strip: no title or buttons.
	var isBare = false {
		didSet {
			updateVisibility()
			needsDisplay = true
		}
	}
	/// Space kept clear at the leading edge, for the window's buttons.
	var leadingInset: CGFloat = 0 { didSet { if leadingInset != oldValue { needsLayout = true } } }
	/// Room kept clear at the trailing edge (for example for a sidebar's toggle button).
	var trailingInset: CGFloat = 0 {
		didSet { if trailingInset != oldValue { needsLayout = true } }
	}
	var isFocused = false {
		didSet {
			updateColors()
			needsDisplay = true
		}
	}
	var onMouseDown: ((NSEvent) -> Void)?
	/// Called when the pointer enters or leaves the header.
	var onPointerRegionChange: (() -> Void)?
	private var headerTrackingArea: NSTrackingArea?
	private var isPointerOver = false { didSet { if isPointerOver != oldValue { updateCloseButton(animated: true) } } }
	var onClose: (() -> Void)?

	/// A plain header keeps its close button out of sight until the pointer is over the header.
	/// VoiceOver finds it either way.
	private func updateCloseButton(animated: Bool = false) {
		let alpha: CGFloat = look.style == .bar || isPointerOver ? 1 : 0
		guard closeButton.alphaValue != alpha else { return }
		NSAnimationContext.runAnimationGroup { context in
			context.duration = animated ? 0.14 : 0
			closeButton.animator().alphaValue = alpha
		}
	}

	private func updateVisibility() {
		titleField.isHidden = isBare
		closeButton.isHidden = isBare || !showsCloseButton
		needsLayout = true
	}

	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		titleField.font = .systemFont(ofSize: 11, weight: .medium)
		titleField.textColor = .secondaryLabelColor
		titleField.lineBreakMode = .byTruncatingTail
		titleField.alignment = .center
		addSubview(titleField)
		pathField.font = titleField.font
		pathField.lineBreakMode = .byTruncatingHead
		pathField.isHidden = true
		addSubview(pathField)

		closeButton.symbolName = "xmark"
		closeButton.symbolPointSize = 9
		closeButton.toolTip = "Close Pane"
		closeButton.target = self
		closeButton.action = #selector(closeClicked)
		closeButton.setAccessibilityLabel("Close Pane")
		addSubview(closeButton)
		updateVisibility()
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

	@objc private func closeClicked() { onClose?() }

	@objc private func actionClicked(_ sender: RiftChromeIconButton) {
		guard let index = actionButtons.firstIndex(of: sender), actions.indices.contains(index)
		else { return }
		if let perform = actions[index].perform { return perform() }
		guard let menu = menuProvider?() else { return }
		// Under the button, and in from the edge it is at.
		let x = actions[index].edge == .leading ? 0 : sender.bounds.width - menu.size.width
		menu.popUp(positioning: nil, at: CGPoint(x: x, y: sender.bounds.maxY + 4), in: sender)
	}

	override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

	/// Whether a window point falls on the title.
	func titleContains(windowPoint: CGPoint) -> Bool {
		!titleField.isHidden && titleField.frame.contains(convert(windowPoint, from: nil))
	}

	/// Edits the title in place; Return commits, Escape cancels.
	func beginRenaming(commit: @escaping (String) -> Void) {
		guard editor == nil else { return }
		let field = NSTextField(string: title)
		field.font = titleField.font
		field.alignment = titleField.alignment
		field.isBordered = false
		field.focusRingType = .none
		field.drawsBackground = true
		field.backgroundColor = .textBackgroundColor.withAlphaComponent(0.6)
		field.wantsLayer = true
		field.layer?.cornerRadius = 4
		field.delegate = self
		field.cell?.isScrollable = true
		field.frame = titleField.frame.insetBy(dx: -4, dy: -2)
		if look.style == .plain {
			// The title starts where it was, with room to grow.
			field.frame = CGRect(
				x: titleField.frame.minX, y: titleField.frame.minY - 1,
				width: max(titleField.frame.width, titleRoom.upperBound - titleField.frame.minX),
				height: titleField.frame.height + 2)
			if let theme = look.theme {
				field.textColor = .rift(.content, in: theme)
				field.backgroundColor = .rift(.canvas, in: theme)
				effectiveAppearance.performAsCurrentDrawingAppearance {
					field.layer?.borderColor = NSColor.rift(.accent, in: theme).cgColor
				}
				field.layer?.borderWidth = 1
			}
		}
		addSubview(field)
		editor = field
		renameCommit = commit
		editedTitle = title
		titleField.isHidden = true
		window?.makeFirstResponder(field)
		field.currentEditor()?.selectAll(nil)
	}

	func controlTextDidEndEditing(_ notification: Notification) {
		guard let field = editor else { return }
		let movement = (notification.userInfo?["NSTextMovement"] as? Int) ?? 0
		editor = nil
		field.removeFromSuperview()
		titleField.isHidden = isBare
		let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		if movement != NSTextMovement.cancel.rawValue, !text.isEmpty, text != editedTitle {
			renameCommit?(text)
		}
		renameCommit = nil
	}

	func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool
	{
		if selector == #selector(cancelOperation(_:)) {
			editor?.stringValue = editedTitle
			window?.makeFirstResponder(nil)
			return true
		}
		return false
	}

	override func layout() {
		super.layout()
		// A hidden header (the top strip is in use) is laid out when it is shown again.
		guard !isHidden else { return }
		var x = leadingInset + 6
		if !closeButton.isHidden {
			closeButton.frame = CGRect(
				x: x, y: ((bounds.height - 20) / 2).rounded(), width: 20, height: 20)
			x += 20 + 2
		}
		// Actions sit at both ends: 2pt apart, 6pt in.
		let size = look.buttonSize
		let y = ((bounds.height - size) / 2).rounded()
		var trailingX = bounds.width - trailingInset - 6
		for (button, action) in zip(actionButtons, actions) where action.edge == .leading {
			button.frame = CGRect(x: x, y: y, width: size, height: size)
			x += size + 2
		}
		for (button, action) in zip(actionButtons, actions).reversed()
		where action.edge == .trailing {
			trailingX -= size
			button.frame = CGRect(x: trailingX, y: y, width: size, height: size)
			trailingX -= 2
		}
		guard look.style == .bar else {
			return layoutTitle(in: x + 6...max(x + 6, trailingX - 6))
		}
		let actionsRoom = bounds.width - trailingX
		// Keep the title centred in the header when there's room, clear of the leading controls.
		let side = max(28, x + 2, trailingInset + 8, actionsRoom + 4)
		let height = titleField.intrinsicContentSize.height
		let width = max(0, bounds.width - side * 2)
		let centred = CGRect(x: side, y: (bounds.height - height) / 2, width: width, height: height)
		if width >= min(titleField.intrinsicContentSize.width, 80) {
			titleField.frame = centred
		} else {
			titleField.frame = CGRect(
				x: x + 2, y: centred.minY, width: max(0, trailingX - x - 6),
				height: height)
		}
	}

	/// Where the title of a plain header can go.
	private var titleRoom: ClosedRange<CGFloat> = 0...0

	/// Puts the path and the title in the middle of the header or at its start, as far as the buttons leave room. The
	/// path is the first to be cut short, and goes altogether rather than be a letter or two.
	private func layoutTitle(in room: ClosedRange<CGFloat>) {
		titleRoom = room
		let space = room.upperBound - room.lowerBound
		// Unlike the intrinsic size, this has the space that a field keeps around its text.
		let title = titleField.cell?.cellSize ?? .zero
		let path = pathField.cell?.cellSize ?? .zero
		let titleWidth = min(title.width.rounded(.up), space)
		var pathWidth =
			isBare || self.path.isEmpty ? 0 : min(path.width.rounded(.up), space - titleWidth)
		if pathWidth < min(path.width, 32) { pathWidth = 0 }
		pathField.isHidden = pathWidth == 0
		// The path ends with what comes between it and the title, so the room at their sides goes.
		let overlap: CGFloat = pathWidth > 0 ? 4 : 0
		let width = pathWidth + titleWidth - overlap
		let wanted = look.titleIsCentered ? ((bounds.width - width) / 2).rounded() : 0
		let x = min(max(wanted, room.lowerBound), room.upperBound - width)
		let y = ((bounds.height - title.height) / 2).rounded()
		pathField.frame = CGRect(x: x, y: y, width: pathWidth, height: title.height)
		titleField.frame = CGRect(
			x: x + pathWidth - overlap, y: y, width: titleWidth, height: title.height)
	}

	override func setFrameSize(_ newSize: NSSize) {
		super.setFrameSize(newSize)
		needsLayout = true
	}

	override func draw(_ dirtyRect: NSRect) {
		guard look.style == .bar else { return }
		NSColor.windowBackgroundColor.setFill()
		bounds.fill()
		if isFocused {
			NSColor.controlAccentColor.withAlphaComponent(0.10).setFill()
			bounds.fill(using: .sourceOver)
		}
		NSColor.separatorColor.setFill()
		CGRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
	}

	// Clicks on the title count as clicks on the header (so the title drags the pane).
	override func hitTest(_ point: NSPoint) -> NSView? {
		let hit = super.hitTest(point)
		return hit === titleField || hit === pathField ? self : hit
	}

	override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
	override var mouseDownCanMoveWindow: Bool { false }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		if let headerTrackingArea { removeTrackingArea(headerTrackingArea) }
		let area = NSTrackingArea(
			rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
			owner: self, userInfo: nil)
		addTrackingArea(area)
		headerTrackingArea = area
	}

	override func mouseEntered(with event: NSEvent) {
		isPointerOver = true
		onPointerRegionChange?()
	}
	override func mouseExited(with event: NSEvent) {
		isPointerOver = false
		onPointerRegionChange?()
	}
}

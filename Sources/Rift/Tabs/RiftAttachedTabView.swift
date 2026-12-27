import AppKit
import RiftCore

/// Draws the selected tab of a bar whose tabs are attached: a fill with round upper corners whose sides
/// curve out at the foot, and an outline that is open below.
///
/// It is a picture of the two ends with a column between them that stretches, so changing the width of
/// a tab, which happens on every frame of an animation, draws nothing.
final class RiftAttachedTabView: NSView {
	var tabs = RiftAttachedTabs() { didSet { if tabs != oldValue { needsDisplay = true } } }
	var style = RiftSurfaceStyle() { didSet { if style != oldValue { needsDisplay = true } } }

	private var drawnHeight: CGFloat = 0

	override init(frame: NSRect) {
		super.init(frame: frame)
		wantsLayer = true
		layerContentsRedrawPolicy = .onSetNeedsDisplay
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override var isFlipped: Bool { true }
	override var wantsUpdateLayer: Bool { true }
	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func setFrameSize(_ size: NSSize) {
		super.setFrameSize(size)
		if size.height != drawnHeight { needsDisplay = true }
	}

	override func viewDidChangeEffectiveAppearance() {
		super.viewDidChangeEffectiveAppearance()
		needsDisplay = true
	}

	override func viewDidChangeBackingProperties() {
		super.viewDidChangeBackingProperties()
		needsDisplay = true
	}

	override func updateLayer() {
		drawnHeight = bounds.height
		let end = (tabs.footRadius + tabs.cornerRadius).rounded(.up)
		let size = CGSize(width: 2 * end + 1, height: bounds.height)
		guard size.height > 0 else { return }
		let (tabs, style) = (tabs, style)
		let image = NSImage(size: size, flipped: true) { _ in
			guard let context = NSGraphicsContext.current?.cgContext else { return false }
			context.addPath(tabs.outline(in: size))
			context.setFillColor((style.fill?.color ?? .clear).cgColor)
			context.fillPath()
			for stroke in style.strokes {
				let half = stroke.width / 2
				context.addPath(tabs.outline(in: size, inset: half, rise: half))
				context.setStrokeColor(stroke.color.cgColor)
				context.setLineWidth(stroke.width)
				context.strokePath()
			}
			return true
		}
		let scale = window?.backingScaleFactor ?? 2
		effectiveAppearance.performAsCurrentDrawingAppearance {
			layer?.contents = image.layerContents(forContentsScale: scale)
		}
		layer?.contentsScale = scale
		layer?.contentsGravity = .resize
		layer?.contentsCenter = CGRect(x: end / size.width, y: 0, width: 1 / size.width, height: 1)
	}
}

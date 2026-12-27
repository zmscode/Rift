import AppKit

/// The icons Rift draws. They are SF Symbols unless the app has some of its own.
@MainActor
public enum RiftSymbols {
	/// Gives the picture for a symbol's name, as large as an SF Symbol of that point size. Where it
	/// gives `nil`, the SF Symbol is used. Setting it again redraws the buttons that are showing.
	public static var custom: ((_ name: String, _ pointSize: CGFloat) -> NSImage?)? {
		didSet { NotificationCenter.default.post(name: changed, object: nil) }
	}

	static let changed = Notification.Name("RiftSymbolsChanged")

	static func image(
		_ name: String, pointSize: CGFloat, weight: NSFont.Weight = .regular
	) -> NSImage? {
		custom?(name, pointSize)
			?? NSImage(systemSymbolName: name, accessibilityDescription: nil)?
			.withSymbolConfiguration(.init(pointSize: pointSize, weight: weight))
	}

	/// For a menu, which has a size of its own for SF Symbols.
	static func menuImage(_ name: String) -> NSImage? {
		custom?(name, NSFont.systemFontSize)
			?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
	}
}

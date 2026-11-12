import Foundation
import Rift

/// One tab: its own split layout of panes, with its focus, zoom and floating panes.
@MainActor
struct Tab: Identifiable, @MainActor Equatable {
	private static var counter = 0

	let id: Int
	var layout: RiftLayout<String>?
	var focused: String?
	var zoomed: String?
	var floating: [RiftFloatingLayer<String>] = []
	/// A name the user gave it; otherwise it is named after its browser's folder.
	var customTitle: String?
	let controller = RiftController<String>()

	init(layout: RiftLayout<String>?) {
		Self.counter += 1
		id = Self.counter
		self.layout = layout
		focused = layout?.firstPaneID
	}

	/// A tab with one browser.
	init(folder: URL) {
		self.init(layout: .pane(Library.shared.makeBrowser(at: folder)))
	}

	/// Every pane in the tab, tiled or floating.
	var panes: [String] { (layout?.paneIDs ?? []) + floating.flatMap(\.layout.paneIDs) }

	/// The browser that commands act on: the focused one, else the one last used, else the first.
	var browser: String? {
		let library = Library.shared
		if let focused, library.isBrowser(focused) { return focused }
		if let active = library.activeBrowser[id], panes.contains(active) { return active }
		return panes.first(where: library.isBrowser)
	}

	func pane(_ kind: PaneKind) -> String? {
		panes.first { Library.shared.kind(of: $0) == kind }
	}

	var inspector: String? { pane(.inspector) }

	var title: String {
		customTitle ?? browser.map(Library.shared.title(of:))
			?? panes.first.map(Library.shared.title(of:)) ?? "Empty"
	}

	var isEmpty: Bool { layout == nil && floating.isEmpty }

	static func == (a: Tab, b: Tab) -> Bool {
		a.id == b.id && a.layout == b.layout && a.focused == b.focused && a.zoomed == b.zoomed
			&& a.floating == b.floating && a.customTitle == b.customTitle
	}
}

/// What a new window opens with, as the string a `WindowGroup` passes along: nothing (a browser
/// at the start folder), one pane, or a torn-off tab's whole layout.
@MainActor
enum WindowSeed {
	static func layout(from value: String?) -> RiftLayout<String> {
		guard let value else { return .pane(Library.shared.makeBrowser(at: Library.start)) }
		if value.hasPrefix("layout:"),
			let data = value.dropFirst("layout:".count).data(using: .utf8),
			let layout = try? JSONDecoder().decode(RiftLayout<String>.self, from: data)
		{
			return layout
		}
		if value.hasPrefix("folder:") {
			let url = URL(fileURLWithPath: String(value.dropFirst("folder:".count)))
			return .pane(Library.shared.makeBrowser(at: url))
		}
		return .pane(value)
	}

	static func value(for layout: RiftLayout<String>) -> String? {
		guard let data = try? JSONEncoder().encode(layout) else { return nil }
		return "layout:" + (String(data: data, encoding: .utf8) ?? "")
	}
}

import Foundation

/// How a browser shows its folder.
enum BrowserViewMode: String, Sendable, CaseIterable {
	case icons, list
	/// Every item as a tile sized by how much room it takes on disk.
	case map

	var symbol: String {
		switch self {
		case .icons: return "square.grid.2x2"
		case .list: return "list.bullet"
		case .map: return "rectangle.split.2x2.fill"
		}
	}

	var title: String { rawValue.capitalized }
}

enum BrowserIconSize: Int, CaseIterable, Sendable {
	case small, medium, large

	var icon: CGFloat { [32, 48, 72][rawValue] }
	/// The cell: the icon, two lines of name, and room around them.
	var cell: CGSize {
		[
			CGSize(width: 84, height: 80), CGSize(width: 100, height: 98),
			CGSize(width: 128, height: 124),
		][
			rawValue]
	}
}

/// One browser pane: the folder it shows, where it has been, how it shows it and what is
/// selected. It lives in the `Library`, so a pane keeps its state when it moves to another tab
/// or window.
@MainActor
@Observable
final class BrowserState {
	let pane: String
	private(set) var folder: URL
	private var back: [URL] = []
	private var forward: [URL] = []

	var viewMode = BrowserViewMode.icons
	var iconSize = BrowserIconSize.medium
	var sort = BrowserSort.name
	var filter = ""
	var isFiltering = false {
		didSet { if !isFiltering { filter = "" } }
	}

	/// The folder's entries as last listed, unsorted.
	var items: [FileItem] = []
	var isUnreadable = false
	/// How much room each item takes on disk (folders with everything in them), as far as the
	/// map has measured.
	var sizes: [URL: Int64] = [:]
	var isMeasuring = false
	var selection: Set<URL> = []
	/// The item whose name is being edited.
	var renaming: URL?
	/// Selected once the folder has been listed again (a new, renamed or pasted item).
	var pendingSelection: Set<URL> = []

	init(pane: String, folder: URL) {
		self.pane = pane
		self.folder = folder
	}

	var canGoBack: Bool { !back.isEmpty }
	var canGoForward: Bool { !forward.isEmpty }
	var canGoUp: Bool { folder.path != "/" }

	func open(_ url: URL) {
		let url = url.standardizedFileURL
		guard url != folder else { return }
		back.append(folder)
		forward.removeAll()
		show(url)
	}

	func goBack() {
		guard let url = back.popLast() else { return }
		forward.append(folder)
		show(url)
	}

	func goForward() {
		guard let url = forward.popLast() else { return }
		back.append(folder)
		show(url)
	}

	func goUp() {
		guard canGoUp else { return }
		let child = folder
		open(folder.deletingLastPathComponent())
		// Coming up out of a folder leaves it selected, as in Finder.
		pendingSelection = [child]
	}

	private func show(_ url: URL) {
		folder = url
		selection = []
		isFiltering = false
		Library.shared.visited(url)
	}

	func item(_ url: URL) -> FileItem? { items.first { $0.url == url } }

	/// The items the filter lets through.
	var visibleItems: [FileItem] {
		let text = filter.trimmingCharacters(in: .whitespaces)
		guard !text.isEmpty else { return items }
		return items.filter { $0.name.localizedCaseInsensitiveContains(text) }
	}

	/// The items in the order the icon view shows them.
	var arranged: [URL] {
		let library = Library.shared
		let sorted = visibleItems.sorted(by: sort, foldersFirst: library.foldersFirst).map(\.url)
		guard sort == .manual, let order = library.arrangements[folder] else { return sorted }
		let present = Set(sorted)
		let known = Set(order)
		return order.filter(present.contains) + sorted.filter { !known.contains($0) }
	}

	/// The selection in the order it is shown.
	var orderedSelection: [URL] { arranged.filter(selection.contains) }

	/// Takes a fresh listing: keeps what is still there selected, and selects what was asked for.
	func listed(_ loaded: [FileItem]?, for folder: URL) {
		guard folder == self.folder else { return }
		isUnreadable = loaded == nil
		items = loaded ?? []
		let present = Set(items.map(\.url))
		let wanted = pendingSelection.intersection(present)
		selection = wanted.isEmpty ? selection.intersection(present) : wanted
		pendingSelection = []
		if let renaming, !present.contains(renaming) { self.renaming = nil }
	}
}

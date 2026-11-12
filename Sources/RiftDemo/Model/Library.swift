import AppKit
import Foundation
import Rift

/// A place in the sidebar.
struct Place: Identifiable, Hashable {
	let name: String
	let symbol: String
	let url: URL
	var id: URL { url }
}

/// What every window shares: the browsers' states, the places, the settings, and the file
/// operations with their undo history.
@MainActor
@Observable
final class Library {
	static let shared = Library()
	nonisolated static let home = FileManager.default.homeDirectoryForCurrentUser

	/// Where new browsers start: a folder given on the command line (`RiftDemo ~/Projects`), or
	/// the home folder.
	nonisolated static let start: URL = {
		guard let path = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("-") })
		else { return home }
		var isFolder: ObjCBool = false
		let expanded = (path as NSString).expandingTildeInPath
		guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isFolder),
			isFolder.boolValue
		else { return home }
		return URL(fileURLWithPath: expanded).standardizedFileURL
	}()

	// MARK: Browsers

	// Browser states are made while windows are being built, so making one mustn't notify
	// observers (that would rebuild the window that is making it).
	@ObservationIgnored private var browsers: [String: BrowserState] = [:]
	@ObservationIgnored private var paneCounter = 0
	/// Each tab's browser that was last used: what the inspector shows the selection of.
	var activeBrowser: [Int: String] = [:]

	func isBrowser(_ pane: String) -> Bool { pane.hasPrefix("browser-") }

	func makeBrowser(at folder: URL) -> String {
		paneCounter += 1
		let pane = "browser-\(paneCounter)"
		browsers[pane] = BrowserState(pane: pane, folder: folder.standardizedFileURL)
		return pane
	}

	func makeInspector() -> String {
		paneCounter += 1
		return "inspector-\(paneCounter)"
	}

	func browser(_ pane: String) -> BrowserState {
		if let state = browsers[pane] { return state }
		let state = BrowserState(pane: pane, folder: Self.start)
		browsers[pane] = state
		return state
	}

	/// A pane's title: its folder's name, or "Inspector".
	func title(of pane: String) -> String {
		isBrowser(pane) ? browser(pane).folder.displayName : "Inspector"
	}

	// MARK: Settings

	var themeID: String = UserDefaults.standard.string(forKey: "theme") ?? "auto" {
		didSet { UserDefaults.standard.set(themeID, forKey: "theme") }
	}
	var isCompact: Bool = UserDefaults.standard.bool(forKey: "compact") {
		didSet { UserDefaults.standard.set(isCompact, forKey: "compact") }
	}
	var tabsInSidebar: Bool = UserDefaults.standard.object(forKey: "tabsInSidebar") as? Bool ?? true
	{
		didSet { UserDefaults.standard.set(tabsInSidebar, forKey: "tabsInSidebar") }
	}
	var showsHiddenFiles: Bool = UserDefaults.standard.bool(forKey: "showsHiddenFiles") {
		didSet { UserDefaults.standard.set(showsHiddenFiles, forKey: "showsHiddenFiles") }
	}
	var foldersFirst: Bool = UserDefaults.standard.object(forKey: "foldersFirst") as? Bool ?? true {
		didSet { UserDefaults.standard.set(foldersFirst, forKey: "foldersFirst") }
	}

	var density: RiftChromeDensity { isCompact ? .compact : .comfortable }

	/// "auto" pairs Paper (light) with Graphite (dark); otherwise one theme for both.
	var theme: RiftThemeSelection {
		FilesThemes.all.first { $0.id == themeID }.map { RiftThemeSelection($0) } ?? .standard
	}

	var configuration: RiftConfiguration {
		var configuration: RiftConfiguration = isCompact ? .compact : .comfortable
		configuration.windowStyle = .headless
		configuration.theme = theme
		configuration.titlebarMetrics = .sidebar(density)
		return configuration
	}

	// MARK: Places

	var favourites: [URL] = Library.loadFavourites() {
		didSet { UserDefaults.standard.set(favourites.map(\.path), forKey: "favourites") }
	}
	/// Folders visited lately, newest first.
	private(set) var recents: [URL] = []
	/// The order each folder's icons were dragged into (kept while the app runs).
	var arrangements: [URL: [URL]] = [:]

	private static func loadFavourites() -> [URL] {
		if let paths = UserDefaults.standard.stringArray(forKey: "favourites") {
			return paths.map { URL(fileURLWithPath: $0) }
		}
		let fm = FileManager.default
		func folder(_ directory: FileManager.SearchPathDirectory) -> URL {
			fm.urls(for: directory, in: .userDomainMask).first ?? home
		}
		return [
			home, folder(.desktopDirectory), folder(.documentDirectory),
			folder(.downloadsDirectory), URL(fileURLWithPath: "/Applications"),
		]
	}

	static func symbol(for url: URL) -> String {
		let fm = FileManager.default
		func folder(_ directory: FileManager.SearchPathDirectory) -> String? {
			fm.urls(for: directory, in: .userDomainMask).first?.path
		}
		switch url.path {
		case home.path: return "house"
		case folder(.desktopDirectory): return "menubar.dock.rectangle"
		case folder(.documentDirectory): return "doc"
		case folder(.downloadsDirectory): return "arrow.down.circle"
		case "/Applications": return "square.grid.3x3"
		default: return "folder"
		}
	}

	var favouritePlaces: [Place] {
		favourites.map { Place(name: $0.displayName, symbol: Self.symbol(for: $0), url: $0) }
	}

	/// The startup disk and every other mounted volume.
	var locations: [Place] {
		_ = contentsRevision
		let root = URL(fileURLWithPath: "/")
		let volumes =
			FileManager.default.mountedVolumeURLs(
				includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes])
			?? []
		return [Place(name: root.displayName, symbol: "internaldrive", url: root)]
			+ volumes.filter { $0.path != "/" }.map {
				Place(name: $0.displayName, symbol: "externaldrive", url: $0)
			}
	}

	var recentPlaces: [Place] {
		recents.filter { !favourites.contains($0) }.prefix(5).map {
			Place(name: $0.displayName, symbol: "clock", url: $0)
		}
	}

	func visited(_ url: URL) {
		recents.removeAll { $0 == url }
		recents.insert(url, at: 0)
		if recents.count > 12 { recents.removeLast(recents.count - 12) }
	}

	func toggleFavourite(_ url: URL) {
		if let index = favourites.firstIndex(of: url) {
			favourites.remove(at: index)
		} else {
			favourites.append(url)
		}
	}

	// MARK: Files on disk

	/// Bumped whenever files change on disk, so browsers list their folders again.
	var contentsRevision = 0
	/// What Undo would take back, newest last.
	var undoStack: [FileOperation] = []
	/// The last thing that happened, shown in the browser's status bar for a moment.
	var notice: Notice?

	struct Notice: Equatable {
		let text: String
		let isError: Bool
		let id = UUID()
	}
}

import AppKit
import Rift
import SwiftUI

/// What the menu bar asks the focused window to do.
struct WindowActions {
	var split: (RiftEdge) -> Void
	var closePane: () -> Void
	var closeOthers: () -> Void
	var zoom: () -> Void
	var toggleFloating: () -> Void
	var balance: () -> Void
	var focus: (RiftDirection) -> Void
	var swap: (RiftDirection) -> Void
	var toggleSidebar: () -> Void
	var toggleInspector: () -> Void
	var toggleShelf: () -> Void
	var showCommandBar: () -> Void
	var showNavigator: () -> Void
	var newTab: () -> Void
	var closeTab: () -> Void
	/// Selects the tab this many places along (wrapping).
	var selectTab: (Int) -> Void
	/// Opens a folder in the tab's browser, or in a new tab.
	var openFolder: (URL, _ inNewTab: Bool) -> Void
	var openInSplit: (URL) -> Void
	var goToFolder: () -> Void
	/// The browser file commands act on.
	var browser: BrowserState?
}

struct WindowActionsKey: FocusedValueKey { typealias Value = WindowActions }

extension FocusedValues {
	var windowActions: WindowActions? {
		get { self[WindowActionsKey.self] }
		set { self[WindowActionsKey.self] = newValue }
	}
}

@main
struct RiftFilesApp: App {
	@FocusedValue(\.windowActions) private var actions
	@NSApplicationDelegateAdaptor(FilesAppDelegate.self) private var appDelegate

	private var library: Library { Library.shared }
	private var browser: BrowserState? { actions?.browser }

	/// Whether a text field (a filter, a rename) is being edited, and so owns the editing keys.
	private var isEditingText: Bool { NSApp.keyWindow?.firstResponder is NSTextView }

	private func send(_ action: Selector) { NSApp.sendAction(action, to: nil, from: nil) }

	var body: some Scene {
		WindowGroup("Rift Files", for: String.self) { $seed in
			FinderWindow(seed: seed)
		}
		.windowStyle(.hiddenTitleBar)
		.defaultSize(width: 1180, height: 760)
		.commands {
			CommandGroup(after: .newItem) {
				Button("New Tab") { actions?.newTab() }.keyboardShortcut("t")
				Button("New Folder") { newFolder() }
					.keyboardShortcut("n", modifiers: [.command, .shift])
				Divider()
				Button("Open") { open() }.keyboardShortcut("o")
				Button("Quick Look") {
					if let browser { QuickLook.shared.toggle(browser.orderedSelection) }
				}
				.keyboardShortcut("y")
				Button("Get Info") { actions?.toggleInspector() }
					.keyboardShortcut("i", modifiers: [.command, .option])
				Divider()
				Button("Rename…") {
					if let browser, browser.selection.count == 1 {
						browser.renaming = browser.selection.first
					}
				}
				Button("Duplicate") {
					if let browser {
						browser.pendingSelection = Set(library.duplicate(browser.orderedSelection))
					}
				}
				.keyboardShortcut("d")
				Button("Move to Trash") {
					if let browser, !isEditingText { library.trash(browser.orderedSelection) }
				}
				.keyboardShortcut(.delete, modifiers: .command)
				Divider()
				Button("Find") { browser?.isFiltering.toggle() }.keyboardShortcut("f")
				Divider()
				Button("Close Pane") { actions?.closePane() }.keyboardShortcut("w")
				Button("Close Tab") { actions?.closeTab() }
					.keyboardShortcut("w", modifiers: [.command, .shift])
			}
			CommandGroup(replacing: .undoRedo) {
				Button(library.undoName.map { "Undo \($0)" } ?? "Undo") {
					// A text field being edited keeps its own undo.
					if isEditingText { send(Selector(("undo:"))) } else { library.undo() }
				}
				.keyboardShortcut("z")
			}
			CommandGroup(replacing: .pasteboard) {
				Button("Cut") { send(#selector(NSText.cut(_:))) }.keyboardShortcut("x")
				Button("Copy") {
					if isEditingText {
						send(#selector(NSText.copy(_:)))
					} else if let browser {
						library.copyToPasteboard(browser.orderedSelection)
					}
				}
				.keyboardShortcut("c")
				Button("Paste") {
					if isEditingText { send(#selector(NSText.paste(_:))) } else { paste(moving: false) }
				}
				.keyboardShortcut("v")
				Button("Move Item Here") { paste(moving: true) }
					.keyboardShortcut("v", modifiers: [.command, .option])
				Button("Select All") { send(#selector(NSResponder.selectAll(_:))) }
					.keyboardShortcut("a")
			}
			CommandGroup(before: .sidebar) {
				Button("as Icons") { browser?.viewMode = .icons }.keyboardShortcut("1")
				Button("as List") { browser?.viewMode = .list }.keyboardShortcut("2")
				Button("as Map") { browser?.viewMode = .map }.keyboardShortcut("3")
				Menu("Sort By") {
					ForEach(BrowserSort.allCases, id: \.self) { sort in
						Button(sort.rawValue) { browser?.sort = sort }
					}
				}
				Button(library.showsHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
					library.showsHiddenFiles.toggle()
				}
				.keyboardShortcut(".", modifiers: [.command, .shift])
				Divider()
				Button("Show or Hide Shelf") { actions?.toggleShelf() }
					.keyboardShortcut("s", modifiers: [.command, .shift])
				Button(library.opensFoldersBeside ? "Open Folders in Place" : "Open Folders Beside") {
					library.opensFoldersBeside.toggle()
				}
				Button("Show or Hide Sidebar") { actions?.toggleSidebar() }
					.keyboardShortcut("s", modifiers: [.command, .option])
				Button(library.tabsInSidebar ? "Show Tabs Across the Top" : "Show Tabs in the Sidebar")
				{
					library.tabsInSidebar.toggle()
				}
				Button(library.isCompact ? "Comfortable Panes" : "Compact Panes") {
					library.isCompact.toggle()
				}
				Menu("Theme") {
					Button("Automatic") { library.themeID = "auto" }
					Divider()
					ForEach(FilesThemes.all) { theme in
						Button(theme.name) { library.themeID = theme.id }
					}
				}
				Divider()
			}
			CommandMenu("Go") {
				Button("Back") { browser?.goBack() }.keyboardShortcut("[")
				Button("Forward") { browser?.goForward() }.keyboardShortcut("]")
				Button("Enclosing Folder") { browser?.goUp() }.keyboardShortcut(.upArrow)
				Divider()
				ForEach(library.favouritePlaces + library.locations) { place in
					Button(place.name) { actions?.openFolder(place.url, false) }
				}
				Divider()
				Button("Command Bar…") { actions?.showCommandBar() }.keyboardShortcut("k")
				Button("Go to Folder…") { actions?.goToFolder() }
					.keyboardShortcut("g", modifiers: [.command, .shift])
				Button("Go to Pane…") { actions?.showNavigator() }.keyboardShortcut("p")
				Divider()
				Button("Show Next Tab") { actions?.selectTab(1) }
					.keyboardShortcut("]", modifiers: [.command, .shift])
				Button("Show Previous Tab") { actions?.selectTab(-1) }
					.keyboardShortcut("[", modifiers: [.command, .shift])
			}
			CommandMenu("Panes") {
				Button("Split Right") { actions?.split(.right) }.keyboardShortcut("\\")
				Button("Split Down") { actions?.split(.bottom) }
					.keyboardShortcut("\\", modifiers: [.command, .shift])
				Divider()
				Button("Float or Dock Pane") { actions?.toggleFloating() }
					.keyboardShortcut("f", modifiers: [.command, .option])
				Button("Zoom Pane") { actions?.zoom() }
					.keyboardShortcut(.return, modifiers: [.command, .shift])
				Button("Balance Panes") { actions?.balance() }
					.keyboardShortcut("=", modifiers: [.command, .option])
				Button("Close Other Panes") { actions?.closeOthers() }
					.keyboardShortcut("w", modifiers: [.command, .option])
				Divider()
				ForEach(Self.directions, id: \.0) { name, direction, key in
					Button("Focus \(name)") { actions?.focus(direction) }
						.keyboardShortcut(key, modifiers: [.command, .option])
				}
				ForEach(Self.directions, id: \.0) { name, direction, key in
					Button("Swap \(name)") { actions?.swap(direction) }
						.keyboardShortcut(key, modifiers: [.command, .control])
				}
			}
		}
	}

	private func newFolder() {
		guard let browser, let made = library.newFolder(in: browser.folder) else { return }
		browser.pendingSelection = [made]
		browser.renaming = made
	}

	/// Opens the selection: a folder in the browser, anything else in its own app.
	private func open() {
		guard let browser else { return }
		var openedFolder = false
		for url in browser.orderedSelection {
			if browser.item(url)?.isFolder == true {
				if !openedFolder { browser.open(url) }
				openedFolder = true
			} else {
				NSWorkspace.shared.open(url)
			}
		}
	}

	private func paste(moving: Bool) {
		guard let browser else { return }
		browser.pendingSelection = Set(library.paste(into: browser.folder, moving: moving))
	}

	private static let directions: [(String, RiftDirection, KeyEquivalent)] = [
		("Left", .left, .leftArrow), ("Right", .right, .rightArrow), ("Up", .up, .upArrow),
		("Down", .down, .downArrow),
	]
}

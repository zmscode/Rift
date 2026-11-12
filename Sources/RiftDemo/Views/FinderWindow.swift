import AppKit
import Rift
import SwiftUI

/// One window: the places sidebar, the tabs, and each tab's split layout of browsers.
struct FinderWindow: View {
	@State private var tabs: [Tab]
	@State private var selection: Int?
	@State private var sidebarCollapsed = false
	@State private var sidebarWidth = RiftSidebarMath.defaultWidth
	@State private var showsNavigator = false
	@State private var showsCommandBar = false
	@State private var showsGoToFolder = false
	@State private var goToPath = ""
	@Environment(\.openWindow) private var openWindow

	private var library: Library { Library.shared }

	init(seed: String?) {
		var first = Tab(layout: WindowSeed.layout(from: seed))
		if seed == nil, let layout = first.layout {
			// A new window starts with a browser and the inspector beside it.
			let browser = layout.firstPaneID
			first.layout = layout.splitting(
				browser, with: Library.shared.makePane(.inspector), edge: .right, position: 0.72)
			first.focused = browser
		}
		_tabs = State(initialValue: [first])
		_selection = State(initialValue: first.id)
	}

	private var selectedIndex: Int? { tabs.firstIndex { $0.id == selection } }
	private var current: Tab? { selectedIndex.map { tabs[$0] } }
	private var currentBrowser: BrowserState? { current?.browser.map(library.browser) }

	var body: some View {
		RiftSidebarSplitView(
			isCollapsed: $sidebarCollapsed, width: $sidebarWidth, density: library.density,
			onDensityChange: { library.isCompact = $0 == .compact },
			accessories: [
				RiftSidebarAccessory(symbolName: "plus.rectangle.on.rectangle", label: "New Tab") {
					actions.newTab()
				},
				RiftSidebarAccessory(symbolName: "rectangle.split.2x1", label: "Split Right") {
					actions.split(.right)
				},
				RiftSidebarAccessory(symbolName: "info.circle", label: "Show or Hide Inspector") {
					actions.toggleInspector()
				},
				RiftSidebarAccessory(symbolName: "tray.full", label: "Show or Hide Shelf") {
					actions.toggleShelf()
				},
			],
			footerAccessories: [
				RiftSidebarAccessory(symbolName: "folder.badge.plus", label: "New Folder") {
					guard let browser = currentBrowser,
						let made = library.newFolder(in: browser.folder)
					else { return }
					browser.pendingSelection = [made]
					browser.renaming = made
				},
				RiftSidebarAccessory(symbolName: "command", label: "Command Bar (⌘K)") {
					showsCommandBar = true
				},
			],
			toggleShortcut: "⌥⌘S",
			theme: library.theme
		) {
			SidebarView(
				currentFolder: currentBrowser?.folder,
				tabList: library.tabsInSidebar ? AnyView(tabList) : nil, actions: actions)
		} content: {
			VStack(spacing: 0) {
				if !library.tabsInSidebar { tabBar }
				ZStack {
					ForEach($tabs) { $tab in
						layoutView($tab).layoutHidden(tab.id != selection)
					}
				}
			}
		}
		.background {
			// The window's canvas, behind the pane surfaces.
			RiftThemeReader { theme in Color(rift: theme[.canvas]) }
				.environment(\.riftThemeSelection, library.theme)
		}
		.environment(\.windowCommands, windowCommands)
		.preferredColorScheme(preferredScheme)
		.ignoresSafeArea()
		.frame(minHeight: 420)
		.focusedSceneValue(\.windowActions, actions)
		.overlay(alignment: .top) {
			if showsNavigator { navigator.padding(.top, 60) }
			if showsCommandBar {
				ZStack(alignment: .top) {
					// A click anywhere else puts the command bar away.
					Color.black.opacity(0.001).contentShape(Rectangle())
						.onTapGesture { showsCommandBar = false }
					CommandBar(
						commands: commandList, openFolder: { openFolder($0, inNewTab: false) },
						onClose: { showsCommandBar = false }
					)
					.padding(.top, 80)
				}
			}
		}
		.sheet(isPresented: $showsGoToFolder) { goToFolderSheet }
		// A tab whose last pane closed or moved away closes too, and the window with the last tab.
		.onChange(of: tabs.map(\.isEmpty)) { _, empties in
			guard empties.contains(true) else { return }
			for id in tabs.filter(\.isEmpty).map(\.id) { closeTab(id) }
		}
	}

	// MARK: Tabs

	/// The tabs as the bar and the sidebar list show them. Moves and renames come back here;
	/// closes go through `closeTab`.
	private var tabItems: Binding<[RiftTab<Int>]> {
		Binding(
			get: {
				tabs.map { tab in
					RiftTab(
						id: tab.id, title: tab.title,
						symbolName: tab.browser == nil
							? (tab.panes.first.map(library.symbol(of:)) ?? "square") : "folder")
				}
			},
			set: { new in
				var reordered: [Tab] = []
				for item in new {
					guard var tab = tabs.first(where: { $0.id == item.id }) else { continue }
					if item.title != tab.title { tab.customTitle = item.title }
					reordered.append(tab)
				}
				tabs = reordered
			})
	}

	private var tabBar: some View {
		RiftTabBar(
			tabs: tabItems, selection: $selection, density: library.density, theme: library.theme,
			onClose: { closeTab($0) }, onTearOff: { id, _ in tearOff(id) },
			onPaneDrop: { paneBecomesTab($0, at: $1) }, onNewTab: { newTab(at: Library.start) }
		)
		.frame(height: RiftTabBarMath.buttonSize(density: library.density) + 12)
		.padding(.horizontal, 6)
	}

	private var tabList: some View {
		RiftTabList(
			tabs: tabItems, selection: $selection, density: library.density, theme: library.theme,
			onClose: { closeTab($0) }, onTearOff: { id, _ in tearOff(id) },
			onPaneDrop: { paneBecomesTab($0, at: $1) })
	}

	private func insertTab(_ tab: Tab) {
		let at = (selectedIndex ?? tabs.count - 1) + 1
		tabs.insert(tab, at: min(at, tabs.count))
		selection = tab.id
	}

	private func newTab(at folder: URL) { insertTab(Tab(folder: folder)) }

	private func closeTab(_ id: Int) {
		guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
		if selection == id {
			selection = RiftTabBarMath.selectionAfterClosing(index: index, count: tabs.count)
				.map { tabs[$0 < index ? $0 : $0 + 1].id }
		}
		tabs.remove(at: index)
		if tabs.isEmpty { NSApp.keyWindow?.close() }
	}

	/// A tab dragged out of the window gets a window of its own.
	private func tearOff(_ id: Int) {
		guard let tab = tabs.first(where: { $0.id == id }), let layout = tab.layout,
			let value = WindowSeed.value(for: layout)
		else { return }
		closeTab(id)
		openWindow(value: value)
	}

	/// A pane dropped between tabs becomes a tab.
	private func paneBecomesTab(_ pane: AnyHashable, at index: Int) -> Bool {
		guard let pane = pane.base as? String else { return false }
		let tab = Tab(layout: .pane(pane))
		tabs.insert(tab, at: min(index, tabs.count))
		selection = tab.id
		return true
	}

	// MARK: Layout

	private func layoutView(_ tab: Binding<Tab>) -> RiftLayoutView<String, PaneView> {
		let id = tab.wrappedValue.id
		let controller = tab.wrappedValue.controller
		return RiftLayoutView(
			layout: tab.layout, focusedPane: tab.focused, zoomedPane: tab.zoomed,
			floating: tab.floating, configuration: library.configuration, controller: controller,
			title: { Library.shared.title(of: $0) },
			onTearOut: { pane, _ in openWindow(value: pane) },
			dragPreview: { AnyView(DragCard(pane: $0)) },
			paneMenu: { pane in paneMenu(pane, controller: controller) }
		) { pane in
			PaneView(pane: pane, tab: id)
		}
	}

	/// The right-click menu on a pane's top strip.
	private func paneMenu(_ pane: String, controller: RiftController<String>) -> [RiftMenuItem] {
		let floats = controller.view?.isFloating(pane) ?? false
		func split(_ edge: RiftEdge) {
			let folder =
				library.isBrowser(pane) ? library.browser(pane).folder : Library.start
			_ = controller.split(pane, edge: edge, newPane: library.makeBrowser(at: folder))
		}
		return [
			RiftMenuItem("Split Right", systemImage: "rectangle.split.2x1") { split(.right) },
			RiftMenuItem("Split Down", systemImage: "rectangle.split.1x2") { split(.bottom) },
			.separator,
			RiftMenuItem(floats ? "Dock Pane" : "Float Pane", systemImage: "macwindow.on.rectangle")
			{
				_ = controller.toggleFloating(pane)
			},
			RiftMenuItem("Zoom Pane", systemImage: "arrow.up.left.and.arrow.down.right") {
				controller.view?.toggleZoom(pane)
			},
			.separator,
			RiftMenuItem("Close Pane", systemImage: "xmark") { _ = controller.close(pane) },
			RiftMenuItem("Close Other Panes") { _ = controller.closeOthers(pane) },
		]
	}

	/// Shows the tab's inspector, or closes it if it is showing.
	private func toggleInspector() {
		guard let tab = current else { return }
		if let inspector = tab.inspector {
			_ = tab.controller.close(inspector)
		} else {
			_ = tab.controller.view?.splitAll(
				edge: .right, newPane: library.makePane(.inspector), position: 0.72)
			// The keyboard stays with the browser.
			if let browser = tab.browser { tab.controller.view?.focus(browser) }
		}
	}

	/// Shows the shelf floating over the tab, or puts it away.
	private func toggleShelf() {
		guard let index = selectedIndex else { return }
		if let shelf = tabs[index].pane(.shelf) {
			_ = tabs[index].controller.close(shelf)
		} else {
			tabs[index].floating.append(
				RiftFloatingLayer(
					bounds: CGRect(x: 0.6, y: 0.5, width: 0.36, height: 0.44),
					layout: .pane(library.makePane(.shelf))))
		}
	}

	/// Opens a folder in a floating pane over the layout: a look inside without leaving. It can
	/// be docked into the layout from its menu, or closed.
	private func peek(_ url: URL) {
		guard let index = selectedIndex else { return }
		let pane = library.makeBrowser(at: url)
		let step = CGFloat(tabs[index].floating.count % 5) * 0.03
		tabs[index].floating.append(
			RiftFloatingLayer(
				bounds: CGRect(x: 0.18 + step, y: 0.12 + step, width: 0.5, height: 0.62),
				layout: .pane(pane)))
		tabs[index].focused = pane
	}

	/// Opens a folder in a new pane to the right of `pane`: a trail of panes, one per level.
	private func openBeside(_ pane: String, _ url: URL) {
		guard let tab = current else { return }
		_ = tab.controller.split(pane, edge: .right, newPane: library.makeBrowser(at: url))
	}

	private func showInspector() {
		if current?.inspector == nil { toggleInspector() }
	}

	// MARK: Overlays

	/// The navigator: every tab's panes, with minimaps.
	private var navigator: some View {
		RiftPaneNavigator(
			sections: tabs.map {
				.init(id: $0.id, title: $0.title, layout: $0.layout, floating: $0.floating)
			},
			current: current?.focused, title: { Library.shared.title(of: $0) },
			symbol: { Library.shared.symbol(of: $0) },
			onPick: { tabID, pane in
				if let id = tabID.base as? Int, let index = tabs.firstIndex(where: { $0.id == id })
				{
					selection = id
					tabs[index].focused = pane
				}
				showsNavigator = false
			},
			onCancel: { showsNavigator = false }
		)
		.shadow(color: .black.opacity(0.3), radius: 20, y: 8)
	}

	private var goToFolderSheet: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Go to the folder:").font(.headline)
			TextField("~/Documents", text: $goToPath)
				.textFieldStyle(.roundedBorder)
				.frame(width: 380)
				.onSubmit(goToFolder)
			HStack {
				Spacer()
				Button("Cancel", role: .cancel) { showsGoToFolder = false }
					.keyboardShortcut(.cancelAction)
				Button("Go", action: goToFolder).keyboardShortcut(.defaultAction)
			}
		}
		.padding(20)
	}

	private func goToFolder() {
		let path = (goToPath.trimmingCharacters(in: .whitespaces) as NSString)
			.expandingTildeInPath
		var isFolder: ObjCBool = false
		guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder),
			isFolder.boolValue
		else {
			NSSound.beep()
			return
		}
		showsGoToFolder = false
		openFolder(URL(fileURLWithPath: path), inNewTab: false)
	}

	// MARK: Commands

	private func openFolder(_ url: URL, inNewTab: Bool) {
		if !inNewTab, let browser = currentBrowser {
			browser.open(url)
		} else {
			newTab(at: url)
		}
	}

	private func openInSplit(_ url: URL) {
		guard let tab = current else { return newTab(at: url) }
		_ = tab.controller.split(tab.browser, edge: .right, newPane: library.makeBrowser(at: url))
	}

	private var windowCommands: WindowCommands {
		WindowCommands(
			openInNewTab: { newTab(at: $0) }, openInSplit: { openInSplit($0) },
			showInspector: { showInspector() }, peek: { peek($0) },
			openBeside: { openBeside($0, $1) })
	}

	/// Everything the command bar offers: commands first, then places and the folders in view.
	private var commandList: [Command] {
		let actions = actions
		let browser = currentBrowser
		var list: [Command] = [
			Command(title: "Split Right", symbol: "rectangle.split.2x1") { actions.split(.right) },
			Command(title: "Split Down", symbol: "rectangle.split.1x2") { actions.split(.bottom) },
			Command(title: "New Tab", symbol: "plus.rectangle.on.rectangle") { actions.newTab() },
			Command(title: "Show or Hide Shelf", symbol: "tray.full") { actions.toggleShelf() },
			Command(title: "Show or Hide Inspector", symbol: "info.circle") {
				actions.toggleInspector()
			},
			Command(title: "Go to Pane…", symbol: "rectangle.3.group") { showsNavigator = true },
			Command(title: "Zoom Pane", symbol: "arrow.up.left.and.arrow.down.right") {
				actions.zoom()
			},
			Command(title: "Float or Dock Pane", symbol: "macwindow.on.rectangle") {
				actions.toggleFloating()
			},
			Command(title: "Balance Panes", symbol: "rectangle.split.3x1") { actions.balance() },
			Command(
				title: library.opensFoldersBeside
					? "Open Folders in Place" : "Open Folders Beside (Trail)",
				symbol: "arrow.right.to.line"
			) {
				library.opensFoldersBeside.toggle()
			},
			Command(
				title: library.showsHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files",
				symbol: "eye"
			) {
				library.showsHiddenFiles.toggle()
			},
			Command(title: library.isCompact ? "Comfortable Panes" : "Compact Panes", symbol: "square")
			{
				library.isCompact.toggle()
			},
		]
		if let browser {
			list += BrowserViewMode.allCases.map { mode in
				Command(title: "Show as \(mode.title)", symbol: mode.symbol) {
					browser.viewMode = mode
				}
			}
			list.append(
				Command(title: "New Folder", symbol: "folder.badge.plus") {
					guard let made = library.newFolder(in: browser.folder) else { return }
					browser.pendingSelection = [made]
					browser.renaming = made
				})
			if browser.canGoUp {
				let parent = browser.folder.deletingLastPathComponent()
				list.append(
					Command(
						title: "Enclosing Folder", detail: parent.path, symbol: "arrow.turn.left.up"
					) {
						browser.goUp()
					})
			}
		}
		list += FilesThemes.all.map { theme in
			Command(title: "Theme: \(theme.name)", symbol: "paintpalette") {
				library.themeID = theme.id
			}
		}
		let places = library.favouritePlaces + library.locations + library.recentPlaces
		list += places.map { place in
			Command(title: place.name, detail: place.url.path, symbol: place.symbol) {
				openFolder(place.url, inNewTab: false)
			}
		}
		// The folders in view, to go one level down by name.
		if let browser {
			list += browser.items.filter(\.isFolder).map { item in
				Command(title: item.name, detail: item.url.path, symbol: "folder") {
					browser.open(item.url)
				}
			}
			list += browser.items.filter(\.isFolder).map { item in
				Command(title: "Peek into \(item.name)", detail: item.url.path, symbol: "eye") {
					peek(item.url)
				}
			}
		}
		return list
	}

	/// A single (non-automatic) theme sets the window's appearance to match it.
	private var preferredScheme: ColorScheme? {
		guard let theme = FilesThemes.all.first(where: { $0.id == library.themeID }) else {
			return nil
		}
		return theme.appearance == .dark ? .dark : .light
	}

	private var actions: WindowActions {
		let tab = current
		let controller = tab?.controller
		let browser = currentBrowser
		return WindowActions(
			split: { edge in
				let folder = browser?.folder ?? Library.start
				_ = controller?.split(edge: edge, newPane: library.makeBrowser(at: folder))
			},
			closePane: { _ = controller?.close() },
			closeOthers: { _ = controller?.closeOthers() },
			zoom: { controller?.toggleZoom() },
			toggleFloating: { _ = controller?.toggleFloating() },
			balance: { controller?.balance() },
			focus: { _ = controller?.moveFocus($0) },
			swap: { _ = controller?.swap(toward: $0) },
			toggleSidebar: { sidebarCollapsed.toggle() },
			toggleInspector: { toggleInspector() },
			toggleShelf: { toggleShelf() },
			showCommandBar: { showsCommandBar = true },
			showNavigator: { showsNavigator = true },
			newTab: { newTab(at: browser?.folder ?? Library.start) },
			closeTab: { if let selection { closeTab(selection) } },
			selectTab: { offset in
				guard let index = selectedIndex, !tabs.isEmpty else { return }
				selection = tabs[(index + offset + tabs.count) % tabs.count].id
			},
			openFolder: { url, inNewTab in openFolder(url, inNewTab: inNewTab) },
			openInSplit: { openInSplit($0) },
			goToFolder: {
				goToPath = ""
				showsGoToFolder = true
			},
			browser: browser)
	}
}

/// The card under the pointer while a pane is dragged.
private struct DragCard: View {
	let pane: String

	var body: some View {
		let library = Library.shared
		HStack(spacing: 8) {
			Image(systemName: library.symbol(of: pane))
			Text(library.title(of: pane)).fontWeight(.medium).lineLimit(1)
		}
		.font(.system(size: 13))
		.padding(.horizontal, 14)
		.padding(.vertical, 9)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
	}
}

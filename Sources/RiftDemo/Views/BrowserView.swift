import AppKit
import Rift
import SwiftUI

/// What a browser can ask its window to do.
struct WindowCommands {
	var openInNewTab: @MainActor (URL) -> Void = { _ in }
	var openInSplit: @MainActor (URL) -> Void = { _ in }
	var showInspector: @MainActor () -> Void = {}
	/// Opens a folder in a floating pane over the layout.
	var peek: @MainActor (URL) -> Void = { _ in }
	/// Opens a folder in a new pane beside this one.
	var openBeside: @MainActor (_ pane: String, URL) -> Void = { _, _ in }
}

private struct WindowCommandsKey: EnvironmentKey {
	static let defaultValue = WindowCommands()
}

extension EnvironmentValues {
	var windowCommands: WindowCommands {
		get { self[WindowCommandsKey.self] }
		set { self[WindowCommandsKey.self] = newValue }
	}
}

/// A folder as icons or a list, over a bar with its path, a filter and a count.
struct BrowserView: View {
	let state: BrowserState
	let tab: Int
	@State private var sortOrder = [
		KeyPathComparator(\FileItem.name, comparator: .localizedStandard)
	]
	@State private var renameText = ""
	@State private var shownNotice: Library.Notice?
	@FocusState private var filterFocused: Bool
	@Environment(\.windowCommands) private var commands

	private var library: Library { Library.shared }

	/// What decides when the folder is listed again.
	private struct LoadKey: Hashable {
		let folder: URL
		let revision: Int
		let showsHidden: Bool
	}

	var body: some View {
		VStack(spacing: 0) {
			Group {
				switch state.viewMode {
				case .icons: icons
				case .list: list
				case .map: MapView(state: state, open: { open($0) }, menu: { menu(for: $0) })
				}
			}
			.overlay { emptyState }
			StatusBar(state: state, notice: shownNotice, filterFocused: $filterFocused)
		}
		.task(
			id: LoadKey(
				folder: state.folder, revision: library.contentsRevision,
				showsHidden: library.showsHiddenFiles)
		) {
			let folder = state.folder
			let showsHidden = library.showsHiddenFiles
			let loaded = await Task.detached {
				FileItem.contents(of: folder, showsHidden: showsHidden)
			}.value
			state.listed(loaded, for: folder)
		}
		.task(id: MeasureKey(folder: state.folder, items: state.items.map(\.url), isOn: state.viewMode == .map)) {
			await measure()
		}
		.onChange(of: state.selection) { _, _ in
			library.activeBrowser[tab] = state.pane
			QuickLook.shared.update(state.orderedSelection)
		}
		.onChange(of: state.renaming) { _, url in
			if let url { renameText = url.lastPathComponent }
		}
		.onChange(of: state.isFiltering) { _, filtering in filterFocused = filtering }
		.onChange(of: library.notice) { _, notice in
			// Notices show for a few seconds in every browser's status bar.
			shownNotice = notice
			guard let notice else { return }
			Task {
				try? await Task.sleep(for: .seconds(4))
				if shownNotice == notice { shownNotice = nil }
			}
		}
		.alert(
			"Rename",
			isPresented: Binding(
				get: { state.renaming != nil }, set: { if !$0 { state.renaming = nil } }),
			presenting: state.renaming
		) { url in
			TextField("Name", text: $renameText)
			Button("Rename") {
				if let renamed = library.rename(url, to: renameText) {
					state.pendingSelection = [renamed]
				}
			}
			Button("Cancel", role: .cancel) {}
		} message: { url in
			Text("Enter a new name for “\(url.lastPathComponent)”.")
		}
	}

	/// What decides when the map measures again.
	private struct MeasureKey: Hashable {
		let folder: URL
		let items: [URL]
		let isOn: Bool
	}

	/// Measures every item for the map, biggest-looking first, filling the map in as it goes.
	private func measure() async {
		guard state.viewMode == .map else { return }
		let present = Set(state.items.map(\.url))
		state.sizes = state.sizes.filter { present.contains($0.key) }
		state.isMeasuring = true
		defer { state.isMeasuring = false }
		// Files are known at once; folders are walked one by one.
		for item in state.items where !item.isFolder && state.sizes[item.url] == nil {
			state.sizes[item.url] = item.size ?? 0
		}
		for item in state.items where state.sizes[item.url] == nil {
			let url = item.url
			let size = await Task.detached(priority: .utility) { DiskUsage.size(of: url) }.value
			if Task.isCancelled { return }
			state.sizes[url] = size
		}
	}

	@ViewBuilder private var emptyState: some View {
		if state.isUnreadable {
			ContentUnavailableView(
				"Can't Open This Folder", systemImage: "lock",
				description: Text("Rift Files may need access in System Settings › Privacy."))
		} else if state.items.isEmpty {
			Text("This folder is empty").foregroundStyle(.tertiary)
		} else if state.visibleItems.isEmpty {
			Text("Nothing matches “\(state.filter)”").foregroundStyle(.tertiary)
		}
	}

	// MARK: Icons

	/// Drag icons to rearrange them, onto a folder to move them into it, or into another browser
	/// to move them to its folder. Holding Option copies instead.
	private var icons: some View {
		let folder = state.folder
		let size = state.iconSize
		return RiftGrid(
			items: Binding(
				get: { state.arranged },
				set: { new in
					// Rearranging by hand turns sorting off; items leaving is not a rearrangement.
					let current = state.arranged
					guard Set(new) == Set(current), new != current else { return }
					library.arrangements[folder] = new
					state.sort = .manual
				}),
			selection: Binding(get: { state.selection }, set: { state.selection = $0 }),
			metrics: RiftGridMetrics(
				itemSize: size.cell, spacing: CGSize(width: 6, height: 6),
				inset: CGSize(width: 10, height: 8)),
			dragGroup: "files",
			label: { $0.lastPathComponent },
			onOpen: { open($0) },
			canDropOnto: { dragged, target in
				state.item(target)?.isFolder == true && !dragged.contains(target)
			},
			onDropOnto: { dragged, target in
				if NSEvent.modifierFlags.contains(.option) {
					library.copy(dragged, into: target)
					return false
				}
				return !library.move(dragged, into: target).isEmpty
			},
			onInsert: { dragged, _ in
				// The items show up when the folder is listed again.
				let arrived =
					NSEvent.modifierFlags.contains(.option)
					? library.copy(dragged, into: folder) : library.move(dragged, into: folder)
				state.pendingSelection = Set(arrived)
				return false
			},
			onKeyDown: { event in
				guard event.keyCode == 49, !state.selection.isEmpty else { return false }  // Space
				// Space peeks into a folder, and looks at anything else.
				let chosen = state.orderedSelection
				if chosen.count == 1, state.item(chosen[0])?.isFolder == true {
					commands.peek(chosen[0])
				} else {
					QuickLook.shared.toggle(chosen)
				}
				return true
			},
			menu: { menu(for: $0) }
		) { cell in
			IconCell(item: state.item(cell.id), url: cell.id, iconSize: size.icon)
		}
	}

	// MARK: List

	private var listItems: [FileItem] {
		let items = state.visibleItems
		guard library.foldersFirst else { return items.sorted(using: sortOrder) }
		return items.filter(\.isFolder).sorted(using: sortOrder)
			+ items.filter { !$0.isFolder }.sorted(using: sortOrder)
	}

	private var list: some View {
		Table(
			listItems, selection: Binding(get: { state.selection }, set: { state.selection = $0 }),
			sortOrder: $sortOrder
		) {
			TableColumn("Name", value: \.name, comparator: .localizedStandard) { item in
				HStack(spacing: 6) {
					Image(nsImage: FileIcons.icon(for: item.url)).resizable()
						.frame(width: 16, height: 16)
					Text(item.name).lineLimit(1)
				}
			}
			.width(min: 140, ideal: 260)
			TableColumn("Date Modified") { item in
				Text(item.modified.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
					.foregroundStyle(.secondary)
			}
			.width(min: 80, ideal: 150)
			TableColumn("Size") { item in
				Text(item.size?.byteText ?? "--").foregroundStyle(.secondary)
			}
			.width(min: 50, ideal: 70)
			TableColumn("Kind", value: \.kind) { item in
				Text(item.kind).foregroundStyle(.secondary)
			}
			.width(min: 60, ideal: 110)
		}
		.font(.system(size: 12))
		.scrollContentBackground(.hidden)
		.alternatingRowBackgrounds(.disabled)
		.contextMenu(forSelectionType: URL.self) { urls in
			let entries = menu(for: urls)
			ForEach(entries.indices, id: \.self) { index in
				if let action = entries[index].action {
					Button(entries[index].title, action: action)
						.disabled(!entries[index].isEnabled)
				} else {
					Divider()
				}
			}
		} primaryAction: { urls in
			open(listItems.map(\.url).filter(urls.contains))
		}
	}

	// MARK: Opening and menus

	/// Opens a folder here (the first of several), and everything else in its own app.
	private func open(_ urls: [URL]) {
		var openedFolder = false
		for url in urls {
			if state.item(url)?.isFolder == true {
				if !openedFolder {
					if library.opensFoldersBeside {
						commands.openBeside(state.pane, url)
					} else {
						state.open(url)
					}
				}
				openedFolder = true
			} else {
				NSWorkspace.shared.open(url)
			}
		}
	}

	/// The menu for a right-click on these items, or on empty space.
	private func menu(for urls: Set<URL>) -> [RiftMenuItem] {
		let folder = state.folder
		let order = state.viewMode == .list ? listItems.map(\.url) : state.arranged
		let chosen = order.filter(urls.contains)
		guard let first = chosen.first else {
			return [
				RiftMenuItem("New Folder") {
					if let made = library.newFolder(in: folder) {
						state.pendingSelection = [made]
						state.renaming = made
					}
				},
				RiftMenuItem("Paste", isEnabled: !library.pasteboardFiles.isEmpty) {
					state.pendingSelection = Set(library.paste(into: folder))
				},
				.separator,
				RiftMenuItem(library.showsHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
					library.showsHiddenFiles.toggle()
				},
				RiftMenuItem(
					library.favourites.contains(folder)
						? "Remove from Favourites" : "Add to Favourites"
				) {
					library.toggleFavourite(folder)
				},
				RiftMenuItem("Show in Finder") {
					NSWorkspace.shared.activateFileViewerSelecting([folder])
				},
			]
		}
		let isFolder = state.item(first)?.isFolder == true
		var entries = [RiftMenuItem("Open") { open(chosen) }]
		if isFolder {
			entries += [
				RiftMenuItem("Open in New Tab") { commands.openInNewTab(first) },
				RiftMenuItem("Open Beside") { commands.openBeside(state.pane, first) },
				RiftMenuItem("Peek") { commands.peek(first) },
			]
		}
		entries += [
			RiftMenuItem("Quick Look") { QuickLook.shared.toggle(chosen) },
			RiftMenuItem("Get Info") { commands.showInspector() },
			RiftMenuItem("Put on the Shelf") { library.addToShelf(chosen) },
			.separator,
			RiftMenuItem("Rename…", isEnabled: chosen.count == 1) { state.renaming = first },
			RiftMenuItem("Duplicate") { state.pendingSelection = Set(library.duplicate(chosen)) },
			RiftMenuItem("Copy") { library.copyToPasteboard(chosen) },
			RiftMenuItem("Move to Trash") { library.trash(chosen) },
			.separator,
		]
		if isFolder {
			entries.append(
				RiftMenuItem(
					library.favourites.contains(first)
						? "Remove from Favourites" : "Add to Favourites"
				) {
					library.toggleFavourite(first)
				})
		}
		entries += [
			RiftMenuItem("Show in Finder") {
				NSWorkspace.shared.activateFileViewerSelecting(chosen)
			},
			RiftMenuItem("Copy Path") {
				NSPasteboard.general.clearContents()
				NSPasteboard.general.setString(
					chosen.map(\.path).joined(separator: "\n"), forType: .string)
			},
		]
		return entries
	}
}

/// One file or folder in the icon view: its icon over its name.
private struct IconCell: View {
	let item: FileItem?
	let url: URL
	let iconSize: CGFloat

	var body: some View {
		VStack(spacing: 4) {
			Image(nsImage: FileIcons.icon(for: url)).resizable()
				.frame(width: iconSize, height: iconSize)
			Text(item?.name ?? url.lastPathComponent)
				.font(.system(size: 11))
				.multilineTextAlignment(.center)
				.lineLimit(2)
				.frame(maxWidth: .infinity)
		}
		.padding(.horizontal, 4)
		.padding(.top, 6)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
	}
}

/// The bar under a browser: the path to its folder (click a folder to go there), a filter
/// field while filtering, and a count or the latest notice.
private struct StatusBar: View {
	let state: BrowserState
	let notice: Library.Notice?
	var filterFocused: FocusState<Bool>.Binding

	private var count: String {
		let shown = state.visibleItems.count
		let total = "\(shown) item\(shown == 1 ? "" : "s")"
		return state.selection.isEmpty ? total : "\(state.selection.count) of \(total) selected"
	}

	var body: some View {
		HStack(spacing: 8) {
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 3) {
					ForEach(Array(state.folder.ancestry.enumerated()), id: \.element) { index, url in
						if index > 0 {
							Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold))
								.foregroundStyle(.tertiary)
						}
						Button(url.displayName) { state.open(url) }
							.buttonStyle(.plain)
							.foregroundStyle(url == state.folder ? .primary : .secondary)
							.help(url.path)
					}
				}
			}
			.defaultScrollAnchor(.trailing)
			if state.isFiltering {
				HStack(spacing: 4) {
					Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
					TextField(
						"Filter", text: Binding(get: { state.filter }, set: { state.filter = $0 })
					)
					.textFieldStyle(.plain)
					.focused(filterFocused)
					.onExitCommand { state.isFiltering = false }
					Button {
						state.isFiltering = false
					} label: {
						Image(systemName: "xmark.circle.fill")
					}
					.buttonStyle(.plain)
					.foregroundStyle(.secondary)
					.help("Clear Filter")
				}
				.padding(.horizontal, 6)
				.frame(width: 150, height: 18)
				.background(Capsule().fill(.primary.opacity(0.08)))
			}
			if let notice {
				Text(notice.text).foregroundStyle(notice.isError ? Color.red : .secondary)
					.lineLimit(1).truncationMode(.middle).frame(maxWidth: 260, alignment: .trailing)
			} else {
				Text(count).foregroundStyle(.secondary).lineLimit(1).fixedSize()
			}
		}
		.font(.system(size: 11))
		.padding(.horizontal, 10)
		.frame(height: 26)
		.background(.primary.opacity(0.04))
	}
}

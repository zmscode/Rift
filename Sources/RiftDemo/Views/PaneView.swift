import Rift
import SwiftUI

/// A pane: a title row that lines up with the window buttons (and moves aside for them), over a
/// browser or the inspector.
struct PaneView: View {
	let pane: RiftPaneContext<String>
	/// The tab the pane is in.
	let tab: Int

	@Environment(\.riftThemeSelection) private var themeSelection
	@Environment(\.colorScheme) private var colorScheme

	private var library: Library { Library.shared }
	private var kind: PaneKind { library.kind(of: pane.paneID) }
	private var isBrowser: Bool { kind == .browser }

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 6) {
				if isBrowser {
					BrowserNavigation(state: library.browser(pane.paneID))
					Spacer(minLength: 0)
					BrowserTitle(state: library.browser(pane.paneID))
					Spacer(minLength: 0)
					BrowserControls(state: library.browser(pane.paneID))
				} else {
					Spacer(minLength: 0)
					Image(systemName: library.symbol(of: pane.paneID)).foregroundStyle(.secondary)
					Text(library.title(of: pane.paneID)).fontWeight(.semibold)
					Spacer(minLength: 0)
				}
			}
			.font(.system(size: 12))
			.lineLimit(1)
			.frame(height: max(pane.presentation.titleRowHeight ?? 30, 30))
			.padding(.leading, max(pane.presentation.titleLeadingInset, 10))
			.padding(.trailing, max(pane.presentation.titleTrailingInset, 10))
			Group {
				if isBrowser {
					BrowserView(state: library.browser(pane.paneID), tab: tab)
				} else if kind == .shelf {
					ShelfView(tab: tab)
				} else {
					InspectorView(tab: tab)
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
		.foregroundStyle(
			Color(rift: (themeSelection ?? .standard).theme(isDark: colorScheme == .dark)[.content])
		)
		.onChange(of: pane.isFocused, initial: true) { _, focused in
			if focused, isBrowser { library.activeBrowser[tab] = pane.paneID }
		}
	}
}

/// A small borderless toolbar button.
private struct ToolButton: View {
	let symbol: String
	let help: String
	var isEnabled = true
	var isOn = false
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Image(systemName: symbol).frame(width: 22, height: 22)
				.background(RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(isOn ? 0.12 : 0)))
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.disabled(!isEnabled)
		.opacity(isEnabled ? 0.85 : 0.3)
		.help(help)
	}
}

/// Back, forward and enclosing folder.
private struct BrowserNavigation: View {
	let state: BrowserState

	var body: some View {
		HStack(spacing: 1) {
			ToolButton(symbol: "chevron.left", help: "Back (⌘[)", isEnabled: state.canGoBack) {
				state.goBack()
			}
			ToolButton(
				symbol: "chevron.right", help: "Forward (⌘])", isEnabled: state.canGoForward
			) {
				state.goForward()
			}
			ToolButton(
				symbol: "arrow.turn.left.up", help: "Enclosing Folder (⌘↑)", isEnabled: state.canGoUp
			) {
				state.goUp()
			}
		}
	}
}

/// The folder's icon and name.
private struct BrowserTitle: View {
	let state: BrowserState

	var body: some View {
		HStack(spacing: 6) {
			Image(nsImage: FileIcons.icon(for: state.folder)).resizable().frame(width: 16, height: 16)
			Text(state.folder.displayName).fontWeight(.semibold)
		}
	}
}

/// Filter, view options and icons-or-list.
private struct BrowserControls: View {
	let state: BrowserState

	var body: some View {
		let library = Library.shared
		HStack(spacing: 1) {
			ToolButton(symbol: "magnifyingglass", help: "Filter (⌘F)", isOn: state.isFiltering) {
				state.isFiltering.toggle()
			}
			Menu {
				Picker("Sort By", selection: Binding(get: { state.sort }, set: { state.sort = $0 })) {
					ForEach(BrowserSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
				}
				.pickerStyle(.inline)
				Picker(
					"Icon Size",
					selection: Binding(get: { state.iconSize }, set: { state.iconSize = $0 })
				) {
					Text("Small").tag(BrowserIconSize.small)
					Text("Medium").tag(BrowserIconSize.medium)
					Text("Large").tag(BrowserIconSize.large)
				}
				.pickerStyle(.inline)
				Toggle(
					"Folders First",
					isOn: Binding(get: { library.foldersFirst }, set: { library.foldersFirst = $0 }))
				Toggle(
					"Show Hidden Files",
					isOn: Binding(
						get: { library.showsHiddenFiles }, set: { library.showsHiddenFiles = $0 }))
			} label: {
				Image(systemName: "slider.horizontal.3").frame(width: 22, height: 22)
			}
			.menuStyle(.borderlessButton)
			.menuIndicator(.hidden)
			.fixedSize()
			.opacity(0.85)
			.help("View Options")
			// The lenses: icons, a list, or a map of what takes the room.
			HStack(spacing: 0) {
				ForEach(BrowserViewMode.allCases, id: \.self) { mode in
					ToolButton(
						symbol: mode.symbol, help: "Show as \(mode.title)",
						isOn: state.viewMode == mode
					) {
						state.viewMode = mode
					}
				}
			}
		}
	}
}

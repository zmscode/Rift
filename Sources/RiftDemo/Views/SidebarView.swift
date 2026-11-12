import Rift
import SwiftUI

/// The sidebar: the tabs (when they live here), favourites, locations and recent folders.
struct SidebarView: View {
	@Environment(\.riftSidebarTitleRowHeight) private var titleRowHeight
	/// The folder the tab's browser shows, to mark its place.
	let currentFolder: URL?
	/// The tabs as sidebar rows, when they live here.
	let tabList: AnyView?
	let actions: WindowActions

	private var library: Library { Library.shared }

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			Color.clear.frame(height: titleRowHeight)
			ScrollView {
				VStack(alignment: .leading, spacing: 16) {
					if let tabList {
						section("Tabs") { tabList.padding(.horizontal, -10) }
					}
					places("Favourites", library.favouritePlaces, canRemove: true)
					places("Locations", library.locations, canRemove: false)
					if !library.recentPlaces.isEmpty {
						places("Recents", library.recentPlaces, canRemove: false)
					}
				}
				.padding(.horizontal, 10)
				.padding(.bottom, 12)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.background(.ultraThinMaterial)
	}

	private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content)
		-> some View
	{
		VStack(alignment: .leading, spacing: 5) {
			Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
				.padding(.horizontal, 8)
			content()
		}
	}

	private func places(_ title: String, _ places: [Place], canRemove: Bool) -> some View {
		section(title) {
			VStack(spacing: 1) {
				ForEach(places) { place in
					PlaceRow(place: place, isCurrent: place.url == currentFolder) {
						// ⌘-click opens the place in a new tab, as in Finder.
						actions.openFolder(place.url, NSEvent.modifierFlags.contains(.command))
					}
					.contextMenu {
						Button("Open") { actions.openFolder(place.url, false) }
						Button("Open in New Tab") { actions.openFolder(place.url, true) }
						Button("Open in Split") { actions.openInSplit(place.url) }
						Divider()
						if canRemove {
							Button("Remove from Favourites") { library.toggleFavourite(place.url) }
						} else if !library.favourites.contains(place.url) {
							Button("Add to Favourites") { library.toggleFavourite(place.url) }
						}
						Button("Show in Finder") {
							NSWorkspace.shared.activateFileViewerSelecting([place.url])
						}
					}
				}
			}
		}
	}
}

private struct PlaceRow: View {
	let place: Place
	let isCurrent: Bool
	let action: () -> Void
	@State private var isHovered = false

	var body: some View {
		Button(action: action) {
			HStack(spacing: 8) {
				Image(systemName: place.symbol).foregroundStyle(Color.accentColor).frame(width: 16)
				Text(place.name).lineLimit(1)
				Spacer(minLength: 0)
			}
			.font(.system(size: 13))
			.padding(.horizontal, 8).padding(.vertical, 4)
			.background(
				RoundedRectangle(cornerRadius: 6).fill(
					.primary.opacity(isCurrent ? 0.12 : isHovered ? 0.05 : 0))
			)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.onHover { isHovered = $0 }
		.help(place.url.path)
	}
}

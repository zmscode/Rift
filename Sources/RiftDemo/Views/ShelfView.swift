import AppKit
import Rift
import SwiftUI

/// The shelf: a place to set files aside. Drag items in from any folder, go somewhere else, and
/// drag them out again (or send them all to the folder you are in). Nothing moves on disk until
/// then. It is a pane like any other, so it can float over the layout or be tiled into it.
struct ShelfView: View {
	let tab: Int
	@State private var selection: Set<URL> = []

	private var library: Library { Library.shared }
	private var destination: BrowserState? { library.activeBrowser[tab].map(library.browser) }

	var body: some View {
		VStack(spacing: 0) {
			RiftGrid(
				items: Binding(get: { library.shelf }, set: { library.shelf = $0 }),
				selection: $selection,
				metrics: RiftGridMetrics(
					itemSize: CGSize(width: 76, height: 78), spacing: CGSize(width: 4, height: 4),
					inset: CGSize(width: 8, height: 8)),
				dragGroup: "files",
				label: { $0.lastPathComponent },
				onOpen: { urls in urls.forEach { NSWorkspace.shared.open($0) } },
				onInsert: { _, _ in
					// The items stay in their folder: have the browsers show them again.
					Task { @MainActor in Library.shared.contentsRevision += 1 }
					return true
				},
				onKeyDown: { event in
					guard event.keyCode == 49, !selection.isEmpty else { return false }  // Space
					QuickLook.shared.toggle(library.shelf.filter(selection.contains))
					return true
				},
				menu: { urls in
					let chosen = library.shelf.filter(urls.contains)
					guard !chosen.isEmpty else {
						return [
							RiftMenuItem("Clear Shelf", isEnabled: !library.shelf.isEmpty) {
								library.shelf = []
							}
						]
					}
					return [
						RiftMenuItem("Quick Look") { QuickLook.shared.toggle(chosen) },
						RiftMenuItem("Show in Finder") {
							NSWorkspace.shared.activateFileViewerSelecting(chosen)
						},
						.separator,
						RiftMenuItem("Take Off the Shelf") {
							library.shelf.removeAll(where: chosen.contains)
						},
					]
				}
			) { cell in
				VStack(spacing: 3) {
					Image(nsImage: FileIcons.icon(for: cell.id)).resizable()
						.frame(width: 36, height: 36)
					Text(cell.id.lastPathComponent).font(.system(size: 10))
						.multilineTextAlignment(.center).lineLimit(2)
						.frame(maxWidth: .infinity)
				}
				.padding(.horizontal, 3)
				.padding(.top, 6)
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
			}
			.overlay {
				if library.shelf.isEmpty {
					VStack(spacing: 6) {
						Image(systemName: "tray.and.arrow.down").font(.system(size: 22))
						Text("Drag files here to set them aside")
							.multilineTextAlignment(.center)
					}
					.font(.system(size: 11))
					.foregroundStyle(.tertiary)
					.padding(12)
					.allowsHitTesting(false)
				}
			}
			HStack(spacing: 6) {
				if let destination {
					Button("Move to “\(destination.folder.displayName)”") {
						send(to: destination, copying: false)
					}
					Button("Copy") { send(to: destination, copying: true) }
						.help("Copy to “\(destination.folder.displayName)”")
				}
				Spacer(minLength: 0)
				Text("\(library.shelf.count)").foregroundStyle(.secondary)
			}
			.controlSize(.small)
			.font(.system(size: 11))
			.lineLimit(1)
			.disabled(library.shelf.isEmpty)
			.padding(.horizontal, 8)
			.frame(height: 30)
			.background(.primary.opacity(0.04))
		}
	}

	/// Sends what is selected (or everything) to the browser's folder.
	private func send(to browser: BrowserState, copying: Bool) {
		let chosen = selection.isEmpty ? library.shelf : library.shelf.filter(selection.contains)
		let arrived =
			copying
			? library.copy(chosen, into: browser.folder) : library.move(chosen, into: browser.folder)
		browser.pendingSelection = Set(arrived)
		// Moved items are gone from where the shelf knew them; items that were already in the
		// folder have nowhere to go, so they come off too.
		if !copying { library.shelf.removeAll(where: chosen.contains) }
		selection = []
	}
}

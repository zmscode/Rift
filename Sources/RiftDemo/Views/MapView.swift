import AppKit
import Rift
import SwiftUI

/// The map lens: every item in the folder as a tile sized by the room it takes on disk, so what
/// is big is plain to see. Click to select, double-click a folder to go into it.
struct MapView: View {
	let state: BrowserState
	let open: ([URL]) -> Void
	let menu: (Set<URL>) -> [RiftMenuItem]

	@Environment(\.riftThemeSelection) private var themeSelection
	@Environment(\.colorScheme) private var colorScheme
	@State private var hovered: URL?

	private var theme: RiftTheme {
		(themeSelection ?? .standard).theme(isDark: colorScheme == .dark)
	}

	/// The colours kinds are told apart by: the theme's terminal colours.
	private static let palette: [RiftColorRole] = [
		.terminalAnsi4, .terminalAnsi2, .terminalAnsi3, .terminalAnsi5, .terminalAnsi6,
		.terminalAnsi1, .terminalAnsi12, .terminalAnsi10, .terminalAnsi11, .terminalAnsi13,
	]

	private func color(for item: FileItem) -> Color {
		if item.isFolder { return Color(rift: theme[.accent]) }
		let code = item.kind.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 9973 }
		return Color(rift: theme[Self.palette[code % Self.palette.count]])
	}

	var body: some View {
		let measured = state.visibleItems.compactMap { item -> (id: URL, value: Double)? in
			guard let size = state.sizes[item.url], size > 0 else { return nil }
			return (item.url, Double(size))
		}
		GeometryReader { proxy in
			let frames = Treemap.layout(
				measured, in: CGRect(origin: .zero, size: proxy.size).insetBy(dx: 8, dy: 8))
			ZStack(alignment: .topLeading) {
				// Empty space takes clicks too, to clear the selection.
				Color.clear.contentShape(Rectangle()).onTapGesture { state.selection = [] }
				ForEach(state.visibleItems) { item in
					if let frame = frames[item.url] {
						tile(item, size: frame.size)
							.frame(width: frame.width, height: frame.height)
							.offset(x: frame.minX, y: frame.minY)
					}
				}
			}
			.animation(.snappy(duration: 0.35), value: frames)
		}
		.overlay {
			if measured.isEmpty, !state.items.isEmpty {
				VStack(spacing: 8) {
					ProgressView().controlSize(.small)
					Text(state.isMeasuring ? "Measuring…" : "Nothing here takes any room")
						.foregroundStyle(.secondary)
				}
			}
		}
	}

	private func tile(_ item: FileItem, size: CGSize) -> some View {
		let isSelected = state.selection.contains(item.url)
		let color = color(for: item)
		let roomy = size.width > 70 && size.height > 34
		return RoundedRectangle(cornerRadius: 6, style: .continuous)
			.fill(color.opacity(hovered == item.url ? 0.5 : 0.34))
			.overlay(
				RoundedRectangle(cornerRadius: 6, style: .continuous)
					.strokeBorder(color.opacity(isSelected ? 1 : 0.55), lineWidth: isSelected ? 2.5 : 1)
			)
			.overlay(alignment: .topLeading) {
				if roomy {
					VStack(alignment: .leading, spacing: 1) {
						HStack(spacing: 4) {
							if size.height > 54 {
								Image(nsImage: FileIcons.icon(for: item.url)).resizable()
									.frame(width: 16, height: 16)
							}
							Text(item.name).fontWeight(.medium).lineLimit(1)
						}
						Text((state.sizes[item.url] ?? 0).byteText)
							.foregroundStyle(.secondary)
					}
					.font(.system(size: 11))
					.padding(6)
				}
			}
			.padding(1.5)
			.contentShape(Rectangle())
			.onHover { hovered = $0 ? item.url : (hovered == item.url ? nil : hovered) }
			.onTapGesture(count: 2) { open([item.url]) }
			.onTapGesture {
				if NSEvent.modifierFlags.contains(.command) {
					state.selection.formSymmetricDifference([item.url])
				} else {
					state.selection = [item.url]
				}
			}
			.contextMenu {
				let entries = menu(isSelected ? state.selection : [item.url])
				ForEach(entries.indices, id: \.self) { index in
					if let action = entries[index].action {
						Button(entries[index].title, action: action)
							.disabled(!entries[index].isEnabled)
					} else {
						Divider()
					}
				}
			}
			.help("\(item.name)\n\((state.sizes[item.url] ?? 0).byteText)")
	}
}

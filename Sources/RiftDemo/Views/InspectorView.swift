import AppKit
import Quartz
import SwiftUI

/// What the tab's browser has selected: a Quick Look preview over its details. With nothing
/// selected it shows the folder itself.
struct InspectorView: View {
	let tab: Int

	private var library: Library { Library.shared }

	/// The browser the inspector follows, and the item it shows.
	private var browser: BrowserState? {
		library.activeBrowser[tab].map(library.browser)
	}

	var body: some View {
		if let browser {
			let chosen = browser.orderedSelection
			if chosen.count > 1 {
				summary(of: chosen, in: browser)
			} else {
				details(of: chosen.first ?? browser.folder)
			}
		} else {
			ContentUnavailableView(
				"Nothing Selected", systemImage: "info.circle",
				description: Text("Select something in a browser."))
		}
	}

	private func details(of url: URL) -> some View {
		let item = FileItem.load(url)
		return VStack(spacing: 0) {
			QuickLookView(url: url)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.padding(10)
			Divider().opacity(0.4)
			VStack(alignment: .leading, spacing: 8) {
				Text(item.name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
					.textSelection(.enabled)
				Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
					row("Kind", item.kind)
					if let size = item.size { row("Size", size.byteText) }
					if let created = item.created { row("Created", date(created)) }
					if let modified = item.modified { row("Modified", date(modified)) }
					row("Where", url.deletingLastPathComponent().path)
				}
				.font(.system(size: 11))
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(12)
		}
	}

	private func summary(of urls: [URL], in browser: BrowserState) -> some View {
		let items = urls.compactMap(browser.item)
		let size = items.compactMap(\.size).reduce(0, +)
		let folders = items.filter(\.isFolder).count
		return VStack(spacing: 10) {
			ZStack {
				ForEach(Array(urls.prefix(4).enumerated().reversed()), id: \.element) { index, url in
					Image(nsImage: FileIcons.icon(for: url)).resizable().frame(width: 72, height: 72)
						.rotationEffect(.degrees(Double(index) * 6 - 6))
						.offset(x: CGFloat(index) * 8 - 8)
				}
			}
			.frame(height: 96)
			Text("\(urls.count) items").font(.system(size: 14, weight: .semibold))
			Text(
				folders == 0
					? size.byteText
					: "\(folders) folder\(folders == 1 ? "" : "s"), files \(size.byteText)"
			)
			.font(.system(size: 11)).foregroundStyle(.secondary)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	private func row(_ label: String, _ value: String) -> some View {
		GridRow {
			Text(label).foregroundStyle(.secondary)
			Text(value).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
		}
	}

	private func date(_ date: Date) -> String {
		date.formatted(date: .abbreviated, time: .shortened)
	}
}

/// A Quick Look preview of one file, in place.
struct QuickLookView: NSViewRepresentable {
	let url: URL

	func makeNSView(context: Context) -> QLPreviewView {
		let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
		view.autostarts = true
		view.shouldCloseWithWindow = false
		return view
	}

	func updateNSView(_ view: QLPreviewView, context: Context) {
		if (view.previewItem as? NSURL) as URL? != url { view.previewItem = url as NSURL }
	}

	func sizeThatFits(_ proposal: ProposedViewSize, nsView: QLPreviewView, context: Context)
		-> CGSize?
	{
		guard let width = proposal.width, let height = proposal.height else { return nil }
		return CGSize(width: width, height: height)
	}
}

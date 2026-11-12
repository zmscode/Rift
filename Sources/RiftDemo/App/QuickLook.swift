import AppKit
import Quartz

/// The Quick Look panel for a browser's selection (Space, or ⌘Y).
@MainActor
final class QuickLook: NSObject, @preconcurrency QLPreviewPanelDataSource {
	static let shared = QuickLook()
	private var urls: [URL] = []

	/// Shows the panel for these items, or closes it if it is open.
	func toggle(_ urls: [URL]) {
		guard let panel = QLPreviewPanel.shared() else { return }
		if panel.isVisible {
			panel.orderOut(nil)
			return
		}
		guard !urls.isEmpty else { return }
		self.urls = urls
		panel.makeKeyAndOrderFront(nil)
		panel.reloadData()
	}

	/// Follows the selection while the panel is open.
	func update(_ urls: [URL]) {
		guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
			panel.isVisible, !urls.isEmpty
		else { return }
		self.urls = urls
		panel.reloadData()
	}

	func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

	func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
		urls.indices.contains(index) ? urls[index] as NSURL : nil
	}
}

/// The app sits at the end of the responder chain, where the Quick Look panel looks for
/// something to control it. It also has folders listed again when the app comes to the front,
/// since files may have changed meanwhile.
final class FilesAppDelegate: NSObject, NSApplicationDelegate {
	override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

	override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
		MainActor.assumeIsolated { panel.dataSource = QuickLook.shared }
	}

	override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
		MainActor.assumeIsolated { panel.dataSource = nil }
	}

	func applicationDidBecomeActive(_ notification: Notification) {
		MainActor.assumeIsolated { Library.shared.contentsRevision += 1 }
	}
}

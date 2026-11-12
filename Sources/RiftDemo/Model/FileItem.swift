import AppKit
import Foundation

/// One entry in a folder.
struct FileItem: Identifiable, Hashable, Sendable {
	let url: URL
	var id: URL { url }
	let name: String
	/// A folder you can open (packages such as apps count as files).
	let isFolder: Bool
	let size: Int64?
	let created: Date?
	let modified: Date?
	let kind: String

	static let keys: [URLResourceKey] = [
		.isDirectoryKey, .isPackageKey, .fileSizeKey, .creationDateKey,
		.contentModificationDateKey, .localizedTypeDescriptionKey, .localizedNameKey,
	]

	nonisolated static func load(_ url: URL) -> FileItem {
		let values = try? url.resourceValues(forKeys: Set(keys))
		let isFolder = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
		return FileItem(
			url: url, name: values?.localizedName ?? url.lastPathComponent, isFolder: isFolder,
			size: isFolder ? nil : values?.fileSize.map(Int64.init),
			created: values?.creationDate, modified: values?.contentModificationDate,
			kind: values?.localizedTypeDescription ?? (isFolder ? "Folder" : "Document"))
	}

	/// A folder's entries, or `nil` if it can't be read.
	nonisolated static func contents(of folder: URL, showsHidden: Bool) -> [FileItem]? {
		guard
			let urls = try? FileManager.default.contentsOfDirectory(
				at: folder, includingPropertiesForKeys: keys,
				options: showsHidden ? [] : [.skipsHiddenFiles])
		else { return nil }
		return urls.map(load)
	}
}

/// How a browser orders its items.
enum BrowserSort: String, CaseIterable, Sendable {
	case name = "Name"
	case kind = "Kind"
	case modified = "Date Modified"
	case size = "Size"
	/// The order the icons were dragged into.
	case manual = "None"
}

extension Array where Element == FileItem {
	/// Sorted as a browser shows them.
	func sorted(by sort: BrowserSort, foldersFirst: Bool) -> [FileItem] {
		func ordered(_ list: [FileItem]) -> [FileItem] {
			switch sort {
			case .name, .manual:
				return list.sorted {
					$0.name.localizedStandardCompare($1.name) == .orderedAscending
				}
			case .kind:
				return list.sorted {
					$0.kind == $1.kind
						? $0.name.localizedStandardCompare($1.name) == .orderedAscending
						: $0.kind.localizedStandardCompare($1.kind) == .orderedAscending
				}
			case .modified:
				return list.sorted {
					($0.modified ?? .distantPast) > ($1.modified ?? .distantPast)
				}
			case .size: return list.sorted { ($0.size ?? -1) > ($1.size ?? -1) }
			}
		}
		guard foldersFirst else { return ordered(self) }
		return ordered(filter(\.isFolder)) + ordered(filter { !$0.isFolder })
	}
}

extension URL {
	/// The name Finder shows ("Macintosh HD" for the startup disk).
	var displayName: String {
		path == "/"
			? (try? resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "/"
			: FileManager.default.displayName(atPath: path)
	}

	/// The folders from the disk down to this one.
	var ancestry: [URL] {
		var urls = [self]
		while let last = urls.last, last.path != "/" {
			urls.append(last.deletingLastPathComponent())
		}
		return urls.reversed()
	}
}

extension Int64 {
	var byteText: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

/// File icons, kept so cells don't ask the system again on every redraw.
@MainActor
enum FileIcons {
	private static let cache = NSCache<NSURL, NSImage>()

	static func icon(for url: URL) -> NSImage {
		if let cached = cache.object(forKey: url as NSURL) { return cached }
		let image = NSWorkspace.shared.icon(forFile: url.path)
		cache.setObject(image, forKey: url as NSURL)
		return image
	}

	static func forget(_ urls: [URL]) {
		for url in urls { cache.removeObject(forKey: url as NSURL) }
	}
}

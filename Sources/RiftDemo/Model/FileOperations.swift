import AppKit
import Foundation

/// Something done to files that Undo can take back.
enum FileOperation {
	/// Items moved or renamed: where each was, and where it is now.
	case moved([(from: URL, to: URL)], name: String)
	/// Items that were made: a new folder, copies, duplicates.
	case created([URL], name: String)
	/// Items put in the Trash: where each was, and where it is in the Trash.
	case trashed([(from: URL, to: URL)])

	var name: String {
		switch self {
		case .moved(_, let name), .created(_, let name): return name
		case .trashed: return "Move to Trash"
		}
	}
}

/// File operations. Nothing here ever replaces an existing item: a move or rename onto a name
/// that is taken is refused, copies get a new name, and deleting means moving to the Trash.
extension Library {
	private func changed(_ text: String) {
		contentsRevision += 1
		// What is no longer where the shelf remembers it comes off the shelf.
		shelf.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
		notice = Notice(text: text, isError: false)
	}

	private func failed(_ text: String) {
		NSSound.beep()
		notice = Notice(text: text, isError: true)
	}

	private func describe(_ urls: [URL]) -> String {
		urls.count == 1 ? "“\(urls[0].lastPathComponent)”" : "\(urls.count) items"
	}

	/// Moves items into a folder. Items already there, or that would land inside themselves or
	/// on a taken name, are left where they are. Returns where the moved items are now.
	@discardableResult
	func move(_ urls: [URL], into folder: URL) -> [URL] {
		let fm = FileManager.default
		var moves: [(from: URL, to: URL)] = []
		let destination = folder.standardizedFileURL.path
		for url in urls {
			let source = url.standardizedFileURL.path
			guard url.deletingLastPathComponent().standardizedFileURL.path != destination else {
				continue
			}
			guard destination != source, !destination.hasPrefix(source + "/") else {
				failed("Can't move “\(url.lastPathComponent)” into itself")
				continue
			}
			let target = folder.appendingPathComponent(url.lastPathComponent)
			guard !fm.fileExists(atPath: target.path) else {
				failed("“\(folder.displayName)” already has “\(url.lastPathComponent)”")
				continue
			}
			do {
				try fm.moveItem(at: url, to: target)
				moves.append((url, target))
			} catch {
				failed(error.localizedDescription)
			}
		}
		guard !moves.isEmpty else { return [] }
		FileIcons.forget(moves.map(\.from))
		undoStack.append(.moved(moves, name: "Move"))
		changed("Moved \(describe(moves.map(\.from))) to “\(folder.displayName)”")
		return moves.map(\.to)
	}

	/// A name for a copy of `url` in `folder` that nothing has yet: "name copy", "name copy 2", …
	private func copyName(for url: URL, in folder: URL) -> URL {
		let fm = FileManager.default
		let plain = folder.appendingPathComponent(url.lastPathComponent)
		guard fm.fileExists(atPath: plain.path) else { return plain }
		let base = url.deletingPathExtension().lastPathComponent
		let ext = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
		var number = 1
		while true {
			let name = number == 1 ? "\(base) copy\(ext)" : "\(base) copy \(number)\(ext)"
			let candidate = folder.appendingPathComponent(name)
			if !fm.fileExists(atPath: candidate.path) { return candidate }
			number += 1
		}
	}

	/// Copies items into a folder, under new names where the names are taken. Returns the copies.
	@discardableResult
	func copy(_ urls: [URL], into folder: URL, name: String = "Copy") -> [URL] {
		var copies: [URL] = []
		for url in urls {
			let target = copyName(for: url, in: folder)
			do {
				try FileManager.default.copyItem(at: url, to: target)
				copies.append(target)
			} catch {
				failed(error.localizedDescription)
			}
		}
		guard !copies.isEmpty else { return [] }
		undoStack.append(.created(copies, name: name))
		changed(
			name == "Duplicate"
				? "Duplicated \(describe(urls))"
				: "Copied \(describe(urls)) to “\(folder.displayName)”")
		return copies
	}

	/// Copies each item beside itself.
	@discardableResult
	func duplicate(_ urls: [URL]) -> [URL] {
		var copies: [URL] = []
		for url in urls {
			copies += copy([url], into: url.deletingLastPathComponent(), name: "Duplicate")
		}
		return copies
	}

	/// Renames an item. Returns its new URL.
	@discardableResult
	func rename(_ url: URL, to name: String) -> URL? {
		let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty, name != url.lastPathComponent else { return nil }
		guard !name.contains("/"), !name.contains(":"), !name.hasPrefix(".") else {
			failed("A name can't start with a dot or contain “/” or “:”")
			return nil
		}
		let target = url.deletingLastPathComponent().appendingPathComponent(name)
		// A change of case only is the same file on a case-insensitive disk.
		let caseOnly = target.path.lowercased() == url.path.lowercased()
		guard caseOnly || !FileManager.default.fileExists(atPath: target.path) else {
			failed("The name “\(name)” is already taken")
			return nil
		}
		do {
			try FileManager.default.moveItem(at: url, to: target)
		} catch {
			failed(error.localizedDescription)
			return nil
		}
		FileIcons.forget([url])
		undoStack.append(.moved([(url, target)], name: "Rename"))
		changed("Renamed “\(url.lastPathComponent)” to “\(name)”")
		return target
	}

	/// Makes "untitled folder" (or "untitled folder 2", …) in a folder.
	@discardableResult
	func newFolder(in folder: URL) -> URL? {
		let fm = FileManager.default
		var target = folder.appendingPathComponent("untitled folder")
		var number = 2
		while fm.fileExists(atPath: target.path) {
			target = folder.appendingPathComponent("untitled folder \(number)")
			number += 1
		}
		do {
			try fm.createDirectory(at: target, withIntermediateDirectories: false)
		} catch {
			failed(error.localizedDescription)
			return nil
		}
		undoStack.append(.created([target], name: "New Folder"))
		changed("Made “\(target.lastPathComponent)”")
		return target
	}

	/// Moves items to the Trash.
	func trash(_ urls: [URL]) {
		var trashed: [(from: URL, to: URL)] = []
		for url in urls {
			var result: NSURL?
			do {
				try FileManager.default.trashItem(at: url, resultingItemURL: &result)
				if let result { trashed.append((url, result as URL)) }
			} catch {
				failed(error.localizedDescription)
			}
		}
		guard !trashed.isEmpty else { return }
		FileIcons.forget(trashed.map(\.from))
		undoStack.append(.trashed(trashed))
		changed("Moved \(describe(trashed.map(\.from))) to the Trash")
	}

	// MARK: Pasteboard

	/// Puts the items on the pasteboard, as Finder does (so they paste into Finder too).
	func copyToPasteboard(_ urls: [URL]) {
		guard !urls.isEmpty else { return }
		NSPasteboard.general.clearContents()
		NSPasteboard.general.writeObjects(urls as [NSURL])
		notice = Notice(text: "Copied \(describe(urls))", isError: false)
	}

	var pasteboardFiles: [URL] {
		NSPasteboard.general.readObjects(
			forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
	}

	/// Copies the pasteboard's files into a folder (or moves them there). Returns the new items.
	@discardableResult
	func paste(into folder: URL, moving: Bool = false) -> [URL] {
		let files = pasteboardFiles
		guard !files.isEmpty else { return [] }
		return moving ? move(files, into: folder) : copy(files, into: folder)
	}

	// MARK: Undo

	var undoName: String? { undoStack.last?.name }

	/// Takes back the last file operation, where the items are still as it left them.
	func undo() {
		guard let operation = undoStack.popLast() else { return }
		let fm = FileManager.default
		func putBack(_ pairs: [(from: URL, to: URL)]) -> Int {
			var count = 0
			for pair in pairs.reversed() {
				// Never onto something that has since taken the old name.
				guard fm.fileExists(atPath: pair.to.path),
					!fm.fileExists(atPath: pair.from.path)
						|| pair.from.path.lowercased() == pair.to.path.lowercased()
				else { continue }
				if (try? fm.moveItem(at: pair.to, to: pair.from)) != nil { count += 1 }
			}
			return count
		}
		switch operation {
		case .moved(let pairs, let name):
			FileIcons.forget(pairs.map(\.to))
			putBack(pairs) > 0
				? changed("Undid \(name.lowercased())")
				: failed("Couldn't undo the \(name.lowercased())")
		case .trashed(let pairs):
			let count = putBack(pairs)
			count > 0
				? changed("Put back \(count) item\(count == 1 ? "" : "s")")
				: failed("Couldn't put the items back")
		case .created(let urls, let name):
			// What was made goes to the Trash, so nothing is lost if it has changed since.
			var count = 0
			for url in urls where fm.fileExists(atPath: url.path) {
				if (try? fm.trashItem(at: url, resultingItemURL: nil)) != nil { count += 1 }
			}
			count > 0
				? changed("Undid \(name.lowercased())")
				: failed("Couldn't undo the \(name.lowercased())")
		}
	}
}

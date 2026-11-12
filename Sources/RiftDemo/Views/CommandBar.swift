import AppKit
import SwiftUI

/// One thing the command bar can do.
struct Command: Identifiable {
	let id = UUID()
	let title: String
	var detail: String = ""
	let symbol: String
	let run: () -> Void
}

/// The command bar (⌘K): type to go to a folder or run a command. It matches the letters you
/// type in order, anywhere in the name, so "dsk" finds Desktop.
struct CommandBar: View {
	/// The commands and places on offer; a typed path is added to them.
	let commands: [Command]
	let openFolder: (URL) -> Void
	let onClose: () -> Void

	@State private var query = ""
	@State private var selected = 0
	@FocusState private var isFocused: Bool

	/// How well `text` matches the query: `nil` for no match, lower is better.
	private func score(_ text: String, _ query: String) -> Int? {
		let text = text.lowercased()
		if let range = text.range(of: query) {
			return text.distance(from: text.startIndex, to: range.lowerBound)
		}
		// The query's letters in order, with gaps.
		var position = text.startIndex
		var gaps = 0
		for letter in query {
			guard let found = text[position...].firstIndex(of: letter) else { return nil }
			gaps += text.distance(from: position, to: found)
			position = text.index(after: found)
		}
		return 100 + gaps
	}

	private var matches: [Command] {
		let query = query.trimmingCharacters(in: .whitespaces).lowercased()
		guard !query.isEmpty else { return commands }
		var found: [Command] = []
		// Something that looks like a path goes first, if there is a folder there.
		if query.hasPrefix("/") || query.hasPrefix("~") {
			let path = (self.query.trimmingCharacters(in: .whitespaces) as NSString)
				.expandingTildeInPath
			var isFolder: ObjCBool = false
			if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder),
				isFolder.boolValue
			{
				let url = URL(fileURLWithPath: path)
				found.append(
					Command(title: "Go to \(url.displayName)", detail: path, symbol: "arrow.right") {
						openFolder(url)
					})
			}
		}
		let scored = commands.compactMap { command in
			score(command.title, query).map { (command, $0) }
		}
		return found + scored.sorted { $0.1 < $1.1 }.prefix(40).map(\.0)
	}

	var body: some View {
		let matches = matches
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "command").foregroundStyle(.secondary)
				TextField("Go to a folder or run a command", text: $query)
					.textFieldStyle(.plain)
					.font(.system(size: 16))
					.focused($isFocused)
					.onSubmit { run(matches) }
			}
			.padding(14)
			Divider()
			ScrollViewReader { proxy in
				ScrollView {
					LazyVStack(spacing: 1) {
						ForEach(Array(matches.enumerated()), id: \.element.id) { index, command in
							// A real button, so it can be pressed by assistive tools too.
							Button {
								selected = index
								run(matches)
							} label: {
								row(command, isSelected: index == selected)
							}
							.buttonStyle(.plain)
							.id(index)
						}
						if matches.isEmpty {
							Text("No matches").foregroundStyle(.tertiary).padding(20)
						}
					}
					.padding(6)
				}
				.frame(maxHeight: 340)
				.onChange(of: selected) { _, index in proxy.scrollTo(index) }
			}
		}
		.frame(width: 520)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
		.overlay(
			RoundedRectangle(cornerRadius: 14, style: .continuous)
				.strokeBorder(.primary.opacity(0.12))
		)
		.shadow(color: .black.opacity(0.35), radius: 24, y: 10)
		.onAppear { isFocused = true }
		.onChange(of: query) { _, _ in selected = 0 }
		.onKeyPress(.downArrow) {
			selected = min(selected + 1, max(matches.count - 1, 0))
			return .handled
		}
		.onKeyPress(.upArrow) {
			selected = max(selected - 1, 0)
			return .handled
		}
		.onKeyPress(.escape) {
			onClose()
			return .handled
		}
	}

	private func row(_ command: Command, isSelected: Bool) -> some View {
		HStack(spacing: 10) {
			Image(systemName: command.symbol).frame(width: 18).foregroundStyle(.secondary)
			Text(command.title).lineLimit(1)
			Spacer(minLength: 8)
			Text(command.detail).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
				.truncationMode(.head)
		}
		.font(.system(size: 13))
		.padding(.horizontal, 10)
		.padding(.vertical, 6)
		.background(
			RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(isSelected ? 0.25 : 0))
		)
		.contentShape(Rectangle())
	}

	private func run(_ matches: [Command]) {
		guard matches.indices.contains(selected) else { return }
		onClose()
		matches[selected].run()
	}
}

import CoreGraphics
import Foundation

/// A squarified treemap: rectangles whose areas are in proportion to their values, kept as close
/// to square as the space allows.
enum Treemap {
	/// Lays `values` out in `rect`. Values of zero or less are left out.
	static func layout<ID: Hashable>(_ values: [(id: ID, value: Double)], in rect: CGRect)
		-> [ID: CGRect]
	{
		let items = values.filter { $0.value > 0 }.sorted { $0.value > $1.value }
		let total = items.reduce(0) { $0 + $1.value }
		guard total > 0, rect.width > 0, rect.height > 0 else { return [:] }
		// Work in areas: each value's share of the rectangle.
		let scale = Double(rect.width * rect.height) / total
		var result: [ID: CGRect] = [:]
		var remaining = rect
		var row: [(id: ID, area: Double)] = []
		var index = 0

		/// The worst aspect ratio in a row laid along a side of length `side`.
		func worst(_ row: [(id: ID, area: Double)], side: Double) -> Double {
			guard let largest = row.map(\.area).max(), let smallest = row.map(\.area).min(),
				side > 0
			else { return .infinity }
			let sum = row.reduce(0) { $0 + $1.area }
			guard sum > 0, smallest > 0 else { return .infinity }
			return max(side * side * largest / (sum * sum), sum * sum / (side * side * smallest))
		}

		/// Places a finished row along the shorter side of what is left, and takes it off.
		func place(_ row: [(id: ID, area: Double)]) {
			let sum = row.reduce(0) { $0 + $1.area }
			guard sum > 0 else { return }
			if remaining.width >= remaining.height {
				// A column down the left edge.
				let width = min(CGFloat(sum) / max(remaining.height, 0.0001), remaining.width)
				var y = remaining.minY
				for item in row {
					let height = CGFloat(item.area) / max(width, 0.0001)
					result[item.id] = CGRect(x: remaining.minX, y: y, width: width, height: height)
					y += height
				}
				remaining = CGRect(
					x: remaining.minX + width, y: remaining.minY,
					width: max(0, remaining.width - width), height: remaining.height)
			} else {
				// A row along the top edge.
				let height = min(CGFloat(sum) / max(remaining.width, 0.0001), remaining.height)
				var x = remaining.minX
				for item in row {
					let width = CGFloat(item.area) / max(height, 0.0001)
					result[item.id] = CGRect(x: x, y: remaining.minY, width: width, height: height)
					x += width
				}
				remaining = CGRect(
					x: remaining.minX, y: remaining.minY + height, width: remaining.width,
					height: max(0, remaining.height - height))
			}
		}

		while index < items.count {
			let next = (id: items[index].id, area: items[index].value * scale)
			let side = Double(min(remaining.width, remaining.height))
			// Add to the row while that keeps its tiles squarer; otherwise start a new one.
			if row.isEmpty || worst(row + [next], side: side) <= worst(row, side: side) {
				row.append(next)
				index += 1
			} else {
				place(row)
				row = []
			}
		}
		place(row)
		return result
	}
}

/// How much room things take on disk.
enum DiskUsage {
	/// A file's allocated size, or a folder's with everything in it.
	nonisolated static func size(of url: URL) -> Int64 {
		let keys: Set<URLResourceKey> = [
			.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
		]
		func allocated(_ url: URL) -> Int64 {
			let values = try? url.resourceValues(forKeys: keys)
			guard values?.isRegularFile == true else { return 0 }
			return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
		}
		var isFolder: ObjCBool = false
		guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
			return 0
		}
		guard isFolder.boolValue else { return allocated(url) }
		guard
			let walker = FileManager.default.enumerator(
				at: url, includingPropertiesForKeys: Array(keys), options: [],
				errorHandler: { _, _ in true })
		else { return 0 }
		var total: Int64 = 0
		var seen = 0
		for case let child as URL in walker {
			total += allocated(child)
			seen += 1
			// Checked now and then, so a pane that moved on stops a long walk.
			if seen % 512 == 0, Task.isCancelled { break }
		}
		return total
	}
}

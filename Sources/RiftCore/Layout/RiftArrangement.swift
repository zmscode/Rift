import CoreGraphics
import Foundation

extension RiftLayout {
	/// How many slots this subtree takes along `axis` when sharing space evenly: a split on the same
	/// axis adds up its children; a pane, or a split across the axis, counts as one.
	public func weight(along axis: RiftAxis) -> Int {
		switch self {
		case .split(let split) where split.axis == axis:
			return split.first.weight(along: axis) + split.second.weight(along: axis)
		default:
			return 1
		}
	}

	/// Resets divider positions so panes share space evenly, leaving splits in `keeping` untouched.
	public func balanced(keeping: Set<UUID> = []) -> RiftLayout {
		guard case .split(var split) = self else { return self }
		split.first = split.first.balanced(keeping: keeping)
		split.second = split.second.balanced(keeping: keeping)
		if !keeping.contains(split.id) {
			let a = Double(split.first.weight(along: split.axis))
			let b = Double(split.second.weight(along: split.axis))
			split.position = a / (a + b)
		}
		return .split(split)
	}

	/// The deepest split whose divider runs along `edge` of `pane`.
	public func splitID(bordering pane: PaneID, on edge: RiftEdge) -> UUID? {
		guard let path = path(to: pane) else { return nil }
		for step in path.reversed() where step.split.axis == edge.axis {
			// A pane in the first child touches its split's divider on its trailing edge.
			if edge.isLeading ? !step.inFirst : step.inFirst { return step.split.id }
		}
		return nil
	}

	/// Moves dividers the way a drag does: only the panes that touch a divider change size.
	///
	/// A split's position is a fraction of its own room, so setting one alone also stretches every
	/// other divider inside it. This moves those as well, so that they stay where they are. A pane
	/// that is as small as it can be hands on the rest to the one behind it.
	public func movingDividers(
		_ updates: [RiftDividerUpdate], in rect: CGRect, metrics: RiftMetrics = RiftMetrics()
	) -> RiftLayout {
		updates.reduce(self) { layout, update in
			guard update.position.isFinite,
				let divider = layout.geometry(in: rect, metrics: metrics).divider(update.splitID),
				divider.available > 0
			else { return layout }
			let range = RiftDividerMath.lengthRange(
				available: divider.available, minLeading: divider.minLeading,
				minTrailing: divider.minTrailing)
			let (old, available, axis) = (divider.leadingLength, divider.available, divider.axis)
			let new = min(
				max(CGFloat(update.position) * available, range.lowerBound), range.upperBound)
			return layout.replacing(.split(update.splitID)) { node in
				guard case .split(var split) = node else { return node }
				split.first = split.first.resized(
					along: axis, from: old, to: new, atEnd: true, metrics: metrics)
				split.second = split.second.resized(
					along: axis, from: available - old, to: available - new, atEnd: false,
					metrics: metrics)
				// Exactly what was asked for where that fits, so that half stays half.
				split.position =
					range.contains(CGFloat(update.position) * available)
					? min(max(update.position, 0), 1) : Double(new / available)
				return .split(split)
			} ?? layout
		}
	}

	/// This subtree with another length along `axis`, taken from or given to the panes at its end, or
	/// at its start.
	private func resized(
		along axis: RiftAxis, from old: CGFloat, to new: CGFloat, atEnd: Bool, metrics: RiftMetrics
	) -> RiftLayout {
		guard old != new, case .split(var split) = self else { return self }
		var (first, second) = ((old: old, new: new), (old: old, new: new))
		if split.axis == axis {
			let (before, after) = (
				old - metrics.dividerThickness, new - metrics.dividerThickness
			)
			guard before > 0, after > 0 else { return self }
			let minFirst = split.first.minimumLength(along: axis, metrics: metrics)
			let minSecond = split.second.minimumLength(along: axis, metrics: metrics)
			first.old = RiftDividerMath.leadingLength(
				position: split.position, available: before, minLeading: minFirst,
				minTrailing: minSecond, displayScale: metrics.displayScale)
			second.old = before - first.old
			let range = RiftDividerMath.lengthRange(
				available: after, minLeading: minFirst, minTrailing: minSecond)
			let wanted = atEnd ? first.old : after - second.old
			first.new = min(max(wanted, range.lowerBound), range.upperBound)
			second.new = after - first.new
			split.position = Double(first.new / after)
		}
		split.first = split.first.resized(
			along: axis, from: first.old, to: first.new, atEnd: atEnd, metrics: metrics)
		split.second = split.second.resized(
			along: axis, from: second.old, to: second.new, atEnd: atEnd, metrics: metrics)
		return .split(split)
	}

	/// The splits whose dividers are elsewhere in `other`, as a fraction of their room.
	public func movedSplitIDs(from other: RiftLayout) -> Set<UUID> {
		Set(splitIDs.filter { position(ofSplit: $0) != other.position(ofSplit: $0) })
	}

	/// The share of the whole that a pane gets when it is put along all of `edge`: as much as each of
	/// the others there would have if they were equal.
	public func share(along edge: RiftEdge) -> CGFloat {
		1 / CGFloat(weight(along: edge.axis) + 1)
	}

	/// Puts `pane`, which may be in the layout already, along all of `edge`, past every other pane.
	public func movingAcross(_ pane: PaneID, edge: RiftEdge) -> RiftLayout? {
		var (rest, splitID) = (self, UUID())
		if contains(pane) {
			guard let removal = removing(.pane(pane)), let remaining = removal.remaining else {
				return nil
			}
			(rest, splitID) = (remaining, removal.collapsedSplitID ?? splitID)
		}
		let share = Double(rest.share(along: edge))
		return rest.wrapping(
			.pane(pane), edge: edge, splitID: splitID,
			position: edge.isLeading ? share : 1 - share)
	}

	/// Moves a divider by `delta` points (positive = toward trailing), honouring minimum sizes. Only
	/// the panes that touch it change size.
	public func movingDivider(
		_ splitID: UUID,
		by delta: CGFloat,
		in rect: CGRect,
		metrics: RiftMetrics = RiftMetrics()
	) -> RiftLayout? {
		guard let divider = geometry(in: rect, metrics: metrics).divider(splitID),
			divider.available > 0
		else {
			return nil
		}
		let range = RiftDividerMath.lengthRange(
			available: divider.available, minLeading: divider.minLeading,
			minTrailing: divider.minTrailing)
		let lead = min(max(divider.leadingLength + delta, range.lowerBound), range.upperBound)
		return movingDividers(
			[RiftDividerUpdate(splitID: splitID, position: Double(lead / divider.available))],
			in: rect, metrics: metrics)
	}

	/// Grows `pane` toward `direction` by `points`, by moving the nearest divider on that side.
	public func resizing(
		_ pane: PaneID,
		toward direction: RiftDirection,
		by points: CGFloat,
		in rect: CGRect,
		metrics: RiftMetrics = RiftMetrics()
	) -> RiftLayout? {
		let edge = direction.edge
		guard let id = splitID(bordering: pane, on: edge) else { return nil }
		return movingDivider(id, by: edge.isLeading ? -points : points, in: rect, metrics: metrics)
	}

	/// Rect of every pane in unit space: the root is (0, 0, 1, 1), y grows downward, and each split
	/// divides its rect by `position` with no room for dividers or minimum sizes.
	public func unitRects() -> [PaneID: CGRect] {
		var result: [PaneID: CGRect] = [:]
		func visit(_ node: RiftLayout, _ rect: CGRect) {
			switch node {
			case .pane(let id):
				result[id] = rect
			case .split(let split):
				let r = CGFloat(split.position)
				switch split.axis {
				case .horizontal:
					visit(
						split.first,
						CGRect(
							x: rect.minX, y: rect.minY, width: r * rect.width, height: rect.height))
					visit(
						split.second,
						CGRect(
							x: rect.minX + r * rect.width, y: rect.minY,
							width: (1 - r) * rect.width, height: rect.height))
				case .vertical:
					visit(
						split.first,
						CGRect(
							x: rect.minX, y: rect.minY, width: rect.width, height: r * rect.height))
					visit(
						split.second,
						CGRect(
							x: rect.minX, y: rect.minY + r * rect.height, width: rect.width,
							height: (1 - r) * rect.height))
				}
			}
		}
		visit(self, CGRect(x: 0, y: 0, width: 1, height: 1))
		return result
	}

	/// The pane next to `pane` in `direction`.
	///
	/// Works in unit space (see `unitRects()`). A candidate must lie wholly past the matching edge
	/// of `pane`; it doesn't need to overlap it. The candidate whose top-left corner is closest to
	/// `pane`'s top-left corner wins, and ties go to the pane earlier in layout order. With
	/// `wraps`, when nothing lies that way the search runs again from one whole layout beyond the
	/// opposite edge.
	public func neighbor(of pane: PaneID, toward direction: RiftDirection, wraps: Bool = false)
		-> PaneID?
	{
		let rects = unitRects()
		guard let from = rects[pane] else { return nil }
		let order = paneIDs
		func search(_ probe: CGRect) -> PaneID? {
			var best: (id: PaneID, distance: CGFloat)?
			for id in order where id != pane {
				guard let leaf = rects[id] else { continue }
				let isCandidate =
					switch direction {
					case .left: leaf.maxX <= probe.minX
					case .right: leaf.minX >= probe.maxX
					case .up: leaf.maxY <= probe.minY
					case .down: leaf.minY >= probe.maxY
					}
				guard isCandidate else { continue }
				let dx = leaf.minX - probe.minX
				let dy = leaf.minY - probe.minY
				let distance = dx * dx + dy * dy
				if best == nil || distance < best!.distance { best = (id, distance) }
			}
			return best?.id
		}
		if let found = search(from) { return found }
		guard wraps else { return nil }
		let shifted: CGRect =
			switch direction {
			case .left: from.offsetBy(dx: 1, dy: 0)
			case .right: from.offsetBy(dx: -1, dy: 0)
			case .up: from.offsetBy(dx: 0, dy: 1)
			case .down: from.offsetBy(dx: 0, dy: -1)
			}
		return search(shifted)
	}

	/// The same as `neighbor(of:toward:wraps:)`; the rect and metrics are not used, because the
	/// search runs in unit space.
	public func neighbor(
		of pane: PaneID,
		toward direction: RiftDirection,
		in rect: CGRect,
		metrics: RiftMetrics = RiftMetrics(),
		wraps: Bool = false
	) -> PaneID? {
		neighbor(of: pane, toward: direction, wraps: wraps)
	}

	/// The pane to swap with when moving `pane` toward `direction`.
	///
	/// Works on laid-out frames. Candidates lie wholly past the matching edge (within 1e-6).
	/// Candidates that overlap `pane` across the axis beat those that don't; then the smaller gap
	/// to the edge wins, then the smaller separation across the axis; remaining ties keep layout
	/// order.
	public func swapNeighbor(
		of pane: PaneID,
		toward direction: RiftDirection,
		in rect: CGRect,
		metrics: RiftMetrics = RiftMetrics()
	) -> PaneID? {
		let frames = geometry(in: rect, metrics: metrics).paneFrames
		guard frames.count > 1, let from = frames[pane] else { return nil }
		let epsilon: CGFloat = 1e-6
		let horizontal = direction == .left || direction == .right
		var best: (id: PaneID, overlaps: Bool, gap: CGFloat, separation: CGFloat)?
		for id in paneIDs where id != pane {
			guard let r = frames[id], !r.isEmpty else { continue }
			let gap: CGFloat
			switch direction {
			case .left:
				guard r.maxX <= from.minX + epsilon else { continue }
				gap = from.minX - r.maxX
			case .right:
				guard r.minX >= from.maxX - epsilon else { continue }
				gap = r.minX - from.maxX
			case .up:
				guard r.maxY <= from.minY + epsilon else { continue }
				gap = from.minY - r.maxY
			case .down:
				guard r.minY >= from.maxY - epsilon else { continue }
				gap = r.minY - from.maxY
			}
			let lo = horizontal ? max(r.minY, from.minY) : max(r.minX, from.minX)
			let hi = horizontal ? min(r.maxY, from.maxY) : min(r.maxX, from.maxX)
			let candidate = (
				id: id, overlaps: hi - lo > epsilon, gap: max(0, gap), separation: max(0, lo - hi)
			)
			guard let current = best else {
				best = candidate
				continue
			}
			if candidate.overlaps != current.overlaps {
				if candidate.overlaps { best = candidate }
			} else if candidate.gap < current.gap - epsilon
				|| (abs(candidate.gap - current.gap) <= epsilon
					&& candidate.separation < current.separation - epsilon)
			{
				best = candidate
			}
		}
		return best?.id
	}
}

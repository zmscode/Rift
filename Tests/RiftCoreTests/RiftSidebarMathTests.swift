import CoreGraphics
import Testing

@testable import RiftCore

@Suite struct SidebarMathTests {
	@Test func widthStaysBetween167AndSixtyPercentUpTo480() {
		#expect(RiftSidebarMath.clampedWidth(100, containerWidth: 1200) == 167)
		#expect(RiftSidebarMath.clampedWidth(300.4, containerWidth: 1200) == 300)
		#expect(RiftSidebarMath.clampedWidth(900, containerWidth: 1200) == 480)
		#expect(RiftSidebarMath.clampedWidth(500, containerWidth: 600) == 360)
		#expect(RiftSidebarMath.maximumWidth(containerWidth: 200) == 167)
		#expect(RiftSidebarMath.maximumWidth(containerWidth: 0) == 480)
	}

	@Test func ownLimitsAreKeptEvenWithoutRoom() {
		func width(_ width: CGFloat, in container: CGFloat, content: CGFloat? = nil) -> CGFloat {
			RiftSidebarMath.clampedWidth(
				width, containerWidth: container, limits: 200...600, contentWidth: content)
		}
		#expect(width(100, in: 1200) == 200)
		#expect(width(900, in: 1200) == 600)
		#expect(width(900, in: 800) == 480)
		#expect(width(900, in: 800, content: 400) == 400)
		#expect(width(900, in: 300, content: 400) == 200)
		#expect(width(900, in: 0) == 600)
	}

	@Test func farToggleGoesAsFarAsTheWindowButtons() {
		func toggle(_ position: RiftSidebarPosition, visible: CGFloat) -> CGRect {
			RiftSidebarMath.farToggleFrame(
				position: position, visibleWidth: visible, containerWidth: 1000,
				windowButtonRoom: 80, size: 28, margin: 6, rowHeight: 38)
		}
		func room(_ position: RiftSidebarPosition, visible: CGFloat) -> CGFloat {
			RiftSidebarMath.roomForFarToggle(
				toggle(position, visible: visible), position: position, visibleWidth: visible,
				containerWidth: 1000, margin: 6)
		}
		#expect(toggle(.left, visible: 240) == CGRect(x: 206, y: 5, width: 28, height: 28))
		#expect(toggle(.left, visible: 0).minX == 80)
		#expect(toggle(.right, visible: 0).minX == 966)
		// An open sidebar has its toggle to itself. Over a folded one, the content makes room.
		#expect(room(.left, visible: 240) == 0)
		#expect(room(.left, visible: 0) == 114)
		#expect(room(.right, visible: 240) == 0)
		#expect(room(.right, visible: 0) == 40)
	}

	@Test func leftSidebarReservesRoomAsItFolds() {
		func room(
			_ p: CGFloat, fullScreen: Bool = false, density: RiftChromeDensity = .comfortable,
			hides: Bool = false
		) -> CGFloat {
			RiftSidebarMath.leadingButtonRoom(
				position: .left, collapseProgress: p, isFullScreen: fullScreen, density: density,
				hidesToggle: hides)
		}
		#expect(room(0) == 0)
		#expect(room(1) == 116)
		#expect(room(0.5) == 58)
		#expect(room(1, density: .compact) == 110)
		#expect(room(1, fullScreen: true) == 32)
		#expect(room(1, hides: true) == 80)
	}

	@Test func rightSidebarKeepsTheButtonsOverThePanes() {
		#expect(
			RiftSidebarMath.leadingButtonRoom(
				position: .right, collapseProgress: 0.3, isFullScreen: false, density: .comfortable,
				hidesToggle: false) == 76)
		#expect(
			RiftSidebarMath.trailingButtonRoom(
				position: .right, collapseProgress: 1, hidesToggle: false)
				== 34)
		#expect(
			RiftSidebarMath.trailingButtonRoom(
				position: .left, collapseProgress: 1, hidesToggle: false)
				== 0)
	}

	@Test func toggleSitsBesideTheWindowButtons() {
		#expect(
			RiftSidebarMath.toggleFrame(
				position: .left, containerWidth: 1000, isFullScreen: false, density: .comfortable)
				== CGRect(x: 93, y: 11, width: 28, height: 28))
		#expect(
			RiftSidebarMath.toggleFrame(
				position: .left, containerWidth: 1000, isFullScreen: false, density: .compact)
				== CGRect(x: 85, y: 5, width: 28, height: 28))
		#expect(
			RiftSidebarMath.toggleFrame(
				position: .right, containerWidth: 1000, isFullScreen: false, density: .comfortable)
				== CGRect(x: 961, y: 11, width: 28, height: 28))
	}

	@Test func swipeNeeds44PointsMostlySideways() {
		#expect(!RiftSidebarMath.swipeIsRecognized(travel: CGSize(width: 40, height: 0)))
		#expect(RiftSidebarMath.swipeIsRecognized(travel: CGSize(width: -44, height: 10)))
		#expect(!RiftSidebarMath.swipeIsRecognized(travel: CGSize(width: 50, height: 40)))
		#expect(RiftSidebarMath.swipeCollapses(dx: -50, position: .left))
		#expect(!RiftSidebarMath.swipeCollapses(dx: -50, position: .right))
	}

	@Test func foldingShrinksTheWindowDownTo480Or720MinusTheSidebar() {
		#expect(RiftSidebarMath.collapsedWindowShrink(windowWidth: 1200, sidebarWidth: 240) == 240)
		// 720 − 240 = 480: a 600pt window can only give 120.
		#expect(RiftSidebarMath.collapsedWindowShrink(windowWidth: 600, sidebarWidth: 240) == 120)
		#expect(RiftSidebarMath.collapsedWindowShrink(windowWidth: 400, sidebarWidth: 240) == 0)
		#expect(RiftSidebarMath.collapsedWindowMinimumWidth(shrink: 240) == 480)
		#expect(RiftSidebarMath.collapsedWindowMinimumWidth(shrink: 100) == 620)
	}
}

@Suite struct SidebarFoldTests {
	@Test func aWindowThatFillsItsScreenKeepsItsWidth() {
		let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
		#expect(
			RiftSidebarMath.windowFillsScreen(
				windowFrame: CGRect(x: 0, y: 0, width: 1400, height: 800), screenFrame: screen))
		#expect(
			!RiftSidebarMath.windowFillsScreen(
				windowFrame: CGRect(x: 0, y: 0, width: 1200, height: 800), screenFrame: screen))
		#expect(
			!RiftSidebarMath.windowFillsScreen(
				windowFrame: CGRect(x: 3000, y: 0, width: 1440, height: 800), screenFrame: screen))
	}

	@Test func foldsTakeTheSpringsSettlingTimeOrThreeTenths() {
		#expect(RiftSidebarMath.foldDuration(curve: .linear) == 0.3)
		#expect(
			RiftSidebarMath.foldDuration(curve: .snappy) == RiftMotionCurve.snappy.settlingDuration)
	}
}

@Suite struct SidebarTitleRowTests {
	@Test func buttonsRunInFromTheOuterEdge() {
		let row = RiftSidebarMath.titleRowButtons(
			count: 2, sidebarWidth: 240, position: .left, density: .comfortable, clearance: 123)
		#expect(
			row.frames == [
				CGRect(x: 202, y: 11, width: 28, height: 28),
				CGRect(x: 172, y: 11, width: 28, height: 28),
			])
		#expect(row.more == nil)
		let right = RiftSidebarMath.titleRowButtons(
			count: 1, sidebarWidth: 240, position: .right, density: .compact, clearance: 40)
		#expect(right.frames == [CGRect(x: 6, y: 5, width: 28, height: 28)])
	}

	@Test func extraButtonsGoIntoAMoreButton() {
		// (240 − 10 − 123 + 2) / 30 = 3 slots: two buttons and "more" for the other three.
		let row = RiftSidebarMath.titleRowButtons(
			count: 5, sidebarWidth: 240, position: .left, density: .comfortable, clearance: 123)
		#expect(row.frames.count == 2)
		#expect(row.more == CGRect(x: 142, y: 11, width: 28, height: 28))
		#expect(row.overflow == 3)
	}

	@Test func footerButtonsRunInwardFromTheTrailingEdge() {
		let frames = RiftSidebarMath.footerButtons(
			count: 2, sidebarWidth: 240, position: .left, density: .comfortable)
		// 26pt circles: the first 11pt in from the edge, the next 4pt further in, 1.5pt low.
		#expect(frames == [
			CGRect(x: 203, y: 8.5, width: 26, height: 26),
			CGRect(x: 173, y: 8.5, width: 26, height: 26),
		])
		let compact = RiftSidebarMath.footerButtons(
			count: 1, sidebarWidth: 240, position: .left, density: .compact)
		#expect(compact == [CGRect(x: 207, y: 7, width: 26, height: 26)])
		let right = RiftSidebarMath.footerButtons(
			count: 1, sidebarWidth: 240, position: .right, density: .compact)
		#expect(right[0].minX == 208)
		// Buttons that would cross the leading margin are left out.
		#expect(
			RiftSidebarMath.footerButtons(
				count: 9, sidebarWidth: 100, position: .left, density: .comfortable
			).count == 2)
		#expect(RiftSidebarMath.titleRowHeight(density: .comfortable) == 49)
		#expect(RiftSidebarMath.titleRowHeight(density: .compact) == 38)
	}
}

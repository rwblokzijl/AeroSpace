@testable import AppBundle
import XCTest

@MainActor
final class CarouselLayoutTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    // MARK: - Geometry

    func testCarouselGeometryOffsetsWindowsTowardTheExposedCorner() async throws {
        config.carouselPaddingHorizontal = 20
        config.carouselPaddingVertical = 20
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .carousel
        workspace.rootTilingContainer.carouselDirection = .tl
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0)
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }

        try await workspace.layoutWorkspace()

        let window1 = workspace.rootTilingContainer.children[0] as! TestWindow
        let window2 = workspace.rootTilingContainer.children[1] as! TestWindow
        let window3 = workspace.rootTilingContainer.children[2] as! TestWindow

        let rect1 = try await window1.getAxRect(.cancellable).orDie()
        let rect2 = try await window2.getAxRect(.cancellable).orDie()
        let rect3 = try await window3.getAxRect(.cancellable).orDie()

        XCTAssertTrue(rect1.topLeftX < rect2.topLeftX && rect2.topLeftX < rect3.topLeftX)
        XCTAssertTrue(rect1.topLeftY < rect2.topLeftY && rect2.topLeftY < rect3.topLeftY)
        assertEquals(rect1.width, rect2.width)
        assertEquals(rect2.width, rect3.width)
        assertEquals(rect1.height, rect2.height)
        assertEquals(rect2.height, rect3.height)
    }

    func testCarouselGeometryClampsLargePaddingToPositiveWindowSizes() async throws {
        config.carouselPaddingHorizontal = 100_000
        config.carouselPaddingVertical = 100_000
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .carousel
        workspace.rootTilingContainer.carouselDirection = .br
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0)
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
            TestWindow.new(id: 4, parent: $0)
        }

        try await workspace.layoutWorkspace()

        for child in workspace.rootTilingContainer.children {
            let window = child as! TestWindow
            let rect = try await window.getAxRect(.cancellable).orDie()
            XCTAssertTrue(rect.width >= 1)
            XCTAssertTrue(rect.height >= 1)
        }
    }

    func testCarouselGeometryUsesAxisSpecificPadding() async throws {
        config.carouselPaddingHorizontal = 60
        config.carouselPaddingVertical = 10
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .carousel
        workspace.rootTilingContainer.carouselDirection = .tl
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0)
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }

        try await workspace.layoutWorkspace()

        let window1 = workspace.rootTilingContainer.children[0] as! TestWindow
        let window2 = workspace.rootTilingContainer.children[1] as! TestWindow
        let rect1 = try await window1.getAxRect(.cancellable).orDie()
        let rect2 = try await window2.getAxRect(.cancellable).orDie()

        assertEquals(rect2.topLeftX - rect1.topLeftX, 60)
        assertEquals(rect2.topLeftY - rect1.topLeftY, 10)
    }

    func testCarouselHitTestingFindsExposedRearWindow() async throws {
        config.carouselPaddingHorizontal = 40
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .carousel
        workspace.rootTilingContainer.carouselDirection = .l
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0)
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }
        try await workspace.layoutWorkspace()

        let rearRect = workspace.rootTilingContainer.children[1].lastAppliedLayoutPhysicalRect.orDie()
        let frontRect = workspace.rootTilingContainer.children[2].lastAppliedLayoutPhysicalRect.orDie()
        let exposedPoint = CGPoint(x: (rearRect.minX + frontRect.minX) / 2, y: rearRect.center.y)

        XCTAssertTrue(rearRect.contains(exposedPoint))
        XCTAssertFalse(frontRect.contains(exposedPoint))
        assertEquals(
            exposedPoint.findWindowRecursively(in: workspace.rootTilingContainer, virtual: false, fullscreenCoversAll: false)?.windowId,
            2,
        )
    }

    // MARK: - Restack planning

    func testCarouselRestackPlanningReturnsEmptySequenceWhenOrderAlreadyMatches() {
        assertEquals(
            computeCarouselRaiseSequence(currentOrder: [4, 3, 2, 1], desiredOrder: [4, 3, 2, 1]),
            [],
        )
    }

    func testCarouselRestackPlanningReraisesOnlyTheChangedPrefix() {
        assertEquals(
            computeCarouselRaiseSequence(currentOrder: [1, 2, 3, 4], desiredOrder: [2, 1, 3, 4]),
            [1, 2],
        )
    }

    func testCarouselRestackPlanningFallsBackToFullRebuildWhenNativeOrderIsIncomplete() {
        assertEquals(
            computeCarouselRaiseSequence(currentOrder: [1, 2, 3], desiredOrder: [4, 1, 2, 3]),
            [3, 2, 1, 4],
        )
    }

    func testCarouselRestackPlanningDerivesPostFocusOrderByMovingFocusedWindowToFront() {
        assertEquals(
            deriveOrderAfterNativeFocus(currentOrder: [42517, 136, 148, 165], focusedWindowId: 165),
            [165, 42517, 136, 148],
        )
    }

    func testRestackTreatsNestedCarouselsAsOneStack() {
        let workspace = Workspace.get(byName: name)
        let root = workspace.rootTilingContainer
        root.layout = .carousel
        root.apply {
            TestWindow.new(id: 1, parent: $0)
            TilingContainer.newHTiles(parent: $0, adaptiveWeight: 1).apply {
                $0.layout = .carousel
                TestWindow.new(id: 2, parent: $0)
                TestWindow.new(id: 3, parent: $0)
            }
            TestWindow.new(id: 4, parent: $0)
        }

        assertEquals(outermostCarouselContainers(in: root), [root])
        assertEquals(desiredCarouselOrder(for: root), [4, 3, 2, 1])
    }
}

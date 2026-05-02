@testable import AppBundle
import XCTest

@MainActor
final class FrozenTreeNodeTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testFrozenContainerPreservesCarouselStateRecursively() {
        let workspace = Workspace.get(byName: name)
        let root = workspace.rootTilingContainer
        root.layout = .carousel
        root.carouselDirection = .tr

        var nested: TilingContainer!
        root.apply {
            TestWindow.new(id: 1, parent: $0)
            nested = TilingContainer.newVTiles(parent: $0, adaptiveWeight: 2)
        }
        nested.layout = .carousel
        nested.carouselDirection = .bl
        nested.apply {
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }

        let frozen = FrozenContainer(root)

        assertEquals(frozen.layout, .carousel)
        assertEquals(frozen.carouselDirection, .tr)
        assertEquals(frozen.orientation, .h)
        assertEquals(frozen.children.count, 2)

        guard case .container(let nestedFrozen) = frozen.children[1] else {
            XCTFail("Expected nested frozen container")
            return
        }
        assertEquals(nestedFrozen.layout, .carousel)
        assertEquals(nestedFrozen.carouselDirection, .bl)
        assertEquals(nestedFrozen.orientation, .v)
        assertEquals(nestedFrozen.children.count, 2)
    }
}

@testable import AppBundle
import Common
import XCTest

@MainActor
final class LayoutCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testLayoutDirectionChangesCarouselDirectionWithoutChangingLayoutFamily() async throws {
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .carousel
        workspace.rootTilingContainer.carouselDirection = .l
        workspace.rootTilingContainer.apply {
            assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            TestWindow.new(id: 2, parent: $0)
        }

        try await parseCommand("layout top-right").cmdOrDie.run(.defaultEnv, .emptyStdin)

        assertEquals(workspace.rootTilingContainer.layout, .carousel)
        assertEquals(workspace.rootTilingContainer.carouselDirection, .tr)
    }

    func testLayoutCarouselPreservesExistingCarouselDirection() async throws {
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .accordion
        workspace.rootTilingContainer.carouselDirection = .br
        workspace.rootTilingContainer.apply {
            assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            TestWindow.new(id: 2, parent: $0)
        }

        try await parseCommand("layout carousel").cmdOrDie.run(.defaultEnv, .emptyStdin)

        assertEquals(workspace.rootTilingContainer.layout, .carousel)
        assertEquals(workspace.rootTilingContainer.carouselDirection, .br)
    }

    func testLayoutCarouselRestacksWhenChangingLayoutFamily() async throws {
        let workspace = Workspace.get(byName: name)
        workspace.rootTilingContainer.layout = .tiles
        workspace.rootTilingContainer.apply {
            assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }

        try await parseCommand("layout carousel").cmdOrDie.run(.defaultEnv, .emptyStdin)

        assertEquals(workspace.rootTilingContainer.layout, .carousel)
        assertEquals(TestWindow.nativeRaiseWindowIds, [1, 2, 3])
    }
}

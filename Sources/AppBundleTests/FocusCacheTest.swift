@testable import AppBundle
import XCTest

final class FocusCacheTest: XCTestCase {
    @MainActor
    override func setUp() async throws {
        setUpWorkspacesForTests()
    }

    @MainActor
    func testNativeFocusResyncsWhenLogicalFocusDriftsWithoutNativeFocusChange() {
        let workspace = focus.workspace
        let window = TestWindow.new(id: 987_654, parent: workspace)

        updateFocusCache(window)
        assertEquals(focus.windowOrNil, window)

        _ = workspace.focusWorkspaceWithoutWindow()
        assertEquals(focus.windowOrNil, nil)

        updateFocusCache(window)
        assertEquals(focus.windowOrNil, window)
    }
}

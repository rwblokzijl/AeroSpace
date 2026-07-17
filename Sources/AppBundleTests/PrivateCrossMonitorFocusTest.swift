@testable import AppBundle
import Carbon
import XCTest

final class PrivateCrossMonitorFocusTest: XCTestCase {
    private func environment(
        screensHaveSeparateSpaces: Bool = true,
        monitorCount: Int = 2,
        sourceMonitorPoint: CGPoint? = .zero,
        targetMonitorPoint: CGPoint? = CGPoint(x: 100, y: 0),
        hasSameAppWindowOnOtherVisibleMonitor: Bool = false,
        isDisabled: Bool = false
    ) -> PrivateCrossMonitorFocusEnvironment {
        .init(
            screensHaveSeparateSpaces: screensHaveSeparateSpaces,
            monitorCount: monitorCount,
            sourceMonitorPoint: sourceMonitorPoint,
            targetMonitorPoint: targetMonitorPoint,
            hasSameAppWindowOnOtherVisibleMonitor: hasSameAppWindowOnOtherVisibleMonitor,
            isDisabled: isDisabled
        )
    }

    private func makeDefaults(_ name: String = #function) -> UserDefaults {
        let suiteName = "PrivateCrossMonitorFocusTest.\(name)"
        let defaults = UserDefaults(suiteName: suiteName).unsafelyUnwrapped
        defaults.removePersistentDomain(forName: suiteName)
        resetPrivateCrossMonitorFocusUserDefaultsForTests(userDefaults: defaults)
        return defaults
    }

    func testDecisionSkipsWhenSeparateSpacesDisabled() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: environment(
                screensHaveSeparateSpaces: false,
                hasSameAppWindowOnOtherVisibleMonitor: true
            )),
            .skip(.separateSpacesDisabled),
        )
    }

    func testDecisionSkipsOnSingleMonitor() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: environment(
                monitorCount: 1,
                hasSameAppWindowOnOtherVisibleMonitor: true
            )),
            .skip(.singleMonitor),
        )
    }

    func testDecisionSkipsOnSameMonitorWithoutVisibleSameAppAmbiguity() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: environment(
                targetMonitorPoint: .zero
            )),
            .skip(.notCrossMonitor),
        )
    }

    func testDecisionSkipsWhenDisabled() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: environment(
                hasSameAppWindowOnOtherVisibleMonitor: true,
                isDisabled: true
            )),
            .skip(.disabled),
        )
    }

    func testDecisionUsesPrivateForCrossMonitorFocus() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: environment()),
            .usePrivate,
        )
    }

    func testDecisionUsesPrivateForVisibleSameAppWindowOnOtherMonitor() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: environment(
                targetMonitorPoint: .zero,
                hasSameAppWindowOnOtherVisibleMonitor: true
            )),
            .usePrivate,
        )
    }

    func testPrivateFocusWindowSetsPendingDuringCallAndClearsAfterSuccess() {
        let defaults = makeDefaults()
        var sawPendingWhileInvoking = false

        let didFocus = privateFocusWindow(
            appPid: 42,
            windowId: 7,
            userDefaults: defaults,
            processSerialNumberProvider: { _ in ProcessSerialNumber(highLongOfPSN: 1, lowLongOfPSN: 2) },
            invokeFront: { _, _, _ in
                sawPendingWhileInvoking = defaults.bool(forKey: privateCrossMonitorFocusPendingKey)
                return .success
            },
            invokeMakeKeyWindow: { _, _ in true },
            invokeFocusWithoutRaise: { _, _, _, _ in false },
        )

        assertTrue(didFocus)
        assertTrue(sawPendingWhileInvoking)
        XCTAssertFalse(defaults.bool(forKey: privateCrossMonitorFocusPendingKey))
        XCTAssertFalse(defaults.bool(forKey: privateCrossMonitorFocusDisabledKey))
    }

    func testPrivateFocusWindowClearsPendingAfterFailure() {
        let defaults = makeDefaults()

        let didFocus = privateFocusWindow(
            appPid: 42,
            windowId: 7,
            userDefaults: defaults,
            processSerialNumberProvider: { _ in ProcessSerialNumber(highLongOfPSN: 1, lowLongOfPSN: 2) },
            invokeFront: { _, _, _ in .failure },
            invokeMakeKeyWindow: { _, _ in true },
            invokeFocusWithoutRaise: { _, _, _, _ in false },
        )

        XCTAssertFalse(didFocus)
        XCTAssertFalse(defaults.bool(forKey: privateCrossMonitorFocusPendingKey))
    }

    func testPrivateFocusWindowUsesFocusWithoutRaiseForSameAppWindowTransitions() {
        let defaults = makeDefaults()
        var didCallFocusWithoutRaise = false
        var didCallMakeKeyWindow = false

        let didFocus = privateFocusWindow(
            appPid: 42,
            windowId: 7,
            previouslyFocusedWindowId: 6,
            userDefaults: defaults,
            processSerialNumberProvider: { _ in ProcessSerialNumber(highLongOfPSN: 1, lowLongOfPSN: 2) },
            invokeFront: { _, _, _ in .success },
            invokeMakeKeyWindow: { _, _ in
                didCallMakeKeyWindow = true
                return true
            },
            invokeFocusWithoutRaise: { _, targetWindowId, _, previousWindowId in
                didCallFocusWithoutRaise = true
                XCTAssertEqual(targetWindowId, 7)
                XCTAssertEqual(previousWindowId, 6)
                return true
            },
        )

        XCTAssertTrue(didFocus)
        XCTAssertTrue(didCallFocusWithoutRaise)
        XCTAssertTrue(didCallMakeKeyWindow)
    }

    func testPrivateFocusWindowFailsWhenFocusWithoutRaiseFails() {
        let defaults = makeDefaults()
        var didCallMakeKeyWindow = false

        let didFocus = privateFocusWindow(
            appPid: 42,
            windowId: 7,
            previouslyFocusedWindowId: 6,
            userDefaults: defaults,
            processSerialNumberProvider: { _ in ProcessSerialNumber(highLongOfPSN: 1, lowLongOfPSN: 2) },
            invokeFront: { _, _, _ in .success },
            invokeMakeKeyWindow: { _, _ in
                didCallMakeKeyWindow = true
                return true
            },
            invokeFocusWithoutRaise: { _, _, _, _ in false },
        )

        XCTAssertFalse(didFocus)
        XCTAssertFalse(didCallMakeKeyWindow)
        XCTAssertFalse(defaults.bool(forKey: privateCrossMonitorFocusPendingKey))
    }

    @MainActor
    func testStartupGuardDisablesPrivateFocusAfterPendingCrashMarker() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: privateCrossMonitorFocusPendingKey)
        defaults.synchronize()

        handlePrivateCrossMonitorFocusStartupGuard(userDefaults: defaults)

        XCTAssertFalse(defaults.bool(forKey: privateCrossMonitorFocusPendingKey))
        assertTrue(defaults.bool(forKey: privateCrossMonitorFocusDisabledKey))
    }
}

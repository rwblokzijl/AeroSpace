@testable import AppBundle
import Carbon
import XCTest

final class PrivateCrossMonitorFocusTest: XCTestCase {
    private func makeDefaults(_ name: String = #function) -> UserDefaults {
        let suiteName = "PrivateCrossMonitorFocusTest.\(name)"
        let defaults = UserDefaults(suiteName: suiteName).unsafelyUnwrapped
        defaults.removePersistentDomain(forName: suiteName)
        resetPrivateCrossMonitorFocusUserDefaultsForTests(userDefaults: defaults)
        return defaults
    }

    func testDecisionSkipsWhenSeparateSpacesDisabled() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: .init(
                screensHaveSeparateSpaces: false,
                monitorCount: 2,
                sourceMonitorPoint: .zero,
                targetMonitorPoint: CGPoint(x: 100, y: 0),
                appWindowCount: 2,
                isDisabled: false
            )),
            .skip(.separateSpacesDisabled),
        )
    }

    func testDecisionSkipsOnSingleMonitor() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: .init(
                screensHaveSeparateSpaces: true,
                monitorCount: 1,
                sourceMonitorPoint: .zero,
                targetMonitorPoint: CGPoint(x: 100, y: 0),
                appWindowCount: 2,
                isDisabled: false
            )),
            .skip(.singleMonitor),
        )
    }

    func testDecisionSkipsOnSameMonitor() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: .init(
                screensHaveSeparateSpaces: true,
                monitorCount: 2,
                sourceMonitorPoint: .zero,
                targetMonitorPoint: .zero,
                appWindowCount: 1,
                isDisabled: false
            )),
            .skip(.notCrossMonitor),
        )
    }

    func testDecisionSkipsWhenDisabled() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: .init(
                screensHaveSeparateSpaces: true,
                monitorCount: 2,
                sourceMonitorPoint: .zero,
                targetMonitorPoint: CGPoint(x: 100, y: 0),
                appWindowCount: 2,
                isDisabled: true
            )),
            .skip(.disabled),
        )
    }

    func testDecisionUsesPrivateOnlyForCrossMonitorFocus() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: .init(
                screensHaveSeparateSpaces: true,
                monitorCount: 2,
                sourceMonitorPoint: .zero,
                targetMonitorPoint: CGPoint(x: 100, y: 0),
                appWindowCount: 1,
                isDisabled: false
            )),
            .usePrivate,
        )
    }

    func testDecisionUsesPrivateForSameMonitorMultiWindowAppFocus() {
        assertEquals(
            privateCrossMonitorFocusDecision(for: .init(
                screensHaveSeparateSpaces: true,
                monitorCount: 2,
                sourceMonitorPoint: .zero,
                targetMonitorPoint: .zero,
                appWindowCount: 2,
                isDisabled: false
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

@testable import AppBundle
import XCTest

@MainActor
final class MacOsEventSuppressionTest: XCTestCase {
    override func setUp() async throws {
        resetMacOsEventSuppressionForTests()
    }

    func testExactMatchSuppressesOnce() {
        registerSuppressedMacOsEvents([
            SuppressedMacOsEvent(
                notification: "AXFocusedWindowChanged",
                windowIds: [42],
                reason: "test",
                expiresAt: Date().addingTimeInterval(10),
            ),
        ])

        assertEquals(
            consumeSuppressedMacOsEvent(notification: "AXFocusedWindowChanged", windowId: 42),
            SuppressionMatch(notification: "AXFocusedWindowChanged", windowId: 42, reason: "test"),
        )
        assertEquals(consumeSuppressedMacOsEvent(notification: "AXFocusedWindowChanged", windowId: 42), nil)
    }

    func testWrongWindowIdDoesNotSuppress() {
        registerSuppressedMacOsEvents([
            SuppressedMacOsEvent(
                notification: "AXFocusedWindowChanged",
                windowIds: [42],
                reason: "test",
                expiresAt: Date().addingTimeInterval(10),
            ),
        ])

        assertEquals(consumeSuppressedMacOsEvent(notification: "AXFocusedWindowChanged", windowId: 43), nil)
    }

    func testWrongNotificationDoesNotSuppress() {
        registerSuppressedMacOsEvents([
            SuppressedMacOsEvent(
                notification: "AXFocusedWindowChanged",
                windowIds: [42],
                reason: "test",
                expiresAt: Date().addingTimeInterval(10),
            ),
        ])

        assertEquals(consumeSuppressedMacOsEvent(notification: "AXMoved", windowId: 42), nil)
    }

    func testExpiredEntryDoesNotSuppress() {
        registerSuppressedMacOsEvents([
            SuppressedMacOsEvent(
                notification: "AXFocusedWindowChanged",
                windowIds: [42],
                reason: "test",
                expiresAt: Date().addingTimeInterval(-1),
            ),
        ])

        assertEquals(consumeSuppressedMacOsEvent(notification: "AXFocusedWindowChanged", windowId: 42), nil)
    }

    func testMultipleWindowIdsConsumeIndependently() {
        registerSuppressedMacOsEvents([
            SuppressedMacOsEvent(
                notification: "AXFocusedWindowChanged",
                windowIds: [1, 2],
                reason: "test",
                expiresAt: Date().addingTimeInterval(10),
            ),
        ])

        assertEquals(
            consumeSuppressedMacOsEvent(notification: "AXFocusedWindowChanged", windowId: 1),
            SuppressionMatch(notification: "AXFocusedWindowChanged", windowId: 1, reason: "test"),
        )
        assertEquals(
            consumeSuppressedMacOsEvent(notification: "AXFocusedWindowChanged", windowId: 2),
            SuppressionMatch(notification: "AXFocusedWindowChanged", windowId: 2, reason: "test"),
        )
    }

    func testSeparateRegistrationsConsumeIndependently() {
        registerSuppressedFocusedWindowChanged(for: [1, 2], reason: "nativeRaise", ttl: 10)

        assertEquals(
            consumeSuppressedMacOsEvent(notification: kAXFocusedWindowChangedNotification as String, windowId: 1),
            SuppressionMatch(notification: kAXFocusedWindowChangedNotification as String, windowId: 1, reason: "nativeRaise"),
        )
        assertEquals(
            consumeSuppressedMacOsEvent(notification: kAXFocusedWindowChangedNotification as String, windowId: 2),
            SuppressionMatch(notification: kAXFocusedWindowChangedNotification as String, windowId: 2, reason: "nativeRaise"),
        )
    }

    func testNativeFocusExpectationSuppressesMismatchedObservationForSameApp() {
        registerSuppressedNativeFocusExpectation(appPid: 42, expectedWindowId: 7, reason: "privateFocus", ttl: 10)

        assertEquals(
            consumeSuppressedNativeFocusObservation(observedWindowId: 8, appPid: 42),
            .suppressed(.init(appPid: 42, observedWindowId: 8, expectedWindowId: 7, reason: "privateFocus")),
        )
    }

    func testNativeFocusExpectationMatchesAndClearsWhenExpectedWindowArrives() {
        registerSuppressedNativeFocusExpectation(appPid: 42, expectedWindowId: 7, reason: "privateFocus", ttl: 10)

        assertEquals(
            consumeSuppressedNativeFocusObservation(observedWindowId: 7, appPid: 42),
            .matched(.init(appPid: 42, observedWindowId: 7, expectedWindowId: 7, reason: "privateFocus")),
        )
        assertEquals(
            consumeSuppressedNativeFocusObservation(observedWindowId: 8, appPid: 42),
            .none,
        )
    }

    func testNativeFocusExpectationDoesNotSuppressNilObservationWithoutAppContext() {
        registerSuppressedNativeFocusExpectation(appPid: 42, expectedWindowId: 7, reason: "privateFocus", ttl: 10)

        assertEquals(
            consumeSuppressedNativeFocusObservation(observedWindowId: nil, appPid: nil),
            .none,
        )
    }

}

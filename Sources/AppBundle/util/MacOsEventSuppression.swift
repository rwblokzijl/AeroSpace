import ApplicationServices
import Foundation

@MainActor
private var macOsEventSuppression = MacOsEventSuppression()

struct SuppressedMacOsEvent: Sendable {
    let notification: String
    let windowIds: Set<UInt32>
    let reason: String
    let expiresAt: Date
}

struct SuppressionMatch: Sendable, Equatable {
    let notification: String
    let windowId: UInt32
    let reason: String
}

struct SuppressedNativeFocusExpectation: Sendable, Equatable {
    let appPid: Int32
    let expectedWindowId: UInt32
    let reason: String
    let expiresAt: Date
}

struct NativeFocusExpectationMatch: Sendable, Equatable {
    let appPid: Int32
    let observedWindowId: UInt32?
    let expectedWindowId: UInt32
    let reason: String
}

enum NativeFocusObservationResult: Sendable, Equatable {
    case none
    case matched(NativeFocusExpectationMatch)
    case suppressed(NativeFocusExpectationMatch)
}

@MainActor
struct MacOsEventSuppression {
    private(set) var events: [SuppressedMacOsEvent] = []
    private(set) var nativeFocusExpectations: [SuppressedNativeFocusExpectation] = []

    mutating func register(_ newEvents: [SuppressedMacOsEvent]) {
        pruneExpired(now: .now)
        events.append(contentsOf: newEvents)
    }

    mutating func registerNativeFocusExpectation(_ expectation: SuppressedNativeFocusExpectation) {
        pruneExpired(now: .now)
        nativeFocusExpectations.removeAll { $0.appPid == expectation.appPid }
        nativeFocusExpectations.append(expectation)
    }

    mutating func consumeIfSuppressed(notification: String, windowId: UInt32?) -> SuppressionMatch? {
        pruneExpired(now: .now)
        guard let windowId else { return nil }
        guard let index = events.firstIndex(where: {
            $0.notification == notification && $0.windowIds.contains(windowId)
        }) else { return nil }
        let event = events[index]
        let remainingWindowIds = event.windowIds.subtracting([windowId])
        if remainingWindowIds.isEmpty {
            events.remove(at: index)
        } else {
            events[index] = SuppressedMacOsEvent(
                notification: event.notification,
                windowIds: remainingWindowIds,
                reason: event.reason,
                expiresAt: event.expiresAt,
            )
        }
        return SuppressionMatch(notification: notification, windowId: windowId, reason: event.reason)
    }

    mutating func consumeNativeFocusObservation(observedWindowId: UInt32?, appPid: Int32?) -> NativeFocusObservationResult {
        pruneExpired(now: .now)
        if let appPid,
           let index = nativeFocusExpectations.lastIndex(where: { $0.appPid == appPid })
        {
            let expectation = nativeFocusExpectations[index]
            let match = NativeFocusExpectationMatch(
                appPid: expectation.appPid,
                observedWindowId: observedWindowId,
                expectedWindowId: expectation.expectedWindowId,
                reason: expectation.reason,
            )
            if observedWindowId == expectation.expectedWindowId {
                nativeFocusExpectations.remove(at: index)
                return .matched(match)
            } else {
                return .suppressed(match)
            }
        }
        return .none
    }

    mutating func pruneExpired(now: Date) {
        events.removeAll { $0.expiresAt <= now }
        nativeFocusExpectations.removeAll { $0.expiresAt <= now }
    }
}

@MainActor
func registerSuppressedMacOsEvents(_ events: [SuppressedMacOsEvent]) {
    macOsEventSuppression.register(events)
    for event in events {
        let fields = mergeFocusDebugFields(
            focusDebugFields(
                windowId: event.windowIds.first,
                notification: event.notification,
                reason: event.reason,
            ),
            [
                "windowIds": event.windowIds.sorted().map(String.init).joined(separator: ","),
                "ttlMs": String(Int(event.expiresAt.timeIntervalSinceNow * 1000)),
            ],
        )
        emitFocusDebugLog(
            "suppression-registered",
            fields: fields,
        )
    }
}

@MainActor
func registerSuppressedFocusedWindowChanged(
    for windowIds: [UInt32],
    reason: String,
    ttl: TimeInterval = 0.2,
) {
    let expiry = Date().addingTimeInterval(ttl)
    registerSuppressedMacOsEvents(windowIds.map {
        SuppressedMacOsEvent(
            notification: kAXFocusedWindowChangedNotification as String,
            windowIds: [$0],
            reason: reason,
            expiresAt: expiry,
        )
    })
}

@MainActor
func consumeSuppressedMacOsEvent(notification: String, windowId: UInt32?) -> SuppressionMatch? {
    let match = macOsEventSuppression.consumeIfSuppressed(notification: notification, windowId: windowId)
    if let match {
        emitFocusDebugLog(
            "suppression-consumed",
            fields: focusDebugFields(
                windowId: match.windowId,
                notification: match.notification,
                reason: match.reason,
            ),
        )
    }
    return match
}

@MainActor
func registerSuppressedNativeFocusExpectation(
    appPid: Int32,
    expectedWindowId: UInt32,
    reason: String,
    ttl: TimeInterval = 0.5,
) {
    let expectation = SuppressedNativeFocusExpectation(
        appPid: appPid,
        expectedWindowId: expectedWindowId,
        reason: reason,
        expiresAt: Date().addingTimeInterval(ttl),
    )
    macOsEventSuppression.registerNativeFocusExpectation(expectation)
    emitFocusDebugLog(
        "native-focus-expectation-registered",
        fields: mergeFocusDebugFields(
            focusDebugFields(windowId: expectedWindowId, reason: reason),
            [
                "appPid": String(appPid),
                "ttlMs": String(Int(ttl * 1000)),
            ],
        ),
    )
}

@MainActor
func consumeSuppressedNativeFocusObservation(observedWindowId: UInt32?, appPid: Int32?) -> NativeFocusObservationResult {
    let result = macOsEventSuppression.consumeNativeFocusObservation(observedWindowId: observedWindowId, appPid: appPid)
    switch result {
        case .none:
            break
        case .matched(let match):
            emitFocusDebugLog(
                "native-focus-expectation-matched",
                fields: mergeFocusDebugFields(
                    focusDebugFields(windowId: match.observedWindowId, reason: match.reason),
                    [
                        "appPid": String(match.appPid),
                        "expectedWindowId": String(match.expectedWindowId),
                    ],
                ),
            )
        case .suppressed(let match):
            emitFocusDebugLog(
                "native-focus-observation-suppressed",
                fields: mergeFocusDebugFields(
                    focusDebugFields(windowId: match.observedWindowId, reason: match.reason),
                    [
                        "appPid": String(match.appPid),
                        "expectedWindowId": String(match.expectedWindowId),
                    ],
                ),
            )
    }
    return result
}

@MainActor
func resetMacOsEventSuppressionForTests() {
    macOsEventSuppression = MacOsEventSuppression()
}

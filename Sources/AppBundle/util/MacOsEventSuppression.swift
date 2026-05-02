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

@MainActor
struct MacOsEventSuppression {
    private(set) var events: [SuppressedMacOsEvent] = []

    mutating func register(_ newEvents: [SuppressedMacOsEvent]) {
        pruneExpired(now: .now)
        events.append(contentsOf: newEvents)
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

    mutating func pruneExpired(now: Date) {
        events.removeAll { $0.expiresAt <= now }
    }
}

@MainActor
func registerSuppressedMacOsEvents(_ events: [SuppressedMacOsEvent]) {
    macOsEventSuppression.register(events)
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
    macOsEventSuppression.consumeIfSuppressed(notification: notification, windowId: windowId)
}

@MainActor
func resetMacOsEventSuppressionForTests() {
    macOsEventSuppression = MacOsEventSuppression()
}

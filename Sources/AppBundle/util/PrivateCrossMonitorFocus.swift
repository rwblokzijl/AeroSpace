import AppKit
import Carbon
import Common
import Foundation
import PrivateApi
import os

private let privateCrossMonitorFocusLogger = Logger(subsystem: aeroSpaceAppId, category: "PrivateCrossMonitorFocus")
private let privateCrossMonitorFocusLock = NSLock()

let privateCrossMonitorFocusPendingKey =
    "i-am-about-to-use-private-api-to-reliably-focus-window-on-another-monitor"
let privateCrossMonitorFocusDisabledKey =
    "i-will-never-use-this-focus-window-on-another-monitor-broken-private-api-from-now-on"

private let privateCrossMonitorFocusModeUserGenerated: UInt32 = 0x200

enum PrivateCrossMonitorFocusSkipReason: String, Equatable {
    case disabled = "explicit-disabled-state"
    case separateSpacesDisabled = "separate-spaces-disabled"
    case singleMonitor = "single-monitor"
    case missingTargetMonitor = "missing-target-monitor"
    case notCrossMonitor = "not-cross-monitor"
}

enum PrivateCrossMonitorFocusDecision: Equatable {
    case usePrivate
    case skip(PrivateCrossMonitorFocusSkipReason)
}

struct PrivateCrossMonitorFocusEnvironment: Equatable, Sendable {
    let screensHaveSeparateSpaces: Bool
    let monitorCount: Int
    let sourceMonitorPoint: CGPoint?
    let targetMonitorPoint: CGPoint?
    let hasSameAppWindowOnOtherVisibleMonitor: Bool
    let isDisabled: Bool
}

func privateCrossMonitorFocusDecision(
    for environment: PrivateCrossMonitorFocusEnvironment,
) -> PrivateCrossMonitorFocusDecision {
    if environment.isDisabled {
        return .skip(.disabled)
    }
    if !environment.screensHaveSeparateSpaces {
        return .skip(.separateSpacesDisabled)
    }
    if environment.monitorCount <= 1 {
        return .skip(.singleMonitor)
    }
    guard let targetMonitorPoint = environment.targetMonitorPoint else {
        return .skip(.missingTargetMonitor)
    }
    if environment.sourceMonitorPoint != targetMonitorPoint { return .usePrivate }
    if environment.hasSameAppWindowOnOtherVisibleMonitor { return .usePrivate }
    return .skip(.notCrossMonitor)
}

@MainActor
func privateCrossMonitorFocusEnvironment(for targetWindow: Window) -> PrivateCrossMonitorFocusEnvironment {
    let sourceMonitorPoint = privateCrossMonitorFocusSourceMonitorPoint()
    let targetMonitorPoint = targetWindow.nodeMonitor?.rect.topLeftCorner
    let hasSameAppWindowOnOtherVisibleMonitor = Workspace.all
        .filter(\.isVisible)
        .flatMap(\.allLeafWindowsRecursive)
        .contains { window in
            window.windowId != targetWindow.windowId &&
                window.app.pid == targetWindow.app.pid &&
                window.nodeMonitor?.rect.topLeftCorner != targetMonitorPoint
        }
    return PrivateCrossMonitorFocusEnvironment(
        screensHaveSeparateSpaces: NSScreen.screensHaveSeparateSpaces,
        monitorCount: monitors.count,
        sourceMonitorPoint: sourceMonitorPoint,
        targetMonitorPoint: targetMonitorPoint,
        hasSameAppWindowOnOtherVisibleMonitor: hasSameAppWindowOnOtherVisibleMonitor,
        isDisabled: isPrivateCrossMonitorFocusDisabled(),
    )
}

func isPrivateCrossMonitorFocusDisabled(userDefaults: UserDefaults = .standard) -> Bool {
    userDefaults.bool(forKey: privateCrossMonitorFocusDisabledKey)
}

@MainActor
func handlePrivateCrossMonitorFocusStartupGuard(userDefaults: UserDefaults = .standard) {
    guard userDefaults.bool(forKey: privateCrossMonitorFocusPendingKey) else { return }
    userDefaults.set(false, forKey: privateCrossMonitorFocusPendingKey)
    userDefaults.set(true, forKey: privateCrossMonitorFocusDisabledKey)
    userDefaults.synchronize()
    emitPrivateCrossMonitorFocusLog(
        event: "startup-disabled",
        appIdForDebug: NSRunningApplication.current.idForDebug,
        windowId: nil,
        sourceMonitorPoint: nil,
        targetMonitorPoint: nil,
        screensHaveSeparateSpaces: NSScreen.screensHaveSeparateSpaces,
        reason: "suspected-crash",
        level: .error,
    )
}

@MainActor
func logPrivateCrossMonitorFocusStartupStatus(userDefaults: UserDefaults = .standard) {
    emitPrivateCrossMonitorFocusLog(
        event: "startup-status",
        appIdForDebug: NSRunningApplication.current.idForDebug,
        windowId: nil,
        sourceMonitorPoint: nil,
        targetMonitorPoint: nil,
        screensHaveSeparateSpaces: NSScreen.screensHaveSeparateSpaces,
        reason: isPrivateCrossMonitorFocusDisabled(userDefaults: userDefaults) ? "disabled" : "enabled",
    )
}

@discardableResult
func privateFocusWindow(
    appPid: Int32,
    windowId: UInt32,
    previouslyFocusedWindowId: UInt32? = nil,
    userDefaults: UserDefaults = .standard,
    processSerialNumberProvider: (Int32) -> ProcessSerialNumber? = getProcessSerialNumber,
    invokeFront: (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> CGError = SLPSSetFrontProcessWithOptionsCompat,
    invokeMakeKeyWindow: (UnsafeMutablePointer<ProcessSerialNumber>, UInt32) -> Bool = MakeKeyWindowCompat,
    invokeFocusWithoutRaise: (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UnsafeMutablePointer<ProcessSerialNumber>, UInt32) -> Bool = FocusWindowWithoutRaiseCompat,
) -> Bool {
    privateCrossMonitorFocusLock.lock()
    defer {
        privateCrossMonitorFocusLock.unlock()
    }
    guard var psn = processSerialNumberProvider(appPid) else { return false }
    userDefaults.set(true, forKey: privateCrossMonitorFocusPendingKey)
    userDefaults.synchronize()
    defer {
        userDefaults.set(false, forKey: privateCrossMonitorFocusPendingKey)
        userDefaults.synchronize()
    }
    guard invokeFront(&psn, windowId, privateCrossMonitorFocusModeUserGenerated) == .success else {
        return false
    }

    if let previouslyFocusedWindowId, previouslyFocusedWindowId != windowId {
        var focusedPsn = psn
        guard invokeFocusWithoutRaise(&psn, windowId, &focusedPsn, previouslyFocusedWindowId) else {
            return false
        }
    }

    return invokeMakeKeyWindow(&psn, windowId)
}

func emitPrivateCrossMonitorFocusLog(
    event: String,
    appIdForDebug: String,
    windowId: UInt32?,
    sourceMonitorPoint: CGPoint?,
    targetMonitorPoint: CGPoint?,
    screensHaveSeparateSpaces: Bool,
    reason: String? = nil,
    level: OSLogType = .default,
) {
    let parts = [
        "event=\(event)",
        "app=\(appIdForDebug)",
        "windowId=\(windowId.map(String.init) ?? "nil")",
        "macOS=\(ProcessInfo.processInfo.operatingSystemVersionString)",
        "screensHaveSeparateSpaces=\(screensHaveSeparateSpaces)",
        "sourceMonitor=\(stringifyMonitorPoint(sourceMonitorPoint))",
        "targetMonitor=\(stringifyMonitorPoint(targetMonitorPoint))",
        "reason=\(reason ?? "nil")",
    ]
    let message = parts.joined(separator: " ")
    privateCrossMonitorFocusLogger.log(level: level, "\(message, privacy: .public)")
}

func resetPrivateCrossMonitorFocusUserDefaultsForTests(userDefaults: UserDefaults) {
    userDefaults.set(false, forKey: privateCrossMonitorFocusPendingKey)
    userDefaults.removeObject(forKey: privateCrossMonitorFocusDisabledKey)
    userDefaults.synchronize()
}

@MainActor
private func privateCrossMonitorFocusSourceMonitorPoint() -> CGPoint? {
    if let nativeFocusedWindowId = getLastKnownNativeFocusedWindowId(),
       let nativeFocusedWindow = Window.get(byId: nativeFocusedWindowId),
       let monitor = nativeFocusedWindow.nodeMonitor
    {
        return monitor.rect.topLeftCorner
    }
    return (focus.windowOrNil?.nodeMonitor ?? focus.workspace.workspaceMonitor).rect.topLeftCorner
}

private func getProcessSerialNumber(_ pid: Int32) -> ProcessSerialNumber? {
    var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: UInt32(kNoProcess))
    return GetProcessForPIDCompat(pid, &psn) == noErr ? psn : nil
}

private func stringifyMonitorPoint(_ point: CGPoint?) -> String {
    point.map { "(\($0.x),\($0.y))" } ?? "nil"
}

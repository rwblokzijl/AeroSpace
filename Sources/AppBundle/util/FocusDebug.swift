import AppKit
import ApplicationServices
import Common
import Dispatch
import PrivateApi
import os

private let focusDebugLogger = Logger(subsystem: aeroSpaceAppId, category: "FocusDebug")

struct FocusDebugAxEventContext: Sendable {
    let notification: String
    let windowId: UInt32?
}

enum FocusDebugAxEvent {
    @TaskLocal static var current: FocusDebugAxEventContext?
}

func emitFocusDebugLog(
    _ event: String,
    fields: [String: String?] = [:],
    level: OSLogType = .default,
) {
    let merged = traceDebugFields(mergeFocusDebugFields(["event": event], fields))
    let parts = merged
        .map { key, value in "\(key)=\(value ?? "nil")" }
        .sorted()
    let message = parts.joined(separator: " ")
    focusDebugLogger.log(level: level, "\(message, privacy: .public)")
}

func mergeFocusDebugFields(
    _ lhs: [String: String?],
    _ rhs: [String: String?],
) -> [String: String?] {
    var result = lhs
    for (key, value) in rhs {
        result[key] = value
    }
    return result
}

private func focusDebugEnvFlag(_ name: String) -> Bool {
    ProcessInfo.processInfo.environment[name] == "1"
}

private func focusDebugEnvDouble(_ name: String) -> Double? {
    ProcessInfo.processInfo.environment[name].flatMap(Double.init)
}

@MainActor
func focusDebugFields(
    windowId: UInt32? = nil,
    notification: String? = nil,
    reason: String? = nil,
    appId: String? = nil,
) -> [String: String?] {
    let logicalWindow = focus.windowOrNil
    let logicalWorkspace = focus.workspace.name
    let nativeWindowId = getLastKnownNativeFocusedWindowId()
    let nativeWorkspace = nativeWindowId
        .flatMap { Window.get(byId: $0)?.nodeWorkspace?.name }
    return [
        "windowId": windowId.map(String.init),
        "notification": notification,
        "axEventWindowId": FocusDebugAxEvent.current?.windowId.map(String.init),
        "axEventNotification": FocusDebugAxEvent.current?.notification,
        "reason": reason,
        "app": appId,
        "logicalWindowId": logicalWindow.map { String($0.windowId) },
        "logicalWorkspace": logicalWorkspace,
        "nativeWindowId": nativeWindowId.map(String.init),
        "nativeWorkspace": nativeWorkspace,
    ]
}

func isDeepFocusDebugEnabled() -> Bool {
    focusDebugEnvFlag("AEROSPACE_DEBUG_FOCUS_DEEP")
}

func deepFocusDebugDelaySeconds() -> Double {
    max(0, focusDebugEnvDouble("AEROSPACE_DEBUG_FOCUS_STEP_DELAY_MS").map { $0 / 1000 } ?? 0)
}

private func deepFocusDebugSleepIfNeeded() {
    let delay = deepFocusDebugDelaySeconds()
    guard delay > 0 else { return }
    Thread.sleep(forTimeInterval: delay)
}

private func axElement(_ app: NSRunningApplication, _ key: String) -> AXUIElement? {
    let axApp = AXUIElementCreateApplication(app.processIdentifier)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(axApp, key as CFString, &value) == .success else { return nil }
    guard let value else { return nil }
    return unsafeBitCast(value, to: AXUIElement.self)
}

private func axBool(_ element: AXUIElement, _ key: String) -> Bool? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value as? Bool
}

private func axString(_ element: AXUIElement, _ key: String) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value as? String
}

private func axWindowId(_ element: AXUIElement) -> UInt32? {
    var windowId = CGWindowID(0)
    return _AXUIElementGetWindow(element, &windowId) == .success ? UInt32(windowId) : nil
}

private func nativeFocusSnapshotFields(
    stage: String,
    targetWindowId: UInt32,
    targetApp: NSRunningApplication,
    logicalFields: [String: String?],
) -> [String: String?] {
    let frontmost = NSWorkspace.shared.frontmostApplication
    let focusedWindow = frontmost.flatMap { axElement($0, kAXFocusedWindowAttribute) }
    let focusedUi = frontmost.flatMap { axElement($0, kAXFocusedUIElementAttribute) }
    return mergeFocusDebugFields(logicalFields, [
        "stage": stage,
        "targetWindowId": String(targetWindowId),
        "targetAppPid": String(targetApp.processIdentifier),
        "targetAppBundleId": targetApp.bundleIdentifier,
        "frontmostPid": frontmost.map { String($0.processIdentifier) },
        "frontmostBundleId": frontmost?.bundleIdentifier,
        "frontmostName": frontmost?.localizedName,
        "frontmostHidden": frontmost.map { String($0.isHidden) },
        "axFocusedWindowId": focusedWindow.flatMap(axWindowId).map(String.init),
        "axFocusedWindowTitle": focusedWindow.flatMap { axString($0, kAXTitleAttribute) },
        "axFocusedWindowFocused": focusedWindow.flatMap { axBool($0, kAXFocusedAttribute) }.map(String.init),
        "axFocusedWindowMain": focusedWindow.flatMap { axBool($0, kAXMainAttribute) }.map(String.init),
        "axFocusedUiWindowId": focusedUi.flatMap(axWindowId).map(String.init),
        "axFocusedUiRole": focusedUi.flatMap { axString($0, kAXRoleAttribute) },
        "axFocusedUiTitle": focusedUi.flatMap { axString($0, kAXTitleAttribute) },
        "visibleWorkspaces": DispatchQueue.main.sync {
            Workspace.all.filter(\.isVisible).map(\.name).sorted().joined(separator: ",")
        },
    ])
}

func emitDeepFocusSnapshotIfEnabled(
    stage: String,
    targetWindowId: UInt32,
    targetApp: NSRunningApplication,
    logicalFields: [String: String?],
) {
    guard isDeepFocusDebugEnabled() else { return }
    deepFocusDebugSleepIfNeeded()
    emitFocusDebugLog(
        "deep-focus-snapshot",
        fields: nativeFocusSnapshotFields(
            stage: stage,
            targetWindowId: targetWindowId,
            targetApp: targetApp,
            logicalFields: logicalFields,
        ),
    )
}

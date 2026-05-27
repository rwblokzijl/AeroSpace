import AppKit
import Common

@MainActor
private var activeRefreshTask: Task<(), any Error>? = nil

@MainActor
func scheduleRefreshSession(
    _ event: RefreshSessionEvent,
    optimisticallyPreLayoutWorkspaces: Bool = false,
    focusDebugAxEvent: FocusDebugAxEventContext? = FocusDebugAxEvent.current,
) {
    let hadActiveRefresh = activeRefreshTask != nil
    activeRefreshTask?.cancel()
    emitTraceDebugLog("refresh-scheduled", fields: [
        "event": String(describing: event),
        "optimisticPreLayout": String(optimisticallyPreLayoutWorkspaces),
        "cancelledPrevious": String(hadActiveRefresh),
        "axEventWindowId": focusDebugAxEvent?.windowId.map(String.init),
        "axEventNotification": focusDebugAxEvent?.notification,
    ])
    activeRefreshTask = Task { @MainActor in
        try await FocusDebugAxEvent.$current.withValue(focusDebugAxEvent) {
            try checkCancellation()
            try await runRefreshSessionBlocking(event, optimisticallyPreLayoutWorkspaces: optimisticallyPreLayoutWorkspaces)
        }
    }
}

@MainActor
func runRefreshSessionBlocking(
    _ event: RefreshSessionEvent,
    layoutWorkspaces shouldLayoutWorkspaces: Bool = true,
    optimisticallyPreLayoutWorkspaces: Bool = false,
) async throws {
    if TraceDebug.current == nil {
        return try await withTraceDebugContext(root: "refresh", fields: ["event": String(describing: event)]) {
            try await runRefreshSessionBlocking(
                event,
                layoutWorkspaces: shouldLayoutWorkspaces,
                optimisticallyPreLayoutWorkspaces: optimisticallyPreLayoutWorkspaces,
            )
        }
    }
    let state = signposter.beginInterval(#function, "event: \(event) axTaskLocalAppThreadToken: \(axTaskLocalAppThreadToken?.idForDebug)")
    defer { signposter.endInterval(#function, state) }
    if !TrayMenuModel.shared.isEnabled { return }
    try await $refreshSessionEvent.withValue(event) {
        try await $_isStartup.withValue(event.isStartup) {
            emitTraceDebugLog("refresh-start", fields: [
                "layoutWorkspaces": String(shouldLayoutWorkspaces),
                "optimisticPreLayout": String(optimisticallyPreLayoutWorkspaces),
            ])
            let nativeFocused = try await getNativeFocusedWindow()
            if let nativeFocused { try await debugWindowsIfRecording(nativeFocused) }
            updateFocusCache(nativeFocused)

            if shouldLayoutWorkspaces && optimisticallyPreLayoutWorkspaces { try await layoutWorkspaces() }

            refreshModel()
            try await refresh()
            gcMonitors()

            updateTrayText()
            SecureInputPanel.shared.refresh()
            try await normalizeLayoutReason()
            if shouldLayoutWorkspaces {
                try await layoutWorkspaces()
                try await restackVisibleCarouselsIfNeeded()
            }
            emitTraceDebugLog("refresh-end")
        }
    }
}

@MainActor
func runLightSession<T>(
    _ event: RefreshSessionEvent,
    _ token: RunSessionGuard,
    body: @MainActor () async throws -> T,
) async throws -> T {
    if TraceDebug.current == nil {
        return try await withTraceDebugContext(root: "light-session", fields: ["event": String(describing: event)]) {
            try await runLightSession(event, token, body: body)
        }
    }
    let state = signposter.beginInterval(#function, "event: \(event) axTaskLocalAppThreadToken: \(axTaskLocalAppThreadToken?.idForDebug)")
    defer { signposter.endInterval(#function, state) }
    let hadActiveRefresh = activeRefreshTask != nil
    activeRefreshTask?.cancel() // Give priority to runSession
    activeRefreshTask = nil
    emitTraceDebugLog("light-session-start", fields: [
        "event": String(describing: event),
        "cancelledRefresh": String(hadActiveRefresh),
    ])
    return try await $refreshSessionEvent.withValue(event) {
        try await $_isStartup.withValue(event.isStartup) {
            let nativeFocused = try await getNativeFocusedWindow()
            if let nativeFocused { try await debugWindowsIfRecording(nativeFocused) }
            updateFocusCache(nativeFocused)
            let focusBefore = focus.windowOrNil

            refreshModel()
            let result = try await body()
            refreshModel()

            let focusAfter = focus.windowOrNil

            updateTrayText()
            SecureInputPanel.shared.refresh()
            try await layoutWorkspaces()
            if focusBefore != focusAfter {
                emitFocusDebugLog(
                    "run-light-session-native-focus",
                    fields: focusDebugFields(windowId: focusAfter?.windowId, reason: String(describing: event)),
                )
                focusAfter?.nativeFocus() // syncFocusToMacOs
            }
            try await restackVisibleCarouselsIfNeeded()
            scheduleRefreshSession(event)
            emitTraceDebugLog("light-session-end", fields: [
                "focusBefore": focusBefore.map { String($0.windowId) },
                "focusAfter": focusAfter.map { String($0.windowId) },
            ])
            return result
        }
    }
}

struct RunSessionGuard: Sendable {
    @MainActor
    static var isServerEnabled: RunSessionGuard? { TrayMenuModel.shared.isEnabled ? forceRun : nil }
    @MainActor
    static func isServerEnabled(orIsEnableCommand command: (any Command)?) -> RunSessionGuard? {
        command is EnableCommand ? .forceRun : .isServerEnabled
    }
    @MainActor
    static func checkServerIsEnabledOrDie(
        file: String = #fileID,
        line: Int = #line,
        column: Int = #column,
        function: String = #function,
    ) -> RunSessionGuard {
        .isServerEnabled ?? dieT("server is disabled", file: file, line: line, column: column, function: function)
    }
    static let forceRun = RunSessionGuard()
    private init() {}
}

@MainActor
func refreshModel() {
    Workspace.garbageCollectUnusedWorkspaces()
    checkOnFocusChangedCallbacks()
    normalizeContainers()
}

@MainActor
private func refresh() async throws {
    // Garbage collect terminated apps and windows before working with all windows
    let mapping = try await MacApp.refreshAllAndGetAliveWindowIds(frontmostAppBundleId: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    let aliveWindowIds = mapping.values.flatMap { $0 }.toSet()
    let modelWindowIds = MacWindow.allWindowsMap.keys.toSet()
    let missingNative = modelWindowIds.subtracting(aliveWindowIds)
    let missingModel = aliveWindowIds.subtracting(modelWindowIds)
    emitTraceDebugLog("native-window-refresh", fields: [
        "modelWindowCount": String(modelWindowIds.count),
        "nativeWindowCount": String(aliveWindowIds.count),
        "missingNativeCount": String(missingNative.count),
        "missingModelCount": String(missingModel.count),
    ])
    for windowId in missingNative.sorted() {
        emitTraceDebugLog("model-native-discrepancy-missing-native", fields: ["windowId": String(windowId)], level: .error)
    }
    for windowId in missingModel.sorted() {
        let app = mapping.first { $0.value.contains(windowId) }?.key
        emitTraceDebugLog("model-native-discrepancy-missing-model", fields: [
            "windowId": String(windowId),
            "app": app?.nsApp.idForDebug,
        ], level: .error)
    }

    for window in MacWindow.allWindows {
        if !aliveWindowIds.contains(window.windowId) {
            window.garbageCollect(skipClosedWindowsCache: false)
        }
    }
    for (app, windowIds) in mapping {
        for windowId in windowIds {
            try await MacWindow.getOrRegister(windowId: windowId, macApp: app)
        }
    }

    // Garbage collect workspaces after apps, because workspaces contain apps.
    Workspace.garbageCollectUnusedWorkspaces()
}

func refreshObs(_ obs: AXObserver, ax: AXUIElement, notif: CFString, data: UnsafeMutableRawPointer?) {
    let notif = notif as String
    let windowId = ax.containingWindowId()
    Task { @MainActor in
        try? await withTraceDebugContext(root: "ax-event", fields: ["windowId": windowId.map(String.init), "notification": notif]) {
            if !TrayMenuModel.shared.isEnabled { return }
            emitFocusDebugLog("ax-event-received", fields: focusDebugFields(windowId: windowId, notification: notif))
            emitTraceDebugLog("ax-event-received", fields: ["windowId": windowId.map(String.init), "notification": notif])
            if let suppression = consumeSuppressedMacOsEvent(notification: notif, windowId: windowId) {
                emitFocusDebugLog(
                    "ax-event-suppressed",
                    fields: focusDebugFields(
                        windowId: suppression.windowId,
                        notification: suppression.notification,
                        reason: suppression.reason,
                    ),
                )
                emitTraceDebugLog("ax-event-suppressed", fields: [
                    "windowId": String(suppression.windowId),
                    "notification": suppression.notification,
                    "reason": suppression.reason,
                ])
                return
            }
            emitFocusDebugLog("ax-event-scheduled", fields: focusDebugFields(windowId: windowId, notification: notif))
            emitTraceDebugLog("ax-event-scheduled", fields: ["windowId": windowId.map(String.init), "notification": notif])
            scheduleRefreshSession(
                .ax(notif),
                focusDebugAxEvent: FocusDebugAxEventContext(notification: notif, windowId: windowId),
            )
        }
    }
}

enum OptimalHideCorner {
    case bottomLeftCorner, bottomRightCorner
}

@MainActor
private func layoutWorkspaces() async throws {
    if !TrayMenuModel.shared.isEnabled {
        for workspace in Workspace.all {
            workspace.allLeafWindowsRecursive.forEach { ($0 as! MacWindow).unhideFromCorner() } // todo as!
            try await workspace.layoutWorkspace() // Unhide tiling windows from corner
        }
        return
    }
    let monitors = monitors
    var monitorToOptimalHideCorner: [CGPoint: OptimalHideCorner] = [:]
    for monitor in monitors {
        let xOff = monitor.width * 0.1
        let yOff = monitor.height * 0.1
        // brc = bottomRightCorner
        let brc1 = monitor.rect.bottomRightCorner + CGPoint(x: 2, y: -yOff)
        let brc2 = monitor.rect.bottomRightCorner + CGPoint(x: -xOff, y: 2)
        let brc3 = monitor.rect.bottomRightCorner + CGPoint(x: 2, y: 2)

        // blc = bottomLeftCorner
        let blc1 = monitor.rect.bottomLeftCorner + CGPoint(x: -2, y: -yOff)
        let blc2 = monitor.rect.bottomLeftCorner + CGPoint(x: xOff, y: 2)
        let blc3 = monitor.rect.bottomLeftCorner + CGPoint(x: -2, y: 2)

        func contains(_ monitor: Monitor, _ point: CGPoint) -> Int { monitor.rect.contains(point) ? 1 : 0 }
        let important = 10

        let corner: OptimalHideCorner =
            monitors.sumOfInt { contains($0, blc1) + contains($0, blc2) + important * contains($0, blc3) } <
            monitors.sumOfInt { contains($0, brc1) + contains($0, brc2) + important * contains($0, brc3) }
            ? .bottomLeftCorner
            : .bottomRightCorner
        monitorToOptimalHideCorner[monitor.rect.topLeftCorner] = corner
    }

    // to reduce flicker, first unhide visible workspaces, then hide invisible ones
    for monitor in monitors {
        let workspace = monitor.activeWorkspace
        workspace.allLeafWindowsRecursive.forEach { ($0 as! MacWindow).unhideFromCorner() } // todo as!
        try await workspace.layoutWorkspace()
    }
    for workspace in Workspace.all where !workspace.isVisible {
        let corner = monitorToOptimalHideCorner[workspace.workspaceMonitor.rect.topLeftCorner] ?? .bottomRightCorner
        for window in workspace.allLeafWindowsRecursive {
            let macWindow = window as! MacWindow // todo as!
            if window.isSticky {
                // Sticky windows should remain visible - don't hide them
                macWindow.unhideFromCorner()
            } else {
                try await macWindow.hideInCorner(corner)
            }
        }
    }
}

@MainActor
private func normalizeContainers() {
    // Can't do it only for visible workspace because most of the commands support --window-id and --workspace flags
    for workspace in Workspace.all {
        workspace.normalizeContainers()
    }
}

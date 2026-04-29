import AppKit
import Common

enum GlobalObserver {
    private static func onNotif(_ notification: Notification) {
        let bundleId = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier

        // Third line of defence against lock screen window. See: closedWindowsCache
        // Second and third lines of defence are technically needed only to avoid potential flickering
        if bundleId == lockScreenAppBundleId {
            return
        }

        let notifName = notification.name.rawValue
        Task { @MainActor in
            try? await withTraceDebugContext(root: "global-event", fields: ["notification": notifName, "app": bundleId]) {
                emitFocusDebugLog(
                    "global-event-received",
                    fields: focusDebugFields(notification: notifName, appId: bundleId),
                )
                emitTraceDebugLog("global-event-received", fields: ["notification": notifName, "app": bundleId])
                // Filter focus events from apps in ignore-focus-from config
                if let bundleId, config.ignoreFocusFrom.contains(bundleId) {
                    emitFocusDebugLog(
                        "global-event-ignored",
                        fields: focusDebugFields(notification: notifName, reason: "ignore-focus-from", appId: bundleId),
                    )
                    emitTraceDebugLog("global-event-ignored", fields: [
                        "notification": notifName,
                        "app": bundleId,
                        "reason": "ignore-focus-from",
                    ])
                    return
                }

                if !TrayMenuModel.shared.isEnabled { return }
                if notifName == NSWorkspace.didActivateApplicationNotification.rawValue {
                    emitFocusDebugLog(
                        "global-event-scheduled",
                        fields: focusDebugFields(notification: notifName, reason: "optimistic-pre-layout", appId: bundleId),
                    )
                    emitTraceDebugLog("global-event-scheduled", fields: [
                        "notification": notifName,
                        "app": bundleId,
                        "optimisticPreLayout": "true",
                    ])
                    scheduleRefreshSession(.globalObserver(notifName), optimisticallyPreLayoutWorkspaces: true)
                } else {
                    emitFocusDebugLog(
                        "global-event-scheduled",
                        fields: focusDebugFields(notification: notifName, appId: bundleId),
                    )
                    emitTraceDebugLog("global-event-scheduled", fields: ["notification": notifName, "app": bundleId])
                    scheduleRefreshSession(.globalObserver(notifName))
                }
            }
        }
    }

    private static func onHideApp(_ notification: Notification) {
        let notifName = notification.name.rawValue
        let bundleId = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
        Task { @MainActor in
            try await withTraceDebugContext(root: "global-hide-event", fields: ["notification": notifName, "app": bundleId]) {
                guard let token: RunSessionGuard = .isServerEnabled else { return }
                emitFocusDebugLog(
                    "global-hide-event-received",
                    fields: focusDebugFields(notification: notifName, appId: bundleId),
                )
                emitTraceDebugLog("global-hide-event-received", fields: ["notification": notifName, "app": bundleId])
                try await runLightSession(.globalObserver(notifName), token) {
                    if config.automaticallyUnhideMacosHiddenApps {
                        if let w = prevFocus?.windowOrNil,
                           w.macAppUnsafe.nsApp.isHidden,
                           // "Hide others" (cmd-alt-h) -> don't force focus
                           // "Hide app" (cmd-h) -> force focus
                           MacApp.allAppsMap.values.count(where: { $0.nsApp.isHidden }) == 1
                        {
                            // Force focus
                            emitFocusDebugLog(
                                "global-hide-force-focus",
                                fields: focusDebugFields(windowId: w.windowId, notification: notifName, appId: w.app.rawAppBundleId),
                            )
                            _ = w.focusWindow()
                            w.nativeFocus()
                        }
                        for app in MacApp.allAppsMap.values {
                            emitTraceDebugLog("native-unhide-app", fields: [
                                "app": app.nsApp.idForDebug,
                                "notification": notifName,
                            ])
                            app.nsApp.unhide()
                        }
                    }
                }
            }
        }
    }

    @MainActor
    static func initObserver() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main, using: onNotif)
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: onNotif)
        nc.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main, using: onHideApp)
        nc.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main, using: onNotif)
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: onNotif)
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main, using: onNotif)

        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            // todo reduce number of refreshSession in the callback
            //  resetManipulatedWithMouseIfPossible might call its own refreshSession
            //  The end of the callback calls refreshSession
            Task { @MainActor in
                try await withTraceDebugContext(root: "global-left-mouse-up") {
                    guard let token: RunSessionGuard = .isServerEnabled else { return }
                    try await resetManipulatedWithMouseIfPossible()
                    let mouseLocation = mouseLocation
                    let clickedMonitor = mouseLocation.monitorApproximation
                    emitFocusDebugLog(
                        "global-left-mouse-up",
                        fields: focusDebugFields(reason: "clicked-monitor=\(clickedMonitor.activeWorkspace.name)"),
                    )
                    emitTraceDebugLog("global-left-mouse-up", fields: [
                        "clickedWorkspace": clickedMonitor.activeWorkspace.name,
                    ])
                    switch true {
                        // Detect clicks on desktop of different monitors
                        case clickedMonitor.activeWorkspace != focus.workspace:
                            emitFocusDebugLog(
                                "global-left-mouse-up-run-session",
                                fields: focusDebugFields(reason: "focus-workspace-without-window=\(clickedMonitor.activeWorkspace.name)"),
                            )
                            _ = try await runLightSession(.globalObserverLeftMouseUp, token) {
                                clickedMonitor.activeWorkspace.focusWorkspaceWithoutWindow()
                            }
                        // Detect close button clicks for unfocused windows. Yes, kAXUIElementDestroyedNotification is that unreliable
                        //  And trigger new window detection that could be delayed due to mouseDown event
                        default:
                            emitFocusDebugLog(
                                "global-left-mouse-up-scheduled",
                                fields: focusDebugFields(notification: NSWorkspace.activeSpaceDidChangeNotification.rawValue),
                            )
                            scheduleRefreshSession(.globalObserverLeftMouseUp)
                    }
                }
            }
        }
    }
}

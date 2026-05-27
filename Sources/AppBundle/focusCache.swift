@MainActor private var lastKnownNativeFocusedWindowId: UInt32? = nil

@MainActor
func getLastKnownNativeFocusedWindowId() -> UInt32? {
    lastKnownNativeFocusedWindowId
}

/// The data should flow (from nativeFocused to focused) and
///                      (from nativeFocused to lastKnownNativeFocusedWindowId)
/// Alternative names: takeFocusFromMacOs, syncFocusFromMacOs
@MainActor func updateFocusCache(_ nativeFocused: Window?) {
    if let axEvent = FocusDebugAxEvent.current {
        let eventWindow = axEvent.windowId.flatMap(Window.get(byId:))
        let nativeWorkspace = nativeFocused?.nodeWorkspace?.name
        let eventWorkspace = eventWindow?.nodeWorkspace?.name
        let nativeAppPid = nativeFocused?.app.pid
        let eventAppPid = eventWindow?.app.pid
        let isMismatch = axEvent.windowId != nativeFocused?.windowId
        emitFocusDebugLog(
            isMismatch ? "focus-cache-ax-native-mismatch" : "focus-cache-ax-native-match",
            fields: [
                "notification": axEvent.notification,
                "axEventWindowId": axEvent.windowId.map(String.init),
                "axEventWorkspace": eventWorkspace,
                "axEventAppPid": eventAppPid.map(String.init),
                "axEventKnown": String(eventWindow != nil),
                "nativeFocusedWindowId": nativeFocused?.windowId.description,
                "nativeFocusedWorkspace": nativeWorkspace,
                "nativeFocusedAppPid": nativeAppPid.map(String.init),
                "sameApp": eventAppPid.flatMap { eventPid in nativeAppPid.map { String(eventPid == $0) } },
                "sameWorkspace": eventWorkspace.flatMap { eventWs in nativeWorkspace.map { String(eventWs == $0) } },
            ],
            level: isMismatch ? .error : .default,
        )

        if isMismatch, eventWindow != nil {
            emitFocusDebugLog(
                "focus-cache-candidate-event-first-sync",
                fields: focusDebugFields(windowId: axEvent.windowId, notification: axEvent.notification, reason: "candidate-only"),
            )
            /*
            Candidate action for dogfood analysis only:
            prefer the concrete AXFocusedWindowChanged event window over the racy global native-focus snapshot.

            if axEvent.notification == (kAXFocusedWindowChangedNotification as String), let eventWindow {
                _ = eventWindow.focusWindow()
                lastKnownNativeFocusedWindowId = eventWindow.windowId
                eventWindow.macAppUnsafe.lastNativeFocusedWindowId = eventWindow.windowId
                return
            }
            */
        }
    }

    if nativeFocused?.parent is MacosPopupWindowsContainer {
        emitFocusDebugLog(
            "focus-cache-skip-popup",
            fields: focusDebugFields(windowId: nativeFocused?.windowId, appId: nativeFocused?.app.rawAppBundleId),
        )
        return
    }
    // Native focus writes can briefly report another window from the same app
    // before the requested window becomes focused. Don't sync that transient
    // read back into AeroSpace's logical focus model.
    switch consumeSuppressedNativeFocusObservation(
        observedWindowId: nativeFocused?.windowId,
        appPid: nativeFocused?.app.pid,
    ) {
        case .suppressed:
            return
        case .matched, .none:
            break
    }
    emitFocusDebugLog(
        "focus-cache-update",
        fields: mergeFocusDebugFields(
            focusDebugFields(windowId: nativeFocused?.windowId, appId: nativeFocused?.app.rawAppBundleId),
            ["nativeChanged": String(nativeFocused?.windowId != lastKnownNativeFocusedWindowId)],
        ),
    )
    if nativeFocused?.windowId != lastKnownNativeFocusedWindowId {
        emitFocusDebugLog(
            "focus-cache-sync-logical-focus",
            fields: focusDebugFields(windowId: nativeFocused?.windowId, appId: nativeFocused?.app.rawAppBundleId),
        )
        _ = nativeFocused?.focusWindow()
        lastKnownNativeFocusedWindowId = nativeFocused?.windowId
    }
    nativeFocused?.macAppUnsafe.lastNativeFocusedWindowId = nativeFocused?.windowId
}

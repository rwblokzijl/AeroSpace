@MainActor private var lastKnownNativeFocusedWindowId: UInt32? = nil

@MainActor
func getLastKnownNativeFocusedWindowId() -> UInt32? {
    lastKnownNativeFocusedWindowId
}

/// The data should flow (from nativeFocused to focused) and
///                      (from nativeFocused to lastKnownNativeFocusedWindowId)
/// Alternative names: takeFocusFromMacOs, syncFocusFromMacOs
@MainActor func updateFocusCache(_ nativeFocused: Window?) {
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

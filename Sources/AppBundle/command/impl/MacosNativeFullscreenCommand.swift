import AppKit
import Common

/// Problem ID-B6E178F2: It's not first-class citizen command in AeroSpace model, since it interacts with macOS API directly.
/// Consecutive macos-native-fullscreen commands may not works as expected (because macOS may report correct state with a
/// delay), or may flicker
///
/// The same applies to macos-native-minimize command
struct MacosNativeFullscreenCommand: Command {
    let args: MacosNativeFullscreenCmdArgs
    /*conforms*/ var shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        guard let target = args.resolveTargetOrReportError(env, io) else { return false }
        guard let window = target.windowOrNil else {
            return io.err(noWindowIsFocused)
        }
        let prevState = try await window.isMacosFullscreen
        let newState: Bool = switch args.toggle {
            case .on: true
            case .off: false
            case .toggle: !prevState
        }
        emitFocusDebugLog(
            "macos-native-fullscreen-command-start",
            fields: mergeFocusDebugFields(
                focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                [
                    "workspace": window.nodeWorkspace?.name,
                    "layoutReason": String(describing: window.layoutReason),
                    "prevState": String(prevState),
                    "newState": String(newState),
                    "toggle": String(describing: args.toggle),
                ]
            ),
        )
        if newState == prevState {
            emitFocusDebugLog(
                "macos-native-fullscreen-command-noop",
                fields: mergeFocusDebugFields(
                    focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                    [
                        "workspace": window.nodeWorkspace?.name,
                        "state": String(prevState),
                    ]
                ),
            )
            if !args.failIfNoop {
                io.err((newState ? "Already fullscreen. " : "Already not fullscreen. ") +
                    "Tip: use --fail-if-noop to exit with non-zero exit code")
            }
            return !args.failIfNoop
        }
        emitFocusDebugLog(
            "macos-native-fullscreen-command-native-write",
            fields: mergeFocusDebugFields(
                focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                [
                    "newState": String(newState),
                ]
            ),
        )
        window.asMacWindow().setNativeFullscreen(newState)
        guard let workspace = window.visualWorkspace else {
            emitFocusDebugLog(
                "macos-native-fullscreen-command-missing-workspace",
                fields: focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
            )
            return io.err(windowIsntPartOfTree(window))
        }
        if newState { // Enter fullscreen
            emitFocusDebugLog(
                "macos-native-fullscreen-command-bind-fullscreen",
                fields: mergeFocusDebugFields(
                    focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                    [
                        "workspace": workspace.name,
                    ]
                ),
            )
            window.bind(to: workspace.macOsNativeFullscreenWindowsContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        } else { // Exit fullscreen
            switch window.layoutReason {
                case .macos(let prevParentKind):
                    emitFocusDebugLog(
                        "macos-native-fullscreen-command-exit-unconventional",
                        fields: mergeFocusDebugFields(
                            focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                            [
                                "workspace": workspace.name,
                                "prevParentKind": String(describing: prevParentKind),
                            ]
                        ),
                    )
                    try await exitMacOsNativeUnconventionalState(window: window, prevParentKind: prevParentKind, workspace: workspace)
                default:
                    emitFocusDebugLog(
                        "macos-native-fullscreen-command-relayout",
                        fields: mergeFocusDebugFields(
                            focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                            [
                                "workspace": workspace.name,
                                "layoutReason": String(describing: window.layoutReason),
                            ]
                        ),
                    )
                    try await window.relayoutWindow(on: workspace)
            }
        }
        emitFocusDebugLog(
            "macos-native-fullscreen-command-finish",
            fields: mergeFocusDebugFields(
                focusDebugFields(windowId: window.windowId, appId: window.app.rawAppBundleId),
                [
                    "workspace": window.nodeWorkspace?.name,
                    "layoutReason": String(describing: window.layoutReason),
                ]
            ),
        )
        return true
    }
}

## Summary

- Implement a deeper private focus repair path for issue `#101`
- Extend the existing `_SLPSSetFrontProcessWithOptions(...)` route with yabai/AutoRaise-style key-window primitives
- Keep the crash guard, gating, and logging around the private path intact

## Implementation choices

- Use the private path for the existing separate-spaces focus ambiguity:
  - target window is on another monitor, or
  - another same-app window is visible on another monitor while focusing the target window
- After the private front call, prefer a key-window repair primitive over the older public AX/AppKit follow-up
- Reuse the remembered last native focused same-app window id when available
- Keep the read-back suppression logic; it still addresses a real write-then-bad-read race
- Build on the shared suppression base branch for generic self-induced AX event suppression

## Scope refinement from dogfood testing

Issue `#101` was originally framed as a cross-monitor bug: when the same app has windows on different monitors/workspaces, switching to a workspace can focus the wrong same-app window. The maintainer's proposed private-API scope was intentionally narrow: only use it when "Displays have separate Spaces" is enabled and the target window is on a different monitor.

Dogfood testing found a slightly broader version of the same failure. Switching from workspace `4` to workspace `1` targeted the correct Work Brave window on workspace `1`, but the public focus path later accepted an `AXFocusedWindowChanged` for a Personal Brave window on visible workspace `201`. From AeroSpace's source/target monitor check this was not a cross-monitor focus, so the branch used the public path. From macOS/Brave's perspective, however, the app activation was still ambiguous because another same-process Brave window was visible on another monitor.

The updated assumption is: the private path is needed when public app activation can choose another visible same-app window. The guard is therefore broader than "target monitor differs from source monitor", but still narrower than "every multi-window app":

- keep the existing crash guard and disabled UserDefaults fallback
- require `NSScreen.screensHaveSeparateSpaces`
- require more than one monitor
- use the private path when the target monitor differs from the source monitor
- also use the private path when another same-app window is visible on a different monitor

Same-monitor multi-window cases without another visible same-app window on a different monitor still use the public path. That keeps the private API surface close to the observed failure mode instead of making all multi-window focus private by default.

## Tried and did not work reliably

- `private`
- `private + AXMain`
- `private + AXMain + AXRaise`
- `private + AXMain + AXRaise + activate`
- Carbon `SetFrontProcessWithOptions(...)`
- app-level `kAXFocusedWindowAttribute` writes
- setting `kAXFocusedAttribute = true` on focusable descendant elements

## What did work

- yabai/AutoRaise-style `SLPS` key-window primitives
- specifically, `SLPSPostEventRecordTo(...)` / `make_key_window(...)` repaired Brave's native focused window and focused UI element in the failing same-app scenario

## Open problem: Brave window creation can pull focus back to the old workspace

Dogfood testing exposed a separate Brave-specific race that is not fixed by this PR.

Observed scenario:

- Start on workspace `1`, where an existing Brave window lives.
- Switch to another workspace, for example `201`.
- Open a new Brave window.
- Sometimes Brave/macOS briefly focuses the already-existing Brave window on workspace `1` before the new window is fully modeled by AeroSpace.
- AeroSpace then accepts that native focus event and updates its logical focused workspace back to `1`.
- When the new window is later discovered and bound into the model, it can inherit the now-wrong `focus.workspace` and end up on workspace `1` instead of the workspace where the user initiated the open.

Relevant event/order in the failing trace:

1. `NSWorkspace.didActivateApplicationNotification` arrives for Brave through `GlobalObserver.onNotif`.
2. `GlobalObserver` schedules `scheduleRefreshSession(.globalObserver(NSWorkspace.didActivateApplicationNotification.rawValue), optimisticallyPreLayoutWorkspaces: true)`.
3. During `runRefreshSessionBlocking(...)`, `getNativeFocusedWindow()` returns an already-modeled Brave window on workspace `1`, not the new Brave window.
4. `updateFocusCache(_:)` emits `focus-cache-sync-logical-focus` and calls `nativeFocused.focusWindow()`, so AeroSpace's logical focus moves back to workspace `1`.
5. The new Brave window is still missing from the model at that point. It only appears later through the native-window refresh path:
   `refresh()` -> `MacApp.refreshAllAndGetAliveWindowIds(...)` -> `MacWindow.getOrRegister(...)` -> `model-window-registered`.
6. The new window binding code uses the current model/focus context, which may now be workspace `1`.

There can also be AX notifications in the same area:

- `kAXFocusedWindowChangedNotification` is handled by `refreshObs(...)` and schedules `scheduleRefreshSession(.ax(kAXFocusedWindowChangedNotification))`.
- `kAXWindowCreatedNotification` is also handled by `refreshObs(...)` and schedules `scheduleRefreshSession(.ax(kAXWindowCreatedNotification))`.

The race is not that these notifications are wrong individually. The problem is the ordering:

- `NSWorkspace.didActivateApplicationNotification` / `kAXFocusedWindowChangedNotification` can make `getNativeFocusedWindow()` report an existing Brave window on workspace `1`.
- `kAXWindowCreatedNotification` and/or the later `refresh()` pass may not yet expose the new Brave window as a modelable window.

The first path references an existing `MacWindow`, so `updateFocusCache(_:)` can confidently sync logical focus. The second path cannot bind the new window until it has a native window id and enough AX/CG state to pass through `MacWindow.getOrRegister(...)`.

From AeroSpace's point of view, the old Brave focus looks like a legitimate native focus change. Neither `NSWorkspace.didActivateApplicationNotification` nor `kAXFocusedWindowChangedNotification` tells us whether the focus happened because the user intentionally selected the old Brave window, or because Brave/macOS temporarily focused an old same-app window while creating a new one.

That ambiguity is why I am not adding a delay-based fix here. A delay around `updateFocusCache(_:)` or after `NSWorkspace.didActivateApplicationNotification` could make this race less likely, but it would add latency to normal focus/workspace changes and still would not prove intent.

A cleaner future fix likely needs targeted provisional state around app activation and new-window discovery, so AeroSpace can distinguish:

- user-driven focus of an existing modeled window
- same-app activation/focus churn immediately preceding `kAXWindowCreatedNotification` / `MacWindow.getOrRegister(...)`

For now, the branch includes the mouse workspace-focus adjustment because it directly relates to cross-monitor focus behavior, but this Brave new-window placement race remains unsolved.

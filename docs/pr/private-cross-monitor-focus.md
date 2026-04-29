## Summary

- Implement a deeper private focus repair path for issue `#101`
- Extend the existing `_SLPSSetFrontProcessWithOptions(...)` route with yabai/AutoRaise-style key-window primitives
- Keep the crash guard, gating, and logging around the private path intact

## Implementation choices

- Use the private path only for the existing cross-monitor / separate-spaces scenario
- After the private front call, prefer a key-window repair primitive over the older public AX/AppKit follow-up
- Reuse the remembered last native focused same-app window id when available
- Keep the read-back suppression logic; it still addresses a real write-then-bad-read race
- Include the mouse workspace-focus adjustment in this branch because dogfood testing made the old focus-stealing race easier to trigger after the private focus changes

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

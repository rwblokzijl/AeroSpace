## Summary

- Fix issue `#101`: same-app window focus can land on the wrong native window when `Displays have separate Spaces` is enabled.
- Keep the existing public AX/AppKit focus path as the default and fallback.
- Add a gated private WindowServer focus path for same-app multi-window focus repair under separate Spaces.
- Treat the original cross-monitor repro as the primary case, but also cover same-monitor multi-window cases observed during dogfood where macOS kept keyboard focus on another same-app window.
- Add crash-guard defaults and logs so the private path can be disabled automatically after a suspected crash.
- Include the mouse workspace-focus adjustment in this branch because dogfood testing showed the old focus-stealing race interacting with the private focus path.

## Problem

The failure is not just that AeroSpace chooses the wrong workspace. AeroSpace can have the correct logical focus and can visually raise the intended window, while macOS still reports a different same-app window as the native focused window. In that state keyboard input goes to the wrong browser window.

Concrete Brave repros used during dogfood testing:

- `201 -> 202 -> 3 -> 1`
- `201 -> 202 -> 3 -> 101`
- `202 -> 1 -> 9 -> 201`

The recurring bad state was: the target workspace/window was visually selected or raised, but `AXFocusedWindow` / keyboard focus still belonged to another Brave window. The original repros were cross-monitor, but the underlying failure is same-app multi-window native focus ambiguity rather than monitor movement by itself.

This is distinct from an empty-workspace observation where macOS may keep another native window focused. That case is expected and is not the bug fixed here.

## Implementation Choices

- The private path is only considered when `NSScreen.screensHaveSeparateSpaces == true`, there is more than one monitor, the target monitor is known, and the crash guard has not disabled the feature.
- The private path is selected when either the source and target monitors differ, or the target app has multiple windows. This keeps the original cross-monitor fix while covering the same-app multi-window focus ambiguity observed during dogfood.
- Same-monitor single-window focus still skips the private path.
- `MacApp.nativeFocus(_:)` still computes the private decision first, logs it, and falls back to the public path when the private path is not selected or fails synchronously.
- The private path still starts with `kAXMainAttribute` so AX state is aligned with the intended target before invoking private WindowServer primitives.
- The public path remains unchanged outside the gated scenario: `kAXMainAttribute`, `kAXRaiseAction`, and `NSRunningApplication.activate(options: .activateIgnoringOtherApps)`.
- The read-back suppression logic stays in place because dogfood traces showed a real write-then-bad-read race where macOS briefly reported the old same-app focused window after AeroSpace had selected the target.

## Private APIs Used

- `_SLPSSetFrontProcessWithOptions(ProcessSerialNumber*, UInt32 windowId, UInt32 mode)` is used as the window-specific fronting primitive. It is stronger than app-level activation because it carries a concrete window id.
- `SLPSPostEventRecordTo(...)` is used through yabai/AutoRaise-style key-window repair code. In dogfood testing this was the step that made Brave's native focused window and focused UI element match the intended target reliably.
- The wrapper resolves `pid -> ProcessSerialNumber` before calling the private fronting primitive and returns `false` on any synchronous failure.

These are private SkyLight / WindowServer APIs. They are not stable public AppKit or Accessibility contracts. The implementation therefore keeps them narrowly gated, logged, crash-guarded, and backed by the existing public fallback.

## Crash Guard And Observability

- Before entering the private call, AeroSpace writes a pending UserDefaults key and synchronizes it.
- After the private call returns successfully, AeroSpace clears the pending key and synchronizes it.
- On startup, if the pending key is still set, AeroSpace assumes the previous run may have crashed in the private path, clears pending, sets the disabled key, and keeps using the public path.
- There is no prompt, config option, or normal UI surface in this PR.
- Relevant logs include private-path selection, success, synchronous failure with public fallback, startup crash-guard disable, disabled-state skip, source/target monitor points, app/window ids, app window count, and separate-spaces state.

## Tried And Rejected

- Pure `_SLPSSetFrontProcessWithOptions(...)` without key-window repair: improved visible selection but did not reliably repair keyboard focus.
- `private + AXMain`: not enough to guarantee same-app keyboard focus.
- `private + AXMain + AXRaise`: raised the correct window more often, but focus could still remain on the wrong same-app window.
- `private + AXMain + AXRaise + activate`: could reactivate the wrong MRU same-app window after earlier steps selected the target.
- Carbon `SetFrontProcessWithOptions(...)`: app/process-level primitive, not sufficiently window-specific.
- App-level `kAXFocusedWindowAttribute` writes: `AXUIElementSetAttributeValue(...)` could return success while Brave still did not move real keyboard focus.
- Setting `kAXFocusedAttribute = true` on descendant elements: did not reliably repair the owning window focus.
- Delay/retry-only fixes: made races less likely in isolated cases but added latency and did not prove user intent.

## What Worked

- The combination of private window-specific fronting and yabai/AutoRaise-style key-window repair made the focused native window and focused UI element match the target in the failing Brave scenarios.
- In successful dogfood runs, logs showed the private path selected and succeeding, and native focus dumps showed `AXFocusedWindow` on the intended target instead of the old same-app window.
- Targeted gating and crash-guard tests cover the decision logic and UserDefaults state transitions.

## Validation Notes

- Unit coverage exists for private-path gating: separate spaces off, single monitor, missing target monitor, same-monitor single-window app, disabled state, cross-monitor, and same-monitor multi-window app.
- Crash-guard tests cover pending-before-call, pending-cleared-after-success, and startup pending-to-disabled transition.
- Earlier full test validation passed with `154` tests and no failures after the issue `#101` focus fix. Re-run before opening the PR because the current dogfood branch has additional local edits.
- Live validation was done with Brave because it reproduced the same-app focus bug reliably on this machine.

## Related But Out Of Scope

Dogfood testing also found a separate Brave/native-fullscreen window-creation problem. When a Brave native fullscreen window is the recent same-app context, opening a new Brave window can create a visible relationship with that fullscreen session. The old fullscreen window may slide away or report `onscreen=-1`, and the new window may appear in the fullscreen context before AeroSpace can move it normally.

That fullscreen issue is not fixed by this PR. Research and a local workaround script exist separately, but the runtime fix was intentionally not included here because restoring the old fullscreen window and breaking the fullscreen-session association were not reliable enough.

## Reviewer Notes

- The main review risk is private API usage. The code is intentionally guarded and has a public fallback.
- The same-monitor multi-window gate is intentional: the private path is solving stale same-app native focus, and cross-monitor movement is one strong way to trigger that bug, not the only condition where it can happen.
- If maintainers prefer the smallest possible first PR, this can be narrowed back to strict cross-monitor gating, but that would leave the same-monitor multi-window dogfood failure mode untreated.
- The mouse workspace-focus change is included because it addresses a focus-stealing path that became visible while testing this branch. It can be split out if maintainers prefer a smaller PR.

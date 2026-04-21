# Issue #101 Native Focus Notes

This document captures the current understanding of the native focus paths involved in issue `#101`, what each call is supposed to do, what it does not guarantee, and which macOS / AeroSpace feedback loops it triggers.

The goal is to make the current behavior debuggable without having to rediscover the call graph from scratch.

## Problem Summary

The relevant failure mode is:

- AeroSpace logically focuses workspace `X`
- AeroSpace may also visually bring the correct window on workspace `X` to the front
- but macOS still reports a different window of the same app as the currently focused native window
- keyboard input can then go to the wrong same-app window on another workspace/monitor

The currently observed concrete variant is:

- AeroSpace ends on workspace `201` with Brave window `88553`
- but native macOS focus can still point to Brave window `88675` on workspace `1`

This is distinct from the "empty workspace" case where macOS may still keep another window focused. That case is expected and not the target of this document.

## Relevant Files

- [Sources/AppBundle/tree/MacApp.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:114)
- [Sources/AppBundle/util/PrivateCrossMonitorFocus.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/PrivateCrossMonitorFocus.swift:1)
- [Sources/AppBundle/util/accessibility.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/accessibility.swift:225)
- [Sources/AppBundle/focusCache.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focusCache.swift:1)
- [Sources/AppBundle/layout/refresh.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/refresh.swift:52)
- [Sources/AppBundle/util/MacOsEventSuppression.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/MacOsEventSuppression.swift:1)
- [Sources/AppBundle/GlobalObserver.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/GlobalObserver.swift:1)
- [Sources/PrivateApi/include/private.h](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/PrivateApi/include/private.h:1)
- [Sources/PrivateApi/include/private.m](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/PrivateApi/include/private.m:1)
- [script/inspect-focus-state.sh](/Users/wessel.blokzijl/tmp/AeroSpace/script/inspect-focus-state.sh:1)

## Native Focus Paths

### Public focus path

Entry point:

- [MacApp.nativeFocus](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:114)

Current public sequence:

1. `window.set(Ax.isMainAttr, true)`
2. `AXUIElementPerformAction(window, kAXRaiseAction)`
3. `nsApp.activate(options: .activateIgnoringOtherApps)`

Code:

- [MacApp.swift:127-143](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:127)

Intent:

- make the target window main
- raise it above sibling windows
- activate the application so it becomes frontmost and should receive keyboard input

What it seems to do well:

- often works for same-monitor focus changes
- usually results in the target app becoming frontmost
- usually updates the focused UI element inside the target window

What it does not guarantee:

- window-specific selection when the same app has multiple windows on multiple monitors/spaces
- that macOS will not reactivate a different MRU window of the same app

What it triggers in AeroSpace:

- `NSWorkspaceDidActivateApplicationNotification`
- sometimes `AXFocusedWindowChanged`
- the general refresh cycle can re-read native focus and feed it back into `updateFocusCache`

### Fast public path

Current condition:

- separate spaces is off, or there is only one monitor
- and `lastNativeFocusedWindowId == windowId` or the app has only one window

Current sequence:

1. `nsApp.activate(options: .activateIgnoringOtherApps)`

Code:

- [MacApp.swift:218-223](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:218)

Intent:

- skip AX work when it is likely unnecessary

What it does:

- app-level activation only

What it does not do:

- no explicit window raise
- no explicit AX main/focused window update

### Private cross-monitor path

Entry point:

- [MacApp.swift:167-217](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:167)

Current gating:

- `NSScreen.screensHaveSeparateSpaces == true`
- more than one monitor
- source monitor differs from target monitor
- workaround not disabled

Code:

- [PrivateCrossMonitorFocus.swift:38-69](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/PrivateCrossMonitorFocus.swift:38)

Current private sequence:

1. `window.set(Ax.isMainAttr, true)`
2. `_SLPSSetFrontProcessWithOptions(psn, windowId, mode)` via `privateFocusWindow(...)`
3. `axApp.threadGuarded.set(Ax.focusedWindowAttr, (windowId, window))`
4. `AXUIElementPerformAction(window, kAXRaiseAction)`
5. `nsApp.activate(options: .activateIgnoringOtherApps)`

Code:

- [MacApp.swift:182-194](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:182)
- [PrivateCrossMonitorFocus.swift:107-123](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/PrivateCrossMonitorFocus.swift:107)
- [private.h:28-30](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/PrivateApi/include/private.h:28)
- [private.m:5-18](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/PrivateApi/include/private.m:5)

Intent:

- use a window-specific WindowServer focus path for cross-monitor same-app cases
- keep AX and AppKit state aligned after that lower-level fronting call

What it seems to do well:

- selects the correct target workspace much more reliably than app-only activation
- brings the correct same-app window to the front much more reliably

What it does not guarantee by itself:

- that the next native focus observation read back by AeroSpace will report the expected window
- that follow-up refreshes will not still see a different same-app window transiently

## Relevant AX / AppKit Operations

### `Ax.isMainAttr` (`kAXMainAttribute`)

Definition:

- [accessibility.swift:229-233](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/accessibility.swift:229)

Observed behavior:

- often becomes `true` on the target window
- does not imply `kAXFocusedAttribute == true`
- does not by itself guarantee keyboard focus

Practical reading:

- "main" is useful, but weaker than real input focus

### `Ax.focusedWindowAttr` (`kAXFocusedWindowAttribute`)

Definition:

- [accessibility.swift:264-268](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/accessibility.swift:264)

Current use:

- explicitly written in the private path after `_SLPSSetFrontProcessWithOptions`

Observed behavior:

- helps align the app AX object with the intended window
- still does not fully eliminate same-app focus bounce-backs on its own

Practical reading:

- stronger than `AXMain`
- still not the final authority when macOS later reports another focused window during refresh
- importantly: `AXUIElementIsAttributeSettable(app, kAXFocusedWindowAttribute)` reports `false`
  for Brave in direct native probes, even though `AXUIElementSetAttributeValue(...)` returns
  success. In practice that write did not move Brave's focus to the target window.

### `kAXRaiseAction`

Current use:

- public path
- private path
- carousel restack logic

Observed behavior:

- changes on-screen ordering
- useful for "bring to front"
- not sufficient to guarantee that typing goes there

Practical reading:

- raise affects stacking
- it is not equivalent to keyboard focus

### `NSRunningApplication.activate`

Current use:

- public path
- private path
- fast public path

Observed behavior:

- makes the app frontmost
- can still surface the wrong same-app window in multi-monitor/separate-spaces scenarios
- also triggers `NSWorkspaceDidActivateApplicationNotification`

Practical reading:

- necessary for real activation
- too coarse by itself for same-app multi-window disambiguation
- in a direct external probe where Codex was frontmost and Brave target window `88553`
  was not, `activate(...)` was the step that moved Brave's `AXFocusedWindow` back to `38061`
  after earlier AX writes had kept it on `88553`

### `_SLPSSetFrontProcessWithOptions`

Declaration:

- [private.h:28-30](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/PrivateApi/include/private.h:28)

Resolution:

- [private.m:7-15](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/PrivateApi/include/private.m:7)

Observed behavior:

- much better at selecting the intended window across monitors
- still needs AX/AppKit follow-up to make the rest of the focus stack coherent

Practical reading:

- this is the best candidate for "window-specific native fronting"
- but it is not the end of the story because AeroSpace later reads native focus back from macOS
- direct live deep snapshots show that for Brave, the private WindowServer fronting call can
  itself already surface the wrong same-app window (`88675`) before AeroSpace performs any
  later `activate(...)`

## AeroSpace Feedback Loops

### `runLightSession(...)`

Code:

- [refresh.swift:52-89](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/refresh.swift:52)

Important sequence:

1. read native focused window via `getNativeFocusedWindow()`
2. call `updateFocusCache(nativeFocused)`
3. run the command body
4. recompute logical focus
5. if `focusBefore != focusAfter`, call `focusAfter?.nativeFocus()`
6. schedule a refresh session

Critical detail:

- AeroSpace both reads native focus from macOS and writes native focus back to macOS inside the same high-level loop
- this makes it very easy to get into a self-reinforcing race if the read-back is temporarily wrong

### `updateFocusCache(...)`

Code:

- [focusCache.swift:11-44](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focusCache.swift:11)

Current responsibility:

- take the currently observed native focused window and sync AeroSpace's logical focus to it

Critical detail:

- if native macOS reports the wrong same-app window even briefly, AeroSpace can move its logical focus to the wrong workspace/window

### `GlobalObserver`

Code:

- [GlobalObserver.swift:4-120](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/GlobalObserver.swift:4)

Relevant incoming notifications:

- `NSWorkspaceDidActivateApplicationNotification`
- `NSWorkspaceActiveSpaceDidChangeNotification`
- app hide/unhide/launch/terminate notifications

Critical detail:

- `NSWorkspaceDidActivateApplicationNotification` is especially important because both public and private focus paths call `nsApp.activate(...)`
- that means AeroSpace will often receive an app-activation callback immediately after its own focus call

### AX observer path

Code:

- [refresh.swift:139-158](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/refresh.swift:139)

Relevant notification:

- `kAXFocusedWindowChangedNotification`

Critical detail:

- this path already had suppressions for known intentional focus changes
- but issue `#101` proved that not all focus bounce-backs come through AX notifications
- some come from the later `getNativeFocusedWindow()` read during refresh

## Existing Suppression Mechanisms

### AX event suppression

Code:

- [MacOsEventSuppression.swift:113-166](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/MacOsEventSuppression.swift:113)

Purpose:

- suppress known intentional `AXFocusedWindowChanged` events

Existing use cases:

- `nativeRaise`
- carousel restack (`carouselRestack`)

Strength:

- good for known AX callback noise

Limitation:

- does not help if the wrong window comes back via `getNativeFocusedWindow()` during refresh rather than through an AX callback

### Native focus expectation suppression

Code:

- [MacOsEventSuppression.swift:168-220](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/MacOsEventSuppression.swift:168)
- [focusCache.swift:19-27](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focusCache.swift:19)
- [MacApp.swift:127-132](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:127)
- [MacApp.swift:176-180](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:176)

Purpose:

- after AeroSpace requests native focus for app `P` and window `W`, remember briefly that `W` is the expected native result
- if macOS immediately reports a different window of the same app during the TTL, ignore that observation

Current behavior:

- if the observed window matches the expected one, consume the expectation and allow sync
- if the observed window is different, suppress the observation
- if there is no app context, do not suppress; this was tightened to avoid over-suppressing unrelated `nil` reads

Observed value:

- this directly addresses the case where AeroSpace lands on workspace `201`, but macOS transiently still reports Brave window `88675` on workspace `1`

## Deep Step Instrumentation

Deep native-focus step snapshots are available as an opt-in debugging mode.

Relevant code:

- [FocusDebug.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/util/FocusDebug.swift:1)
- [MacApp.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/MacApp.swift:127)

Enable it by starting the debug app with:

```bash
AEROSPACE_DEBUG_FOCUS_DEEP=1 AEROSPACE_DEBUG_FOCUS_STEP_DELAY_MS=250 ./.debug/AeroSpaceApp
```

Behavior:

- logs a `deep-focus-snapshot` after each important focus step
- can optionally sleep between steps to let macOS settle before sampling state

Current private-path stages:

- `private.before`
- `private.after-main`
- `private.after-private-front`
- `private.after-focused-window`
- `private.after-raise`
- `private.after-activate`

Current public-path stages:

- `public.before`
- `public.after-main`
- `public.after-raise`
- `public.after-activate`

Each deep snapshot currently records:

- AeroSpace logical focus
- AeroSpace remembered native focus
- frontmost app
- AX focused window id/title/main/focused
- AX focused UI element window/role/title
- visible workspaces

This mode is intentionally heavyweight and is meant only for live debugging.

## Current Observations From Manual Experiments

### Observation 1: visual correctness is not enough

We repeatedly observed states where:

- AeroSpace focused workspace/window matched the intended target
- the frontmost app also matched the intended app
- but native AX focused window still pointed to a different same-app window

That is the direct explanation for "it looks selected, but typing goes elsewhere".

### Observation 2: `AXMain == true` does not imply actual input focus

In many snapshots:

- `focused-window.main == true`
- `focused-window.focused == false`

This confirms that "main" is not enough for our purpose.

### Observation 3: the real typing target is often visible in `focused-ui`

When the OS was behaving correctly:

- `focused-ui.windowId` matched the intended window
- `focused-ui.focused == true`

When the OS was behaving incorrectly:

- `focused-ui.windowId` and/or `focused-window.windowId` remained attached to the previous same-app window

### Observation 4: the critical bad read often happens after AeroSpace's own focus write

The problematic sequence is often:

1. AeroSpace issues native focus to the intended window
2. that focus call succeeds
3. app activation / observer callbacks / refreshes fire
4. AeroSpace asks macOS again which window is focused
5. macOS returns the wrong same-app window
6. `updateFocusCache(...)` used to believe that result and pull logical focus back

### Observation 5: empty-workspace native focus mismatch is expected noise

When switching to a workspace with no real focused window:

- AeroSpace can have no focused window
- macOS can still report the previous native focused window

This is expected and not the issue we are targeting.

### Observation 6: why this became visible now

Before the private path, the typical failure mode was often more coarse:

- the wrong same-app window was brought forward early
- AeroSpace appeared to land on the wrong workspace or the wrong instance immediately

After introducing the private path:

- the correct target window is selected much more often
- but the remaining mismatch has become more precise:
  the intended workspace/window can be visually correct while macOS native focus still points at the previous same-app window

So this is not necessarily a brand new bug introduced by the private path. A more accurate framing is:

- the private path solved the larger "wrong same-app window comes forward" problem often enough
- which exposed the smaller and deeper "OS focused window / focused UI element still lags behind" problem much more clearly

### Observation 7: app-level AX focused-window writes are not a reliable fix

Direct native probes against Brave showed:

- `AXUIElementIsAttributeSettable(app, kAXFocusedWindowAttribute) == false`
- `AXUIElementIsAttributeSettable(app, kAXFocusedUIElementAttribute) == false`
- writes to `kAXFocusedWindowAttribute` on the app can still return success
- but in the failing Brave scenario those writes did not move either
  `AXFocusedWindow` or `AXFocusedUIElement` to the target window

Practical reading:

- "just set focusedWindow" is not a dependable repair step for Chromium/Brave

### Observation 8: writable `AXFocused` descendants also did not repair Brave

In the failing Brave state (`88553` intended, `88675` actually focused), we traversed focusable
descendants under the target window and found multiple elements where:

- `AXUIElementIsAttributeSettable(element, kAXFocusedAttribute) == true`
- `AXUIElementSetAttributeValue(element, kAXFocusedAttribute, true)` returned success

Those writes still did not move:

- `AXFocusedWindow`
- `AXFocusedUIElement`

away from Brave window `88675`.

Practical reading:

- the accessibility tree exposes focusable descendants,
  but setting `AXFocused=true` on those descendants was not sufficient to retarget keyboard focus
  in Brave

### Observation 9: `AXMain` can help in some direct probes, but not in the failing live Brave path

Two direct probes gave different outcomes:

- when Brave was already frontmost and the focus stack was relatively simple, setting
  `kAXMainAttribute = true` on target window `88553` immediately moved both
  `AXFocusedWindow` and `AXFocusedUIElement` to `88553`
- in the full live failing repro (`202 -> 1 -> 9 -> 201`), after the private path had already
  surfaced Brave `88675`, re-applying `AXMain` to `88553` did not move native focus away from `88675`

Practical reading:

- `AXMain` is the strongest public signal we have seen so far for retargeting same-app focus
- but it is still state-dependent and not reliable enough on its own once Brave is already in
  the broken cross-workspace state

### Observation 10: current status of likely fix directions

What now looks plausible:

- keep the native-focus expectation suppression, because the write-then-bad-read race is real
- continue using the inspect/deep-log tooling to distinguish window-selection bugs from
  keyboard-focus bugs
- explore whether Chromium-specific behavior can be influenced through a different native path,
  because generic AX writes appear too weak

What currently looks weak:

- relying on `activate(...)` to preserve the intended same-app window
- relying on app-level `kAXFocusedWindowAttribute` writes
- relying on descendant `kAXFocusedAttribute = true` writes alone

### Observation 11: tested private-plus-public repair sequences did not recover Brave

We tested the following repair variants from the already-broken state:

- `private -> main -> raise`
- `private -> main`
- `private only`
- `private -> main -> raise -> conditional activate`
- `private -> main -> raise -> activate`

Measured outcome:

- none of these variants moved Brave's native focus from window `88675` to target window `88553`
- when the state was already broken, `AXFocusedWindow` and `AXFocusedUIElement` stayed attached
  to `88675`

Practical reading:

- combining the current private call with the existing public primitives is not enough by itself
- the remaining problem is not just "wrong ordering of known calls"
- the next useful hypotheses need to involve either:
  - a different native primitive
  - a stronger app-specific heuristic
  - or accepting that AeroSpace can mitigate the read-back race but not fully force Brave's
    keyboard focus in this state

### Observation 12: yabai / AutoRaise style SLPS key-window primitives are the first ones that worked

AutoRaise's `EXPERIMENTAL_FOCUS_FIRST` path uses code adapted from yabai. The relevant pieces are:

- `_SLPSSetFrontProcessWithOptions(...)`
- `window_manager_make_key_window(...)`
- `SLPSPostEventRecordTo(...)`

Source pointers:

- AutoRaise README mentions `EXPERIMENTAL_FOCUS_FIRST` as an undocumented private-API feature
- AutoRaise source calls `_SLPSSetFrontProcessWithOptions(...)`
- AutoRaise source then calls `window_manager_make_key_window(...)`
- `window_manager_focus_window_without_raise(...)` also uses `SLPSPostEventRecordTo(...)`

We reproduced these primitives locally outside AeroSpace and tested them on the failing Brave case.

Key result:

- the yabai/AutoRaise style `focus_without_raise` route moved both
  `AXFocusedWindow` and `AXFocusedUIElement` from Brave window `88675`
  to target window `88553`

This is the first tested primitive family that actually repaired the broken same-app keyboard focus.

### Observation 13: `make_key_window` appears to be the strongest minimal sub-primitive

We then split the yabai/AutoRaise route into smaller pieces:

- focus events only (`SLPSPostEventRecordTo(...)` sequence)
- `make_key_window(...)` only
- focus events plus `make_key_window(...)`

Observed behavior:

- `make_key_window(...)` by itself was sufficient in at least one direct Brave probe where the
  app was already frontmost but the wrong Brave window had keyboard focus
- the full `focus_without_raise` route also worked
- the pure event-posting route alone was not clearly useful in the same way

Practical reading:

- the most promising next implementation direction is:
  - keep `_SLPSSetFrontProcessWithOptions(...)`
  - add a compat wrapper for `SLPSPostEventRecordTo(...)`
  - implement `window_manager_make_key_window(...)`
  - try calling `make_key_window(...)` immediately after the private front call in AeroSpace

This is now a stronger candidate than any combination of:

- `AXMain`
- `AXFocusedWindow`
- `AXRaise`
- `NSRunningApplication.activate(...)`

## Practical Heuristics Going Forward

When debugging a focus problem, distinguish these layers explicitly:

- AeroSpace logical focus:
  workspace and window from the CLI
- Native app activation:
  `NSWorkspace.shared.frontmostApplication`
- Native focused window:
  AX `kAXFocusedWindowAttribute`
- Actual text input target:
  AX `kAXFocusedUIElementAttribute`

The most useful single command right now is:

```bash
./script/inspect-focus-state.sh
```

That script combines all of the above and is the fastest way to see whether we have:

- a logical-focus bug
- a native window-selection bug
- or a keyboard-focus/UI-element bug

## Fullscreen Testing Protocol

For the native-fullscreen / empty-workspace bug, AeroSpace state alone is not enough to validate a fix.

The earlier bad test method was:

- switch to an empty workspace
- inspect only:
  - AeroSpace focused workspace/window
  - AX focused window / focused UI element
- conclude the bug was fixed if those looked correct

Why that is insufficient:

- AeroSpace can report the logical workspace/window correctly while macOS still renders or routes the
  real app/window on another Space
- AX focus can also look temporarily correct without proving that the new window actually opened on
  the intended Space
- especially for native fullscreen, the real failure is often "where macOS rendered the window / which
  Space owns it", not just "what AeroSpace thinks" or "which AX window is focused"

The correct test method for this bug is:

1. First verify that there is an actual native fullscreen source window.
   Required check:
   - `list-windows --all` must show the source window with `window-layout = macos_native_fullscreen`

2. Then switch to a workspace that is truly empty in AeroSpace.
   Required check:
   - focused workspace is the target empty workspace
   - no focused AeroSpace window

3. Then verify the native empty-workspace handoff.
   Required checks:
   - inspect `frontmost app`
   - inspect `AXFocusedWindow`
   - inspect `AXFocusedUIElement`
   - confirm that macOS no longer reports the old fullscreen Brave window as the active native target

4. Only then create the new window.
   For this bug, prefer a command that actually creates a new window, not just a generic app activate.

5. Then validate the actual location of the new window, not only the logical workspace assignment.
   Required checks:
   - the newly created window id
   - the workspace AeroSpace assigned to it
   - the frontmost app / AX focused window / AX focused UI element
   - and a real macOS-visible signal that the window is on the intended Space

For live testing on this machine, the best practical macOS-visible signal is:

- whether the user actually remains on the intended workspace after window creation
- whether the new window is visibly present there
- whether the original fullscreen Space did not steal the session back

In short:

- wrong test: "AeroSpace says workspace 3 and AX says Brave, therefore fixed"
- right test: "the source window was truly native fullscreen, the empty workspace truly detached from
  that fullscreen context, and the newly created window actually appeared on the intended Space"

## Short Conclusions

- `raise` is about stacking, not real focus
- `AXMain` is not real focus
- `AXFocusedWindow` is stronger, but still not enough if later refreshes read back the wrong native window
- `activate` is necessary, but app-level and too coarse on its own
- `_SLPSSetFrontProcessWithOptions` is the most promising window-specific primitive, but AeroSpace must guard the read-back path afterward
- issue `#101` is fundamentally a write-then-bad-read problem, not only a "which write call should we use?" problem

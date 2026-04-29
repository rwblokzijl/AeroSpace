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

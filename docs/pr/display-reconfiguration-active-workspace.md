# Display Reconfiguration Active Workspace Repair

Dogfood testing found that AeroSpace can crash after unlock or display reconfiguration with an infinite recursion in `Monitor.activeWorkspace`.

This local change makes that path linear: `activeWorkspace` now checks the cache, attempts one monitor/workspace rearrangement, checks the cache again, and falls back without recursing if the monitor still has no active workspace.

## Problem

The old implementation intentionally used recursion as a "repair once, then retry" shortcut. That is reasonable only if `rearrangeWorkspacesOnMonitors()` always repopulates `screenPointToVisibleWorkspace` for the monitor.

Crash reports on this machine showed that assumption can fail during monitor churn:

- `AeroSpace-2026-04-24-164927.ips`
- `AeroSpace-2026-04-26-113400.ips`
- `AeroSpace-2026-04-27-113628.ips`
- `AeroSpace-2026-04-30-122724.ips`
- `AeroSpace-2026-04-30-134900.ips`

All showed a stack overflow / `SIGSEGV` with roughly 87k recursive calls through `Monitor.activeWorkspace`.

The likely failure shape is:

1. `Monitor.activeWorkspace` cannot find the monitor in `screenPointToVisibleWorkspace`.
2. It calls `rearrangeWorkspacesOnMonitors()`.
3. Monitor/workspace assignment still fails for that monitor, likely because display state is transient or `workspace-to-monitor-force-assignment` rejects the candidate workspace.
4. The old code recursively calls `activeWorkspace` again.
5. The same state repeats until stack overflow.

## Proposed Solution

Make `Monitor.activeWorkspace` linear:

1. Check the current cache.
2. Try `rearrangeWorkspacesOnMonitors()` once.
3. Check the repaired cache.
4. If still missing and the monitor is still current, create a stub workspace for that monitor.
5. If the monitor appears stale, return the active workspace of the nearest current monitor.
6. If even that is unavailable, return the current focused workspace.

This does not fully solve the underlying monitor/workspace assignment failure, but it makes the failure mode non-fatal, reviewable, and debuggable. It also preserves the existing lazy-repair behavior when monitor rearrangement succeeds.

The first dogfood version replaced recursion with `dieT(...)`. That confirmed the failure shape, but it still killed AeroSpace after unlock when `onFocusedMonitorChanged` asked a stale `Monitor` for its active workspace. The current version logs the fallback path through `TraceDebug` instead.

## Upstream Context

This appears related to the same monitor-reconfiguration problem class as:

- https://github.com/nikitabobko/AeroSpace/issues/184
- https://github.com/nikitabobko/AeroSpace/issues/1613

Those older issues were fixed for earlier failure modes, but this dogfood crash is a post-fix variant where monitor rearrangement does not establish a valid active workspace and the retry path recurses until stack overflow.

## Alternatives

- Keep recursion and add a recursion counter.
  This would prevent stack overflow, but it keeps the control flow unnecessarily indirect.

- Return a stub workspace directly from `activeWorkspace` whenever repair fails.
  This avoids a crash, but risks silently creating a logically invalid monitor/workspace mapping if the monitor object is stale. The current version only creates a stub when the monitor point is still present in the current monitor list.

- Change `rearrangeWorkspacesOnMonitors()` so it always guarantees one active workspace per current monitor.
  This is probably the deeper correct fix, but it has more behavioral risk because it needs to decide how force-assigned workspaces behave during transient monitor states.

- Suppress refresh/layout work during display reconfiguration.
  This may avoid transient bad states, but it requires a reliable display-reconfiguration signal and would be broader than this narrow fix.

## TODO

- Dogfood the linear failure path and verify that AeroSpace no longer stack-overflows after unlock.
- If the diagnostic still triggers, capture the monitor list, `screenPointToVisibleWorkspace`, `visibleWorkspaceToScreenPoint`, and force-assignment decision that prevented repair.
- Investigate whether `rearrangeWorkspacesOnMonitors()` should have a force-assignment bypass for temporary stub workspaces during display churn.
- Investigate whether display reconfiguration should temporarily delay refresh/layout sessions.
- Decide whether this should be a standalone upstream PR or part of a broader display-reconfiguration stability PR.

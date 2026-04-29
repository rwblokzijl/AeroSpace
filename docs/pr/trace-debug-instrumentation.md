## Summary

- Add trace IDs across AeroSpace event handling, command execution, model mutation, refresh, and native macOS actions
- Make focus/debug logs easier to correlate after a visible desktop jump or delayed focus change
- Keep this branch personal/local unless explicitly promoted to an upstream PR

## Implementation choices

- Use task-local trace context so related logs carry the same `traceId` and `traceRoot`
- Propagate trace context through run-loop callbacks
- Add trace fields to existing `FocusDebug` output instead of creating a separate disconnected stream
- Log model mutations such as binding, garbage collection, and child order changes
- Log native write-side actions such as focus, raise, frame changes, fullscreen, minimize, and close
- Log model/native discrepancies during refresh

## Intended use

- Dogfood this branch through `local/dogfood-all`
- Reproduce an issue, then inspect unified logs around the visible glitch
- Use `traceId` to follow one event through scheduling, refresh, model changes, and native writes

## Not intended for upstream yet

- The instrumentation is intentionally broad and noisy
- It may be useful for diagnosis, but it should be trimmed before any upstream PR

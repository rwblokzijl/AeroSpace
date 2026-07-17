# Per-workspace initial root container layout

## Summary

This change adds `[[on-workspace-created]]` config blocks that let users choose the initial root container layout for matching workspaces.

The main use case is keeping workspace-specific layouts stable after restart without using `on-window-detected` rules that also affect newly opened windows later.

## User-facing behavior

```toml
[[on-workspace-created]]
if.workspace = '2'
initial-root-container-layout = 'accordion'

[[on-workspace-created]]
if.workspace-regex-substring = '^20'
initial-root-container-layout = 'tiles'
```

- Rules are evaluated in config order.
- The first matching rule wins.
- If no rule matches, AeroSpace falls back to `default-root-container-layout`.
- The rule only affects the initial root tiling container creation for a workspace. It does not rewrite an existing workspace layout.

## Implementation choices

- I used an event-style name to align with `on-window-detected`, but chose `created` instead of `detected` because workspaces are AeroSpace model objects rather than native macOS objects.
- I named the setting `initial-root-container-layout` instead of `default-root-container-layout` to make the lifecycle explicit: it only applies when the root container is first created.
- I intentionally did not add `check-further-rules` in v1. First-match-wins keeps the behavior simple and matches the default `on-window-detected` mental model.

## Future workspace settings

This branch intentionally implements only initial root container layout. The same `[[on-workspace-created]]` section could later support:

- per-workspace initial root container orientation
- per-workspace initial carousel direction
- per-workspace gaps or padding overrides
- per-workspace normalization preferences
- moving monitor assignment into this structure in a future design
- per-workspace startup behavior, such as persistence or eager restore

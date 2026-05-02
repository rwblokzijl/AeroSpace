# AGENTS.md

## Safe Testing Protocol

This repository is being developed on a machine that is actively used during development. AeroSpace can rearrange or interrupt the current desktop session, so testing must be split into safe and unsafe categories.

### Allowed without asking first

- Static code inspection and repository exploration
- Plain `swift build`
- CLI-only validation that does not launch, replace, or attach to the live AeroSpace app

### Allowed without asking first, but may modify generated or build state

- `build-debug.sh`
- `build-release.sh`
- `run-tests.sh`
- `run-swift-test.sh`
- `generate.sh`
- Unit and integration test commands that do not launch the live AeroSpace app
- CLI-only validation that does not attach to or restart the desktop window manager

### Must ask the user first

- Running `run-debug.sh`
- Running the built `AeroSpace.app` from `.debug` or `.release`
- Launching `AeroSpaceApp` directly
- Restarting, replacing, killing, or attaching to the live AeroSpace instance
- Running `install-from-sources.sh`
- Any manual or automated test that may move, resize, focus, minimize, or otherwise rearrange the user’s current windows
- Any test that depends on Accessibility interactions against the active desktop session

### Approval flow

Before any unsafe test:

1. State exactly which command will be run.
2. State the expected desktop impact in one sentence.
3. Wait for explicit user approval.

### Preferred validation order

1. Do static review first.
2. Run build-only validation next.
3. Run unit and non-desktop tests next.
4. Stop for user review of the code changes.
5. Only then request approval for live manual testing.

## Window Snapshots

A window snapshot is the saved AeroSpace live-server state needed to manually put the desktop back after restarting or replacing AeroSpace. It should include:

- all windows AeroSpace knows about
- each window's workspace, monitor, app, title, parent-container layout, and root-container layout
- all workspaces, their monitor assignment, visibility/focus flags, and root-container layout
- the focused workspace
- the focused window, if AeroSpace currently reports one
- CLI/server version information so client/server mismatches are visible

Snapshots are read-only CLI queries and are safe from a desktop-session perspective. They do not move, resize, focus, kill, launch, or restart anything.

Create a snapshot under `.window-snapshots/<timestamp>`:

```sh
SNAP=".window-snapshots/$(date '+%Y%m%d-%H%M%S')"
mkdir -p "$SNAP"

/opt/homebrew/bin/aerospace list-windows --all --json > "$SNAP/windows.json" 2> "$SNAP/windows.err"
/opt/homebrew/bin/aerospace list-workspaces --all --json > "$SNAP/workspaces.json" 2> "$SNAP/workspaces.err"
/opt/homebrew/bin/aerospace list-monitors --json > "$SNAP/monitors.json" 2> "$SNAP/monitors.err" || true

/opt/homebrew/bin/aerospace list-windows --focused --json > "$SNAP/focused-window.json" 2> "$SNAP/focused-window.err" || true
/opt/homebrew/bin/aerospace list-workspaces --focused --json > "$SNAP/focused-workspace.json" 2> "$SNAP/focused-workspace.err" || true

/opt/homebrew/bin/aerospace list-windows --all \
  --format '%{window-id} | %{app-name} | %{window-title} | ws=%{workspace} | focused_ws=%{workspace-is-focused} | visible_ws=%{workspace-is-visible} | layout=%{window-parent-container-layout} | root=%{workspace-root-container-layout} | monitor=%{monitor-name}' \
  > "$SNAP/windows.txt" 2> "$SNAP/windows-txt.err"

/opt/homebrew/bin/aerospace list-workspaces --all \
  --format '%{workspace} | focused=%{workspace-is-focused} | visible=%{workspace-is-visible} | monitor=%{monitor-name} | root=%{workspace-root-container-layout}' \
  > "$SNAP/workspaces.txt" 2> "$SNAP/workspaces-txt.err"

/opt/homebrew/bin/aerospace --version > "$SNAP/version.txt" 2> "$SNAP/version.err" || true
```

Add a small manifest after creating the files:

```sh
{
  printf 'created_at=%s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
  printf 'cwd=%s\n' "$(pwd)"
  printf 'source_branch=%s\n' "$(git branch --show-current)"
  printf 'source_head=%s\n' "$(git rev-parse HEAD)"
} > "$SNAP/manifest.txt"
```

Interpreting snapshot files:

- `windows.txt` is the fastest restore checklist.
- `windows.json`, `workspaces.json`, and `monitors.json` are the machine-readable source of truth.
- `focused-workspace.json` stores the workspace to return to after restart.
- `focused-window.json` stores the window to focus after restart when available.
- If `focused-window.json` is empty and `focused-window.err` says `No window is focused`, preserve that fact. Do not invent a focused window from the visible workspace.
- If `version.txt` reports a client/server mismatch, the snapshot still reflects the running AeroSpace server state. That is usually what is needed before replacing or restarting the app.

Restoring a snapshot is currently a manual process:

1. Start or restart AeroSpace.
2. Use `windows.txt` to check every listed window is still on its recorded workspace.
3. Move misplaced windows back with `aerospace move-node-to-workspace <workspace>` while that window is focused.
4. Use the recorded `root=` and `layout=` values to restore workspace/container layouts with `aerospace layout ...`.
5. Return to the recorded focused workspace with `aerospace workspace <workspace>`.
6. If `focused-window.json` contains a window, focus that same window manually or with an appropriate `focus`/workspace navigation command.
7. Re-run the snapshot commands and compare `windows.txt`, `workspaces.txt`, and the focus files against the original snapshot.

Important limitation: current public CLI output does not expose a full recursive tree dump. The snapshot captures workspace membership, window order as listed by AeroSpace, parent layout, and root layout, but nested split/container structure may need to be reconstructed manually from the visible desktop or additional debug output.

### Notes for AeroSpace feature work

- Prefer coverage through parser, config, command, and layout unit tests before considering a live app run.
- `build-debug.sh`, `build-release.sh`, and `run-tests.sh` are non-live validation steps, but they can regenerate tracked files or otherwise modify repository/build state.
- `build-release.sh` is safe from a desktop-session perspective, but it signs binaries, runs Xcode app-bundle builds, and creates release packaging outputs in `.release/`.
- `install-from-sources.sh` is unsafe for a shared development machine because it uninstalls the existing Homebrew-installed `aerospace` before installing the local build.
- `run-debug.sh` uses the normal AeroSpace config resolution rules unless a custom config is passed explicitly. By default, the debug app will read `~/.aerospace.toml` or `${XDG_CONFIG_HOME}/aerospace/aerospace.toml`, so it can affect the user's real desktop session with their real config.
- On this machine, non-interactive shells may pick `/usr/bin/ruby` 2.6 and fail Bundler with `Could not find 'bundler' (4.0.6)`. Use the project rbenv Ruby explicitly for docs/release/install commands that touch Bundler: `RBENV_VERSION=3.3.6 PATH="$HOME/.rbenv/shims:$PATH" ./script/install-dep.sh --bundler`, and apply the same prefix to `./build-docs.sh`, `./build-release.sh`, or `./install-from-sources.sh` when needed.
- If `swiftly run swift` fails because `.swift-version` names a missing toolchain, install the exact repo version with `swiftly install "$(cat .swift-version)"`. This is the preferred fix over bypassing `.swift-version`.
- If `install-from-sources.sh` fails because `brew install-path` is unknown while `brew-install-path` is already installed, run `brew link nikitabobko/tap/brew-install-path`. If a stale `aerospace-dev` cask blocks reinstall with an existing app in the Caskroom, `brew uninstall --cask --force aerospace-dev` has been validated as the clean Homebrew cleanup path.
- To avoid unrelated Homebrew auto-update churn during local installs, prefer `HOMEBREW_NO_AUTO_UPDATE=1 RBENV_VERSION=3.3.6 PATH="$HOME/.rbenv/shims:$PATH" ./install-from-sources.sh --dont-rebuild` after a successful release build.
- If installing a branch from a temporary worktree, use a worktree path whose basename is exactly `AeroSpace`, for example `/tmp/AeroSpace`. XcodeGen writes that basename into `AeroSpace.xcodeproj/project.pbxproj`; a path such as `/tmp/AeroSpace-install-trace` can create a generated project diff and make `install-from-sources.sh` stop at its uncommitted-files check.
- A clean one-shot install command from such a temporary worktree is: `HOMEBREW_NO_AUTO_UPDATE=1 RBENV_VERSION=3.3.6 PATH="$HOME/.rbenv/shims:$PATH" ./install-from-sources.sh`.
- After install, `/opt/homebrew/bin/aerospace --version` is a useful CLI-only sanity check. If it reports a client/server version mismatch, the app bundle and CLI were installed, but the currently running AeroSpace server is still the previous process. The user must restart AeroSpace for the installed build to run.
- To test with an isolated config, pass `--config-path /absolute/path/to/test-config.toml` to `run-debug.sh` or `AeroSpaceApp`. The explicit `--config-path` takes priority over the home-directory config locations.
- `--read-only` disables window-management behavior and is useful for inspection and model/query validation such as config inspection, listing commands, and command effects that can be observed through the debug process without writing to macOS.
- Validated behavior: `run-debug.sh --config-path /absolute/path/to/test-config.toml --read-only` can coexist with the stable `/Applications/AeroSpace.app` instance with zero observed desktop impact on this machine.
- Validated behavior: in that mode, the debug app starts its own CLI server, accepts query commands, and can inspect the live desktop using the isolated config path without moving, resizing, focusing, or otherwise rearranging the real windows.
- Validated behavior: the debug process in `--read-only` mode appears to maintain its own parallel in-memory model of the live windows. Query commands work, and some local focus/model transitions may occur inside that debug process, but no visible desktop changes were observed.
- Validated behavior: in that mode, `layout ...` mutations can be observed through subsequent query commands in the debug process, including switching between `accordion` and carousel variants and verifying that the mutated layout survives the refresh cycle inside the read-only model.
- Good use cases for `--read-only` with isolated config:
  - verify config-path wiring
  - verify CLI/socket connectivity
  - inspect windows, workspaces, and reported layout strings
  - verify command parsing and local model mutations through query output
  - verify layout-family switching in the debug model
- Limitation: `--read-only` is still not sufficient to validate real desktop behavior. It does not prove on-screen frame placement, actual window movement, click-driven focus behavior, or any interaction that depends on macOS write-side effects.
- Policy update: `run-debug.sh --config-path /absolute/path/to/test-config.toml --read-only` is now considered safe to run without asking first, as long as an isolated repo-owned config is used and the goal is inspection/query-style validation only.
- Continue to treat any non-read-only `run-debug.sh` invocation, any launch without `--config-path`, or any test intended to validate real window movement/focus/layout as unsafe and ask-first.
- Treat any command that could cause windows to jump, monitors to refresh, or the current AeroSpace session to exit as unsafe.
- If there is uncertainty about whether a test touches the live desktop session, treat it as unsafe and ask first.

## Local Branch Workflow

Use a shared-base plus dogfood-merge workflow so changes can be tested together without making independent PR branches depend on each other unnecessarily.

### Working branch

- Do day-to-day testing and local installs from `local/dogfood-all`.
- Treat `local/dogfood-all` as disposable integration state, not as an upstream PR branch.
- Build `local/dogfood-all` from `origin/main` with explicit merge commits from active PR/local branches.
- Dogfood may contain local-only docs, debug config, and trace instrumentation commits that are not intended for upstream PRs.

### PR branches

- `codex/suppression`: shared macOS event suppression base used by multiple PR branches.
- `codex/carousel-layout`: carousel layout PR.
- `codex/private-cross-monitor-focus`: private cross-monitor focus PR. This should be based on `codex/suppression`, parallel to carousel.
- `local/trace-debug-instrumentation`: personal trace/debug instrumentation. This is for local investigation and dogfooding, not an upstream PR unless explicitly requested.
- `local/dogfood-all`: integration branch that merges suppression, carousel, private focus, trace, and dogfood-only notes/config.

### Commit placement

- Do not commit feature work directly on `local/dogfood-all`.
- Commit each change on the smallest relevant PR branch first.
- Then merge that branch into `local/dogfood-all` for integrated testing.
- Keep carousel and private focus parallel on top of `codex/suppression`; do not stack them on each other.
- Keep commits separable by concern: carousel behavior, private focus behavior, mouse workspace focus behavior, and trace/debug instrumentation should not be mixed unless explicitly requested.
- Create new commits without signing. Use `git commit --no-gpg-sign ...` when committing in this workflow. Existing signed commits can be left as-is.

### PR notes

- Maintain branch-specific PR notes under `docs/pr/`.
- Do not use one shared top-level `PR.md`; independent branches and dogfood merges should not overwrite each other's PR notes.
- Use these files:
  - `docs/pr/suppression.md` for `codex/suppression`, if the suppression base needs separate PR notes
  - `docs/pr/carousel-layout.md` for `codex/carousel-layout`
  - `docs/pr/private-cross-monitor-focus.md` for `codex/private-cross-monitor-focus`
  - `docs/pr/trace-debug-instrumentation.md` for local dogfood trace/debug notes
- Each PR note file should describe only that branch's proposed change, not the entire local dogfood stack.
- When updating a branch, update only that branch's own note file so the diff remains reviewable.

## Trace Logging

The dogfood build may include local trace/debug instrumentation that writes to macOS Unified Logging.

### Reading logs

- Use `/usr/bin/log` explicitly. In interactive `zsh`, `log` can resolve differently and fail with confusing argument errors.
- Include `--info --debug`; otherwise debug trace entries may be omitted.
- Historical trace query:

```sh
/usr/bin/log show --info --debug --style compact --last 10m \
  --predicate 'subsystem == "bobko.aerospace" AND category == "TraceDebug"'
```

- Historical focus query:

```sh
/usr/bin/log show --info --debug --style compact --last 10m \
  --predicate 'subsystem == "bobko.aerospace" AND category == "FocusDebug"'
```

- Live trace stream:

```sh
/usr/bin/log stream --info --debug --style compact \
  --predicate 'subsystem == "bobko.aerospace" AND (category == "TraceDebug" OR category == "FocusDebug")'
```

- Narrow an incident by time and save to a temporary file before grepping. Unified logs are noisy, and direct terminal output is easy to truncate:

```sh
/usr/bin/log show --info --debug --style compact \
  --start '2026-04-29 15:25:00' \
  --end '2026-04-29 15:26:00' \
  --predicate 'subsystem == "bobko.aerospace" AND (category == "TraceDebug" OR category == "FocusDebug")' \
  > /tmp/aerospace-incident.log 2>/tmp/aerospace-incident.err

rg 'traceId=|traceRoot=|command-start|native-window|model-window|focus-cache|workspace|windowId=' /tmp/aerospace-incident.log
```

### Interpreting trace logs

- `traceId` links log lines emitted while handling the same event or command.
- `traceRoot` identifies where the flow started, for example `hotkey`, `socket-request`, `ax-event`, `global-event`, `global-left-mouse-up`, or `refresh`.
- `refreshEvent` shows the refresh cause currently being processed, for example `ax(AXFocusedWindowChanged)`, `ax(AXWindowCreated)`, `onFocusedMonitorChanged`, or `socketServer`.
- `FocusDebug` lines show both logical AeroSpace focus and native macOS focus:
  - `logicalWindowId` / `logicalWorkspace` are AeroSpace's current model focus.
  - `nativeWindowId` / `nativeWorkspace` are what macOS currently reports.
  - `focus-cache-sync-logical-focus` means AeroSpace accepted native focus and updated logical focus.
- `TraceDebug` model/native discrepancy lines are important for placement bugs:
  - `model-native-discrepancy-missing-model` means macOS has a window that AeroSpace has not modeled yet.
  - `native-window-detected` is the start of registering that native window.
  - `model-bind-request`, `model-bind-done`, and `model-window-registered` show which workspace/container AeroSpace chose for the new model window.
- `native-set-frame-request` and `native-set-frame-done` show write-side actions AeroSpace performed on macOS windows.
- `cancelledPrevious=true` or `CancellationError()` means another refresh/session superseded the current work. Check the later `traceId` before assuming the cancelled flow produced the final visible state.

### Useful incident patterns

- To debug a window ending up on the wrong workspace, search for that `windowId` and then inspect the first nearby `model-window-registered` line. Its `windowWorkspace` is the workspace AeroSpace assigned.
- If a new window is registered during `onFocusedMonitorChanged` or `AXFocusedWindowChanged`, compare the preceding `FocusDebug` lines. A native focus sync may have changed `focus.workspace` before the new-window binding happened.
- `AXWindowCreated` can be noisy for browser child windows. Treat it as a clue, not proof of the relevant user-visible window creation, unless it is followed by `missingModelCount=1` and `model-window-registered`.

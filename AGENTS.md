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

Use a stacked local workflow so changes can be dogfooded together while still producing clean PRs.

### Working branch

- Do day-to-day testing and local installs from `local/dogfood-all`.
- Treat `local/dogfood-all` as disposable integration state, not as an upstream PR branch.
- After committing a change to its relevant branch, rebase or merge `local/dogfood-all` forward so the installed build can contain all active work.

### PR branches

- `codex/carousel-layout`: carousel layout PR.
- `codex/private-cross-monitor-focus`: private cross-monitor focus PR. Mouse-driven workspace focus fixes belong here when they address the same cross-monitor focus behavior.
- `codex/trace-debug-instrumentation`: personal trace/debug instrumentation. This is for local investigation and dogfooding, not an upstream PR unless explicitly requested.

### Commit placement

- Do not commit feature work directly on `local/dogfood-all`.
- Commit each change on the smallest relevant PR branch first.
- Then replay that branch into `local/dogfood-all` for integrated testing.
- Keep commits separable by concern: carousel behavior, private focus behavior, mouse workspace focus behavior, and trace/debug instrumentation should not be mixed unless explicitly requested.

### PR notes

- Maintain branch-specific PR notes under `docs/pr/`.
- Do not use one shared top-level `PR.md` for stacked branches because rebases will overwrite or conflict on the same file.
- Use these files:
  - `docs/pr/carousel-layout.md` for `codex/carousel-layout`
  - `docs/pr/private-cross-monitor-focus.md` for `codex/private-cross-monitor-focus`
  - `docs/pr/trace-debug-instrumentation.md` for `codex/trace-debug-instrumentation`
- Each PR note file should describe only that branch's proposed change, not the entire local dogfood stack.
- When a branch is stacked on another branch, update only that branch's own note file so the diff remains reviewable.

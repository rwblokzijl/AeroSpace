#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -n "${AEROSPACE_BIN:-}" ]]; then
  aerospace_bin="$AEROSPACE_BIN"
elif [[ -x "$ROOT_DIR/.debug/aerospace" ]]; then
  aerospace_bin="$ROOT_DIR/.debug/aerospace"
elif command -v aerospace >/dev/null 2>&1; then
  aerospace_bin="$(command -v aerospace)"
else
  aerospace_bin=""
fi

log_predicate='subsystem == "bobko.aerospace.debug" AND (category == "FocusDebug" OR category == "PrivateCrossMonitorFocus")'
log_window="${LOG_WINDOW:-2m}"

echo "== Inspect Focus State =="
echo "timestamp: $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
echo "cwd: $ROOT_DIR"
echo

if [[ -n "$aerospace_bin" ]]; then
  echo "== AeroSpace =="
  echo "cli: $aerospace_bin"
  "$aerospace_bin" list-workspaces --focused --format 'focused-workspace: %{workspace}' || true
  "$aerospace_bin" list-windows --focused --format 'focused-window: %{window-id} | %{workspace} | %{app-name} | %{window-title}' || true
  echo "-- visible workspaces --"
  "$aerospace_bin" list-workspaces --all --format '%{workspace} | focused=%{workspace-is-focused} | visible=%{workspace-is-visible}' || true
  echo "-- all windows --"
  "$aerospace_bin" list-windows --all --format '%{window-id} | %{workspace} | %{window-layout} | %{app-name} | %{window-title}' || true
  echo
fi

/usr/bin/swift - <<'SWIFT'
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

func attr<T>(_ element: AXUIElement, _ key: String, cast: (AnyObject) -> T?) -> T? {
    var value: AnyObject?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    guard let value else { return nil }
    return cast(value)
}

func boolAttr(_ element: AXUIElement, _ key: String) -> Bool? {
    attr(element, key) { $0 as? Bool }
}

func stringAttr(_ element: AXUIElement, _ key: String) -> String? {
    attr(element, key) { $0 as? String }
}

func windowId(_ element: AXUIElement) -> UInt32? {
    var id = CGWindowID(0)
    return _AXUIElementGetWindow(element, &id) == .success ? UInt32(id) : nil
}

func focusedWindow(for app: NSRunningApplication) -> AXUIElement? {
    let axApp = AXUIElementCreateApplication(app.processIdentifier)
    return attr(axApp, kAXFocusedWindowAttribute) { ($0 as! AXUIElement) }
}

func focusedUiElement(for app: NSRunningApplication) -> AXUIElement? {
    let axApp = AXUIElementCreateApplication(app.processIdentifier)
    return attr(axApp, kAXFocusedUIElementAttribute) { ($0 as! AXUIElement) }
}

func describe(_ element: AXUIElement?) -> [String: String] {
    guard let element else { return [:] }
    var result: [String: String] = [:]
    result["windowId"] = windowId(element).map(String.init) ?? "nil"
    result["title"] = stringAttr(element, kAXTitleAttribute) ?? "nil"
    result["role"] = stringAttr(element, kAXRoleAttribute) ?? "nil"
    result["subrole"] = stringAttr(element, kAXSubroleAttribute) ?? "nil"
    result["focused"] = boolAttr(element, kAXFocusedAttribute).map(String.init) ?? "nil"
    result["main"] = boolAttr(element, kAXMainAttribute).map(String.init) ?? "nil"
    return result
}

func printDict(_ prefix: String, _ dict: [String: String]) {
    for key in dict.keys.sorted() {
        print("\(prefix)\(key): \(dict[key]!)")
    }
}

print("== Native macOS ==")
var frontmostPid: pid_t = 0
if let frontmost = NSWorkspace.shared.frontmostApplication {
    frontmostPid = frontmost.processIdentifier
    print("frontmost.pid: \(frontmost.processIdentifier)")
    print("frontmost.bundleId: \(frontmost.bundleIdentifier ?? "nil")")
    print("frontmost.name: \(frontmost.localizedName ?? "nil")")
    print("frontmost.hidden: \(frontmost.isHidden)")
    let focusedWindowInfo = describe(focusedWindow(for: frontmost))
    printDict("focused-window.", focusedWindowInfo)
    let focusedUiInfo = describe(focusedUiElement(for: frontmost))
    printDict("focused-ui.", focusedUiInfo)
} else {
    print("frontmost: nil")
}

print("")
print("== On-screen window stack ==")
let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
for (index, info) in windows.prefix(20).enumerated() {
    let owner = info[kCGWindowOwnerName as String] as? String ?? "nil"
    let pid = info[kCGWindowOwnerPID as String] as? Int ?? -1
    let id = info[kCGWindowNumber as String] as? Int ?? -1
    let layer = info[kCGWindowLayer as String] as? Int ?? -1
    let name = info[kCGWindowName as String] as? String ?? "nil"
    let alpha = info[kCGWindowAlpha as String] as? Double ?? -1
    print(String(format: "%02d | id=%d pid=%d layer=%d alpha=%.2f owner=%@ title=%@", index, id, pid, layer, alpha, owner, name))
}

print("")
print("== Normal app windows (layer 0) ==")
let normalWindows = windows.filter { ($0[kCGWindowLayer as String] as? Int ?? -1) == 0 }
for (index, info) in normalWindows.prefix(20).enumerated() {
    let owner = info[kCGWindowOwnerName as String] as? String ?? "nil"
    let pid = info[kCGWindowOwnerPID as String] as? Int ?? -1
    let id = info[kCGWindowNumber as String] as? Int ?? -1
    let name = info[kCGWindowName as String] as? String ?? "nil"
    let alpha = info[kCGWindowAlpha as String] as? Double ?? -1
    print(String(format: "%02d | id=%d pid=%d alpha=%.2f owner=%@ title=%@", index, id, pid, alpha, owner, name))
}

print("")
print("== Frontmost app windows ==")
for (index, info) in normalWindows.filter({ ($0[kCGWindowOwnerPID as String] as? Int32) == frontmostPid }).prefix(10).enumerated() {
    let owner = info[kCGWindowOwnerName as String] as? String ?? "nil"
    let pid = info[kCGWindowOwnerPID as String] as? Int ?? -1
    let id = info[kCGWindowNumber as String] as? Int ?? -1
    let name = info[kCGWindowName as String] as? String ?? "nil"
    let alpha = info[kCGWindowAlpha as String] as? Double ?? -1
    print(String(format: "%02d | id=%d pid=%d alpha=%.2f owner=%@ title=%@", index, id, pid, alpha, owner, name))
}
SWIFT

echo
echo "== Recent Focus Logs =="
/usr/bin/log show --last "$log_window" --style compact --predicate "$log_predicate" 2>/dev/null | tail -n 120 || true

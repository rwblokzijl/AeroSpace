import Common
import Foundation
import os

private let traceDebugLogger = Logger(subsystem: aeroSpaceAppId, category: "TraceDebug")

struct TraceDebugContext: Sendable {
    let id: UInt64
    let root: String
}

enum TraceDebug {
    @TaskLocal static var current: TraceDebugContext?
}

@MainActor
private var nextTraceDebugId: UInt64 = 1

@MainActor
private func makeTraceDebugContext(root: String) -> TraceDebugContext {
    defer { nextTraceDebugId += 1 }
    return TraceDebugContext(id: nextTraceDebugId, root: root)
}

func traceDebugFields(_ fields: [String: String?] = [:]) -> [String: String?] {
    var result = fields
    if let trace = TraceDebug.current {
        result["traceId"] = String(trace.id)
        result["traceRoot"] = trace.root
    }
    if let event = refreshSessionEvent {
        result["refreshEvent"] = String(describing: event)
    }
    return result
}

func emitTraceDebugLog(
    _ event: String,
    fields: [String: String?] = [:],
    level: OSLogType = .default,
) {
    let merged = traceDebugFields(mergeFocusDebugFields(["event": event], fields))
    let parts = merged
        .map { key, value in "\(key)=\(value ?? "nil")" }
        .sorted()
    traceDebugLogger.log(level: level, "\(parts.joined(separator: " "), privacy: .public)")
}

@MainActor
func withTraceDebugContext<T>(
    root: String,
    fields: [String: String?] = [:],
    _ body: @MainActor () async throws -> T,
) async throws -> T {
    let context = makeTraceDebugContext(root: root)
    return try await TraceDebug.$current.withValue(context) {
        emitTraceDebugLog("trace-start", fields: fields)
        do {
            let result = try await body()
            emitTraceDebugLog("trace-end", fields: fields)
            return result
        } catch {
            emitTraceDebugLog(
                "trace-error",
                fields: mergeFocusDebugFields(fields, ["error": String(describing: error)]),
                level: .error,
            )
            throw error
        }
    }
}

@MainActor
func traceNodeFields(_ node: TreeNode?, prefix: String = "node") -> [String: String?] {
    guard let node else { return [prefix: nil] }
    var result: [String: String?] = [
        prefix: String(describing: type(of: node)),
        "\(prefix)Object": String(ObjectIdentifier(node).hashValue),
        "\(prefix)Workspace": node.nodeWorkspace?.name,
    ]
    if let window = node as? Window {
        result["\(prefix)WindowId"] = String(window.windowId)
    }
    if let container = node as? TilingContainer {
        result["\(prefix)Layout"] = String(describing: container.layout)
        result["\(prefix)Orientation"] = String(describing: container.orientation)
        result["\(prefix)CarouselDirection"] = String(describing: container.carouselDirection)
        result["\(prefix)ChildrenCount"] = String(container.children.count)
    }
    return result
}

func tracePoint(_ point: CGPoint?) -> String? {
    point.map { "(\($0.x),\($0.y))" }
}

func traceSize(_ size: CGSize?) -> String? {
    size.map { "(\($0.width),\($0.height))" }
}

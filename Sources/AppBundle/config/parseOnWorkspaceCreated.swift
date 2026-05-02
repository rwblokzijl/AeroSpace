import Common
import TOMLKit

struct WorkspaceCreatedCallback: ConvenienceCopyable, Equatable {
    var matcher: WorkspaceCreatedCallbackMatcher = WorkspaceCreatedCallbackMatcher()
    var rawInitialRootContainerLayout: Layout? = nil

    var initialRootContainerLayout: Layout {
        rawInitialRootContainerLayout ?? dieT("ID-7FA9D7B3 should have discarded nil")
    }

    static func == (lhs: WorkspaceCreatedCallback, rhs: WorkspaceCreatedCallback) -> Bool {
        lhs.matcher == rhs.matcher &&
            lhs.rawInitialRootContainerLayout == rhs.rawInitialRootContainerLayout
    }
}

struct WorkspaceCreatedCallbackMatcher: ConvenienceCopyable, Equatable {
    var workspace: String?
    var workspaceRegexSubstring: Regex<AnyRegexOutput>?

    static func == (lhs: WorkspaceCreatedCallbackMatcher, rhs: WorkspaceCreatedCallbackMatcher) -> Bool {
        check(lhs.workspaceRegexSubstring == nil && rhs.workspaceRegexSubstring == nil)
        return lhs.workspace == rhs.workspace
    }
}

private let workspaceCreatedParser: [String: any ParserProtocol<WorkspaceCreatedCallback>] = [
    "if": Parser(\.matcher, parseMatcher),
    "initial-root-container-layout": Parser(\.rawInitialRootContainerLayout, upcast(parseInitialRootContainerLayout)),
]

private let matcherParsers: [String: any ParserProtocol<WorkspaceCreatedCallbackMatcher>] = [
    "workspace": Parser(\.workspace, upcast(parseString)),
    "workspace-regex-substring": Parser(\.workspaceRegexSubstring, upcast(parseCaseInsensitiveRegex)),
]

private func upcast<T>(_ fun: @escaping @Sendable (TOMLValueConvertible, TomlBacktrace) -> ParsedToml<T>) -> @Sendable (TOMLValueConvertible, TomlBacktrace) -> ParsedToml<T?> {
    { fun($0, $1).map { $0 } }
}

func parseOnWorkspaceCreatedArray(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> [WorkspaceCreatedCallback] {
    guard let array = raw.array else {
        errors += [expectedActualTypeError(expected: .array, actual: raw.type, backtrace)]
        return []
    }
    return array.enumerated().map { (index, raw) in
        parseWorkspaceCreatedCallback(raw, backtrace + .index(index), &errors)
    }.filterNotNil()
}

private func parseMatcher(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> WorkspaceCreatedCallbackMatcher {
    parseTable(raw, WorkspaceCreatedCallbackMatcher(), matcherParsers, backtrace, &errors)
}

private func parseWorkspaceCreatedCallback(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> WorkspaceCreatedCallback? {
    var myErrors: [TomlParseError] = []
    let hasInitialRootContainerLayout = raw.table?["initial-root-container-layout"] != nil
    let callback = parseTable(raw, WorkspaceCreatedCallback(), workspaceCreatedParser, backtrace, &myErrors)

    if !hasInitialRootContainerLayout {
        myErrors.append(.semantic(backtrace, "'initial-root-container-layout' is mandatory key"))
    }

    if !myErrors.isEmpty {
        errors += myErrors
        return nil
    }

    return callback
}

private func parseInitialRootContainerLayout(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<Layout> {
    parseLayout(raw, backtrace)
}

extension WorkspaceCreatedCallback {
    func matches(workspaceName: String) -> Bool {
        if let workspace = matcher.workspace, workspace != workspaceName {
            return false
        }
        if let regex = matcher.workspaceRegexSubstring, !workspaceName.contains(regex) {
            return false
        }
        return true
    }
}

extension Config {
    func initialRootContainerLayout(for workspaceName: String) -> Layout {
        onWorkspaceCreated.first { $0.matches(workspaceName: workspaceName) }?.initialRootContainerLayout
            ?? defaultRootContainerLayout
    }
}

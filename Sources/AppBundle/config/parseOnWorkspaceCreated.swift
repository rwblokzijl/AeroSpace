import Common

struct WorkspaceCreatedCallback: ConvenienceMutable, Equatable {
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

struct WorkspaceCreatedCallbackMatcher: ConvenienceMutable, Equatable {
    var workspace: String?
    var workspaceRegexSubstring: CaseInsensitiveRegex?

    static func == (lhs: WorkspaceCreatedCallbackMatcher, rhs: WorkspaceCreatedCallbackMatcher) -> Bool {
        lhs.workspace == rhs.workspace && lhs.workspaceRegexSubstring == rhs.workspaceRegexSubstring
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

private func upcast<T>(
    _ fun: @escaping @Sendable (OrderedJson, ConfigBacktrace) -> ResOrConfigParseDiagnostic<T>,
) -> @Sendable (OrderedJson, ConfigBacktrace) -> ResOrConfigParseDiagnostic<T?> {
    { fun($0, $1).map(Optional.init) }
}

func parseOnWorkspaceCreatedArray(_ raw: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> [WorkspaceCreatedCallback] {
    guard let array = raw.asArrayOrNil else {
        c.errors += [expectedActualTypeDiagnostic(expected: .array, actual: raw.tomlType, backtrace)]
        return []
    }
    return array.enumerated().map { (index, raw) in
        parseWorkspaceCreatedCallback(raw, backtrace + .index(index), &c)
    }.filterNotNil()
}

private func parseMatcher(_ raw: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> WorkspaceCreatedCallbackMatcher {
    parseTable(raw, WorkspaceCreatedCallbackMatcher(), matcherParsers, backtrace, &c)
}

private func parseWorkspaceCreatedCallback(_ raw: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> WorkspaceCreatedCallback? {
    var myContext = ConfigParserContext(configVersion: c.configVersion, errors: [], warnings: [])
    let hasInitialRootContainerLayout = raw.asDictOrNil?["initial-root-container-layout"] != nil
    let callback = parseTable(raw, WorkspaceCreatedCallback(), workspaceCreatedParser, backtrace, &myContext)

    if !hasInitialRootContainerLayout {
        myContext.errors.append(.init(backtrace, "'initial-root-container-layout' is mandatory key"))
    }

    if !myContext.errors.isEmpty {
        c.errors += myContext.errors
        c.warnings += myContext.warnings
        return nil
    }

    return callback
}

private func parseInitialRootContainerLayout(_ raw: OrderedJson, _ backtrace: ConfigBacktrace) -> ResOrConfigParseDiagnostic<Layout> {
    parseString(raw, backtrace)
        .flatMap { $0.parseLayout().toResult(.init(backtrace, "Can't parse layout '\($0)'")) }
}

extension WorkspaceCreatedCallback {
    @MainActor
    func matches(workspaceName: String) -> Bool {
        if let workspace = matcher.workspace, workspace != workspaceName {
            return false
        }
        if let regex = matcher.workspaceRegexSubstring, !workspaceName.contains(caseInsensitiveRegex: regex) {
            return false
        }
        return true
    }
}

extension Config {
    @MainActor
    func initialRootContainerLayout(for workspaceName: String) -> Layout {
        onWorkspaceCreated.first { $0.matches(workspaceName: workspaceName) }?.initialRootContainerLayout
            ?? defaultRootContainerLayout
    }
}

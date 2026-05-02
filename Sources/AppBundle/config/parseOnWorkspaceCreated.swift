import Common
import TOMLKit

struct WorkspaceCreatedCallback: ConvenienceCopyable, Equatable {
    var matcher: WorkspaceCreatedCallbackMatcher = WorkspaceCreatedCallbackMatcher()
    var rawInitialRootContainerLayout: (layout: Layout, carouselDirection: CarouselDirection?)? = nil

    var initialRootContainerLayout: (layout: Layout, carouselDirection: CarouselDirection?) {
        rawInitialRootContainerLayout ?? dieT("ID-7FA9D7B3 should have discarded nil")
    }

    static func == (lhs: WorkspaceCreatedCallback, rhs: WorkspaceCreatedCallback) -> Bool {
        let lhsInitialLayout = lhs.rawInitialRootContainerLayout
        let rhsInitialLayout = rhs.rawInitialRootContainerLayout
        return lhs.matcher == rhs.matcher &&
            lhsInitialLayout?.layout == rhsInitialLayout?.layout &&
            lhsInitialLayout?.carouselDirection == rhsInitialLayout?.carouselDirection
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

private func parseInitialRootContainerLayout(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<(layout: Layout, carouselDirection: CarouselDirection?)> {
    parseString(raw, backtrace)
        .flatMap { layoutString in
            let result: (layout: Layout, carouselDirection: CarouselDirection?)? = switch layoutString {
                case "l_carousel": (.carousel, .l)
                case "r_carousel": (.carousel, .r)
                case "t_carousel": (.carousel, .t)
                case "b_carousel": (.carousel, .b)
                case "tl_carousel": (.carousel, .tl)
                case "tr_carousel": (.carousel, .tr)
                case "bl_carousel": (.carousel, .bl)
                case "br_carousel": (.carousel, .br)
                default:
                    layoutString.parseLayout().map { ($0, nil) }
            }
            return result.orFailure(.semantic(backtrace, "Can't parse layout '\(layoutString)'"))
        }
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
    func initialRootContainerLayout(for workspaceName: String) -> (layout: Layout, carouselDirection: CarouselDirection) {
        guard let initialRootContainerLayout = onWorkspaceCreated.first(where: { $0.matches(workspaceName: workspaceName) })?.initialRootContainerLayout else {
            return (defaultRootContainerLayout, defaultRootContainerCarouselDirection)
        }
        return (
            initialRootContainerLayout.layout,
            initialRootContainerLayout.carouselDirection ?? defaultRootContainerCarouselDirection
        )
    }
}

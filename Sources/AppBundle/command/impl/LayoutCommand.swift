import AppKit
import Common

struct LayoutCommand: Command {
    let args: LayoutCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }

        let node: ConventionalWindowParentCases
        switch args.root ? nil : target.windowOrNil {
            case let window?:
                switch window.windowParentCases {
                    case .floatingWindowsContainer(let it):
                        node = .floatingWindowsContainer(it)
                    case .tilingContainer(let it):
                        node = .tilingContainer(it)
                    case .macosFullscreenWindowsContainer,
                         .macosHiddenAppsWindowsContainer,
                         .macosMinimizedWindowsContainer:
                        let msg = "Can't change layout for macOS minimized, fullscreen windows or windows or hidden apps. " +
                            "This behavior is subject to change"
                        return .fail(io.err(msg))
                    case .unbound, .macosPopupWindowsContainer:
                        return .fail(io.err(bugPrompt()))
                }
            case nil:
                node = .tilingContainer(target.workspace.rootTilingContainer)
        }

        let targetDescription = args.toggleBetween.val.first(where: { !node.matchesDescription($0) })
            ?? args.toggleBetween.val.first.orDie()
        if node.matchesDescription(targetDescription) {
            switch args.failIfNoop {
                case true: return .fail
                case false:
                    let msg = "Already in the requested \(targetDescription.rawValue) mode. " +
                        "Tip: use --fail-if-noop to exit with non-zero exit code"
                    return .succ(io.err(msg))
            }
        }
        switch targetDescription {
            case .h_accordion:
                return await changeTilingLayout(io, targetLayout: .accordion, targetOrientation: .h, targetCarouselDirection: nil, node: node)
            case .v_accordion:
                return await changeTilingLayout(io, targetLayout: .accordion, targetOrientation: .v, targetCarouselDirection: nil, node: node)
            case .h_tiles:
                return await changeTilingLayout(io, targetLayout: .tiles, targetOrientation: .h, targetCarouselDirection: nil, node: node)
            case .v_tiles:
                return await changeTilingLayout(io, targetLayout: .tiles, targetOrientation: .v, targetCarouselDirection: nil, node: node)
            case .accordion:
                return await changeTilingLayout(io, targetLayout: .accordion, targetOrientation: nil, targetCarouselDirection: nil, node: node)
            case .tiles:
                return await changeTilingLayout(io, targetLayout: .tiles, targetOrientation: nil, targetCarouselDirection: nil, node: node)
            case .carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: nil, node: node)
            case .l_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .l, node: node)
            case .r_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .r, node: node)
            case .t_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .t, node: node)
            case .b_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .b, node: node)
            case .tl_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .tl, node: node)
            case .tr_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .tr, node: node)
            case .bl_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .bl, node: node)
            case .br_carousel:
                return await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .br, node: node)
            case .horizontal:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: .h, targetCarouselDirection: nil, node: node)
            case .vertical:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: .v, targetCarouselDirection: nil, node: node)
            case .left:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .l, node: node)
            case .right:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .r, node: node)
            case .top:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .t, node: node)
            case .bottom:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .b, node: node)
            case .topLeft:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .tl, node: node)
            case .topRight:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .tr, node: node)
            case .bottomLeft:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .bl, node: node)
            case .bottomRight:
                return await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .br, node: node)
            case .tiling:
                guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
                switch node {
                    case .tilingContainer:
                        return .succ // Nothing to do
                    case .floatingWindowsContainer(let container):
                        window.lastFloatingSize = (try? await window.getAxSize(.nonCancellable)) ?? window.lastFloatingSize
                        guard let workspace = container.nodeWorkspace else { return .fail(io.err(bugPrompt())) }
                        do {
                            try await window.relayoutWindow(on: workspace, .nonCancellable, forceTile: true)
                        } catch {
                            return .fail(io.err(bugPrompt()))
                        }
                        return .succ
                }
            case .floating:
                guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
                let workspace = target.workspace
                window.bindAsFloatingWindow(to: workspace)
                if let size = window.lastFloatingSize { window.setAxFrame(nil, size) }
                return .succ
        }
    }
}

@MainActor private func changeTilingLayout(
    _ io: CmdIo,
    targetLayout: Layout?,
    targetOrientation: Orientation?,
    targetCarouselDirection: CarouselDirection?,
    node: ConventionalWindowParentCases,
) async -> BinaryExitCode {
    switch node {
        case .floatingWindowsContainer:
            return .fail(io.err("The window is non-tiling"))
        case .tilingContainer(let parent):
            if targetLayout == nil, targetOrientation != nil, parent.layout == .carousel {
                return .fail(io.err("Carousel layout doesn't support 'horizontal' or 'vertical'. Use an explicit '*_carousel' layout"))
            }
            if targetLayout == nil, targetCarouselDirection != nil, parent.layout != .carousel {
                return .fail(io.err("Carousel direction can only be changed for carousel layout. Use 'layout carousel' or an explicit '*_carousel' layout"))
            }
            let targetLayout = targetLayout ?? parent.layout
            let targetOrientation = targetOrientation ?? parent.orientation
            let targetCarouselDirection = targetCarouselDirection ?? parent.carouselDirection
            parent.layout = targetLayout
            parent.carouselDirection = targetCarouselDirection
            switch targetLayout {
                case .tiles, .accordion:
                    parent.changeOrientation(targetOrientation)
                case .carousel:
                    do {
                        try await restackCarouselIfNeeded(parent)
                    } catch {
                        return .fail(io.err(bugPrompt()))
                    }
            }
            return .succ
    }
}

extension ConventionalWindowParentCases {
    fileprivate func matchesDescription(_ layout: LayoutCmdArgs.LayoutDescription) -> Bool {
        return switch layout {
            case .accordion:   tilingContainerOrNil?.layout == .accordion
            case .tiles:       tilingContainerOrNil?.layout == .tiles
            case .carousel:    tilingContainerOrNil?.layout == .carousel
            case .l_carousel:  tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .l } == true
            case .r_carousel:  tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .r } == true
            case .t_carousel:  tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .t } == true
            case .b_carousel:  tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .b } == true
            case .tl_carousel: tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .tl } == true
            case .tr_carousel: tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .tr } == true
            case .bl_carousel: tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .bl } == true
            case .br_carousel: tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .br } == true
            case .horizontal:  tilingContainerOrNil.map { $0.layout != .carousel && $0.orientation == .h } == true
            case .vertical:    tilingContainerOrNil.map { $0.layout != .carousel && $0.orientation == .v } == true
            case .left:        tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .l } == true
            case .right:       tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .r } == true
            case .top:         tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .t } == true
            case .bottom:      tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .b } == true
            case .topLeft:     tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .tl } == true
            case .topRight:    tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .tr } == true
            case .bottomLeft:  tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .bl } == true
            case .bottomRight: tilingContainerOrNil.map { $0.layout == .carousel && $0.carouselDirection == .br } == true
            case .h_accordion: tilingContainerOrNil.map { $0.layout == .accordion && $0.orientation == .h } == true
            case .v_accordion: tilingContainerOrNil.map { $0.layout == .accordion && $0.orientation == .v } == true
            case .h_tiles:     tilingContainerOrNil.map { $0.layout == .tiles && $0.orientation == .h } == true
            case .v_tiles:     tilingContainerOrNil.map { $0.layout == .tiles && $0.orientation == .v } == true
            case .tiling:      tilingContainerOrNil != nil
            case .floating:    floatingWindowsContainerOrNil != nil
        }
    }
}

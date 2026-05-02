import AppKit
import Common

struct LayoutCommand: Command {
    let args: LayoutCmdArgs
    /*conforms*/ var shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        guard let target = args.resolveTargetOrReportError(env, io) else { return false }
        guard let window = target.windowOrNil else {
            return io.err(noWindowIsFocused)
        }
        let targetDescription = args.toggleBetween.val.first(where: { !window.matchesDescription($0) })
            ?? args.toggleBetween.val.first.orDie()
        if window.matchesDescription(targetDescription) { return false }
        switch targetDescription {
            case .h_accordion:
                return try await changeTilingLayout(io, targetLayout: .accordion, targetOrientation: .h, targetCarouselDirection: nil, window: window)
            case .v_accordion:
                return try await changeTilingLayout(io, targetLayout: .accordion, targetOrientation: .v, targetCarouselDirection: nil, window: window)
            case .h_tiles:
                return try await changeTilingLayout(io, targetLayout: .tiles, targetOrientation: .h, targetCarouselDirection: nil, window: window)
            case .v_tiles:
                return try await changeTilingLayout(io, targetLayout: .tiles, targetOrientation: .v, targetCarouselDirection: nil, window: window)
            case .accordion:
                return try await changeTilingLayout(io, targetLayout: .accordion, targetOrientation: nil, targetCarouselDirection: nil, window: window)
            case .tiles:
                return try await changeTilingLayout(io, targetLayout: .tiles, targetOrientation: nil, targetCarouselDirection: nil, window: window)
            case .carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: nil, window: window)
            case .l_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .l, window: window)
            case .r_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .r, window: window)
            case .t_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .t, window: window)
            case .b_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .b, window: window)
            case .tl_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .tl, window: window)
            case .tr_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .tr, window: window)
            case .bl_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .bl, window: window)
            case .br_carousel:
                return try await changeTilingLayout(io, targetLayout: .carousel, targetOrientation: nil, targetCarouselDirection: .br, window: window)
            case .horizontal:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: .h, targetCarouselDirection: nil, window: window)
            case .vertical:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: .v, targetCarouselDirection: nil, window: window)
            case .left:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .l, window: window)
            case .right:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .r, window: window)
            case .top:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .t, window: window)
            case .bottom:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .b, window: window)
            case .topLeft:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .tl, window: window)
            case .topRight:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .tr, window: window)
            case .bottomLeft:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .bl, window: window)
            case .bottomRight:
                return try await changeTilingLayout(io, targetLayout: nil, targetOrientation: nil, targetCarouselDirection: .br, window: window)
            case .tiling:
                guard let parent = window.parent else { return false }
                switch parent.cases {
                    case .macosPopupWindowsContainer:
                        return false // Impossible
                    case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer, .macosHiddenAppsWindowsContainer:
                        return io.err("Can't change layout for macOS minimized, fullscreen windows or windows or hidden apps. This behavior is subject to change")
                    case .tilingContainer:
                        return true // Nothing to do
                    case .workspace(let workspace):
                        window.isSticky = false  // Clear sticky when tiling
                        window.lastFloatingSize = try await window.getAxSize() ?? window.lastFloatingSize
                        try await window.relayoutWindow(on: workspace, forceTile: true)
                        return true
                }
            case .floating:
                window.isSticky = false  // Clear sticky when explicitly setting floating
                let workspace = target.workspace
                window.bindAsFloatingWindow(to: workspace)
                if let size = window.lastFloatingSize { window.setAxFrame(nil, size) }
                return true
            case .sticky:
                guard let parent = window.parent else { return false }
                switch parent.cases {
                    case .macosPopupWindowsContainer:
                        return io.err("Can't make popup windows sticky")
                    case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer, .macosHiddenAppsWindowsContainer:
                        return io.err("Can't make macOS minimized, fullscreen, or hidden app windows sticky")
                    case .tilingContainer:
                        // Convert to floating first, then make sticky
                        window.lastFloatingSize = try await window.getAxSize() ?? window.lastFloatingSize
                        let workspace = target.workspace
                        window.bindAsFloatingWindow(to: workspace)
                        if let size = window.lastFloatingSize { window.setAxFrame(nil, size) }
                        window.isSticky = true
                        return true
                    case .workspace:
                        // Already floating, toggle sticky
                        window.isSticky.toggle()
                        return true
                }
        }
    }
}

@MainActor private func changeTilingLayout(
    _ io: CmdIo,
    targetLayout: Layout?,
    targetOrientation: Orientation?,
    targetCarouselDirection: CarouselDirection?,
    window: Window,
) async throws -> Bool {
    guard let parent = window.parent else { return false }
    switch parent.cases {
        case .tilingContainer(let parent):
            if targetLayout == nil, targetOrientation != nil, parent.layout == .carousel {
                return io.err("Carousel layout doesn't support 'horizontal' or 'vertical'. Use an explicit '*_carousel' layout")
            }
            if targetLayout == nil, targetCarouselDirection != nil, parent.layout != .carousel {
                return io.err("Carousel direction can only be changed for carousel layout. Use 'layout carousel' or an explicit '*_carousel' layout")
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
                    try await restackCarouselIfNeeded(parent)
            }
            return true
        case .workspace, .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer,
             .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
            return io.err("The window is non-tiling")
    }
}

extension Window {
    fileprivate func matchesDescription(_ layout: LayoutCmdArgs.LayoutDescription) -> Bool {
        return switch layout {
            case .accordion:   (parent as? TilingContainer)?.layout == .accordion
            case .tiles:       (parent as? TilingContainer)?.layout == .tiles
            case .carousel:    (parent as? TilingContainer)?.layout == .carousel
            case .l_carousel:  (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .l } == true
            case .r_carousel:  (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .r } == true
            case .t_carousel:  (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .t } == true
            case .b_carousel:  (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .b } == true
            case .tl_carousel: (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .tl } == true
            case .tr_carousel: (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .tr } == true
            case .bl_carousel: (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .bl } == true
            case .br_carousel: (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .br } == true
            case .horizontal:  (parent as? TilingContainer)?.orientation == .h
            case .vertical:    (parent as? TilingContainer)?.orientation == .v
            case .left:        (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .l } == true
            case .right:       (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .r } == true
            case .top:         (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .t } == true
            case .bottom:      (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .b } == true
            case .topLeft:     (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .tl } == true
            case .topRight:    (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .tr } == true
            case .bottomLeft:  (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .bl } == true
            case .bottomRight: (parent as? TilingContainer).map { $0.layout == .carousel && $0.carouselDirection == .br } == true
            case .h_accordion: (parent as? TilingContainer).map { $0.layout == .accordion && $0.orientation == .h } == true
            case .v_accordion: (parent as? TilingContainer).map { $0.layout == .accordion && $0.orientation == .v } == true
            case .h_tiles:     (parent as? TilingContainer).map { $0.layout == .tiles && $0.orientation == .h } == true
            case .v_tiles:     (parent as? TilingContainer).map { $0.layout == .tiles && $0.orientation == .v } == true
            case .tiling:      parent is TilingContainer
            case .floating:    parent is Workspace && !isSticky
            case .sticky:      parent is Workspace && isSticky
        }
    }
}

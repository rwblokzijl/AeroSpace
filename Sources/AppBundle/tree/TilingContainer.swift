import AppKit
import Common

final class TilingContainer: TreeNode, NonLeafTreeNodeObject { // todo consider renaming to GenericContainer
    fileprivate var _orientation: Orientation
    var orientation: Orientation { _orientation }
    var layout: Layout
    var carouselDirection: CarouselDirection

    @MainActor
    init(
        parent: NonLeafTreeNodeObject,
        adaptiveWeight: CGFloat,
        _ orientation: Orientation,
        _ layout: Layout,
        carouselDirection: CarouselDirection = .l,
        index: Int,
    ) {
        self._orientation = orientation
        self.layout = layout
        self.carouselDirection = carouselDirection
        super.init(parent: parent, adaptiveWeight: adaptiveWeight, index: index)
    }

    @MainActor
    static func newHTiles(parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) -> TilingContainer {
        TilingContainer(parent: parent, adaptiveWeight: adaptiveWeight, .h, .tiles, index: index)
    }

    @MainActor
    static func newVTiles(parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) -> TilingContainer {
        TilingContainer(parent: parent, adaptiveWeight: adaptiveWeight, .v, .tiles, index: index)
    }
}

extension TilingContainer {
    var isRootContainer: Bool { parent is Workspace }

    @MainActor
    func changeOrientation(_ targetOrientation: Orientation) {
        if orientation == targetOrientation {
            return
        }
        if config.enableNormalizationOppositeOrientationForNestedContainers {
            var orientation = targetOrientation
            parentsWithSelf
                .filterIsInstance(of: TilingContainer.self)
                .forEach {
                    $0._orientation = orientation
                    orientation = orientation.opposite
                }
        } else {
            _orientation = targetOrientation
        }
    }

    func normalizeOppositeOrientationForNestedContainers() {
        if orientation == (parent as? TilingContainer)?.orientation {
            _orientation = orientation.opposite
        }
        for child in children {
            (child as? TilingContainer)?.normalizeOppositeOrientationForNestedContainers()
        }
    }
}

enum Layout: String {
    case tiles
    case accordion
    case carousel
}

enum CarouselDirection: String {
    case l
    case r
    case t
    case b
    case tl
    case tr
    case bl
    case br
}

enum CarouselRotationDirection {
    case forward
    case backward
}

extension CarouselDirection {
    var stepDirection: (x: CGFloat, y: CGFloat) {
        switch self {
            case .l: (-1, 0)
            case .r: (1, 0)
            case .t: (0, -1)
            case .b: (0, 1)
            case .tl: (-1, -1)
            case .tr: (1, -1)
            case .bl: (-1, 1)
            case .br: (1, 1)
        }
    }
}

extension TilingContainer {
    var effectiveLayoutDescription: LayoutCmdArgs.LayoutDescription {
        switch layout {
            case .tiles:
                orientation == .h ? .h_tiles : .v_tiles
            case .accordion:
                orientation == .h ? .h_accordion : .v_accordion
            case .carousel:
                switch carouselDirection {
                    case .l: .l_carousel
                    case .r: .r_carousel
                    case .t: .t_carousel
                    case .b: .b_carousel
                    case .tl: .tl_carousel
                    case .tr: .tr_carousel
                    case .bl: .bl_carousel
                    case .br: .br_carousel
                }
        }
    }

    func carouselRotationDirection(for direction: CardinalDirection) -> CarouselRotationDirection? {
        guard layout == .carousel else { return nil }
        switch carouselDirection {
            case .l:
                switch direction {
                    case .left: return .forward
                    case .right: return .backward
                    case .up, .down: return nil
                }
            case .r:
                switch direction {
                    case .left: return .backward
                    case .right: return .forward
                    case .up, .down: return nil
                }
            case .t:
                switch direction {
                    case .up: return .forward
                    case .down: return .backward
                    case .left, .right: return nil
                }
            case .b:
                switch direction {
                    case .up: return .backward
                    case .down: return .forward
                    case .left, .right: return nil
                }
            case .tl:
                switch direction {
                    case .left, .up: return .forward
                    case .right, .down: return .backward
                }
            case .tr:
                switch direction {
                    case .right, .up: return .forward
                    case .left, .down: return .backward
                }
            case .bl:
                switch direction {
                    case .left, .down: return .forward
                    case .right, .up: return .backward
                }
            case .br:
                switch direction {
                    case .right, .down: return .forward
                    case .left, .up: return .backward
                }
        }
    }
}

extension String {
    func parseLayout() -> Layout? {
        if let parsed = Layout(rawValue: self) {
            return parsed
        } else if self == "list" {
            return .tiles
        } else {
            return nil
        }
    }

    func parseLayoutAndCarouselDirection() -> (layout: Layout, carouselDirection: CarouselDirection)? {
        switch self {
            case "l_carousel": (.carousel, .l)
            case "r_carousel": (.carousel, .r)
            case "t_carousel": (.carousel, .t)
            case "b_carousel": (.carousel, .b)
            case "tl_carousel": (.carousel, .tl)
            case "tr_carousel": (.carousel, .tr)
            case "bl_carousel": (.carousel, .bl)
            case "br_carousel": (.carousel, .br)
            default:
                parseLayout().map { ($0, .l) }
        }
    }
}

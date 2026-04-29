# Carousel Architecture Overview

This note explains the parts of AeroSpace that matter for the `carousel` change, with comparisons to Python where helpful.

## Big Picture

AeroSpace organizes windows as a tree:

- A `Workspace` is the root of the visible tiling tree on a monitor.
- A `TilingContainer` is an internal node that arranges children.
- A `Window` is usually a leaf node.

The tree is the main model. Commands such as `focus`, `move`, `resize`, and `layout` mostly work by:

1. Finding the relevant node or container in the tree
2. Updating tree state
3. Re-running layout to convert tree state into window frames

Python analogy:

- `TreeNode` is like a base class
- `Workspace`, `TilingContainer`, and `Window` are subclasses
- `layoutRecursive(...)` is the renderer that walks the model and computes geometry

## Core Types

### `TreeNode`

Defined in [Sources/AppBundle/tree/TreeNode.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/TreeNode.swift).

This is the base object for the tree. It stores:

- `children`
- `parent`
- MRU tracking (`mostRecentChild`)
- cached geometry (`lastAppliedLayoutPhysicalRect`, `lastAppliedLayoutVirtualRect`)
- weight logic used by `tiles`

Python analogy:

```python
class TreeNode:
    def __init__(self):
        self.children = []
        self.parent = None
```

The Swift version also carries layout-related behavior directly on the base class, such as weight propagation and child rotation.

### `Workspace`

Defined in [Sources/AppBundle/tree/Workspace.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/Workspace.swift) and [Sources/AppBundle/tree/WorkspaceEx.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/WorkspaceEx.swift).

`Workspace` is a named root node. It owns:

- the root tiling container
- floating windows
- monitor assignment / visibility logic

In practice, the tiling part of a workspace always starts at `workspace.rootTilingContainer`.

### `TilingContainer`

Defined in [Sources/AppBundle/tree/TilingContainer.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/TilingContainer.swift).

This is the important type for carousel.

It stores three separate concepts:

- `layout`: which layout family this container uses
- `orientation`: which axis the container uses when axis matters
- `carouselDirection`: which carousel variant is active when `layout == .carousel`

Current internal model:

- `Layout.tiles`
- `Layout.accordion`
- `Layout.carousel`

And separately:

- `Orientation.h`
- `Orientation.v`

And separately:

- `CarouselDirection.l`
- `CarouselDirection.r`
- `CarouselDirection.t`
- `CarouselDirection.b`
- `CarouselDirection.tl`
- `CarouselDirection.tr`
- `CarouselDirection.bl`
- `CarouselDirection.br`

That split is deliberate:

- `orientation` is an axis concept
- `carouselDirection` is a presentation-direction concept
- diagonal carousel is not an axis, so it does not fit inside `Orientation`

### `Window`

`Window` is usually the leaf node that eventually gets an Accessibility frame assigned.

When layout runs, the tree walk eventually reaches a `Window`, and AeroSpace calls `setAxFrame(...)` or fullscreen layout logic.

## Tree Shapes

```mermaid
classDiagram
    class TreeNode {
      +children: [TreeNode]
      +parent
      +mostRecentChild
      +getWeight()
      +setWeight()
      +rotateChildren()
    }

    class Workspace {
      +name: String
      +rootTilingContainer
      +floatingWindows
      +workspaceMonitor
    }

    class TilingContainer {
      +layout: Layout
      +orientation: Orientation
      +carouselDirection: CarouselDirection
      +changeOrientation()
      +carouselRotationDirection()
    }

    class Window {
      +windowId: UInt32
      +focusWindow()
      +setAxFrame()
    }

    TreeNode <|-- Workspace
    TreeNode <|-- TilingContainer
    TreeNode <|-- Window
    Workspace "1" --> "1" TilingContainer : root tiling container
    TilingContainer --> TreeNode : children
```

Typical runtime shape:

```mermaid
graph TD
    W["Workspace"]
    R["Root TilingContainer"]
    C1["TilingContainer"]
    A["Window A"]
    B["Window B"]
    C["Window C"]
    F["Floating Window"]

    W --> R
    R --> A
    R --> C1
    C1 --> B
    C1 --> C
    W --> F
```

The important distinction is:

- windows under `TilingContainer` are tiled
- windows directly under `Workspace` are floating

## How Layout Is Rendered

The main layout renderer is in [Sources/AppBundle/layout/layoutRecursive.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/layoutRecursive.swift).

The control flow is:

1. start at the workspace
2. recurse into the root tiling container
3. branch by container layout
4. assign rectangles to children
5. recurse until reaching windows

For `TilingContainer`, the key switch is:

- `layoutTiles(...)`
- `layoutAccordion(...)`
- `layoutCarousel(...)`

That is the main reason the new internal model uses `Layout.carousel` as a family-level case. It mirrors how `tiles` and `accordion` are already dispatched.

Python analogy:

```python
def layout_container(container):
    if container.layout == "tiles":
        layout_tiles(container)
    elif container.layout == "accordion":
        layout_accordion(container)
    elif container.layout == "carousel":
        layout_carousel(container)
```

## Why `orientation` Stayed Separate From `carouselDirection`

This was the most important architectural decision in the refactor.

`Orientation` is used all over the codebase as a low-level axis type:

- weight propagation
- resize math
- gap lookup
- coordinate projection
- finding siblings in `left/right/up/down` navigation

Examples:

- [Sources/Common/model/CardinalDirection.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/Common/model/CardinalDirection.swift) maps `left/right/up/down` to `Orientation.h/.v`
- [Sources/AppBundle/tree/TreeNode.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/TreeNode.swift) uses `Orientation` in `getWeight(_:)` and `setWeight(_:)`
- [Sources/AppBundle/layout/layoutRecursive.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/layoutRecursive.swift) uses `orientation` to decide whether widths or heights are split

If `Orientation` were expanded to also mean `tl/tr/bl/br`, then:

- it would stop being “axis” and become a mixed concept
- all those axis-based places would need either special cases or a second axis abstraction anyway

So keeping:

- `orientation` for axis
- `carouselDirection` for carousel presentation

is the smaller and cleaner change.

## How Focus Works

Focus behavior is mostly command-driven.

Relevant files:

- [Sources/AppBundle/command/impl/FocusCommand.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/command/impl/FocusCommand.swift)
- [Sources/AppBundle/tree/TreeNodeEx.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/TreeNodeEx.swift)
- [Sources/AppBundle/focus.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focus.swift)

There are two important paths:

### 1. Directional focus

Example: `focus right`

The command:

1. finds the current window
2. asks the tree for the closest container that can satisfy movement in that direction
3. either:
   - moves to an adjacent sibling in an axis-aligned container, or
   - rotates a carousel container and then focuses the new front child

### 2. Non-directional focus

Example:

- mouse focus
- `focus --window-id ...`
- restoring workspace focus

These paths do not come from arrow semantics, so they still need a helper that says:

“if a window inside a carousel becomes focused by some other means, rotate its carousel ancestors so that branch is visually frontmost.”

That helper lives in [Sources/AppBundle/focus.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focus.swift) as `rotateCarouselAncestorsToFront()`.

## Carousel Focus Flow

```mermaid
sequenceDiagram
    participant User
    participant FocusCommand
    participant TreeNodeEx
    participant TilingContainer
    participant Window
    participant FocusState

    User->>FocusCommand: focus right
    FocusCommand->>TreeNodeEx: closestFocusTargetContainer(in: .right)
    TreeNodeEx-->>FocusCommand: directional or carousel target

    alt directional container
        FocusCommand->>Window: focus adjacent leaf window
    else carousel container
        FocusCommand->>TilingContainer: rotateChildren(by: normalizeSteps)
        FocusCommand->>TilingContainer: rotateChildren(by: +/- 1)
        FocusCommand->>Window: focus new front child
    end

    Window->>FocusState: setFocus(...)
    FocusState->>TilingContainer: rotateCarouselAncestorsToFront() for non-directional consistency
```

## Click And Other External Triggers

Not all focus changes come from AeroSpace commands.

There is an important second category:

- mouse click on a window
- native macOS app/window focus change
- workspace activation that restores focus
- any refresh cycle that detects the focused native window changed outside the command layer

These paths do not start in `FocusCommand`.

### Native focus sync path

The main refresh loop is in [Sources/AppBundle/layout/refresh.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/refresh.swift).

Early in a refresh session, AeroSpace does this:

1. ask macOS for the currently focused window with `getNativeFocusedWindow()` in [Sources/AppBundle/getNativeFocusedWindow.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/getNativeFocusedWindow.swift)
2. pass that result into `updateFocusCache(...)` in [Sources/AppBundle/focusCache.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focusCache.swift)
3. if the native focused window changed, call `nativeFocused?.focusWindow()`
4. `focusWindow()` calls `setFocus(to:)` in [Sources/AppBundle/focus.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/focus.swift)

So a mouse click is effectively converted into the same internal focus state update used elsewhere, but it enters through refresh/native sync instead of the `focus ...` command.

### Why accordion reacts to click

Accordion behavior is MRU-driven.

In `setFocus(to:)`, AeroSpace calls:

- `newFocus.windowOrNil?.markAsMostRecentChild()`

That updates MRU ancestry for the focused window.

Later, `layoutAccordion(...)` in [Sources/AppBundle/layout/layoutRecursive.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/layoutRecursive.swift) looks at:

- `mostRecentChild`
- `mruIndex`

and uses that to determine which child gets the selected/front position.

So when you click an accordion window:

- macOS changes focus
- AeroSpace syncs that focus
- the clicked window becomes MRU
- accordion layout puts that window into the selected position

### Why carousel reacts to click

Carousel click behavior is different.

Directional keyboard focus rotates carousel containers explicitly in `FocusCommand`.
But a click is not directional, so there is no `left/right/up/down` rule to apply.

That is why `setFocus(to:)` also calls:

- `newFocus.windowOrNil?.rotateCarouselAncestorsToFront()`

This helper walks up the ancestors of the newly focused window.
For each ancestor that is a carousel container, it moves the clicked branch into the front slot.

So when you click a carousel window:

- macOS changes focus
- AeroSpace syncs that focus
- the clicked branch is rotated to the front in each carousel ancestor
- `layoutCarousel(...)` renders it as the visible front card

### External trigger diagram

```mermaid
sequenceDiagram
    participant UserOrMacOS as "User / macOS"
    participant Refresh as "refresh session"
    participant Native as "getNativeFocusedWindow()"
    participant Cache as "updateFocusCache()"
    participant Window as "focusWindow()"
    participant FocusState as "setFocus(to:)"
    participant Accordion as "accordion MRU"
    participant Carousel as "carousel ancestor rotation"

    UserOrMacOS->>Refresh: focus changed outside command layer
    Refresh->>Native: query native focused window
    Native-->>Refresh: Window?
    Refresh->>Cache: updateFocusCache(nativeFocused)
    Cache->>Window: focusWindow()
    Window->>FocusState: setFocus(to:)
    FocusState->>Accordion: markAsMostRecentChild()
    FocusState->>Carousel: rotateCarouselAncestorsToFront()
```

## Other Important External Triggers

These are also worth knowing because they can affect behavior without starting from a direct layout/focus command.

### Refresh sessions

Many macOS events schedule a refresh session.

Examples:

- accessibility notifications
- startup
- menu bar actions
- config reload

Refresh sessions live in [Sources/AppBundle/layout/refresh.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/layout/refresh.swift).

The refresh pipeline does more than focus sync:

- refresh the model from macOS
- garbage collect dead windows/apps
- normalize containers
- re-layout visible workspaces

So a user-visible layout change can happen because a refresh observed changed state, not only because a command directly requested layout.

### Normalization

After refreshes and many commands, AeroSpace normalizes the tree.

That logic lives under tree normalization code, such as:

- [Sources/AppBundle/tree/normalizeContainers.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/normalizeContainers.swift)

Normalization can:

- remove empty containers
- flatten redundant containers
- preserve or repair MRU where needed

So tree structure can shift slightly after operations even when the command itself did not explicitly “rebuild” the tree.

### Workspace visibility changes

Changing active workspace on a monitor can indirectly affect:

- which workspace is focused
- which window becomes the effective focused window
- whether hidden workspaces are laid out or windows are hidden in corners

This is handled through the workspace/monitor logic in [Sources/AppBundle/tree/Workspace.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/tree/Workspace.swift) together with the refresh/layout pipeline.

### Mouse-driven move/resize

Mouse move and resize paths are separate from command parsing too.

Relevant files:

- [Sources/AppBundle/mouse/moveWithMouse.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/mouse/moveWithMouse.swift)
- [Sources/AppBundle/mouse/resizeWithMouse.swift](/Users/wessel.blokzijl/tmp/AeroSpace/Sources/AppBundle/mouse/resizeWithMouse.swift)

These paths use cached layout rectangles and tree relationships directly. They are another example of behavior that does not originate from a textual command.

## Why `effectiveLayoutDescription` Exists

The public layout string is not stored directly.

Instead it is derived from internal state:

- tiles: `layout + orientation`
- accordion: `layout + orientation`
- carousel: `layout + carouselDirection`

That mapping is centralized in `TilingContainer.effectiveLayoutDescription`.

Without that helper, the same conversion logic would be repeated in command formatting, listing output, tests, and possibly docs-related code.

Python analogy:

```python
@property
def effective_layout_description(self):
    ...
```

It is effectively a computed property that serializes internal state into the public command vocabulary.

## Swift Syntax Notes For A Python Reader

### `struct` vs `class`

- `class` is a reference type, closer to normal Python objects
- `struct` is a value type, more like an immutable-style data record, though Swift structs can still be mutable

In this area:

- `TreeNode`, `Workspace`, `TilingContainer`, `Window` are classes
- command-argument types are often structs

### `enum`

Swift enums are more powerful than Python `Enum`.

They are closer to:

- Python enums
- plus tagged unions / sum types

Example:

```swift
enum Layout {
    case tiles
    case accordion
    case carousel
}
```

This is used heavily instead of subclassing tiny strategy objects.

### `extension`

An `extension` is a way to add methods or computed properties to an existing type, often in another file section.

Python analogy:

- not exactly monkey-patching
- more like splitting one class definition across modules, but statically and safely

Example:

- the base `TreeNode` class is in one file
- helper traversal methods can be added in `TreeNodeEx.swift`

### Access control

Common levels you will see:

- `private`: visible only in the surrounding declaration / scope
- `fileprivate`: visible anywhere in the same file
- no keyword: internal to the module

Python has no strong equivalent. Think of this as enforced naming discipline, not just convention.

### `@MainActor`

This means “run on the main UI actor/thread.”

Python analogy:

- similar to “this must run on the GUI thread”
- or “this function is logically serialized on the main event loop”

This matters because AeroSpace manipulates macOS UI state and accessibility APIs.

## Upstream Review Framing

If you want to explain the architecture choice upstream, the short version is:

1. `carousel` was refactored to match the existing family-level handling of `tiles` and `accordion`
2. axis and presentation direction are different concepts in this codebase
3. therefore `layout`, `orientation`, and `carouselDirection` stay separate
4. explicit public names like `tl_carousel` still round-trip through parsing and formatting

That makes the change easier to reason about in generic code and limits carousel-specific branching to the places that actually need it.

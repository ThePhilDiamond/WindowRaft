import AppKit

/// A display's whole area and the part clear of the menu bar and Dock, in screen coordinates.
struct DisplayArea: Equatable {
    let frame: NSRect
    let visibleFrame: NSRect
}

/// Where the picture goes while it is dragged, worked out from facts alone so the selftest can
/// check it.
///
/// The rule: the picture belongs to the display under the pointer (its home display). When the
/// pointer crosses onto another display, the picture moves there at once, at that display's size,
/// with the pointer at the same place in it. On its home display it follows the pointer, and any
/// part of it past that display's edge is hidden.
///
/// Why the window never reaches past its home display's edge: macOS picks a window's display, and
/// so its pixel density, from the window's frame, and its window server and AppKit use different
/// rules for a window across two displays. While they disagree, a window drawn for a 2x laptop is
/// shown on a 1x monitor twice as large, one corner of the picture cut off by the window's edge
/// (seen on a DisplayLink monitor, 18 December 2026). A window on one display leaves nothing to
/// disagree about.
enum DragPlacement {
    struct Result {
        /// The layout to show, its window kept off every other display.
        let layout: Layout
        /// The home display's index in the displays given.
        let home: Int
        /// Whether the picture moved to another display.
        let switched: Bool
        let cardOnLeft: Bool
        let cardOnTop: Bool
    }

    /// - Parameters:
    ///   - content: where the drag puts the picture (screen coordinates), before any change of display.
    ///   - pointer: the pointer, in screen coordinates.
    ///   - home: the index of the display the picture is on now.
    ///   - cardInside: whether the button card is inside the picture now (kept while on one display).
    static func place(content: NSRect, pointer: NSPoint, displays: [DisplayArea], home: Int, cardOnLeft: Bool, cardOnTop: Bool,
                      cardInside: Bool, aspect: CGFloat, sizePercent: Int, shape: Shape, corner: Corner) -> Result {
        let frames = displays.map(\.frame)
        func otherDisplays(_ i: Int) -> [NSRect] { frames.enumerated().filter { $0.offset != i }.map(\.element) }
        let target = display(under: pointer, in: frames) ?? home
        // A fresh placement: on a change of display, or when the drag's picture isn't on its display
        // at all (a display went away mid-drag). The picture goes wholly onto the display, at its
        // size there, with the pointer at the same place in it where the display's edge allows. It
        // is kept within the display's whole area, not the part clear of the menu bar and Dock (the
        // drop does that), so the pointer stays on it as it crosses past a menu bar or Dock.
        if target != home || !content.intersects(frames[home]) {
            let d = displays[target]
            let size = Layout.forScreen(screenFrame: d.frame, visibleFrame: d.visibleFrame, aspect: aspect, sizePercent: sizePercent,
                                   shape: shape, corner: corner).content.size
            let c = center(keeping: pointer, in: content, size: size)
            let left = c.x < d.visibleFrame.midX, top = c.y > d.visibleFrame.midY
            let fresh = Layout.forScreen(screenFrame: d.frame, visibleFrame: d.visibleFrame, aspect: aspect, sizePercent: sizePercent,
                                    shape: shape, corner: corner, freeCenter: c, cardOnLeft: left, cardOnTop: top)
            let L = Layout.forPicture(content: fitInside(d.frame, centered: c, size: fresh.content.size), shape: shape,
                                 cardOnLeft: left, cardOnTop: top, cardInside: !fresh.controls.beside)
            return Result(layout: L.clipped(home: d.frame, others: otherDisplays(target)), home: target, switched: true, cardOnLeft: left, cardOnTop: top)
        }
        let d = displays[home]
        let left = Controls.cardOnLeft(current: cardOnLeft, centerX: content.midX, area: d.visibleFrame)
        let top = Controls.cardOnTop(current: cardOnTop, centerY: content.midY, area: d.visibleFrame)
        let L = Layout.forPicture(content: content, shape: shape, cardOnLeft: left, cardOnTop: top, cardInside: cardInside)
        return Result(layout: L.clipped(home: d.frame, others: otherDisplays(home)), home: home, switched: false, cardOnLeft: left, cardOnTop: top)
    }

    /// A rectangle of `size` centered on `c` as far as `area` allows, wholly inside it.
    static func fitInside(_ area: NSRect, centered c: NSPoint, size: CGSize) -> NSRect {
        NSRect(x: min(max((c.x - size.width / 2).rounded(), area.minX), area.maxX - size.width),
               y: min(max((c.y - size.height / 2).rounded(), area.minY), area.maxY - size.height),
               width: size.width, height: size.height)
    }

    /// The display a pointer is on (its index), or nil when it is on none. AppKit's convention for
    /// pointer positions (NSMouseInRect): a display's top row is on it, its bottom edge on the one below.
    static func display(under p: NSPoint, in frames: [NSRect]) -> Int? {
        frames.firstIndex { NSMouseInRect(p, $0, false) }
    }

    /// The center of a picture of `size` with the pointer at the same place in it, as a share of
    /// its width and height, as in `content`. (A pointer on the card beside the picture is past its
    /// edge; the placement then keeps the picture wholly on its display.)
    static func center(keeping p: NSPoint, in content: NSRect, size: CGSize) -> NSPoint {
        let fx = content.width > 0 ? (p.x - content.minX) / content.width : 0.5
        let fy = content.height > 0 ? (p.y - content.minY) / content.height : 0.5
        return NSPoint(x: p.x - fx * size.width + size.width / 2, y: p.y - fy * size.height + size.height / 2)
    }
}

extension Layout {
    /// The same layout with its window cut at its display's edge wherever another display lies
    /// beyond that edge, so no part of the window is on another display. An edge with no display
    /// beyond keeps the window's shadow room (nothing is drawn there, and the window keeps its size
    /// for the slide into a corner). The picture keeps its place; any part of it past a cut isn't shown.
    func clipped(home: NSRect, others: [NSRect]) -> Layout {
        guard Self.cutToDisplay(window, home: home, others: others) != window else { return self }
        // something is cut: on whole points, so each cut edge lands exactly on the display's edge
        // (only then, so an uncut window keeps its size for the slide into a corner)
        let w = Self.cutToDisplay(window.integral, home: home, others: others)
        guard w.width > 0, w.height > 0 else { return self }
        return Layout(content: content, window: w, pad: pad, radius: radius, controls: controls)
    }

    /// `window` with each edge that reaches onto another display moved back to the display's edge.
    private static func cutToDisplay(_ window: NSRect, home: NSRect, others: [NSRect]) -> NSRect {
        var w = window
        func onOtherDisplay(_ r: NSRect) -> Bool { others.contains { $0.intersects(r) } }
        if w.maxY > home.maxY, onOtherDisplay(NSRect(x: w.minX, y: home.maxY, width: w.width, height: w.maxY - home.maxY)) {
            w.size.height = home.maxY - w.minY
        }
        if w.minY < home.minY, onOtherDisplay(NSRect(x: w.minX, y: w.minY, width: w.width, height: home.minY - w.minY)) {
            w = NSRect(x: w.minX, y: home.minY, width: w.width, height: w.maxY - home.minY)
        }
        if w.maxX > home.maxX, onOtherDisplay(NSRect(x: home.maxX, y: w.minY, width: w.maxX - home.maxX, height: w.height)) {
            w.size.width = home.maxX - w.minX
        }
        if w.minX < home.minX, onOtherDisplay(NSRect(x: w.minX, y: w.minY, width: home.minX - w.minX, height: w.height)) {
            w = NSRect(x: home.minX, y: w.minY, width: w.maxX - home.minX, height: w.height)
        }
        return w
    }
}

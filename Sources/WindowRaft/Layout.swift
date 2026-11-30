import AppKit

/// Where the panel goes and how it is drawn, all in points. The numbers are
/// the ones Mac.apk's screen camera uses for its floating camera image
/// (runtime/src/screen_camera.mm, BuildLayout), so both look the same.
struct Layout {
    /// The picture's rectangle, in screen coordinates.
    let content: NSRect
    /// The panel window: the picture plus room for its shadows.
    let window: NSRect
    /// Space between the window's edge and the picture.
    let pad: CGFloat
    /// Corner radius of the picture (half the side for a circle).
    let radius: CGFloat

    // The floating effect: a wide, soft shadow that lifts the picture off the
    // screen and a tight one that defines its edge. Sized from the picture.
    var ambientBlur: CGFloat { max(4, content.height * 0.10) }
    var ambientDrop: CGFloat { content.height * 0.04 }
    let ambientOpacity: Float = 0.55
    var contactBlur: CGFloat { max(1.5, content.height * 0.02) }
    var contactDrop: CGFloat { content.height * 0.01 }
    let contactOpacity: Float = 0.35

    /// - Parameters:
    ///   - aspect: the captured window's width over its height.
    static func make(screen: NSScreen, aspect: CGFloat, sizePercent: Int, shape: Shape, corner: Corner, freeCenter: NSPoint? = nil) -> Layout {
        make(screenFrame: screen.frame, visibleFrame: screen.visibleFrame, aspect: aspect,
             sizePercent: sizePercent, shape: shape, corner: corner, freeCenter: freeCenter)
    }

    /// - Parameters:
    ///   - visibleFrame: the part of the screen clear of the menu bar and Dock.
    ///   - freeCenter: with free placement, where the picture's center goes; it is kept wholly
    ///     inside the area clear of the menu bar and Dock. Nil: the corner, with its margin.
    static func make(screenFrame: NSRect, visibleFrame area: NSRect, aspect: CGFloat, sizePercent: Int,
                     shape: Shape, corner: Corner, freeCenter: NSPoint? = nil) -> Layout {
        let screenHeight = screenFrame.height
        let margin = (screenHeight * 0.03).rounded()

        // The height is the chosen share of the screen height. Rounded and
        // rectangle show the whole window, so the width follows its aspect
        // ratio; the circle is as wide as it is tall.
        var h = (screenHeight * CGFloat(sizePercent) / 100).rounded()
        var w = shape == .circle ? h : (h * aspect).rounded()
        let maxW = area.width - 2 * margin, maxH = area.height - 2 * margin
        if w > maxW { h = (h * maxW / w).rounded(); w = maxW }
        if h > maxH { w = (w * maxH / h).rounded(); h = maxH }
        if shape == .circle { w = min(w, h); h = w }

        var x = corner.isLeft ? area.minX + margin : area.maxX - margin - w
        var y = corner.isTop ? area.maxY - margin - h : area.minY + margin
        if let p = freeCenter {
            x = min(max((p.x - w / 2).rounded(), area.minX), area.maxX - w)
            y = min(max((p.y - h / 2).rounded(), area.minY), area.maxY - h)
        }
        let content = NSRect(x: x, y: y, width: w, height: h)

        let radius: CGFloat = shape == .circle ? h / 2 : shape == .rounded ? (h * 0.12).rounded() : 0
        // Room for the ambient shadow: about three blur radii plus its drop.
        let pad = (3 * max(4, h * 0.10) + h * 0.04).rounded(.up)
        return Layout(content: content, window: content.insetBy(dx: -pad, dy: -pad), pad: pad, radius: radius)
    }

    /// The capture size in pixels: the picture's own pixel size. For a circle
    /// the window is captured whole at a size that covers the circle, and the
    /// circle is cut from its center.
    /// Zoomed in, the window is captured that much larger, so the part shown stays sharp
    /// (Capture caps it at the window's own pixels).
    func capturePixels(scale: CGFloat, aspect: CGFloat, shape: Shape, zoom: CGFloat = 1) -> CGSize {
        let w = content.width * scale * zoom, h = content.height * scale * zoom
        guard shape == .circle else { return CGSize(width: w, height: h) }
        return aspect >= 1 ? CGSize(width: h * aspect, height: h) : CGSize(width: w, height: w / aspect)
    }

    /// How far below the picture's top the sharing note's pill starts: lower in a circle,
    /// where the circle is wide enough for it.
    static func noteTop(height h: CGFloat, circle: Bool) -> CGFloat { circle ? h * 0.16 : max(6, h * 0.05) }
    /// The note's tallest pill (11-point type).
    static let noteMaxHeight: CGFloat = (11 * 1.8).rounded(.up)

    /// The Snap to Corners button on the picture: a circle near its bottom-right corner, in the
    /// picture's own coordinates (y up from its bottom), moved in from a rounded corner so it stays
    /// inside the shape (a circle included), and below the sharing note at the top. Nil when the
    /// picture is too small or too narrow for that: then there is no button, and the menu's
    /// Snap to Corners item is the way to switch it.
    static func pinButton(width w: CGFloat, height h: CGFloat, radius: CGFloat) -> CGRect? {
        let side = min(28, max(20, (h * 0.1).rounded()))
        let margin = max(6, (h * 0.04).rounded())
        let r = max(0, min(radius, w / 2, h / 2))
        let inset = (margin + r * (1 - 1 / 2.squareRoot())).rounded()   // clear of a rounded corner
        let b = CGRect(x: w - inset - side, y: inset, width: side, height: side)
        let circle = abs(w - h) < 1 && r >= h / 2 - 0.5
        guard diskFits(b, width: w, height: h, radius: r, gap: 4),
              b.maxY <= h - noteTop(height: h, circle: circle) - noteMaxHeight - 2 else { return nil }
        return b
    }

    /// Whether the circle in `b` lies inside a w by h rectangle with corners of `radius`, at least
    /// `gap` points in from its edge.
    static func diskFits(_ b: CGRect, width w: CGFloat, height h: CGFloat, radius: CGFloat, gap: CGFloat) -> Bool {
        let rho = b.width / 2 + gap, c = NSPoint(x: b.midX, y: b.midY)
        guard c.x >= rho, c.x <= w - rho, c.y >= rho, c.y <= h - rho else { return false }
        let R = max(0, min(radius, w / 2, h / 2))
        guard R > rho else { return true }
        let q = NSPoint(x: min(max(c.x, R), w - R), y: min(max(c.y, R), h - R))
        return hypot(c.x - q.x, c.y - q.y) <= R - rho
    }

    /// The part of the captured picture shown at a zoom: its center, 1/zoom of it each way,
    /// in the unit square a layer's contentsRect uses.
    static func zoomRect(_ zoom: CGFloat) -> CGRect {
        let f = 1 / max(1, zoom)
        return CGRect(x: (1 - f) / 2, y: (1 - f) / 2, width: f, height: f)
    }
}

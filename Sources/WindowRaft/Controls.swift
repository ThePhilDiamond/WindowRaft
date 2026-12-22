import AppKit

/// The button card on the picture: three 24-point buttons, Snap to Corners at the bottom with
/// smaller and larger above it, on a dark card that is always the same size. Large pictures hold it
/// inside a bottom corner (a curved band inside the edge of a circle), with the buttons
/// faint and the card's background showing only while the pointer is near. Below 2.5 times the
/// card's height it slides out beside the picture instead (a curved band around a circle), while
/// the pointer is on the picture or the card's place. Inside or beside, it is on one side, the
/// card's side: the side nearer the screen's edge, decided where the picture is put and kept while
/// it resizes (see `cardOnLeft`).
/// All positions are in the picture's own coordinates: y up from its bottom, and beside the
/// picture, outside its bounds.
struct Controls {
    static let buttonSide: CGFloat = 24, gap: CGFloat = 6, cardPad: CGFloat = 6
    static let cardWidth = buttonSide + 2 * cardPad                       // 36
    static let cardHeight = 3 * buttonSide + 2 * gap + 2 * cardPad        // 96
    /// The smallest picture: the button column plus 8 points above and below it.
    static let minPictureHeight = 3 * buttonSide + 2 * gap + 16           // 100
    /// Below this height the card goes beside the picture.
    static let besideBelow = 2.5 * cardHeight                             // 240
    /// Between the picture and the card beside it, and inside from the picture's edge.
    static let besideGap: CGFloat = 6, edge: CGFloat = 8, circleEdge: CGFloat = 6
    /// How far around the card the pointer still counts as on it.
    static let reach: CGFloat = 6
    /// How far the card and its reach extend beyond the picture's side when beside it.
    static let besideExtent = besideGap + cardWidth + reach

    /// Inside the picture's bottom-right or bottom-left corner, or beside it on the right or left.
    enum Placement: Equatable { case insideRight, insideLeft, right, left }
    let placement: Placement
    /// Whether the card is at the picture's top (a top corner), not its bottom.
    var top = false
    /// Each button's center.
    let centers: [PictureControl: CGPoint]
    /// The card's outline.
    let card: CGPath
    /// The card and `reach` around it: with the picture, where the pointer brings the card.
    let reachArea: CGPath
    /// Beside the picture, where the card slides out from (an offset toward the picture).
    let tucked: CGVector

    var beside: Bool { placement == .right || placement == .left }

    /// - Parameters:
    ///   - onLeft, onTop: the card's corner.
    ///   - inside: put the card inside the picture even below 240 points, where it fits (for a picture
    ///     too wide for the screen to have room beside it).
    static func forPicture(width w: CGFloat, height h: CGFloat, radius: CGFloat, circle: Bool, onLeft: Bool, onTop: Bool = false,
                     inside forceInside: Bool = false) -> Controls {
        let r = max(0, min(radius, w / 2, h / 2))
        var card: Controls
        if h >= besideBelow || forceInside, let inside = insideCard(width: w, height: h, radius: r, circle: circle) {
            card = onLeft ? inside.mirrored(width: w, as: .insideLeft) : inside
        } else {
            card = besideCard(width: w, height: h, radius: r, circle: circle, onLeft: onLeft)
        }
        return onTop ? card.flipped(height: h) : card
    }

    /// The same card reflected top for bottom, for a top corner. The buttons keep their order up the
    /// column (larger at the top, then smaller, then Snap to Corners), so plus is always above minus.
    private func flipped(height h: CGFloat) -> Controls {
        var m = CGAffineTransform(translationX: 0, y: h).scaledBy(x: 1, y: -1)
        let ys = centers.values.map { CGPoint(x: $0.x, y: h - $0.y) }.sorted { $0.y < $1.y }
        var c = Controls(placement: placement, centers: zip(PictureControl.allCases, ys).reduce(into: [:]) { $0[$1.0] = $1.1 },
                         card: card.copy(using: &m) ?? card, reachArea: reachArea.copy(using: &m) ?? reachArea, tucked: tucked)
        c.top = true
        return c
    }

    /// How far the card's reach goes past each edge of a w by h picture.
    func overhang(width w: CGFloat, height h: CGFloat) -> (left: CGFloat, right: CGFloat, below: CGFloat, above: CGFloat) {
        let b = reachArea.boundingBoxOfPath
        return (max(0, -b.minX).rounded(.up), max(0, b.maxX - w).rounded(.up), max(0, -b.minY).rounded(.up), max(0, b.maxY - h).rounded(.up))
    }

    /// How far past the screen's middle (as a share of the distance from the middle to the edge)
    /// a dragged picture's center goes before its card changes side, so a quick drag that only
    /// just crosses the middle doesn't flip it.
    static let sideMargin: CGFloat = 0.25

    /// The card's side for a picture centered at `x` on a screen whose usable area spans `area`
    /// (true: left): the side nearer that edge, but kept (`current`) until the center is
    /// `sideMargin` past the middle. Nil `current`: no side yet, so the nearer edge.
    static func cardOnLeft(current: Bool?, centerX x: CGFloat, area: NSRect) -> Bool {
        nearerLowEdge(current: current, at: x, low: area.minX, high: area.maxX)
    }

    /// The same for top and bottom (true: top).
    static func cardOnTop(current: Bool?, centerY y: CGFloat, area: NSRect) -> Bool {
        !nearerLowEdge(current: current.map { !$0 }, at: y, low: area.minY, high: area.maxY)
    }

    private static func nearerLowEdge(current: Bool?, at v: CGFloat, low: CGFloat, high: CGFloat) -> Bool {
        let mid = (low + high) / 2, band = sideMargin * (high - low) / 2
        switch current {
        case true?: return v < mid + band
        case false?: return v < mid - band
        case nil: return v < mid
        }
    }

    /// The angle between neighbouring buttons on a circle of radius `rho`.
    private static func buttonAngle(_ rho: CGFloat) -> CGFloat { 2 * asin(min(1, (buttonSide + gap) / 2 / rho)) }

    /// A band along an arc, with round ends.
    private static func arcBand(center c: CGPoint, rho: CGFloat, from a0: CGFloat, to a1: CGFloat, width: CGFloat) -> CGPath {
        let arc = CGMutablePath()
        arc.addArc(center: c, radius: rho, startAngle: a0, endAngle: a1, clockwise: false)
        return arc.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }

    private static func rectCard(_ p: Placement, centers: [CGPoint], cardRect: CGRect, cornerRadius: CGFloat, tucked: CGVector) -> Controls {
        let cr = min(cornerRadius, cardRect.width / 2)
        let reach = cardRect.insetBy(dx: -Self.reach, dy: -Self.reach)
        return Controls(placement: p, centers: zip(PictureControl.allCases, centers).reduce(into: [:]) { $0[$1.0] = $1.1 },
                        card: CGPath(roundedRect: cardRect, cornerWidth: cr, cornerHeight: cr, transform: nil),
                        reachArea: CGPath(roundedRect: reach, cornerWidth: cr + Self.reach, cornerHeight: cr + Self.reach, transform: nil),
                        tucked: tucked)
    }

    /// Inside the picture, or nil when the card doesn't fit there (a narrow picture).
    private static func insideCard(width w: CGFloat, height h: CGFloat, radius r: CGFloat, circle: Bool) -> Controls? {
        if circle {
            let c = CGPoint(x: w / 2, y: h / 2), rho = r - circleEdge - cardWidth / 2
            guard rho > cardWidth else { return nil }
            let s = buttonAngle(rho), mid = -CGFloat.pi / 4
            let angles = [mid - s, mid, mid + s]
            let centers = angles.map { CGPoint(x: c.x + rho * cos($0), y: c.y + rho * sin($0)) }
            return Controls(placement: .insideRight, centers: zip(PictureControl.allCases, centers).reduce(into: [:]) { $0[$1.0] = $1.1 },
                            card: arcBand(center: c, rho: rho, from: angles[0], to: angles[2], width: cardWidth),
                            reachArea: arcBand(center: c, rho: rho, from: angles[0], to: angles[2], width: cardWidth + 2 * reach),
                            tucked: .zero)
        }
        // in from a rounded corner far enough that the card's round bottom stays `edge` inside it
        let capR = min(r, cardWidth / 2) == 0 ? 0 : cardWidth / 2
        var inset = edge
        if r > capR + edge { inset = max(edge, r - capR - (r - capR - edge) / 2.squareRoot()) }
        inset = inset.rounded(.up)
        let card = CGRect(x: w - inset - cardWidth, y: inset, width: cardWidth, height: cardHeight)
        // (at 240 points and up the card is well below the sharing note; the selftest checks it)
        guard card.minX >= edge else { return nil }
        let centers = (0..<3).map { CGPoint(x: card.midX, y: card.minY + cardPad + buttonSide / 2 + CGFloat($0) * (buttonSide + gap)) }
        return rectCard(.insideRight, centers: centers, cardRect: card, cornerRadius: r, tucked: .zero)
    }

    /// The same card reflected across the picture's middle (left for right).
    private func mirrored(width w: CGFloat, as p: Placement) -> Controls {
        var m = CGAffineTransform(translationX: w, y: 0).scaledBy(x: -1, y: 1)
        // (mirrored before any flip to the top, so `top` is still false here)
        return Controls(placement: p, centers: centers.mapValues { CGPoint(x: w - $0.x, y: $0.y) },
                        card: card.copy(using: &m) ?? card, reachArea: reachArea.copy(using: &m) ?? reachArea,
                        tucked: CGVector(dx: -tucked.dx, dy: tucked.dy))
    }

    private static func besideCard(width w: CGFloat, height h: CGFloat, radius r: CGFloat, circle: Bool, onLeft: Bool) -> Controls {
        let p: Placement = onLeft ? .left : .right
        let tucked = CGVector(dx: onLeft ? besideGap + cardWidth : -(besideGap + cardWidth), dy: 0)
        if circle {
            let c = CGPoint(x: w / 2, y: h / 2), rho = r + besideGap + cardWidth / 2
            let s = buttonAngle(rho), mid = -CGFloat.pi / 9                       // a little below the right-hand side
            let angles = [mid - s, mid, mid + s]
            var centers = angles.map { CGPoint(x: c.x + rho * cos($0), y: c.y + rho * sin($0)) }
            var card = arcBand(center: c, rho: rho, from: angles[0], to: angles[2], width: cardWidth)
            var reachArea = arcBand(center: c, rho: rho, from: angles[0], to: angles[2], width: cardWidth + 2 * reach)
            if onLeft {   // mirrored across the picture's middle
                centers = centers.map { CGPoint(x: w - $0.x, y: $0.y) }
                var m = CGAffineTransform(translationX: w, y: 0).scaledBy(x: -1, y: 1)
                card = card.copy(using: &m) ?? card
                reachArea = reachArea.copy(using: &m) ?? reachArea
            }
            return Controls(placement: p, centers: zip(PictureControl.allCases, centers).reduce(into: [:]) { $0[$1.0] = $1.1 },
                            card: card, reachArea: reachArea, tucked: tucked)
        }
        let y = max(0, min(edge, ((h - cardHeight) / 2).rounded(.down)))
        let card = CGRect(x: onLeft ? -besideGap - cardWidth : w + besideGap, y: y, width: cardWidth, height: cardHeight)
        let centers = (0..<3).map { CGPoint(x: card.midX, y: card.minY + cardPad + buttonSide / 2 + CGFloat($0) * (buttonSide + gap)) }
        return rectCard(p, centers: centers, cardRect: card, cornerRadius: r, tucked: tucked)
    }
}

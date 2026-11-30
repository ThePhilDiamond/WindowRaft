import AppKit
import QuartzCore

/// The buttons on the picture, bottom to top: Snap to Corners, smaller, larger.
enum PictureControl: String, CaseIterable {
    case pin, smaller, larger
}

/// One round button on the picture: a see-through dark fill with a light ring and a white icon,
/// and a dark halo outside the ring and behind the icon, so one edge shows on any background.
/// The ring and halo are always solid; at rest the fill is lighter and the icon slightly faded,
/// and under the pointer the fill darkens and the icon is solid. A button that can't act (larger
/// at the largest size) keeps its ring with a dim icon, and doesn't brighten.
final class PictureButton {
    let layer = CALayer()
    private let icon = CALayer()
    static let restingFill: CGFloat = 0.2, brightFill: CGFloat = 0.55
    static let restingIcon: Float = 0.8, dimIcon: Float = 0.3
    private(set) var bright = false
    private var scale: CGFloat = 2

    /// The SF Symbol shown.
    var symbol = "" {
        didSet { if symbol != oldValue { drawIcon() } }
    }
    /// Whether a click does something.
    var enabled = true {
        didSet { if enabled != oldValue { if !enabled { bright = false }; restyle(animated: false) } }
    }

    init() {
        layer.borderWidth = 1
        layer.borderColor = NSColor.white.withAlphaComponent(0.85).cgColor
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = 0.6
        layer.shadowRadius = 1.5
        layer.shadowOffset = .zero
        icon.shadowColor = NSColor.black.cgColor
        icon.shadowOpacity = 0.7
        icon.shadowRadius = 1
        icon.shadowOffset = .zero
        layer.addSublayer(icon)
        restyle(animated: false)
    }

    /// Where the button goes, in its parent layer's coordinates; nil hides it.
    func place(_ frame: CGRect?, scale: CGFloat) {
        self.scale = scale
        layer.isHidden = frame == nil
        layer.frame = frame ?? .zero
        layer.cornerRadius = layer.frame.height / 2
        layer.shadowPath = CGPath(ellipseIn: layer.bounds, transform: nil)
        layer.contentsScale = scale
        drawIcon()
    }

    /// The button's frame in its parent layer, or nil when it isn't shown.
    var frame: CGRect? { layer.isHidden || layer.frame.width <= 0 ? nil : layer.frame }

    func setBright(_ on: Bool) {
        let b = on && enabled
        guard b != bright else { return }
        bright = b
        restyle(animated: true)
    }

    private func restyle(animated: Bool) {
        CATransaction.begin()
        if animated { CATransaction.setAnimationDuration(0.15) } else { CATransaction.setDisableActions(true) }
        layer.backgroundColor = NSColor.black.withAlphaComponent(bright ? Self.brightFill : Self.restingFill).cgColor
        icon.opacity = !enabled ? Self.dimIcon : (bright ? 1 : Self.restingIcon)
        CATransaction.commit()
    }

    private func drawIcon() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = layer.bounds
        let config = NSImage.SymbolConfiguration(pointSize: (b.height * 0.48).rounded(), weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        if b.height > 0, !symbol.isEmpty,
           let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let s = image.size
            icon.frame = CGRect(x: ((b.width - s.width) / 2).rounded(), y: ((b.height - s.height) / 2).rounded(), width: s.width, height: s.height)
            icon.contents = image.layerContents(forContentsScale: scale)
            icon.contentsScale = scale
        }
        CATransaction.commit()
    }

    // For the selftest.
    var iconDrawn: Bool { icon.contents != nil }
    var fill: CGFloat { layer.backgroundColor?.alpha ?? 0 }
    var iconOpacity: Float { icon.opacity }
    /// A light ring (seen on dark pictures) and a dark halo and icon shadow (seen on light ones),
    /// all solid whatever the state.
    var hasEdges: Bool {
        layer.opacity == 1 && layer.borderWidth > 0 && (layer.borderColor?.components?.first ?? 0) > 0.9
            && (layer.borderColor?.alpha ?? 0) >= 0.85 && layer.shadowOpacity > 0 && layer.shadowPath != nil
            && icon.shadowOpacity > 0
    }
}

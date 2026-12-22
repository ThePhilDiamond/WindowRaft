import AppKit

/// A one-line hint at the top of the screen while macOS's window picker is open. The picker's
/// button says "Share Window" and macOS offers no way to change it, so the hint says what the
/// click does here: it floats the window, and shares nothing.
/// With Switch Window, the window floating until then (which the picker doesn't offer) gets a
/// dim and a card saying it is already floating.
final class PickerHint {
    private var panel: NSPanel?
    private var current: NSPanel?
    private var keepOver: [NSObjectProtocol] = []
    private var settle: Timer?
    private var timeout: Timer?

    static let text = "Click the window to float, then Share Window. Nothing is shared."
    static let currentText = "This window is already floating"
    static let currentDetail = "Choose another window to float instead."

    /// A window's bounds from the window list (top-left origin, from the main display's top) as an
    /// AppKit frame (bottom-left origin), given the main display's height.
    static func appKitFrame(_ bounds: CGRect, mainHeight: CGFloat) -> NSRect {
        NSRect(x: bounds.minX, y: mainHeight - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    /// `current`: the window floating until now and its bounds from the window list, if switching.
    func show(current: (id: CGWindowID, bounds: CGRect)? = nil) {
        hide()
        // only for a window on screen now (not minimized or on another Space), where it is now
        if let current, let main = NSScreen.screens.first, let bounds = Self.onScreenBounds(of: current.id),
           bounds.width > 0, bounds.height > 0 {
            showFloatingNotice(Self.appKitFrame(bounds, mainHeight: main.frame.height), over: current.id)
        }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let label = NSTextField(labelWithString: Self.text)
        label.font = font
        label.textColor = .white
        label.sizeToFit()
        let padX: CGFloat = 16, padY: CGFloat = 9
        let size = NSSize(width: (label.frame.width + padX * 2).rounded(.up), height: (label.frame.height + padY * 2).rounded(.up))
        let area = screen.visibleFrame
        let frame = NSRect(x: (area.midX - size.width / 2).rounded(), y: area.maxY - 14 - size.height, width: size.width, height: size.height)

        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu                       // above ordinary windows while the picker is up
        p.ignoresMouseEvents = true                // never in the way of the picker
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.sharingType = .none                      // like the picture, not in screen captures
        p.isReleasedWhenClosed = false

        let back = NSView(frame: NSRect(origin: .zero, size: size))
        back.wantsLayer = true
        back.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        back.layer?.cornerRadius = size.height / 2
        back.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        back.layer?.borderWidth = 1
        label.frame.origin = NSPoint(x: padX, y: padY)
        back.addSubview(label)
        p.contentView = back
        p.orderFrontRegardless()
        panel = p
        // gone after two minutes even if the picker never reports back
        timeout = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in self?.hide() }
    }

    private func showFloatingNotice(_ frame: NSRect, over window: CGWindowID) {
        let p = Self.overlayPanel(frame)
        p.level = .normal   // in the ordinary stack just over the window, so windows in front of it cover it too
        let dim = NSView(frame: NSRect(origin: .zero, size: frame.size))
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        dim.layer?.cornerRadius = 10

        // a card like macOS's own notices: the app's icon, a bold line, a quieter line under it,
        // on the system material (light or dark with the Mac's appearance)
        let title = NSTextField(labelWithString: Self.currentText)
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .labelColor
        title.sizeToFit()
        let detail = NSTextField(labelWithString: Self.currentDetail)
        detail.font = NSFont.systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.sizeToFit()
        let iconSide: CGFloat = 36
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.imageScaling = .scaleProportionallyUpOrDown
        let pad: CGFloat = 14, gap: CGFloat = 10, lineGap: CGFloat = 2
        let textWidth = max(title.frame.width, detail.frame.width)
        let textHeight = title.frame.height + lineGap + detail.frame.height
        let card = NSSize(width: (pad + iconSide + gap + textWidth + pad + 4).rounded(.up),
                          height: (max(iconSide, textHeight) + pad * 2).rounded(.up))
        let back = NSVisualEffectView(frame: NSRect(x: ((frame.width - card.width) / 2).rounded(),
                                                    y: ((frame.height - card.height) / 2).rounded(),
                                                    width: card.width, height: card.height))
        back.material = .popover
        back.blendingMode = .withinWindow
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 12
        back.layer?.masksToBounds = true
        back.layer?.borderColor = NSColor.separatorColor.cgColor
        back.layer?.borderWidth = 0.5
        icon.frame = NSRect(x: pad, y: ((card.height - iconSide) / 2).rounded(), width: iconSide, height: iconSide)
        let textBottom = ((card.height - textHeight) / 2).rounded()
        detail.frame.origin = NSPoint(x: pad + iconSide + gap, y: textBottom)
        title.frame.origin = NSPoint(x: pad + iconSide + gap, y: textBottom + detail.frame.height + lineGap)
        back.addSubview(icon)
        back.addSubview(title)
        back.addSubview(detail)
        if Self.cardFits(card, in: frame.size) { dim.addSubview(back) }   // a window too small for it keeps just the dim
        p.contentView = dim
        p.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]   // on the window's Space only
        p.order(.above, relativeTo: Int(window))
        current = p
        // While the picker is open, another app may come forward (Cmd-Tab, a click) or the Space change:
        // then, and only then, the notice goes back just over the window, follows it if moved, and goes
        // if it's off screen. Nothing runs on a timer: a timer reordering windows (even only when out of
        // place) sometimes kept Cmd-Tab from finishing on key release. The check runs once the switch is
        // done, and again 0.3 s later, when the windows have settled.
        let recheck: (Notification) -> Void = { [weak self, weak p] _ in
            guard let p else { return }
            Self.putBack(p, over: window)
            self?.settle?.invalidate()
            self?.settle = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak p] _ in
                if let p { Self.putBack(p, over: window) }
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        keepOver = [ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: recheck),
                    ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: recheck)]
    }

    /// Puts the notice back just over its window, where it is now, or out of sight while the window
    /// is off screen; changes only what is out of place.
    private static func putBack(_ p: NSPanel, over window: CGWindowID) {
        guard let main = NSScreen.screens.first else { return }
        guard let bounds = onScreenBounds(of: window) else { if p.isVisible { p.orderOut(nil) }; return }
        let f = appKitFrame(bounds, mainHeight: main.frame.height)
        if f.size == p.frame.size && f.origin != p.frame.origin { p.setFrameOrigin(f.origin) }   // moved (a resized window keeps the old card size)
        let above = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow], window) as? [[String: Any]] ?? []
        if !p.isVisible || !isJustAbove(CGWindowID(p.windowNumber), in: above) { p.order(.above, relativeTo: Int(window)) }
    }

    /// Whether `panel` is the window just over the one whose `above` list (front to back) is given.
    static func isJustAbove(_ panel: CGWindowID, in above: [[String: Any]]) -> Bool {
        (above.last?[kCGWindowNumber as String] as? NSNumber)?.uint32Value == panel
    }

    /// Whether the card, with a margin of 12 points all round, fits on a window of `size`.
    static func cardFits(_ card: NSSize, in size: NSSize) -> Bool {
        card.width + 24 <= size.width && card.height + 24 <= size.height
    }

    /// The window's bounds while it is on screen (not closed, minimized, or on another Space).
    static func onScreenBounds(of window: CGWindowID) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], window) as? [[String: Any]],
              let e = list.first, (e[kCGWindowIsOnscreen as String] as? Bool) == true,
              let dict = e[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: dict)
    }

    private static func overlayPanel(_ frame: NSRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true                // never in the way of the picker
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.sharingType = .none                      // like the picture, not in screen captures
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        return p
    }

    func hide() {
        timeout?.invalidate()
        timeout = nil
        panel?.orderOut(nil)
        panel = nil
        for o in keepOver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        keepOver = []
        settle?.invalidate()
        settle = nil
        current?.orderOut(nil)
        current = nil
    }
}

import AppKit
import QuartzCore

/// The floating panel: borderless, always on top, on every Space and over
/// full-screen apps, never takes focus, and left out of screen sharing.
final class PiPPanel: NSPanel {
    /// On from when the picture shows until it goes, so nothing is watched with nothing floating.
    private let pointerWatch: PointerWatch

    init(pointerWatch: PointerWatch = PointerWatch()) {
        self.pointerWatch = pointerWatch
        super.init(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false                 // the shadows are drawn by PiPView
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false                 // PiPView moves it, so it can snap
        sharingType = .none               // not in screen captures (tested on macOS 26.6.2)
        animationBehavior = .none
        contentView = PiPView()
        pointerWatch.onMove = { [weak self] in self?.pipView.refreshPointer() }
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        pointerWatch.start()
        pipView.refreshPointer()          // where it is now: nothing was watching until here
    }

    override func orderOut(_ sender: Any?) {
        pointerWatch.stop()
        pipView.pointerMoved(to: nil)     // so the next picture doesn't start with this one's card out
        super.orderOut(sender)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// macOS keeps a window's top edge below the menu bar. This window's top edge is
    /// transparent room for the shadow, about a third of the picture's height, so that rule
    /// kept the picture itself well below the top of the screen, both when dragged and in
    /// the top corners. Window Raft places the picture itself, clear of the menu bar
    /// (Layout.forScreen), so the window is left where it is put.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    var pipView: PiPView { contentView as! PiPView }
}

/// Draws the live picture with its shape, two shadows and a hairline, and
/// handles dragging and the right-click menu.
final class PiPView: NSView {
    private let ambient = CALayer()
    private let contact = CALayer()
    private let video = CALayer()
    private let outline = CAShapeLayer()
    /// A small note across the top of the picture saying whether screen shares show it.
    private let note = CALayer()
    private let noteText = CATextLayer()
    /// The note's wordings, longest first; the longest that fits is shown.
    private var noteStrings: [String] = []
    private var noteHideTimer: Timer?
    private var hovering = false
    private var noteScale: CGFloat = 2
    /// Off: the note never shows.
    var noteEnabled = true {
        didSet { if !noteEnabled { noteHideTimer?.invalidate(); showNote(false) } }
    }

    /// The button card (see Controls): its background and three buttons, in one layer that sits
    /// above the picture when the card is inside it, and behind it when the card slides out beside it.
    private let controlsLayer = CALayer()
    private let cardLayer = CAShapeLayer()
    private let buttons: [PictureControl: PictureButton] = Dictionary(uniqueKeysWithValues: PictureControl.allCases.map { ($0, PictureButton()) })
    /// The card: a dark fill (seen on light pictures) with a light outline (seen on dark ones).
    static let cardFill: CGFloat = 0.55, cardEdge: CGFloat = 0.55
    private var pressedControl: PictureControl?
    private var windowObservers: [NSObjectProtocol] = []
    /// Whether the pointer is on the picture or the card's place: the card shows, and so does the
    /// sharing note.
    private(set) var pointerIn = false
    /// Whether the picture snaps to corners, shown by the pin button's icon: a pin, or a crossed-out pin.
    var snapping = true {
        didSet { buttons[.pin]?.symbol = Self.pinSymbol(snapping: snapping) }
    }
    static func pinSymbol(snapping: Bool) -> String { snapping ? "pin.fill" : "pin.slash" }
    /// Whether a size step would change the picture; a button that can't is dimmed and does nothing.
    var canGrow = true { didSet { buttons[.larger]?.enabled = canGrow } }
    var canShrink = true { didSet { buttons[.smaller]?.enabled = canShrink } }
    /// A click on the pin button.
    var onToggleSnap: (() -> Void)?
    /// A click on larger (+1) or smaller (-1), with that button's center on screen.
    var onSizeStep: ((Int, PictureControl, NSPoint) -> Void)?
    /// The pointer has left the picture and the card's place.
    var onPointerLeft: (() -> Void)?

    /// Called as the picture is dragged, with where the drag puts the picture and the pointer, in
    /// screen coordinates. The app places the window (DragPlacement); the view doesn't move it.
    var onDragMoved: ((NSRect, NSPoint) -> Void)?
    /// Called on release after a drag, with the picture's center in screen coordinates.
    var onDragEnded: ((NSPoint) -> Void)?
    var menuProvider: (() -> NSMenu)?
    /// Scrolling over the picture: whole steps, up to zoom in, down to zoom out.
    var onZoomSteps: ((Int) -> Void)?
    /// Pinching on a trackpad: the change in magnification (0.1 is 10% larger).
    var onPinch: ((CGFloat) -> Void)?
    var onPinchBegan: (() -> Void)?
    private var scrollAccumulated: CGFloat = 0

    private var layout: Layout?
    private var dragStartMouse: NSPoint?
    /// The picture's rectangle on screen when the drag started (or was last restarted).
    private var dragStartContent = NSRect.zero
    private var moved = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        let root = layer!
        root.backgroundColor = NSColor.clear.cgColor
        for s in [ambient, contact] {
            s.shadowColor = NSColor.black.cgColor
            s.zPosition = -2              // below the card when it sits behind the picture
            root.addSublayer(s)
        }
        video.backgroundColor = NSColor.black.cgColor
        video.masksToBounds = true
        video.cornerCurve = .circular
        root.addSublayer(video)
        outline.fillColor = nil
        outline.strokeColor = NSColor.white.withAlphaComponent(0.35).cgColor
        root.addSublayer(outline)
        note.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
        note.opacity = 0
        noteText.alignmentMode = .center
        noteText.isWrapped = false
        noteText.truncationMode = .end
        note.addSublayer(noteText)
        video.addSublayer(note)      // inside the picture, so its shape clips it
        buttons[.pin]?.symbol = Self.pinSymbol(snapping: snapping)
        buttons[.smaller]?.symbol = "minus"
        buttons[.larger]?.symbol = "plus"
        cardLayer.fillColor = NSColor.black.withAlphaComponent(Self.cardFill).cgColor
        cardLayer.strokeColor = NSColor.white.withAlphaComponent(Self.cardEdge).cgColor
        cardLayer.lineWidth = 1
        controlsLayer.addSublayer(cardLayer)
        for c in PictureControl.allCases { if let b = buttons[c] { controlsLayer.addSublayer(b.layer) } }
        root.addSublayer(controlsLayer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameter slideFrom: when the card changes corner under a still picture (while dragging),
    ///   where on screen the card was, relative to its new place: it slides from there.
    func apply(_ L: Layout, shape: Shape, scale: CGFloat, slideFrom: CGVector? = nil) {
        layout = L
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let r = CGRect(origin: L.contentOrigin, size: L.content.size)
        let local = CGRect(origin: .zero, size: r.size)
        let radius = min(L.radius, r.width / 2, r.height / 2)
        let path = CGPath(roundedRect: local, cornerWidth: radius, cornerHeight: radius, transform: nil)

        let shadows: [(CALayer, CGFloat, CGFloat, Float)] = [
            (ambient, L.ambientBlur, L.ambientDrop, L.ambientOpacity),
            (contact, L.contactBlur, L.contactDrop, L.contactOpacity),
        ]
        for (s, blur, drop, opacity) in shadows {
            s.frame = r
            s.shadowPath = path
            s.shadowRadius = blur
            s.shadowOffset = CGSize(width: 0, height: -drop)   // y points up: a drop is downward
            s.shadowOpacity = opacity
        }

        video.frame = r
        video.cornerRadius = radius
        // Rounded and rectangle: the whole window, fitted (the panel has the
        // window's aspect ratio). Circle: filled, so the circle is cut from
        // the center of the picture. Never stretched.
        video.contentsGravity = shape == .circle ? .resizeAspectFill : .resizeAspect

        let px = 1 / scale                                       // a 1-pixel hairline
        let inner = local.insetBy(dx: px / 2, dy: px / 2)
        let innerRadius = max(0, min(radius - px / 2, inner.width / 2, inner.height / 2))
        outline.frame = r
        outline.lineWidth = px
        outline.path = CGPath(roundedRect: inner, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil)

        for l in [layer!, ambient, contact, video, outline] { l.contentsScale = scale }
        noteScale = scale
        layoutNote()
        // the card: fixed size, placed from the picture's corner
        controlsLayer.frame = CGRect(origin: .zero, size: L.window.size)
        controlsLayer.zPosition = L.controls.beside ? -1 : 1
        var move = CGAffineTransform(translationX: r.minX, y: r.minY)
        cardLayer.path = L.controls.card.copy(using: &move)
        let side = Controls.buttonSide
        for c in PictureControl.allCases {
            let frame = L.controls.centers[c].map { CGRect(x: r.minX + $0.x - side / 2, y: r.minY + $0.y - side / 2, width: side, height: side) }
            buttons[c]?.place(frame, scale: scale)
        }
        for l in [controlsLayer, cardLayer] { l.contentsScale = scale }
        showControls(animated: false)
        CATransaction.commit()
        if let d = slideFrom, d.dx != 0 || d.dy != 0 {
            let slide = CABasicAnimation(keyPath: "transform.translation")
            slide.fromValue = NSValue(size: CGSize(width: d.dx, height: d.dy))
            slide.toValue = NSValue(size: .zero)
            slide.isAdditive = true
            slide.duration = 0.22
            slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            controlsLayer.add(slide, forKey: "slide")
        }
        updateTrackingAreas()
    }

    /// The card's center on screen (for a slide when it changes corner).
    var cardCenter: NSPoint? {
        guard let layout, let window else { return nil }
        let b = layout.controls.card.boundingBoxOfPath
        return NSPoint(x: window.frame.minX + layout.contentOrigin.x + b.midX, y: window.frame.minY + layout.contentOrigin.y + b.midY)
    }

    // MARK: The screen-share note

    /// Sets the note's wordings, longest first (the longest that fits is shown); the note
    /// shows on hover, and for a few seconds after `flashNote`.
    func setNote(_ wordings: [String]) {
        noteStrings = wordings
        layoutNote()
    }

    /// Shows the note for four seconds (longer while the pointer is over the picture).
    func flashNote() {
        guard noteEnabled else { return }
        showNote(true)
        noteHideTimer?.invalidate()
        noteHideTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            guard let self, !self.hovering else { return }
            self.showNote(false)
        }
    }

    private func showNote(_ visible: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        note.opacity = visible ? 1 : 0
        CATransaction.commit()
    }

    /// A pill near the top of the picture, its text sized to the picture and kept inside
    /// its shape: lower down in a circle, where the circle is wide enough.
    private func layoutNote() {
        guard let L = layout else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let w = L.content.width, h = L.content.height
        let isCircle = abs(w - h) < 1 && L.radius >= h / 2 - 0.5
        func styledText(_ str: String, _ s: CGFloat) -> NSAttributedString {
            NSAttributedString(string: str, attributes: [
                .font: NSFont.systemFont(ofSize: s, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(0.95)])
        }
        let room = isCircle ? w * 0.72 : w * 0.9
        // readable first: the longest wording that fits at 11 points, then smaller type, down to 9
        var size: CGFloat = 11
        var text = styledText(noteStrings.last ?? "", size)
        search: for s in stride(from: CGFloat(11), through: 9, by: -1) {
            for str in noteStrings {
                let t = styledText(str, s)
                if t.size().width + s * 1.6 <= room { size = s; text = t; break search }
            }
            size = s; text = styledText(noteStrings.last ?? "", s)
        }
        let pillW = min(room, (text.size().width + size * 1.6).rounded(.up))
        let pillH = (size * 1.8).rounded(.up)
        let top = Layout.noteTop(height: h, circle: isCircle)
        // the video layer's own coordinates: y up from its bottom
        // at the top, or at the bottom when the button card is in a top corner of the picture
        let noteLow = L.controls.top && !L.controls.beside
        note.frame = CGRect(x: ((w - pillW) / 2).rounded(), y: (noteLow ? top : h - top - pillH).rounded(), width: pillW, height: pillH)
        note.cornerRadius = pillH / 2
        noteText.string = text
        noteText.frame = CGRect(x: size * 0.8, y: (pillH - text.size().height) / 2 - 0.5, width: pillW - size * 1.6, height: text.size().height + 1)
        note.contentsScale = noteScale
        noteText.contentsScale = noteScale
        CATransaction.commit()
    }

    // MARK: The button card

    /// A button's frame in this view's coordinates; nil when it isn't shown.
    func controlFrame(_ c: PictureControl) -> CGRect? { buttons[c]?.frame }

    /// The button under a point in this view's coordinates: within its circle and a point around
    /// it, the same area that brightens it. Nothing while the card is tucked away.
    func control(at p: NSPoint) -> PictureControl? {
        guard let layout, !layout.controls.beside || pointerIn else { return nil }
        return PictureControl.allCases.first { c in
            controlFrame(c).map { hypot(p.x - $0.midX, p.y - $0.midY) <= $0.width / 2 + 1 } ?? false
        }
    }

    /// A press and release on the same button, without dragging between, is a click on it.
    /// A drag that starts on a button moves the picture, as anywhere else.
    static func clicked(pressed: PictureControl?, moved: Bool, released: PictureControl?) -> PictureControl? {
        guard let pressed, !moved, released == pressed else { return nil }
        return pressed
    }

    private func clickButton(_ c: PictureControl) {
        guard buttons[c]?.enabled == true else { return }
        switch c {
        case .pin: onToggleSnap?()
        case .smaller, .larger:
            guard let f = controlFrame(c) else { return }
            let origin = window?.frame.origin ?? .zero
            let center = NSPoint(x: origin.x + f.midX, y: origin.y + f.midY)
            onSizeStep?(c == .larger ? 1 : -1, c, center)
        }
    }

    /// Inside the picture: the buttons always show (faint at rest) and the card's background only
    /// while the pointer is in. Beside it: the card and buttons slide out from behind the picture
    /// while the pointer is in, and back while it isn't.
    private func showControls(animated: Bool) {
        guard let layout else { return }
        CATransaction.begin()
        if animated { CATransaction.setAnimationDuration(0.18) } else { CATransaction.setDisableActions(true) }
        if layout.controls.beside {
            cardLayer.opacity = 1
            controlsLayer.opacity = pointerIn ? 1 : 0
            let t = layout.controls.tucked
            controlsLayer.setAffineTransform(pointerIn ? .identity : CGAffineTransform(translationX: t.dx, y: t.dy))
        } else {
            controlsLayer.opacity = 1
            controlsLayer.setAffineTransform(.identity)
            cardLayer.opacity = pointerIn ? 1 : 0
        }
        CATransaction.commit()
    }

    /// Where the pointer is (in this view's coordinates; nil: not known). The card, the sharing
    /// note and the buttons' brightness all follow from this one fact, so they can't disagree, and
    /// nothing goes stale when the picture resizes or moves under a still pointer.
    func pointerMoved(to p: NSPoint?) {
        guard let layout else { return }
        let o = layout.contentOrigin
        let inArea = p.map { layout.pointerArea(contains: CGPoint(x: $0.x - o.x, y: $0.y - o.y)) } ?? false
        if inArea != pointerIn {
            pointerIn = inArea
            hovering = inArea
            if inArea { if noteEnabled { showNote(true) } } else if noteHideTimer?.isValid != true { showNote(false) }
            showControls(animated: true)
            if !inArea { onPointerLeft?() }
        }
        let over = inArea ? p.flatMap { control(at: $0) } : nil
        for c in PictureControl.allCases { buttons[c]?.setBright(c == over) }
    }

    /// Reads the pointer's position now. Called on every pointer move (the app watches them), after
    /// each layout, and when the window moves or resizes.
    func refreshPointer() {
        guard let window, window.isVisible else { return }
        pointerMoved(to: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for o in windowObservers { NotificationCenter.default.removeObserver(o) }
        windowObservers = []
        if let window {
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.refreshPointer()
                })
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
        // no pointer check here: during a layout the window still has its old frame (the app checks
        // once the new frame is set)
    }

    override func mouseEntered(with event: NSEvent) { refreshPointer() }
    override func mouseExited(with event: NSEvent) { refreshPointer() }
    override func mouseMoved(with event: NSEvent) { refreshPointer() }

    // For the selftest.
    func button(_ c: PictureControl) -> PictureButton? { buttons[c] }
    var pointerOnPicture: Bool { hovering }
    var cardShowing: Bool { controlsLayer.opacity == 1 && (layout?.controls.beside == true || cardLayer.opacity == 1) }
    var buttonsShowing: Bool { controlsLayer.opacity == 1 }
    var noteShowing: Bool { note.opacity == 1 }
    /// Whether the card has a light outline, so it shows on dark backgrounds.
    var cardHasEdge: Bool {
        cardLayer.lineWidth >= 1 && (cardLayer.strokeColor?.alpha ?? 0) >= 0.5 && (cardLayer.strokeColor?.components?.first ?? 0) > 0.9
    }
    var noteFrame: CGRect { note.frame }
    /// Beside the picture: the card above the shadows and below the picture. Inside: above the picture.
    var cardLayeredRight: Bool {
        guard let layout else { return false }
        return layout.controls.beside
            ? ambient.zPosition < controlsLayer.zPosition && contact.zPosition < controlsLayer.zPosition && controlsLayer.zPosition < video.zPosition
            : controlsLayer.zPosition > video.zPosition && controlsLayer.zPosition > outline.zPosition
    }
    /// Beside the picture with the pointer away: the card moved toward the picture, behind it.
    var cardTucked: Bool { controlsLayer.affineTransform() != .identity }

    /// Shows the center of the picture, 1/zoom of it each way (1: the whole window).
    func setZoom(_ zoom: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.contentsRect = Layout.zoomRect(zoom)
        CATransaction.commit()
    }

    func show(_ surface: IOSurfaceRef) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.contents = surface
        CATransaction.commit()
    }

    func clearPicture() {
        video.contents = nil
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        pressedControl = control(at: convert(event.locationInWindow, from: nil))
        beginDrag(at: NSEvent.mouseLocation)
    }

    override func mouseDragged(with event: NSEvent) {
        drag(to: NSEvent.mouseLocation)
    }

    /// The picture's rectangle on screen now: the app moves the window only through `apply`, so
    /// the layout's picture is where the picture is.
    var pictureOnScreen: NSRect? { layout?.content }

    /// A press that may start a drag, with the pointer on screen.
    func beginDrag(at pointer: NSPoint) {
        dragStartMouse = pointer
        dragStartContent = pictureOnScreen ?? .zero
        moved = false
    }

    /// The pointer moved with the button down: past 3 points it is a drag, and the picture goes
    /// with the pointer (placed by the app).
    func drag(to pointer: NSPoint) {
        guard let start = dragStartMouse else { return }
        let dx = pointer.x - start.x, dy = pointer.y - start.y
        if !moved && hypot(dx, dy) < 3 { return }
        moved = true
        onDragMoved?(dragStartContent.offsetBy(dx: dx, dy: dy), pointer)
    }

    /// Whether a drag is under way (past its first 3 points, the button still down).
    var isDragging: Bool { dragStartMouse != nil && moved }

    /// The app moved the picture to another display mid-drag, at a new size: the drag goes on from there.
    func restartDrag(content: NSRect, pointer: NSPoint) {
        guard dragStartMouse != nil else { return }
        dragStartMouse = pointer
        dragStartContent = content
    }

    override func mouseUp(with event: NSEvent) {
        // the drag is over before the app hears of it, so the drop lays the picture out as a drop
        let wasDragging = isDragging
        let pressed = pressedControl
        dragStartMouse = nil
        pressedControl = nil
        let released = control(at: convert(event.locationInWindow, from: nil))
        if let c = Self.clicked(pressed: pressed, moved: moved, released: released) {
            clickButton(c)
            return
        }
        guard wasDragging, let p = pictureOnScreen else { return }
        onDragEnded?(NSPoint(x: p.midX, y: p.midY))
    }

    override func scrollWheel(with event: NSEvent) {
        // a mouse wheel moves in lines, one step each; a trackpad in points, one step per 12
        let d = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 12 : event.scrollingDeltaY
        scrollAccumulated += d
        var steps = 0
        while scrollAccumulated >= 1 { steps += 1; scrollAccumulated -= 1 }
        while scrollAccumulated <= -1 { steps -= 1; scrollAccumulated += 1 }
        if steps != 0 { onZoomSteps?(steps) }
        if event.phase == .ended || event.momentumPhase == .ended { scrollAccumulated = 0 }
    }

    override func magnify(with event: NSEvent) {
        if event.phase == .began { onPinchBegan?() }
        onPinch?(event.magnification)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = menuProvider?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

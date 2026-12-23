import AppKit

/// The menu-bar item, the panel, and the glue between them and the capture.
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate, CaptureDelegate {
    private let settings = Settings()
    private let capture = Capture()
    private let panel = PiPPanel()
    private let hint = PickerHint()
    private var statusItem: NSStatusItem!
    private var aspect: CGFloat = 16.0 / 9.0
    private var lastStop: String?
    /// The zoom while pinching, unrounded, so small pinches add up.
    private var pinchZoom: CGFloat?
    /// After a size step with Snap to Corners on, where the picture is held so the button stays under
    /// the pointer; it settles into the nearest corner when the pointer leaves it. Nil otherwise.
    private var heldCenter: NSPoint?
    private var frontHiding = FrontHiding()
    /// The layout last applied to the panel.
    private var lastLayout: Layout?
    /// The button card's side: the side nearer the screen's edge where the picture was put (its
    /// corner, or with free placement where it was dropped, changing only once a drag takes the
    /// picture's center a margin past the screen's middle). Resizing keeps it, so the card stays put
    /// and the picture grows and shrinks from it. Nil until first worked out.
    private var cardOnLeft: Bool?
    /// The same for top and bottom: the card is in the picture's corner nearest the screen's corner.
    private var cardOnTop: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Window Raft's own mark, drawn by scripts/make-icon.swift as a template so macOS colors it for
        // light and dark menu bars; the system's picture-in-picture symbol if it is missing
        if let mark = Bundle.main.image(forResource: "MenuIcon") {
            mark.isTemplate = true
            mark.accessibilityDescription = "Window Raft"
            statusItem.button?.image = mark
        } else {
            statusItem.button?.image = NSImage(systemSymbolName: "pip", accessibilityDescription: "Window Raft")
        }
        let menu = AppController.newMenu()
        menu.delegate = self
        statusItem.menu = menu

        capture.delegate = self
        capture.onPickerClosed = { [weak self] in self?.hint.hide() }
        panel.pipView.onDragEnded = { [weak self] center in self?.dropped(at: center) }
        panel.pipView.onDragMoved = { [weak self] content, pointer in self?.dragMoved(content: content, pointer: pointer) }
        panel.pipView.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        panel.pipView.onZoomSteps = { [weak self] steps in self?.zoom(by: steps) }
        panel.pipView.onPinch = { [weak self] m in self?.pinch(m) }
        panel.pipView.onPinchBegan = { [weak self] in self?.pinchZoom = nil }
        panel.pipView.onToggleSnap = { [weak self] in self?.toggleSnapToCorners() }
        panel.pipView.onSizeStep = { [weak self] step, control, anchor in self?.stepSize(step, control: control, anchor: anchor) }
        // settled after the current layout finishes, and only if the pointer is still away
        panel.pipView.onPointerLeft = { [weak self] in DispatchQueue.main.async { self?.settleIntoCorner() } }
        panel.acceptsMouseMovedEvents = true
        applySharing()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.relayout() }
        Updater.shared.schedule()
        // WINDOWRAFT_UPDATE_TEST=1: check now and install if there is an update, reporting each step (docs/UPDATES.md)
        if ProcessInfo.processInfo.environment["WINDOWRAFT_UPDATE_TEST"] != nil {
            Task { @MainActor in
                await Updater.shared.check(quiet: false)
                FileHandle.standardError.write(Data("update test: after check: \(Updater.shared.phase)\n".utf8))
                if case .available = Updater.shared.phase {
                    await Updater.shared.install()
                    FileHandle.standardError.write(Data("update test: after install: \(Updater.shared.phase)\n".utf8))
                }
            }
        }
        // Nothing opens at launch: the picker would cover the menu bar icon, the way to control
        // Window Raft. A window is picked from the menu (Pick a Window…).
    }

    /// Opening Window Raft again while it runs (from Finder, Launchpad, or Spotlight) shows its menu
    /// under the pointer: a way in when macOS hides the menu bar icon, as it does behind the camera
    /// notch when the menu bar is full.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.activate()
        makeMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return false
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fillMenu(menu)
    }

    private func makeMenu() -> NSMenu {
        let menu = AppController.newMenu()
        fillMenu(menu)
        return menu
    }

    /// The menu bar menu and the picture's right-click menu. Their items are enabled or greyed out
    /// as `fillMenu` sets them: left to macOS, any item whose target answers its action is enabled, so
    /// Stop Floating and Checking for Updates… could be chosen while greyed out.
    static func newMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        return menu
    }

    private func fillMenu(_ menu: NSMenu) {
        if case .available(let v) = Updater.shared.phase {
            menu.addItem(menuItem("Install Window Raft \(v)…", #selector(installUpdate)))
            menu.addItem(menuItem("What's New in \(v)", #selector(openReleasePage)))
            menu.addItem(.separator())
        }
        menu.addItem(menuItem(capture.isRunning ? "Switch Window…" : "Pick a Window…", #selector(pickWindow)))
        menu.addItem(AppController.stopItem(floating: capture.isRunning, target: self))
        if !capture.isRunning, let lastStop {
            let note = NSMenuItem(title: lastStop, action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }
        menu.addItem(.separator())

        let snap = menuItem("Snap to Corners", #selector(toggleSnapToCorners))
        snap.state = settings.placement == .corners ? .on : .off
        menu.addItem(snap)

        let sizes = NSMenu()
        for p in Settings.sizeChoices {
            let i = menuItem("\(p)%\(p == 30 ? " (default)" : "")", #selector(setSize(_:)))
            i.tag = p
            i.state = settings.sizePercent == p ? .on : .off
            sizes.addItem(i)
        }
        menu.addItem(submenu("Size (Height of Screen)", sizes))

        let zooms = NSMenu()
        let zoom = settings.zoomPercent
        for z in Settings.zoomChoices {
            let i = menuItem(z == 100 ? "100% (Whole Window)" : "\(z)%", #selector(setZoom(_:)))
            i.tag = z
            i.state = zoom == z ? .on : .off
            zooms.addItem(i)
        }
        if !Settings.zoomChoices.contains(zoom) {
            // set by scrolling or pinching: shown, ticked, so the menu says where it is
            let i = menuItem("\(zoom)%", #selector(setZoom(_:)))
            i.tag = zoom
            i.state = .on
            zooms.addItem(.separator())
            zooms.addItem(i)
        }
        let zoomTip = NSMenuItem(title: "Scroll or pinch on the picture to zoom", action: nil, keyEquivalent: "")
        zoomTip.isEnabled = false
        zooms.addItem(.separator())
        zooms.addItem(zoomTip)
        menu.addItem(submenu("Zoom (Center of Window)", zooms))

        let shapes = NSMenu()
        for s in Shape.allCases {
            let i = menuItem(s.title, #selector(setShape(_:)))
            i.representedObject = s.rawValue
            i.state = settings.shape == s ? .on : .off
            shapes.addItem(i)
        }
        menu.addItem(submenu("Shape", shapes))

        menu.addItem(.separator())
        let hide = menuItem("Hide from Screen Sharing", #selector(toggleHideFromSharing))
        hide.state = settings.hideFromSharing ? .on : .off
        menu.addItem(hide)
        let note = menuItem("Show Sharing Note on Picture", #selector(toggleShareNote))
        note.state = settings.showShareNote ? .on : .off
        menu.addItem(note)

        menu.addItem(.separator())
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let about = NSMenuItem(title: "Window Raft v\(version)", action: nil, keyEquivalent: "")
        about.isEnabled = false
        menu.addItem(about)
        let checking = Updater.shared.phase == .checking || Updater.shared.phase == .installing
        var checkTitle = checking ? "Checking for Updates…" : "Check for Updates…"
        // an update found but not installed (Later) stays on this item, which opens its offer again
        if case .available(let v) = Updater.shared.phase { checkTitle = "Update Available: Window Raft \(v)…" }
        let check = menuItem(checkTitle, #selector(checkForUpdates))
        check.isEnabled = !checking
        menu.addItem(check)
        let auto = menuItem("Check for Updates Automatically", #selector(toggleAutomaticUpdates))
        auto.state = Updater.shared.automatic ? .on : .off
        menu.addItem(auto)
        menu.addItem(NSMenuItem(title: "Quit Window Raft", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// Stop Floating closes the picture; it is greyed out unless a picture is floating.
    static func stopItem(floating: Bool, target: AnyObject?) -> NSMenuItem {
        let i = NSMenuItem(title: "Stop Floating", action: #selector(stopPiP), keyEquivalent: "")
        i.target = target
        i.isEnabled = floating
        return i
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = menu
        return i
    }

    @objc private func pickWindow() {
        hint.show(current: capture.floatingWindow())   // before showPicker() stops the floating window
        capture.showPicker()
    }
    @objc func stopPiP() { capture.stop() }

    @objc private func toggleHideFromSharing() {
        settings.hideFromSharing.toggle()
        applySharing()
        if panel.isVisible { panel.pipView.flashNote() }
    }

    @objc private func toggleShareNote() {
        settings.showShareNote.toggle()
        applySharing()
        if panel.isVisible { panel.pipView.flashNote() }
    }

    /// The picture is left out of screen sharing unless that is turned off; its note says which,
    /// unless the note is turned off too.
    private func applySharing() {
        panel.sharingType = settings.hideFromSharing ? .none : .readOnly
        panel.pipView.noteEnabled = settings.showShareNote
        panel.pipView.setNote(settings.hideFromSharing
            ? ["Not visible in screen shares (change or hide this in the menu)", "Not visible in screen shares", "Not shared"]
            : ["Visible in screen shares (change or hide this in the menu)", "Visible in screen shares", "Shared"])
    }

    // MARK: Updates

    @objc private func checkForUpdates() {
        if case .available(let v) = Updater.shared.phase { offerUpdate(v); return }
        Task { @MainActor in
            await Updater.shared.check(quiet: false)
            switch Updater.shared.phase {
            case .available(let v): offerUpdate(v)
            case .upToDate: showAlert("Window Raft is up to date", "You have the latest version, \(Updater.currentVersion).")
            case .failed(let why): showAlert("Couldn't check for updates", why)
            default: break
            }
            Updater.shared.acknowledge()
        }
    }

    @objc private func toggleAutomaticUpdates() {
        Updater.shared.automatic.toggle()
    }

    @objc private func installUpdate() {
        Task { @MainActor in
            await Updater.shared.install()
            // reached only if it didn't install (on success Window Raft reopens as the new version)
            if case .failed(let why) = Updater.shared.phase {
                showAlert("The update wasn't installed", why)
                Updater.shared.acknowledge()
            }
        }
    }

    @objc private func openReleasePage() {
        if let page = Updater.shared.releasePage { NSWorkspace.shared.open(page) }
    }

    private func offerUpdate(_ version: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Window Raft \(version) is available"
        alert.informativeText = "You have \(Updater.currentVersion). Installing replaces this copy (the old one goes to the Trash) and reopens Window Raft; a floating picture stops until you pick the window again."
        alert.addButton(withTitle: "Install")
        alert.addButton(withTitle: "Later")
        // What's new is shown here, not in a button: an alert's buttons all close it, which lost the offer
        alert.accessoryView = whatsNewView(version)
        if alert.runModal() == .alertFirstButtonReturn { installUpdate() }
    }

    /// The release's notes, scrolling if long, and a link to its page on GitHub, which opens in the
    /// browser and leaves the offer open.
    private func whatsNewView(_ version: String) -> NSView {
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let text = NSMutableAttributedString()
        let bullet = NSMutableParagraphStyle()
        bullet.headIndent = 12
        bullet.paragraphSpacing = 3
        bullet.tabStops = [NSTextTab(textAlignment: .left, location: 12)]
        bullet.defaultTabInterval = 12
        let heading = NSMutableParagraphStyle()
        heading.paragraphSpacingBefore = 6
        heading.paragraphSpacing = 2
        let sections = Updater.shared.releaseNotes.map(Updater.whatsNew) ?? []
        // label colors follow light and dark mode (without one, text is drawn black)
        let ink = NSColor.labelColor
        text.append(NSAttributedString(string: "What's new in \(version)\n", attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize), .foregroundColor: ink]))
        for section in sections {
            text.append(NSAttributedString(string: section.heading + "\n", attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: ink, .paragraphStyle: heading]))
            for item in section.items {
                text.append(NSAttributedString(string: "•\t" + item + "\n", attributes: [.font: small, .foregroundColor: ink, .paragraphStyle: bullet]))
            }
        }
        if sections.isEmpty {
            text.append(NSAttributedString(string: "The release's notes couldn't be read here.\n", attributes: [.font: small, .foregroundColor: ink]))
        }
        if let page = Updater.shared.releasePage {
            let linkStyle = NSMutableParagraphStyle()
            linkStyle.paragraphSpacingBefore = 6
            text.append(NSAttributedString(string: "Release page on GitHub", attributes: [.font: small, .link: page, .paragraphStyle: linkStyle]))
        }
        let width: CGFloat = 340
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        view.isEditable = false
        view.isSelectable = true            // links need it
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textStorage?.setAttributedString(text)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let used = view.layoutManager?.usedRect(for: view.textContainer!).height ?? 100
        let height = min(ceil(used) + 2, 220)
        view.frame.size.height = max(ceil(used) + 2, height)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.hasVerticalScroller = used + 2 > 220
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = view
        return scroll
    }

    private func showAlert(_ title: String, _ text: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }

    /// Snap to Corners on: the picture settles into the nearest corner; off: it stays where dropped.
    @objc private func toggleSnapToCorners() {
        heldCenter = nil
        let p: Placement = settings.placement == .corners ? .free : .corners
        // keep the picture where it is when freeing it; snap it to the nearest corner when anchoring it
        let center = pictureCenter
        settings.placement = p
        if p == .free {
            settings.freeCenter = center
            relayout()
        } else {
            dropped(at: center)
        }
    }

    @objc private func setZoom(_ sender: NSMenuItem) {
        settings.zoomPercent = sender.tag
        relayout()
    }

    /// Scrolling: 10% a step.
    private func zoom(by steps: Int) {
        let z = settings.zoomPercent
        let next = Settings.clampZoom((z / 10 + steps) * 10)   // onto whole tens, then step
        guard next != z else { return }
        settings.zoomPercent = next
        relayout()
    }

    /// Pinching: in proportion, 1% at a time.
    private func pinch(_ magnification: CGFloat) {
        let current = pinchZoom ?? CGFloat(settings.zoomPercent)
        let next = min(CGFloat(Settings.zoomRange.upperBound), max(CGFloat(Settings.zoomRange.lowerBound), current * (1 + magnification)))
        pinchZoom = next
        let rounded = Int(next.rounded())
        guard rounded != settings.zoomPercent else { return }
        settings.zoomPercent = rounded
        relayout()
    }

    @objc private func setSize(_ sender: NSMenuItem) {
        settings.sizePercent = sender.tag
        relayout()
    }

    /// The picture's larger and smaller buttons: one size choice up or down, as in the Size menu
    /// (skipping choices that wouldn't change the picture), with the picture moved so the clicked
    /// button stays under the pointer, ready for another click.
    private func stepSize(_ step: Int, control: PictureControl, anchor: NSPoint) {
        // (not if the picture went while the button was held down)
        guard panel.isVisible, let next = Settings.effectiveStep(from: settings.sizePercent, step: step, height: height(at:)) else { return }
        let start = pictureCenter
        settings.sizePercent = next
        let screen = self.screen
        let center = Layout.anchoredCenter(anchor: anchor, control: control, start: start) { c in
            Layout.forScreen(screen: screen, aspect: aspect, sizePercent: next, shape: settings.shape, corner: settings.corner, freeCenter: c,
                        cardOnLeft: cardSide(on: screen).left, cardOnTop: cardSide(on: screen).top)
        }
        if settings.placement == .free { settings.freeCenter = center } else { heldCenter = center }
        relayout()
    }

    /// The pointer left the picture after size steps: with Snap to Corners on, it settles back into
    /// its corner (the one it was resized from, so a picture that grew past the middle of the screen
    /// doesn't jump to the other side).
    private func settleIntoCorner() {
        guard heldCenter != nil, !panel.pipView.pointerIn, !panel.pipView.isDragging else { return }
        heldCenter = nil
        relayout(animated: true)
    }

    /// While dragging: the picture follows the pointer on the display under the pointer, and moves
    /// to another display, at its size there, the moment the pointer crosses onto it; its window
    /// never reaches past that display's edge (DragPlacement says why). On one display, the card
    /// changes side once the picture's center is a margin past the display's middle, sliding across
    /// under the still picture.
    private func dragMoved(content: NSRect, pointer: NSPoint) {
        guard let L = lastLayout, let left = cardOnLeft, let top = cardOnTop else { return }
        let screens = NSScreen.screens
        let homeID = screen.displayID
        guard let home = screens.firstIndex(where: { $0.displayID == homeID }) else { return }
        let r = DragPlacement.place(content: content, pointer: pointer,
                                    displays: screens.map { DisplayArea(frame: $0.frame, visibleFrame: $0.visibleFrame) },
                                    home: home, cardOnLeft: left, cardOnTop: top, cardInside: !L.controls.beside,
                                    aspect: aspect, sizePercent: settings.sizePercent, shape: settings.shape, corner: settings.corner)
        let target = screens[r.home]
        var slide: CGVector?
        if !r.switched, r.cardOnLeft != left || r.cardOnTop != top, let before = panel.pipView.cardCenter {
            let box = r.layout.controls.card.boundingBoxOfPath
            slide = CGVector(dx: before.x - (r.layout.content.minX + box.midX), dy: before.y - (r.layout.content.minY + box.midY))
        }
        cardOnLeft = r.cardOnLeft
        cardOnTop = r.cardOnTop
        if r.switched { settings.screenID = target.displayID }
        show(r.layout, on: target, slideFrom: slide)
        if r.switched { panel.pipView.restartDrag(content: r.layout.content, pointer: pointer) }
    }

    /// The picture's height at a size choice, on its screen now.
    private func height(at size: Int) -> CGFloat {
        Layout.forScreen(screen: screen, aspect: aspect, sizePercent: size, shape: settings.shape, corner: settings.corner).content.height
    }

    @objc private func setShape(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let s = Shape(rawValue: raw) else { return }
        settings.shape = s
        relayout()
    }

    // MARK: Layout

    private var screen: NSScreen {
        if let id = settings.screenID, let s = NSScreen.screens.first(where: { $0.displayID == id }) { return s }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    /// The picture's center on screen now, or where it would go.
    private var pictureCenter: NSPoint {
        if panel.isVisible, let L = lastLayout {
            return NSPoint(x: panel.frame.minX + L.contentOrigin.x + L.content.width / 2,
                           y: panel.frame.minY + L.contentOrigin.y + L.content.height / 2)
        }
        let L = currentLayout(on: screen)
        return NSPoint(x: L.content.midX, y: L.content.midY)
    }

    /// The card's corner, worked out the first time from where the picture goes.
    private func cardSide(on screen: NSScreen) -> (left: Bool, top: Bool) {
        if let cardOnLeft, let cardOnTop { return (cardOnLeft, cardOnTop) }
        let area = screen.visibleFrame
        let side: (left: Bool, top: Bool)
        if settings.placement == .free, let c = settings.freeCenter { side = (c.x < area.midX, c.y > area.midY) }
        else { side = (settings.corner.isLeft, settings.corner.isTop) }
        cardOnLeft = side.left
        cardOnTop = side.top
        return side
    }

    /// Mid-drag, the picture is laid out where the drag has it (at its new size, centered where it
    /// was, even past the display's edge), not where it was last dropped.
    private func currentLayout(on screen: NSScreen) -> Layout {
        let side = cardSide(on: screen)
        let rest = Layout.forScreen(screen: screen, aspect: aspect, sizePercent: settings.sizePercent, shape: settings.shape,
                               corner: settings.corner, freeCenter: heldCenter ?? (settings.placement == .free ? settings.freeCenter : nil),
                               cardOnLeft: side.left, cardOnTop: side.top)
        guard panel.pipView.isDragging, let was = lastLayout?.content else { return rest }
        let s = rest.content.size
        return Layout.forPicture(content: NSRect(x: (was.midX - s.width / 2).rounded(), y: (was.midY - s.height / 2).rounded(), width: s.width, height: s.height),
                            shape: settings.shape, cardOnLeft: side.left, cardOnTop: side.top, cardInside: !rest.controls.beside)
    }

    @discardableResult
    private func relayout(animated: Bool = false) -> CGSize {
        let screen = self.screen
        let pixels = show(currentLayout(on: screen), on: screen, animated: animated)
        // a layout mid-drag (a zoom, the window's shape changing, a display change): the drag goes on from it
        if let L = lastLayout { panel.pipView.restartDrag(content: L.content, pointer: NSEvent.mouseLocation) }
        return pixels
    }

    /// Shows a layout on its display, its window kept off every other display (DragPlacement says
    /// why), and sizes the capture for it. Returns the capture size in pixels.
    @discardableResult
    private func show(_ layout: Layout, on screen: NSScreen, animated: Bool = false, slideFrom: CGVector? = nil) -> CGSize {
        let L = layout.clipped(home: screen.frame, others: NSScreen.screens.filter { $0.displayID != screen.displayID }.map(\.frame))
        // animated only if the picture keeps its place in the window (the card can change sides)
        let sameSize = panel.frame.size == L.window.size && lastLayout?.contentOrigin == L.contentOrigin
        let zoom = CGFloat(settings.zoomPercent) / 100
        panel.pipView.snapping = settings.placement == .corners
        panel.pipView.canGrow = Settings.effectiveStep(from: settings.sizePercent, step: 1, height: height(at:)) != nil
        panel.pipView.canShrink = Settings.effectiveStep(from: settings.sizePercent, step: -1, height: height(at:)) != nil
        lastLayout = L
        panel.pipView.apply(L, shape: settings.shape, scale: screen.backingScaleFactor, slideFrom: slideFrom)
        panel.pipView.setZoom(zoom)
        panel.setFrame(L.window, display: true, animate: animated && sameSize && panel.isVisible && !panel.pipView.isDragging)
        panel.pipView.refreshPointer()
        let pixels = L.capturePixels(scale: screen.backingScaleFactor, aspect: aspect, shape: settings.shape, zoom: zoom)
        capture.setPixelSize(pixels)
        return pixels
    }

    /// After a drag: snapped to the nearest corner of its display (the one the pointer was on, as
    /// the drag left it), or, with free placement, left there (kept wholly on screen).
    private func dropped(at center: NSPoint) {
        pinchZoom = nil
        heldCenter = nil
        let target = screen
        settings.screenID = target.displayID
        if settings.placement == .free {
            settings.freeCenter = center
            relayout()
            return
        }
        let area = target.visibleFrame
        let left = center.x < area.midX, top = center.y > area.midY
        settings.corner = top ? (left ? .topLeft : .topRight) : (left ? .bottomLeft : .bottomRight)
        cardOnLeft = left              // the corner's own edges
        cardOnTop = top
        relayout(animated: true)
    }

    // MARK: CaptureDelegate

    func captureLayout(forAspect aspect: CGFloat) -> CGSize {
        self.aspect = aspect
        return relayout()
    }

    func captureDidReceive(_ surface: IOSurfaceRef) {
        panel.pipView.show(surface)
        if !panel.isVisible && !frontHiding.hidden {
            lastStop = nil
            panel.orderFrontRegardless()
            panel.pipView.flashNote()
        }
    }

    /// The picture hides while its own window is in front (FrontHiding says when), and comes back
    /// when another window is.
    func captureWindow(_ id: CGWindowID, inFront: Bool?) {
        let canHide = panel.isVisible && !panel.pipView.isDragging
        guard frontHiding.update(window: id, inFront: inFront, canHide: canHide) else { return }
        capture.slowed = frontHiding.hidden
        if frontHiding.hidden {
            panel.orderOut(nil)
        } else if inFront == nil ? capture.isRunning : capture.confirmWindow() {
            // (after a look, a closed window ends the capture here instead of coming back; a new
            // window just chosen isn't looked at yet, as Capture is still switching to it)
            panel.orderFrontRegardless()
        }
    }

    func captureDidEnd(reason: String?) {
        frontHiding = FrontHiding()
        heldCenter = nil
        panel.orderOut(nil)
        panel.pipView.clearPicture()
        lastStop = reason
        if let reason { NSLog("Window Raft: \(reason)") }
    }
}

if CommandLine.arguments.contains("--selftest") {
    exit(Selftest.run())
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()

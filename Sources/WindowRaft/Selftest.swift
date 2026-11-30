import AppKit
import CryptoKit

/// `Window Raft --selftest`: checks the panel's layout, the remembered options, updates, and the
/// menu's Stop Floating item, without opening a window or capturing anything, so CI can run it.
/// The expected numbers are the styling rules in README.md ("How it looks").
enum Selftest {
    private static var passed = 0
    private static var failures: [String] = []

    private static func check(_ ok: Bool, _ what: String) {
        if ok { passed += 1 } else { failures.append(what) }
    }

    private static func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.5) -> Bool { abs(a - b) <= tolerance }

    static func run() -> Int32 {
        // A 1470 x 956 point screen (a 13-inch MacBook Air) with a 33-point menu bar and a hidden Dock.
        let screen = NSRect(x: 0, y: 0, width: 1470, height: 956)
        let visible = NSRect(x: 0, y: 0, width: 1470, height: 923)
        func layout(_ aspect: CGFloat = 16.0 / 9.0, _ size: Int = 30, _ shape: Shape = .rounded, _ corner: Corner = .bottomRight) -> Layout {
            Layout.make(screenFrame: screen, visibleFrame: visible, aspect: aspect, sizePercent: size, shape: shape, corner: corner)
        }

        // Defaults: 30% of the screen height, bottom right, 3% margin, 12% radius.
        let d = layout()
        check(d.content.height == 287, "default height is 30% of 956 (287), got \(d.content.height)")
        check(d.content.width == 510, "default width follows 16:9 (510), got \(d.content.width)")
        check(d.content.maxX == 1470 - 29 && d.content.minY == 29, "default sits 29 points (3%) from the bottom-right edges, got \(d.content)")
        check(d.radius == 34, "rounded radius is 12% of the height (34), got \(d.radius)")

        // Corners, measured from the area clear of the menu bar.
        let tl = layout(16.0 / 9.0, 30, .rounded, .topLeft)
        check(tl.content.minX == 29 && tl.content.maxY == 923 - 29, "top left sits 29 points from the left and below the menu bar, got \(tl.content)")
        let tr = layout(16.0 / 9.0, 30, .rounded, .topRight)
        check(tr.content.maxX == 1441 && tr.content.maxY == 894, "top right corner, got \(tr.content)")
        let bl = layout(16.0 / 9.0, 30, .rounded, .bottomLeft)
        check(bl.content.minX == 29 && bl.content.minY == 29, "bottom left corner, got \(bl.content)")

        // Shapes.
        let c = layout(16.0 / 9.0, 30, .circle)
        check(c.content.width == c.content.height, "a circle is as wide as it is tall, got \(c.content.size)")
        check(c.radius == c.content.height / 2, "a circle's radius is half its side, got \(c.radius)")
        check(layout(16.0 / 9.0, 30, .rect).radius == 0, "a rectangle has sharp corners")

        // Never stretched: the panel keeps the window's aspect ratio, even when clamped to the screen.
        for (aspect, size) in [(16.0 / 9.0, 90), (4.0, 50), (0.5, 90), (1.0, 10), (21.0 / 9.0, 70)] as [(CGFloat, Int)] {
            let l = layout(aspect, size)
            check(near(l.content.width / l.content.height, aspect, 0.02), "aspect \(aspect) at \(size)% kept, got \(l.content.width / l.content.height)")
            check(l.content.minX >= 29 && l.content.maxX <= 1441 && l.content.minY >= 29 && l.content.maxY <= 894,
                  "aspect \(aspect) at \(size)% stays inside the margins, got \(l.content)")
        }
        let tall = layout(0.5, 90, .circle)
        check(tall.content.width == tall.content.height && tall.content.height <= 923 - 58, "a 90% circle fits on screen, got \(tall.content)")

        // The floating effect, sized from the panel.
        check(near(d.ambientBlur, 28.7) && near(d.ambientDrop, 11.48) && d.ambientOpacity == 0.55, "ambient shadow: blur 10%, drop 4%, 55%")
        check(near(d.contactBlur, 5.74) && near(d.contactDrop, 2.87) && d.contactOpacity == 0.35, "contact shadow: blur 2%, drop 1%, 35%")
        let small = layout(16.0 / 9.0, 10)
        check(small.ambientBlur >= 4 && small.contactBlur >= 1.5, "small panels keep the minimum blurs (4 and 1.5)")
        check(d.pad >= 3 * d.ambientBlur + d.ambientDrop, "the window leaves room for the whole shadow")
        check(d.window == d.content.insetBy(dx: -d.pad, dy: -d.pad), "the window is the picture plus its shadow room")

        // Capture size: the picture's own pixels; for a circle, the whole window covering it.
        let px = d.capturePixels(scale: 2, aspect: 16.0 / 9.0, shape: .rounded)
        check(px == CGSize(width: 1020, height: 574), "capture at the panel's pixel size, got \(px)")
        let cpx = c.capturePixels(scale: 2, aspect: 16.0 / 9.0, shape: .circle)
        check(cpx.height == c.content.height * 2 && near(cpx.width / cpx.height, 16.0 / 9.0, 0.01), "a circle captures the whole window at the circle's height, got \(cpx)")
        let cpxTall = c.capturePixels(scale: 2, aspect: 0.5, shape: .circle)
        check(cpxTall.width == c.content.width * 2 && cpxTall.height == cpxTall.width * 2, "a tall window's circle captures at the circle's width, got \(cpxTall)")

        // Free placement: the picture goes where it was dropped, kept wholly on screen.
        let free = Layout.make(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded,
                               corner: .bottomRight, freeCenter: NSPoint(x: 600, y: 500))
        check(near(free.content.midX, 600, 1) && near(free.content.midY, 500, 1), "free placement centers the picture where dropped, got \(free.content)")
        let pushed = Layout.make(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded,
                                 corner: .bottomRight, freeCenter: NSPoint(x: 1460, y: 950))
        check(pushed.content.maxX == 1470 && pushed.content.maxY == 923, "a drop past the top-right keeps the picture on screen, below the menu bar, got \(pushed.content)")
        let low = Layout.make(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded,
                              corner: .topLeft, freeCenter: NSPoint(x: -50, y: -50))
        check(low.content.minX == 0 && low.content.minY == 0, "a drop past the bottom-left keeps the picture on screen, got \(low.content)")

        // Zoom: the center 1/zoom of the picture, captured that much larger.
        check(Layout.zoomRect(1) == CGRect(x: 0, y: 0, width: 1, height: 1), "100% shows the whole window")
        check(Layout.zoomRect(2) == CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), "200% shows the center half each way, got \(Layout.zoomRect(2))")
        check(near(Layout.zoomRect(4).width, 0.25, 0.0001) && near(Layout.zoomRect(4).midX, 0.5, 0.0001), "400% shows the center quarter each way")
        let zpx = d.capturePixels(scale: 2, aspect: 16.0 / 9.0, shape: .rounded, zoom: 2)
        check(zpx == CGSize(width: 2040, height: 1148), "at 200% the window is captured twice as large, got \(zpx)")

        // Updates: version order, the macOS check, and the signature check with a throwaway key.
        check(Updater.newer("0.2.0", than: "0.1.0") && Updater.newer("0.10.0", than: "0.9.9") && !Updater.newer("0.1.0", than: "0.1.0") && !Updater.newer("0.1", than: "0.1.0"),
              "versions compare by number, part by part")
        let tahoe = OperatingSystemVersion(majorVersion: 26, minorVersion: 6, patchVersion: 2)
        check(Updater.runs(minimum: "26.0", on: tahoe) && Updater.runs(minimum: nil, on: tahoe) && !Updater.runs(minimum: "27.0", on: tahoe),
              "an update needing a newer macOS is recognized")
        let key = Curve25519.Signing.PrivateKey()
        let blob = Data("WindowRaft-v9.9.9.zip".utf8)
        let signature = (try? key.signature(for: blob))?.base64EncodedString() ?? ""
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        check(Updater.verify(blob, signature: signature, publicKey: pub), "a correctly signed download verifies")
        check(!Updater.verify(blob + Data([0]), signature: signature, publicKey: pub), "a changed download is refused")
        check(!Updater.verify(blob, signature: signature, publicKey: Updater.publicKey), "a download signed with another key is refused")
        check(Data(base64Encoded: Updater.publicKey)?.count == 32, "the built-in update key is a 32-byte Ed25519 public key")
        // What's new, read from notes shaped like the release workflow's (CHANGELOG.md's section, then the downloads line).
        let notes = "\n### Added\n\n- One **new** thing.\n- Another.\n\n### Changed\n\n### Fixed\n\n- A `fix`.\n\n\n**Downloads:** `WindowRaft-v9.9.9.zip` is the app.\n"
        let news = Updater.whatsNew(notes)
        check(news.map(\.heading) == ["Added", "Fixed"], "what's new keeps headings with items, in order, got \(news.map(\.heading))")
        check(news.first?.items == ["One new thing.", "Another."] && news.last?.items == ["A fix."], "what's new lists the items without Markdown marks, got \(news.map(\.items))")
        check(Updater.whatsNew("**Downloads:** the app.").isEmpty, "the downloads line alone gives nothing to show")

        // The menu: Stop Floating is greyed out unless a picture is floating, and stays so once the menu
        // is updated, as macOS does before showing it (with an app, and a target that answers the action).
        // The app must exist: without one, macOS enables nothing by itself, and this check would pass
        // even if the menu left enabling to macOS.
        _ = NSApplication.shared
        let answers = MenuAnswers()
        for floating in [false, true] {
            let menu = AppController.newMenu()
            let stop = AppController.stopItem(floating: floating, target: answers)
            menu.addItem(stop)
            menu.update()
            check(stop.title == "Stop Floating" && stop.isEnabled == floating,
                  "Stop Floating is \(floating ? "enabled" : "greyed out") \(floating ? "while" : "unless") a picture is floating, got enabled \(stop.isEnabled)")
        }

        // The Snap to Corners button, on screens 600, 956 and 1440 points high, at every shape, size, and
        // aspects from a narrow sidebar (1:5) to a wide strip (5:1): either no button (the picture too
        // small for one), or a 20 to 28 point circle at least 4 points inside the picture's shape, in its
        // bottom half, reaching past its middle, and clear of the sharing note's tallest pill at the top.
        // On the 956-point screen, every window from 9:16 to 16:9 gets one at every size and shape.
        var pinOK = true, pinWhy = "", pinMissing = ""
        for screenH in [600, 956, 1440] as [CGFloat] {
            let sf = NSRect(x: 0, y: 0, width: (screenH * 1.54).rounded(), height: screenH)
            let vf = NSRect(x: 0, y: 0, width: sf.width, height: screenH - 33)
            for shape in Shape.allCases {
                for aspect in [0.2, 0.25, 0.3, 0.4, 9.0 / 16.0, 0.75, 1, 4.0 / 3.0, 16.0 / 9.0, 2.5, 5] as [CGFloat] {
                    for size in Settings.sizeChoices {
                        let l = Layout.make(screenFrame: sf, visibleFrame: vf, aspect: aspect, sizePercent: size, shape: shape, corner: .bottomRight)
                        let w = l.content.width, h = l.content.height
                        guard let b = Layout.pinButton(width: w, height: h, radius: l.radius) else {
                            if screenH == 956 && aspect >= 9.0 / 16.0 - 0.001 && aspect <= 16.0 / 9.0 + 0.001 { pinMissing = "\(shape) \(aspect) \(size)%" }
                            continue
                        }
                        let rho = b.width / 2 + 4, c = NSPoint(x: b.midX, y: b.midY)
                        let R = min(l.radius, w / 2, h / 2)
                        let q = NSPoint(x: min(max(c.x, R), w - R), y: min(max(c.y, R), h - R))
                        let inside = c.x >= rho && c.x <= w - rho && c.y >= rho && c.y <= h - rho
                            && (R <= rho || hypot(c.x - q.x, c.y - q.y) <= R - rho)
                        let isCircle = abs(w - h) < 1 && R >= h / 2 - 0.5
                        let noteBottom = h - (isCircle ? h * 0.16 : max(6, h * 0.05)) - 20
                        if !(inside && b.width == b.height && (20...28).contains(b.width) && b.maxX > w / 2 && c.y < h / 2 && b.maxY < noteBottom) {
                            pinOK = false; pinWhy = "\(screenH)-point screen, \(shape) \(aspect) \(size)%: button \(b) in \(w) x \(h), radius \(R)"
                        }
                    }
                }
            }
        }
        check(pinOK, "the Snap to Corners button sits inside the picture, below the note, 20 to 28 points across\(pinWhy.isEmpty ? "" : ", not at " + pinWhy)")
        check(pinMissing.isEmpty, "every window from 9:16 to 16:9 has the button, missing at \(pinMissing)")
        let view = PiPView()
        let pl = layout()
        view.frame = CGRect(origin: .zero, size: pl.window.size)
        view.apply(pl, shape: .rounded, scale: 2)
        check(view.pinIconDrawn, "the button's icon is drawn when the picture first appears")
        check(view.pinHasEdges, "the button has a light ring and a dark halo, so it shows on dark and light pictures")
        let pinArea = view.pinFrameInView ?? .zero
        check(pinArea.width > 0 && view.trackingAreas.contains { $0.userInfo?["pin"] != nil && $0.rect == pinArea },
              "the button has its own pointer area, the size of the button")
        var toggles = 0
        view.onToggleSnap = { toggles += 1 }
        let onPin = NSPoint(x: pinArea.midX, y: pinArea.midY)
        let middle = NSPoint(x: pl.pad + pl.content.width / 2, y: pl.pad + pl.content.height / 2)
        func click(_ down: NSPoint, _ up: NSPoint) {
            for (type, p) in [(NSEvent.EventType.leftMouseDown, down), (.leftMouseUp, up)] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    if type == .leftMouseDown { view.mouseDown(with: e) } else { view.mouseUp(with: e) }
                }
            }
        }
        click(onPin, onPin)
        check(toggles == 1, "a click on the button switches Snap to Corners, got \(toggles) switches")
        click(middle, middle)
        click(onPin, middle)
        click(middle, onPin)
        check(toggles == 1, "a click elsewhere on the picture, or one pressed or released off the button, switches nothing, got \(toggles - 1)")
        check(PiPView.clickToggles(pressedOnPin: true, moved: false, releasedOnPin: true)
              && !PiPView.clickToggles(pressedOnPin: true, moved: true, releasedOnPin: true),
              "a drag that starts on the button moves the picture instead of switching")
        view.pointerEntered(pin: false)
        view.pointerEntered(pin: true)
        let bright = view.pinOpacity
        view.pointerExited(pin: true)
        check(bright == 1 && view.pinOpacity == PiPView.pinIdleOpacity && PiPView.pinIdleOpacity < 1 && view.pointerOnPicture,
              "the button is faint, solid under the pointer, and leaving it for the picture keeps the sharing note's hover")
        view.pointerExited(pin: false)
        view.snapping = false
        let crossed = view.pinSymbolName
        view.snapping = true
        check(view.pinSymbolName == "pin.fill" && crossed == "pin.slash"
              && NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil) != nil
              && NSImage(systemSymbolName: "pin.slash", accessibilityDescription: nil) != nil,
              "the button shows a pin while snapping and a crossed-out pin while not, and both symbols exist")

        // Remembered options, in a scratch defaults domain.
        let suite = "io.github.thephildiamond.FloatPiP.selftest"
        let scratch = UserDefaults(suiteName: suite)!
        scratch.removePersistentDomain(forName: suite)
        let s = Settings(defaults: scratch)
        check(s.corner == .bottomRight && s.sizePercent == 30 && s.shape == .rounded && s.screenID == nil, "defaults: bottom right, 30%, rounded, main screen")
        s.sizePercent = 5; check(s.sizePercent == 10, "size is at least 10%")
        s.sizePercent = 95; check(s.sizePercent == 90, "size is at most 90%")
        s.corner = .topLeft; s.shape = .circle; s.screenID = 7
        check(s.placement == .corners && s.freeCenter == nil && s.zoomPercent == 100, "defaults: snap to corners, no free position, 100% zoom")
        check(s.hideFromSharing, "by default the picture is hidden from screen sharing")
        check(s.showShareNote, "by default the sharing note shows")
        s.zoomPercent = 50; check(s.zoomPercent == 100, "zoom is at least 100%")
        s.zoomPercent = 900; check(s.zoomPercent == 400, "zoom is at most 400%")
        s.zoomPercent = 170; s.placement = .free; s.freeCenter = NSPoint(x: 321, y: 654)
        let again = Settings(defaults: scratch)
        check(again.corner == .topLeft && again.shape == .circle && again.screenID == 7, "options are remembered")
        check(again.zoomPercent == 170 && again.placement == .free && again.freeCenter == NSPoint(x: 321, y: 654), "zoom and free position are remembered")
        scratch.removePersistentDomain(forName: suite)

        if failures.isEmpty {
            print("Window Raft selftest: all \(passed) checks passed.")
            return 0
        }
        for f in failures { print("FAILED: \(f)") }
        print("Window Raft selftest: \(failures.count) of \(passed + failures.count) checks failed.")
        return 1
    }
}

/// Answers Stop Floating's action, as Window Raft's controller does, so macOS would enable the item.
private final class MenuAnswers: NSObject {
    @objc func stopPiP() {}
}

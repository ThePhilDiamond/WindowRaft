import AppKit
import CryptoKit
import CoreMedia
import ScreenCaptureKit

/// `Window Raft --selftest`: checks the panel's layout, the remembered options, updates, the
/// menu's Stop Floating item, and the pointer watching, without showing or capturing anything on screen, so CI can run it.
/// The expected numbers are the styling rules in README.md ("How it looks").
enum Selftest {
    private static var passed = 0
    private static var failures: [String] = []

    private static func check(_ ok: Bool, _ what: String) {
        if ok { passed += 1 } else { failures.append(what) }
    }

    private static func nearlyEqual(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.5) -> Bool { abs(a - b) <= tolerance }

    static func run() -> Int32 {
        // A 1470 x 956 point screen (a 13-inch MacBook Air) with a 33-point menu bar and a hidden Dock.
        let screen = NSRect(x: 0, y: 0, width: 1470, height: 956)
        let visible = NSRect(x: 0, y: 0, width: 1470, height: 923)
        func layout(_ aspect: CGFloat = 16.0 / 9.0, _ size: Int = 30, _ shape: Shape = .rounded, _ corner: Corner = .bottomRight) -> Layout {
            Layout.forScreen(screenFrame: screen, visibleFrame: visible, aspect: aspect, sizePercent: size, shape: shape, corner: corner)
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
            check(nearlyEqual(l.content.width / l.content.height, aspect, 0.02), "aspect \(aspect) at \(size)% kept, got \(l.content.width / l.content.height)")
            check(l.content.minX >= 29 && l.content.maxX <= 1441 && l.content.minY >= 29 && l.content.maxY <= 894,
                  "aspect \(aspect) at \(size)% stays inside the margins, got \(l.content)")
        }
        let tall = layout(0.5, 90, .circle)
        check(tall.content.width == tall.content.height && tall.content.height <= 923 - 58, "a 90% circle fits on screen, got \(tall.content)")

        // The floating effect, sized from the panel.
        check(nearlyEqual(d.ambientBlur, 28.7) && nearlyEqual(d.ambientDrop, 11.48) && d.ambientOpacity == 0.55, "ambient shadow: blur 10%, drop 4%, 55%")
        check(nearlyEqual(d.contactBlur, 5.74) && nearlyEqual(d.contactDrop, 2.87) && d.contactOpacity == 0.35, "contact shadow: blur 2%, drop 1%, 35%")
        let small = layout(16.0 / 9.0, 10)
        check(small.ambientBlur >= 4 && small.contactBlur >= 1.5, "small panels keep the minimum blurs (4 and 1.5)")
        check(d.pad >= 3 * d.ambientBlur + d.ambientDrop, "the window leaves room for the whole shadow")
        check(d.window == d.content.insetBy(dx: -d.pad, dy: -d.pad) && !d.controls.beside,
              "at the default size the window is the picture plus its shadow room, with the button card inside the picture")

        // Capture size: the picture's own pixels; for a circle, the whole window covering it.
        let px = d.capturePixels(scale: 2, aspect: 16.0 / 9.0, shape: .rounded)
        check(px == CGSize(width: 1020, height: 574), "capture at the panel's pixel size, got \(px)")
        let cpx = c.capturePixels(scale: 2, aspect: 16.0 / 9.0, shape: .circle)
        check(cpx.height == c.content.height * 2 && nearlyEqual(cpx.width / cpx.height, 16.0 / 9.0, 0.01), "a circle captures the whole window at the circle's height, got \(cpx)")
        let cpxTall = c.capturePixels(scale: 2, aspect: 0.5, shape: .circle)
        check(cpxTall.width == c.content.width * 2 && cpxTall.height == cpxTall.width * 2, "a tall window's circle captures at the circle's width, got \(cpxTall)")

        // Free placement: the picture goes where it was dropped, kept wholly on screen.
        let free = Layout.forScreen(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded,
                               corner: .bottomRight, freeCenter: NSPoint(x: 600, y: 500))
        check(nearlyEqual(free.content.midX, 600, 1) && nearlyEqual(free.content.midY, 500, 1), "free placement centers the picture where dropped, got \(free.content)")
        let pushed = Layout.forScreen(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded,
                                 corner: .bottomRight, freeCenter: NSPoint(x: 1460, y: 950))
        check(pushed.content.maxX == 1470 && pushed.content.maxY == 923, "a drop past the top-right keeps the picture on screen, below the menu bar, got \(pushed.content)")
        let low = Layout.forScreen(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded,
                              corner: .topLeft, freeCenter: NSPoint(x: -50, y: -50))
        check(low.content.minX == 0 && low.content.minY == 0, "a drop past the bottom-left keeps the picture on screen, got \(low.content)")

        // Zoom: the center 1/zoom of the picture, captured that much larger.
        check(Layout.zoomRect(1) == CGRect(x: 0, y: 0, width: 1, height: 1), "100% shows the whole window")
        check(Layout.zoomRect(2) == CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), "200% shows the center half each way, got \(Layout.zoomRect(2))")
        check(nearlyEqual(Layout.zoomRect(4).width, 0.25, 0.0001) && nearlyEqual(Layout.zoomRect(4).midX, 0.5, 0.0001), "400% shows the center quarter each way")
        let zpx = d.capturePixels(scale: 2, aspect: 16.0 / 9.0, shape: .rounded, zoom: 2)
        check(zpx == CGSize(width: 2040, height: 1148), "at 200% the window is captured twice as large, got \(zpx)")

        // Updates: version order, the macOS check, and the signature check with a throwaway key.
        check(Updater.isNewer("0.2.0", than: "0.1.0") && Updater.isNewer("0.10.0", than: "0.9.9") && !Updater.isNewer("0.1.0", than: "0.1.0") && !Updater.isNewer("0.1", than: "0.1.0"),
              "versions compare by number, part by part")
        let tahoe = OperatingSystemVersion(majorVersion: 26, minorVersion: 6, patchVersion: 2)
        check(Updater.macOSMeets(minimum: "26.0", on: tahoe) && Updater.macOSMeets(minimum: nil, on: tahoe) && !Updater.macOSMeets(minimum: "27.0", on: tahoe),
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

        // The button card (Controls), on screens 600, 956 and 1440 points high, every shape and size,
        // window aspects from a narrow sidebar (1:5) to a wide strip (5:1), in each corner:
        // - no picture is under 100 points high (the button column plus margins);
        // - the card is beside the picture below 240 points (2.5 times its 96), and inside above it
        //   wherever it fits;
        // - inside: every button at least 4 points inside the picture's shape and below the sharing note;
        //   beside: no button over the picture;
        // - buttons never overlap, the pin lowest and larger highest; on a circle they follow an arc;
        // - the window holds the picture's shadow room and the card's reach;
        // - the pointer area takes in the picture, every button, and the gap between picture and card.
        var cardOK = true, cardWhy = ""
        func cardFail(_ why: String) { if cardOK { cardOK = false; cardWhy = why } }
        for screenH in [600, 956, 1440] as [CGFloat] {
            let sf = NSRect(x: 0, y: 0, width: (screenH * 1.54).rounded(), height: screenH)
            let vf = NSRect(x: 0, y: 0, width: sf.width, height: screenH - 33)
            for shape in Shape.allCases {
                for aspect in [0.2, 0.3, 9.0 / 16.0, 1, 16.0 / 9.0, 2.5, 5] as [CGFloat] {
                    for size in Settings.sizeChoices {
                        for corner in Corner.allCases {
                            let l = Layout.forScreen(screenFrame: sf, visibleFrame: vf, aspect: aspect, sizePercent: size, shape: shape, corner: corner)
                            let w = l.content.width, h = l.content.height, k = l.controls
                            let R = min(l.radius, w / 2, h / 2)
                            let isCircle = shape == .circle
                            let at = "\(Int(screenH))-point screen, \(shape) \(aspect) \(size)% \(corner): \(w) x \(h), card \(k.placement)"
                            let side = Controls.buttonSide
                            if h < 100 { cardFail("under 100 points high at \(at)") }
                            let tooWide = w + Controls.besideExtent > vf.width - 2 * (screenH * 0.03).rounded()
                            if h < 240 && !k.beside && !tooWide { cardFail("card inside below 240 points at \(at)") }
                            let cs = PictureControl.allCases.compactMap { k.centers[$0] }
                            if cs.count != 3 { cardFail("missing buttons at \(at)"); continue }
                            for (a, b) in zip(cs, cs.dropFirst()) where hypot(b.x - a.x, b.y - a.y) < side + Controls.gap - 0.5 || b.y <= a.y {
                                cardFail("buttons overlap or out of order at \(at)")
                            }
                            if isCircle {
                                let ds = cs.map { hypot($0.x - w / 2, $0.y - h / 2) }
                                if (ds.max() ?? 0) - (ds.min() ?? 0) > 0.5 { cardFail("circle buttons off the arc at \(at)") }
                            }
                            let noteBottom = h - (isCircle ? h * 0.16 : max(6, h * 0.05)) - 20
                            for c in cs {
                                if k.beside {
                                    let over = isCircle ? hypot(c.x - w / 2, c.y - h / 2) < R + side / 2
                                        : (c.x + side / 2 > 0 && c.x - side / 2 < w)
                                    if over { cardFail("a button over the picture at \(at)") }
                                } else {
                                    let rho = side / 2 + 4
                                    let q = NSPoint(x: min(max(c.x, R), w - R), y: min(max(c.y, R), h - R))
                                    let inside = c.x >= rho && c.x <= w - rho && c.y >= rho && c.y <= h - rho
                                        && (R <= rho || hypot(c.x - q.x, c.y - q.y) <= R - rho)
                                    // the note is at the top, or at the bottom under a card in a top corner
                                    let noteLowTop = (isCircle ? h * 0.16 : max(6, h * 0.05)) + 20
                                    let clear = k.top ? c.y - side / 2 > noteLowTop : c.y + side / 2 < noteBottom
                                    if !inside || !clear { cardFail("a button outside the shape or under the note at \(at)") }
                                }
                                if !l.pointerArea(contains: c) { cardFail("a button outside the pointer area at \(at)") }
                            }
                            // the card and its buttons are on the side its placement names (or centered, in a picture
                            // barely wider than the card)
                            let cardBox = k.card.boundingBoxOfPath
                            let onLeftSide = cardBox.midX < w / 2 && cs.allSatisfy { $0.x < w / 2 }
                            let onRightSide = cardBox.midX > w / 2 && cs.allSatisfy { $0.x > w / 2 }
                            let centered = abs(cardBox.midX - w / 2) < 1 && cs.allSatisfy { abs($0.x - w / 2) < 1 }   // a picture as narrow as the card
                            if !centered && ((k.placement == .insideLeft || k.placement == .left) ? !onLeftSide : !onRightSide) {
                                cardFail("card or buttons on the wrong side at \(at)")
                            }
                            if !k.beside {
                                // the card itself stays inside the picture, clear of its edge
                                let fits = isCircle
                                    ? cs.allSatisfy { hypot($0.x - w / 2, $0.y - h / 2) + Controls.cardWidth / 2 <= R - 4 }
                                    : CGRect(x: 0, y: 0, width: w, height: h).insetBy(dx: 4, dy: 4).contains(k.card.boundingBoxOfPath)
                                if !fits { cardFail("the card reaches the picture's edge at \(at)") }
                            }
                            let shadowRoom = l.content.insetBy(dx: -l.pad, dy: -l.pad)
                            let reach = k.reachArea.boundingBoxOfPath.offsetBy(dx: l.content.minX, dy: l.content.minY)
                            if !l.window.contains(shadowRoom) || !l.window.insetBy(dx: -0.5, dy: -0.5).contains(reach) { cardFail("window too small at \(at)") }
                            if !l.pointerArea(contains: CGPoint(x: w / 2, y: h / 2)) { cardFail("picture outside the pointer area at \(at)") }
                            if k.beside, !isCircle, let pin = k.centers[.pin] {
                                let gapPoint = CGPoint(x: k.placement == .right ? w + Controls.besideGap / 2 : -Controls.besideGap / 2, y: pin.y)
                                let far = CGPoint(x: k.placement == .right ? w + Controls.besideExtent + 20 : -Controls.besideExtent - 20, y: pin.y)
                                if !l.pointerArea(contains: gapPoint) || l.pointerArea(contains: far) { cardFail("pointer area misses the gap or reaches too far at \(at)") }
                            }
                            let wantLeft = corner.isLeft
                            if (k.placement == .left || k.placement == .insideLeft) != wantLeft || k.top != corner.isTop { cardFail("card not in the corner's edge side at \(at)") }
                            if k.beside && (reach.minX < vf.minX - 0.5 || reach.maxX > vf.maxX + 0.5 || reach.minY < vf.minY - 0.5 || reach.maxY > vf.maxY + 0.5) {
                                cardFail("card off the screen at \(at)")
                            }
                        }
                    }
                }
            }
        }
        check(cardOK, "the button card is placed inside or beside every picture as designed\(cardWhy.isEmpty ? "" : ", not at " + cardWhy)")
        let sf956 = NSRect(x: 0, y: 0, width: 1470, height: 956), vf956 = NSRect(x: 0, y: 0, width: 1470, height: 923)
        func airLayout(_ size: Int, _ shape: Shape = .rounded, _ aspect: CGFloat = 16.0 / 9.0, _ corner: Corner = .bottomRight, _ center: NSPoint? = nil,
                 _ onLeft: Bool? = nil, _ onTop: Bool? = nil) -> Layout {
            Layout.forScreen(screenFrame: sf956, visibleFrame: vf956, aspect: aspect, sizePercent: size, shape: shape, corner: corner, freeCenter: center,
                        cardOnLeft: onLeft, cardOnTop: onTop)
        }
        func makeViewForNote(_ l: Layout) -> PiPView {
            let v = PiPView()
            v.frame = CGRect(origin: .zero, size: l.window.size)
            v.setNote(["Hidden from screen sharing"])
            v.apply(l, shape: .rounded, scale: 2)
            return v
        }
        check(airLayout(20).controls.beside && airLayout(25).controls.beside && !airLayout(30).controls.beside && airLayout(25, .circle).controls.beside && !airLayout(30, .circle).controls.beside
              && airLayout(10).content.height == 100,
              "on a 13-inch MacBook Air, the card is beside the picture up to 25% (239 points) and inside from 30% (287); 10% is the 100-point minimum")
// The card's side: the side nearer the screen's edge, with room made for a card beside the picture,
        // kept until a dragged picture's center is a quarter of the way past the middle toward the other edge.
        let br = airLayout(20), blc = airLayout(20, .rounded, 16.0 / 9.0, .bottomLeft), tlc = airLayout(20, .circle, 16.0 / 9.0, .topLeft)
        check(br.controls.placement == .right && blc.controls.placement == .left && tlc.controls.placement == .left
              && [br, blc, tlc, airLayout(20, .rounded, 16.0 / 9.0, .bottomRight, NSPoint(x: 1460, y: 400)), airLayout(10, .circle, 16.0 / 9.0, .bottomRight, NSPoint(x: 700, y: 0)),
                  airLayout(25, .rounded, 6, .bottomLeft), airLayout(25, .rounded, 6, .bottomLeft, NSPoint(x: 0, y: 400))].allSatisfy { l in
                      vf956.contains(l.controls.reachArea.boundingBoxOfPath.offsetBy(dx: l.content.minX, dy: l.content.minY)) && l.content.minX == l.content.minX.rounded()
                  }
              && airLayout(20, .rounded, 16.0 / 9.0, .bottomRight, NSPoint(x: 700, y: 400)).controls.placement == .left
              && !airLayout(25, .rounded, 6, .bottomLeft).controls.beside,
              "beside a small picture the card slides out on the side nearer the screen's edge, with room kept for it on screen (a picture too wide for that has it inside)")
        check(Controls.cardOnLeft(current: false, centerX: 600, area: vf956) == false && Controls.cardOnLeft(current: false, centerX: 550, area: vf956) == true
              && Controls.cardOnLeft(current: true, centerX: 870, area: vf956) == true && Controls.cardOnLeft(current: true, centerX: 920, area: vf956) == false
              && Controls.cardOnLeft(current: nil, centerX: 700, area: vf956) == true && Controls.cardOnLeft(current: nil, centerX: 800, area: vf956) == false
              && Controls.cardOnTop(current: false, centerY: 520, area: vf956) == false && Controls.cardOnTop(current: false, centerY: 580, area: vf956) == true
              && Controls.cardOnTop(current: true, centerY: 400, area: vf956) == true && Controls.cardOnTop(current: true, centerY: 340, area: vf956) == false
              && Controls.cardOnTop(current: nil, centerY: 470, area: vf956) == true,
              "a dragged card changes side or end only once the picture's center is a quarter of the way past the middle")
        // a card in a top corner: the note moves to the bottom; the buttons keep plus above minus; plus in a
        // top corner keeps its button under the pointer
        let topCard = airLayout(30, .rounded, 16.0 / 9.0, .topRight), topView = makeViewForNote(topCard)
        let tb = topCard.controls
        check(tb.top && (tb.centers[.larger]?.y ?? 0) > (tb.centers[.smaller]?.y ?? 0) && (tb.centers[.smaller]?.y ?? 0) > (tb.centers[.pin]?.y ?? 0)
              && (tb.centers[.pin]?.y ?? 0) > topCard.content.height / 2
              && topView.noteFrame.maxY < topCard.content.height / 2 && makeViewForNote(airLayout(30)).noteFrame.minY > airLayout(30).content.height / 2,
              "in a top corner the card is at the picture's top, plus above minus, and the sharing note moves to the bottom")
        do {
            let before = airLayout(30, .rounded, 16.0 / 9.0, .topLeft, nil, true)
            let c0 = before.controls.centers[.larger] ?? .zero
            let anchor = NSPoint(x: before.content.minX + c0.x, y: before.content.minY + c0.y)
            let center = Layout.anchoredCenter(anchor: anchor, control: .larger, start: NSPoint(x: before.content.midX, y: before.content.midY)) {
                Layout.forScreen(screenFrame: sf956, visibleFrame: vf956, aspect: 16.0 / 9.0, sizePercent: 35, shape: .rounded, corner: .topLeft, freeCenter: $0,
                            cardOnLeft: true, cardOnTop: true)
            }
            let after = Layout.forScreen(screenFrame: sf956, visibleFrame: vf956, aspect: 16.0 / 9.0, sizePercent: 35, shape: .rounded, corner: .topLeft,
                                    freeCenter: center, cardOnLeft: true, cardOnTop: true)
            let c1 = after.controls.centers[.larger] ?? .zero
            check(hypot(after.content.minX + c1.x - anchor.x, after.content.minY + c1.y - anchor.y) <= 1,
                  "plus in a top corner keeps its button under the pointer")
        }
        let mid = NSRect(x: 600, y: 300, width: 191 * 16 / 9, height: 191)
        let asRight = Layout.forPicture(content: mid, shape: .rounded, cardOnLeft: false), asLeft = Layout.forPicture(content: mid, shape: .rounded, cardOnLeft: true)
        check(asRight.content == mid && asLeft.content == mid && asRight.controls.placement == .right && asLeft.controls.placement == .left
              && asLeft.window.contains(asLeft.controls.reachArea.boundingBoxOfPath.offsetBy(dx: mid.minX, dy: mid.minY)),
              "when the card changes side under a dragged picture, the picture stays put and the window takes in the card")
        check(airLayout(30).controls.placement == .insideRight && airLayout(30, .rounded, 16.0 / 9.0, .bottomLeft).controls.placement == .insideLeft
              && airLayout(30, .rounded, 16.0 / 9.0, .topLeft).controls.placement == .insideLeft && airLayout(30, .circle, 16.0 / 9.0, .topRight).controls.placement == .insideRight
              && airLayout(30, .circle, 16.0 / 9.0, .bottomLeft).controls.placement == .insideLeft
              && airLayout(40, .rounded, 16.0 / 9.0, .bottomRight, NSPoint(x: 500, y: 400)).controls.placement == .insideLeft
              && airLayout(40, .rounded, 16.0 / 9.0, .bottomRight, NSPoint(x: 1000, y: 400)).controls.placement == .insideRight,
              "inside the picture, the card sits on the side nearer the screen's edge")

        // Size steps that change nothing are skipped, and the buttons say so.
        let wideH: (Int) -> CGFloat = { Layout.forScreen(screenFrame: NSRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 949),
                                                    aspect: 3, sizePercent: $0, shape: .rounded, corner: .bottomRight).content.height }
        let airH: (Int) -> CGFloat = { airLayout($0).content.height }
        check(Settings.effectiveStep(from: 50, step: 1, height: wideH) == nil && Settings.effectiveStep(from: 40, step: 1, height: wideH) == 45
              && Settings.effectiveStep(from: 15, step: -1, height: airH) == 10 && Settings.effectiveStep(from: 10, step: -1, height: airH) == nil
              && Settings.effectiveStep(from: 30, step: 1, height: airH) == 35,
              "larger and smaller skip size choices that wouldn't change the picture, and stop where none would")
        check(Settings.nextSize(from: 30, step: 1) == 35 && Settings.nextSize(from: 30, step: -1) == 25 && Settings.nextSize(from: 33, step: -1) == 30
              && Settings.nextSize(from: 90, step: 1) == nil && Settings.nextSize(from: 10, step: -1) == nil,
              "size steps follow the Size menu's choices")

        // A size step keeps the clicked button under the pointer: from every size, each corner, rounded
        // and circle, the button's center after the step is where it was (unless the screen's edge
        // stops the picture, which it then touches).
        var anchorOK = true, anchorWhy = ""
        for shape in [Shape.rounded, .circle] {
            for corner in Corner.allCases {
                for size in Settings.sizeChoices {
                    for (control, step) in [(PictureControl.larger, 1), (.smaller, -1)] {
                        guard let next = Settings.nextSize(from: size, step: step) else { continue }
                        let before = airLayout(size, shape, 16.0 / 9.0, corner, nil, corner.isLeft, corner.isTop)
                        guard let c0 = before.controls.centers[control] else { anchorOK = false; continue }
                        let anchor = NSPoint(x: before.content.minX + c0.x, y: before.content.minY + c0.y)
                        let start = NSPoint(x: before.content.midX, y: before.content.midY)
                        let center = Layout.anchoredCenter(anchor: anchor, control: control, start: start) { airLayout(next, shape, 16.0 / 9.0, corner, $0, corner.isLeft, corner.isTop) }
                        let after = airLayout(next, shape, 16.0 / 9.0, corner, center, corner.isLeft, corner.isTop)
                        if before.controls.placement != after.controls.placement
                            && !(before.controls.beside != after.controls.beside) { anchorOK = false; anchorWhy = "\(shape) \(corner) \(size)%: the card changed side while resizing" }
                        guard let c1 = after.controls.centers[control] else { anchorOK = false; continue }
                        let p = NSPoint(x: after.content.minX + c1.x, y: after.content.minY + c1.y)
                        let atEdge = after.content.minX <= vf956.minX + 0.5 || after.content.maxX >= vf956.maxX - 0.5
                            || after.content.minY <= vf956.minY + 0.5 || after.content.maxY >= vf956.maxY - 0.5
                        if hypot(p.x - anchor.x, p.y - anchor.y) > 1 && !atEdge {
                            anchorOK = false; anchorWhy = "\(shape) \(corner) \(size)% \(control): moved from \(anchor) to \(p), picture \(after.content), card \(after.controls.placement)"
                        }
                    }
                }
            }
        }
        check(anchorOK, "a size step keeps the clicked button under the pointer\(anchorWhy.isEmpty ? "" : ", not at " + anchorWhy)")
        // near the screen's edge, where the picture first lands clamped, the correction still puts the button right
        do {
            let before = airLayout(15, .rounded, 16.0 / 9.0, .bottomRight, NSPoint(x: 1350, y: 100))
            let c0 = before.controls.centers[.smaller] ?? .zero
            let anchor = NSPoint(x: before.content.minX + c0.x, y: before.content.minY + c0.y)
            let center = Layout.anchoredCenter(anchor: anchor, control: .smaller, start: NSPoint(x: before.content.midX, y: before.content.midY)) {
                airLayout(10, .rounded, 16.0 / 9.0, .bottomRight, $0)
            }
            let after = airLayout(10, .rounded, 16.0 / 9.0, .bottomRight, center)
            let c1 = after.controls.centers[.smaller] ?? .zero
            check(hypot(after.content.minX + c1.x - anchor.x, after.content.minY + c1.y - anchor.y) <= 1,
                  "a size step near the screen's edge still ends with the button under the pointer")
        }

        // Two displays, as Phil's DisplayLink monitor sat: a 2x laptop and a 1x 1440p monitor above it,
        // further left. The picture belongs to the display under the pointer, and its window never
        // reaches past that display's edge (DragPlacement).
        let laptop = DisplayArea(frame: screen, visibleFrame: visible)
        let monitor = DisplayArea(frame: NSRect(x: -850, y: 956, width: 2560, height: 1440), visibleFrame: NSRect(x: -850, y: 956, width: 2560, height: 1440))
        let pair = [laptop, monitor]
        func onLaptop(_ center: NSPoint) -> Layout {
            Layout.forScreen(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 70, shape: .rounded, corner: .topLeft, freeCenter: center)
        }
        let high = onLaptop(NSPoint(x: 735, y: 700))
        let up = [monitor.frame]
        let cut = high.clipped(home: screen, others: up)
        check(high.window.intersects(monitor.frame) && !cut.window.intersects(monitor.frame) && cut.window.maxY == screen.maxY
              && cut.window.minX == high.window.minX && cut.window.minY == high.window.minY && cut.window.maxX == high.window.maxX
              && cut.content == high.content && cut.contentOrigin == CGPoint(x: high.content.minX - cut.window.minX, y: high.content.minY - cut.window.minY),
              "a window reaching onto another display is cut at that edge only, the picture keeping its place, got \(cut.window)")
        let nudged = Layout.forPicture(content: high.content.offsetBy(dx: 0.3, dy: 0.7), shape: .rounded, cardOnLeft: true).clipped(home: screen, others: up)
        check(nudged.window == nudged.window.integral && nudged.window.maxY == screen.maxY && !nudged.window.intersects(monitor.frame),
              "a cut window is on whole points, its cut edge exactly on the display's edge, got \(nudged.window)")
        let corner = layout()
        check(!screen.contains(corner.window) && corner.clipped(home: screen, others: []).window == corner.window
              && corner.clipped(home: screen, others: up).window == corner.window,
              "an edge with no display beyond keeps the window's shadow room (a corner picture's window, so it can slide into its corner)")
        let tidy = Layout.forScreen(screenFrame: screen, visibleFrame: visible, aspect: 16.0 / 9.0, sizePercent: 30, shape: .rounded, corner: .topLeft, freeCenter: NSPoint(x: 735, y: 460))
        check(tidy.clipped(home: screen, others: up).window == tidy.window, "a window wholly on its display is left as it is")
        let halfway = Layout.forPicture(content: tidy.content.offsetBy(dx: 0.5, dy: 0.5), shape: .rounded, cardOnLeft: true)
        check(halfway.clipped(home: screen, others: up).window == halfway.window,
              "a window off whole points that needs no cut is left exactly as it is (so a drop can slide into its corner)")
        func place(_ content: NSRect, _ pointer: NSPoint, home: Int = 0, left: Bool = true, top: Bool = true, in displays: [DisplayArea] = pair, size: Int = 70) -> DragPlacement.Result {
            DragPlacement.place(content: content, pointer: pointer, displays: displays, home: home, cardOnLeft: left, cardOnTop: top, cardInside: true,
                                aspect: 16.0 / 9.0, sizePercent: size, shape: .rounded, corner: .topLeft)
        }
        // dragged up past the laptop's top with the pointer still on the laptop
        let past = high.content.offsetBy(dx: 0, dy: 200)
        let stay = place(past, NSPoint(x: past.midX, y: 950))
        check(stay.home == 0 && !stay.switched && stay.layout.content == past && !stay.layout.window.intersects(monitor.frame),
              "with the pointer on its display the picture follows it there, its window kept off the other display, got \(stay.layout.window)")
        // the pointer crosses onto the monitor, halfway across the picture and a tenth of the way up
        let pointer = NSPoint(x: past.midX, y: 960)
        let grab = NSRect(x: pointer.x - past.width / 2, y: pointer.y - past.height / 10, width: past.width, height: past.height)
        let moved = place(grab, pointer)
        let m = moved.layout.content
        check(moved.home == 1 && moved.switched && m.height == 1008 && nearlyEqual((pointer.x - m.minX) / m.width, 0.5, 0.01)
              && monitor.visibleFrame.contains(m) && m.minY - pointer.y < 50 && !moved.layout.window.intersects(screen),
              "when the pointer crosses onto another display the picture moves wholly onto it at its size there (70% of 1440, 1008), the pointer's place across it kept and the picture just past the edge, its window off the first display, got \(m) in \(moved.layout.window)")
        // at 30% the picture fits with room around it, so the pointer's place across it is kept off center too
        let small30 = NSRect(x: 300, y: 700, width: 510, height: 287)
        let grip = NSPoint(x: small30.minX + small30.width / 4, y: 960)
        let quarter = place(small30.offsetBy(dx: 0, dy: grip.y - 700 - 28.7), grip, size: 30).layout.content
        check(quarter.height == 432 && nearlyEqual((grip.x - quarter.minX) / quarter.width, 0.25, 0.01),
              "held a quarter of the way across, the picture is still held there on the new display at its size there (30% of 1440, 432), got \(quarter)")
        let homeAgain = place(m, NSPoint(x: m.midX, y: 900), home: 1)
        check(homeAgain.home == 0 && homeAgain.switched && homeAgain.layout.content.height == 669 && screen.contains(homeAgain.layout.content)
              && !homeAgain.layout.window.intersects(monitor.frame),
              "and back onto the laptop at its size there (70% of 956, 669), got \(homeAgain.layout.content)")
        // crossing down past the laptop's 33-point menu bar, held halfway down the picture: the pointer stays on it
        let down = place(m, NSPoint(x: m.midX, y: 955), home: 1).layout.content
        check(down.height == 669 && screen.contains(down) && down.maxY == screen.maxY && NSMouseInRect(NSPoint(x: m.midX, y: 955), down, false),
              "crossing past a menu bar, the picture stays under the pointer (the drop clears the menu bar), got \(down)")
        let gap = place(past, NSPoint(x: 1800, y: 1500))
        let gapAbove = place(m, NSPoint(x: 1800, y: 1500), home: 1)
        check(gap.home == 0 && !gap.switched && gapAbove.home == 1 && !gapAbove.switched, "with the pointer over no display the picture stays on its display")
        check(DragPlacement.display(under: NSPoint(x: 100, y: 956), in: pair.map(\.frame)) == 0 && DragPlacement.display(under: NSPoint(x: 100, y: 956.5), in: pair.map(\.frame)) == 1
              && DragPlacement.display(under: NSPoint(x: 100, y: 2396), in: pair.map(\.frame)) == 1,
              "a display's top row is on it, as AppKit counts pointer positions")
        let keep = place(NSRect(x: 600, y: 300, width: 300, height: 169), NSPoint(x: 700, y: 400), left: true)
        let keepEnd = place(NSRect(x: 600, y: 395, width: 300, height: 169), NSPoint(x: 700, y: 400), top: false)
        let keepTop = place(NSRect(x: 600, y: 330, width: 300, height: 169), NSPoint(x: 700, y: 400), top: true)
        check(keep.cardOnLeft && !keepEnd.cardOnTop && keepTop.cardOnTop,
              "on one display, the card keeps its side and its end until the picture is a margin past the middle")
        // pressed on the card beside a small picture, out past its right edge, and dragged onto a monitor to the right
        let beside = [laptop, DisplayArea(frame: NSRect(x: 1470, y: 0, width: 2560, height: 1440), visibleFrame: NSRect(x: 1470, y: 0, width: 2560, height: 1440))]
        let smallPic = NSRect(x: 1250, y: 400, width: 178, height: 100)
        let card = place(smallPic, NSPoint(x: 1471, y: 450), left: false, in: beside, size: 10)
        check(card.home == 1 && beside[1].frame.contains(card.layout.content) && !card.layout.window.intersects(screen),
              "dragged by the card beside it, the picture still lands wholly on the new display, got \(card.layout.content)")
        // a display went away mid-drag: the drag's picture is on no display, the pointer on the laptop
        let lost = place(NSRect(x: -1500, y: 3000, width: 900, height: 506), NSPoint(x: 735, y: 478))
        check(lost.switched && lost.home == 0 && screen.contains(lost.layout.content) && !lost.layout.window.intersects(monitor.frame),
              "a drag whose picture is on no display places it afresh on the pointer's display, got \(lost.layout.content)")

        // The view reports where a drag puts the picture and leaves the window to the app.
        do {
            let v = PiPView()
            v.frame = CGRect(origin: .zero, size: tidy.window.size)
            v.apply(tidy, shape: .rounded, scale: 2)
            var reports: [(NSRect, NSPoint)] = []
            v.onDragMoved = { reports.append(($0, $1)) }
            var draggingAtDrop: Bool?
            v.onDragEnded = { _ in draggingAtDrop = v.isDragging }
            v.beginDrag(at: NSPoint(x: 1200, y: 100))
            v.drag(to: NSPoint(x: 1201, y: 101))
            let quiet = reports.isEmpty && !v.isDragging
            v.drag(to: NSPoint(x: 1190, y: 105))
            let first = reports.last
            let dragging = v.isDragging
            let elsewhere = NSRect(x: -500, y: 1200, width: 900, height: 506)
            v.restartDrag(content: elsewhere, pointer: NSPoint(x: -100, y: 1300))
            v.drag(to: NSPoint(x: -96, y: 1300))
            let second = reports.last
            if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0, windowNumber: 0,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { v.mouseUp(with: up) }
            check(quiet && dragging && first?.0 == tidy.content.offsetBy(dx: -10, dy: 5) && first?.1 == NSPoint(x: 1190, y: 105)
                  && second?.0 == elsewhere.offsetBy(dx: 4, dy: 0) && reports.count == 2 && draggingAtDrop == false && !v.isDragging,
                  "a drag starts past 3 points, reports the picture moved with the pointer, goes on from where the app moves it, and is over before the drop is reported")
        }

        // The card in a view: the pointer brings it, its buttons click, and leaving reports once.
        func makeView(_ l: Layout) -> PiPView {
            let v = PiPView()
            v.frame = CGRect(origin: .zero, size: l.window.size)
            v.apply(l, shape: .rounded, scale: 2)
            return v
        }
        func buttonCenter(_ v: PiPView, _ c: PictureControl) -> NSPoint { let f = v.controlFrame(c) ?? .zero; return NSPoint(x: f.midX, y: f.midY) }
        func click(_ v: PiPView, _ down: NSPoint, _ up: NSPoint) {
            for (type, p) in [(NSEvent.EventType.leftMouseDown, down), (.leftMouseUp, up)] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    if type == .leftMouseDown { v.mouseDown(with: e) } else { v.mouseUp(with: e) }
                }
            }
        }
        let big = airLayout(30)
        let view = makeView(big)
        let all = PictureControl.allCases
        check(all.allSatisfy { view.button($0)?.iconDrawn == true && view.button($0)?.hasEdges == true },
              "every button's icon is drawn when the picture first appears, with a solid light ring and dark halo")
        check(view.trackingAreas.contains { $0.options.contains(.mouseMoved) && $0.options.contains(.inVisibleRect) },
              "the view follows the pointer over all of its window")
        let middle = NSPoint(x: big.contentOrigin.x + big.content.width / 2, y: big.contentOrigin.y + big.content.height / 2)
        var leaves = 0
        view.onPointerLeft = { leaves += 1 }
        view.pointerMoved(to: nil)
        let restInside = view.buttonsShowing && !view.cardShowing
        view.pointerMoved(to: middle)
        let inInside = view.cardShowing && view.pointerOnPicture && view.noteShowing
        view.pointerMoved(to: buttonCenter(view, .smaller))
        let lit = view.button(.smaller).map { $0.bright && $0.fill == PictureButton.brightFill && $0.iconOpacity == 1 && $0.hasEdges } ?? false
        let othersDark = !(view.button(.pin)?.bright ?? true) && !(view.button(.larger)?.bright ?? true)
        view.pointerMoved(to: middle)
        let back = view.button(.smaller).map { !$0.bright && $0.fill == PictureButton.restingFill && $0.iconOpacity == PictureButton.restingIcon } ?? false
        view.pointerMoved(to: NSPoint(x: -500, y: -500))
        check(restInside && inInside && lit && othersDark && back && leaves == 1 && !view.cardShowing && !view.pointerOnPicture && !view.noteShowing
              && view.cardLayeredRight && view.cardHasEdge,
              "inside a large picture the buttons rest faint, the card shows with the pointer on the picture, only the button under it brightens, and leaving reports once")

        var toggles = 0, steps: [Int] = [], anchors: [NSPoint] = []
        view.onToggleSnap = { toggles += 1 }
        view.onSizeStep = { step, _, anchor in steps.append(step); anchors.append(anchor) }
        view.pointerMoved(to: middle)
        click(view, buttonCenter(view, .pin), buttonCenter(view, .pin))
        click(view, buttonCenter(view, .larger), buttonCenter(view, .larger))
        click(view, buttonCenter(view, .smaller), buttonCenter(view, .smaller))
        check(toggles == 1 && steps == [1, -1] && anchors.last == buttonCenter(view, .smaller),
              "the pin button switches Snap to Corners, larger steps up and smaller down, each with its own center; got \(toggles) switches and steps \(steps)")
        click(view, middle, middle)
        click(view, buttonCenter(view, .pin), middle)
        click(view, middle, buttonCenter(view, .pin))
        click(view, buttonCenter(view, .pin), buttonCenter(view, .larger))
        check(toggles == 1 && steps == [1, -1], "a click elsewhere, or pressed on one button and released off it, does nothing")
        check(PiPView.clicked(pressed: .larger, moved: false, released: .larger) == .larger
              && PiPView.clicked(pressed: .larger, moved: true, released: .larger) == nil,
              "a drag that starts on a button moves the picture instead of clicking it")
        view.pointerMoved(to: buttonCenter(view, .larger))
        let wasBright = view.button(.larger)?.bright == true
        view.canGrow = false
        let clearedOnDisable = view.button(.larger)?.bright == false
        view.pointerMoved(to: buttonCenter(view, .larger))
        click(view, buttonCenter(view, .larger), buttonCenter(view, .larger))
        let dimmed = view.button(.larger).map { $0.iconOpacity == PictureButton.dimIcon && !$0.bright } ?? false
        view.canGrow = true
        view.canShrink = false
        let shrinkDim = view.button(.smaller).map { $0.iconOpacity == PictureButton.dimIcon } ?? false
        view.canShrink = true
        check(steps == [1, -1] && dimmed && shrinkDim && wasBright && clearedOnDisable, "a button that can't change the size is dimmed, doesn't brighten, and does nothing")

        let smallLayout = airLayout(20)
        let side = makeView(smallLayout)
        side.pointerMoved(to: nil)
        let restBeside = !side.buttonsShowing && side.cardTucked && side.cardLayeredRight
        let tuckedClick = side.control(at: buttonCenter(side, .pin)) == nil
        side.pointerMoved(to: buttonCenter(side, .pin))     // the card's place, beside the picture
        let outBeside = side.buttonsShowing && side.cardShowing && side.button(.pin)?.bright == true && side.pointerOnPicture && !side.cardTucked
        side.pointerMoved(to: NSPoint(x: -500, y: -500))
        check(smallLayout.controls.beside && restBeside && tuckedClick && outBeside && !side.buttonsShowing,
              "beside a small picture the card is tucked away at rest, slides out with the pointer on its place, and its buttons work only while out")

        view.snapping = false
        let crossed = view.button(.pin)?.symbol
        view.snapping = true
        check(view.button(.pin)?.symbol == "pin.fill" && crossed == "pin.slash" && view.button(.larger)?.symbol == "plus" && view.button(.smaller)?.symbol == "minus"
              && ["pin.fill", "pin.slash", "plus", "minus"].allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil },
              "the buttons show a pin (crossed out when not snapping), a plus and a minus, and those symbols exist")

        // The pointer is watched only between start and stop: once however often it is started, taken
        // away wholly by stop, and again by a later start.
        do {
            var installs = 0, removed: [Int] = [], moves = 0
            var report: (() -> Void)?
            let watch = PointerWatch(install: { installs += 1; report = $0; return [installs * 10, installs * 10 + 1] },
                                     remove: { removed.append($0 as? Int ?? -1) })
            watch.onMove = { moves += 1 }
            watch.stop()
            let offAtFirst = !watch.isOn && installs == 0 && removed.isEmpty
            watch.start(); watch.start()
            report?()
            let onOnce = watch.isOn && installs == 1 && moves == 1
            watch.stop(); watch.stop()
            let off = !watch.isOn && removed == [10, 11]
            watch.start()
            report?()
            let again = watch.isOn && installs == 2 && moves == 2
            watch.stop()
            check(offAtFirst && onOnce && off && again && removed == [10, 11, 20, 21],
                  "the pointer is watched only between start and stop, once at a time; got \(installs) starts, \(moves) moves, removed \(removed)")
        }

        // The panel watches from when it shows until it goes, and forgets the pointer when it goes. (Shown
        // fully transparent and off every screen, so nothing is seen.)
        do {
            var events: [String] = [], report: (() -> Void)?
            let panel = PiPPanel(pointerWatch: PointerWatch(install: { report = $0; events.append("on"); return [0] }, remove: { _ in events.append("off") }))
            let l = airLayout(30)
            panel.pipView.apply(l, shape: .rounded, scale: 2)
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
            panel.setFrame(NSRect(origin: NSPoint(x: -30000, y: -30000), size: l.window.size), display: false)
            panel.orderOut(nil)
            let quietAtFirst = events.isEmpty
            panel.orderFrontRegardless()
            panel.orderFrontRegardless()
            let onOnce = events == ["on"]
            let middle = NSPoint(x: l.contentOrigin.x + l.content.width / 2, y: l.contentOrigin.y + l.content.height / 2)
            panel.pipView.pointerMoved(to: middle)
            report?()                       // a move: read again, and the pointer isn't out there
            let readAgain = !panel.pipView.pointerIn
            panel.pipView.pointerMoved(to: middle)
            panel.orderOut(nil)
            let forgot = !panel.pipView.pointerIn && events == ["on", "off"]
            panel.pipView.pointerMoved(to: middle)
            panel.orderFrontRegardless()
            let readAtShow = !panel.pipView.pointerIn
            panel.orderOut(nil)
            check(quietAtFirst && onOnce && readAgain && forgot && readAtShow && events == ["on", "off", "on", "off"],
                  "the pointer is watched while the picture shows and not otherwise; got \(events), read on a move \(readAgain), forgotten \(forgot), read at show \(readAtShow)")
            check(PointerWatch.systemMonitors {}.count == 2, "the pointer is watched over other apps' windows and this app's")
        }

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

        // The picture hides while its own window is in front. A window list, front to back:
        // Window Raft's panel (layer 3), a palette of the call app (process 10, layer 3), then the
        // call app's windows 5 and 6, then another app's window.
        func entry(_ n: UInt32, _ pid: Int32, _ layer: Int, _ frame: CGRect? = nil, alpha: Double = 1) -> [String: Any] {
            var e: [String: Any] = [kCGWindowNumber as String: NSNumber(value: n), kCGWindowOwnerPID as String: NSNumber(value: pid),
                                    kCGWindowLayer as String: NSNumber(value: layer), kCGWindowAlpha as String: NSNumber(value: alpha)]
            if let frame { e[kCGWindowBounds as String] = frame.dictionaryRepresentation }
            return e
        }
        var list = [entry(90, 99, 3), entry(40, 10, 3), entry(5, 10, 0), entry(6, 10, 0), entry(7, 20, 0)]
        check(FrontWatch.isFront(5, owner: 10, in: list), "the app's first ordinary window is in front, past floating windows and palettes")
        check(!FrontWatch.isFront(6, owner: 10, in: list), "the app's second window is not in front")
        check(!FrontWatch.isFront(5, owner: 10, in: []), "with no window list, nothing is in front")
        check(FrontWatch.isFront(5, owner: 10, in: [entry(7, 20, 0), entry(5, 10, 0)]),
              "only the window's own app's windows count (another app's window listed ahead doesn't hide it)")
        let callWindow = CGRect(x: 100, y: 100, width: 800, height: 600)
        check(!FrontWatch.isFront(5, owner: 10, in: [entry(41, 10, 0, CGRect(x: 120, y: 130, width: 600, height: 400)), entry(5, 10, 0, callWindow)]),
              "a smaller window of the app over it (a popped-out chat over a maximized call) is another window in front")
        // measured on macOS 26: a captured window gets a 66 x 20 window of its app over its buttons, 16 points in
        let badge = CGRect(x: callWindow.minX + 16, y: callWindow.minY + 16, width: 66, height: 20)
        check(FrontWatch.isFront(5, owner: 10, in: [entry(44, 10, 0, badge), entry(5, 10, 0, callWindow)]),
              "the small window macOS puts over a captured window's buttons doesn't count as another window")
        check(FrontWatch.isFront(150054, owner: 10, in: [entry(150632, 10, 0, CGRect(x: 675, y: 143, width: 66, height: 20)),
                                                         entry(150054, 10, 0, CGRect(x: 659, y: 127, width: 771, height: 625))]),
              "the badge exactly as recorded on System Settings (20 December 2026) is passed over")
        check(!FrontWatch.isFront(5, owner: 10, in: [entry(45, 10, 0, CGRect(x: callWindow.maxX - 50, y: callWindow.minY + 16, width: 66, height: 20)),
                                                    entry(5, 10, 0, callWindow)]),
              "a small window of the app reaching past the window's edge is another window")
        check(!FrontWatch.isFront(5, owner: 10, in: [entry(46, 10, 0, CGRect(x: callWindow.minX + 20, y: callWindow.minY + 20, width: 101, height: 20)),
                                                    entry(5, 10, 0, callWindow)]),
              "a window on it wider than 100 points counts")
        check(!FrontWatch.isFront(5, owner: 10, in: [entry(47, 10, 0, CGRect(x: callWindow.minX + 20, y: callWindow.minY + 20, width: 20, height: 101)),
                                                    entry(5, 10, 0, callWindow)]),
              "a window on it taller than 100 points counts")
        check(FrontWatch.isFront(5, owner: 10, in: [entry(48, 10, 0, CGRect(x: callWindow.minX + 20, y: callWindow.minY + 20, width: 100, height: 100)),
                                                    entry(5, 10, 0, callWindow)]),
              "a window on it of 100 points each way is passed over")
        check(FrontWatch.isFront(5, owner: 10, in: [entry(42, 10, 0, CGRect(x: 0, y: 0, width: 50, height: 50), alpha: 0), entry(5, 10, 0, callWindow)]),
              "an invisible window of the app doesn't count")
        check(!FrontWatch.isFront(5, owner: 10, in: [entry(6, 10, 0, callWindow)]), "a window not on screen (closed or minimized) isn't in front")
        var frontApp: pid_t? = 20
        var looks: [Bool?] = []
        let watch = FrontWatch(frontPID: { frontApp }, windowList: { list }, ownPID: 99)
        watch.onCheck = { looks.append($0) }
        watch.watch(window: 5, owner: 10)
        check(looks == [false] && !watch.isPolling, "while another app is in front the window isn't, and nothing polls")
        frontApp = 10; watch.check()
        check(looks.last == true && watch.isPolling, "with its app in front the window is in front, and its app's windows are looked at often")
        list = [entry(6, 10, 0), entry(5, 10, 0)]; watch.check()
        check(looks.last == false && watch.isPolling, "switching to another window of the same app is seen")
        frontApp = 20; watch.check()
        check(looks.last == false && !watch.isPolling, "when another app comes forward, the frequent looks stop")
        frontApp = 99; watch.check()
        check(looks.last == .some(nil) && !watch.isPolling, "with Window Raft itself in front (its picker, its menu) a look tells nothing")
        frontApp = 10; watch.check(); watch.stop()
        let seen = looks.count
        watch.check()
        check(!watch.isWatching && !watch.isPolling && looks.count == seen, "once stopped, nothing is watched or reported")

        var hiding = FrontHiding()
        check(!hiding.update(window: 5, inFront: nil, canHide: true) && !hiding.update(window: 5, inFront: true, canHide: true) && !hiding.hidden,
              "a look while Window Raft's picker is in front isn't 'behind', so coming back to the picked window keeps the picture")
        hiding = FrontHiding()
        check(!hiding.update(window: 5, inFront: true, canHide: true) && !hiding.hidden,
              "a picture first shown over its window already in front stays (picking a window always shows it)")
        check(!hiding.update(window: 5, inFront: false, canHide: true) && !hiding.hidden, "another window in front: the picture shows")
        check(!hiding.update(window: 5, inFront: true, canHide: false) && !hiding.hidden, "while the picture can't hide (being dragged) it stays")
        check(hiding.update(window: 5, inFront: true, canHide: true) && hiding.hidden, "and hides at the next look once it can")
        check(!hiding.update(window: 5, inFront: true, canHide: false) && hiding.hidden, "once hidden it stays hidden while its window is in front")
        check(!hiding.update(window: 5, inFront: nil, canHide: true) && hiding.hidden, "a look that tells nothing leaves it hidden")
        check(hiding.update(window: 5, inFront: false, canHide: false) && !hiding.hidden, "another window in front: the picture comes back")
        _ = hiding.update(window: 5, inFront: true, canHide: true)
        check(hiding.update(window: 8, inFront: true, canHide: true) && !hiding.hidden,
              "choosing another window brings the picture back, even with the new window in front")
        _ = hiding.update(window: 8, inFront: false, canHide: true); _ = hiding.update(window: 8, inFront: true, canHide: true)
        check(hiding.update(window: 9, inFront: nil, canHide: true) && !hiding.hidden,
              "the word that a new window was chosen brings the picture back by itself, before any look")
        check(Capture.frameInterval(slowed: false) == CMTime(value: 1, timescale: 30) && Capture.frameInterval(slowed: true) == CMTime(value: 1, timescale: 1),
              "at most 30 frames a second, one while the picture steps aside")

        check(PickerHint.appKitFrame(CGRect(x: 659, y: 127, width: 771, height: 625), mainHeight: 1117)
                == NSRect(x: 659, y: 365, width: 771, height: 625),
              "the already-floating notice sits on the window (window-list bounds turned into screen coordinates)")
        check(PickerHint.cardFits(NSSize(width: 304, height: 64), in: NSSize(width: 328, height: 88))
                && !PickerHint.cardFits(NSSize(width: 304, height: 64), in: NSSize(width: 327, height: 400))
                && !PickerHint.cardFits(NSSize(width: 304, height: 64), in: NSSize(width: 800, height: 87)),
              "the already-floating card shows only on a window with room for it and a 12-point margin")
        let stackAbove: [[String: Any]] = [[kCGWindowNumber as String: NSNumber(value: 30)], [kCGWindowNumber as String: NSNumber(value: 77)]]
        check(PickerHint.isJustAbove(77, in: stackAbove) && !PickerHint.isJustAbove(30, in: stackAbove) && !PickerHint.isJustAbove(77, in: []),
              "the notice is reordered only when it isn't the window just over its window (Cmd-Tab finishes)")
        let switching = Capture.pickerConfiguration(leavingOut: 61898, bundleID: "raft")
        check(switching.excludedWindowIDs == [61898], "Switch Window leaves the floating window out of the picker")
        check(Capture.pickerConfiguration(leavingOut: nil, bundleID: "raft").excludedWindowIDs.isEmpty,
              "Pick a Window, with nothing floating, leaves no window out")
        check(switching.excludedBundleIDs == ["raft"] && switching.allowedPickerModes == [.singleWindow]
                && !switching.allowsChangingSelectedContent,
              "the picker offers single windows, never Window Raft's own, and macOS's menu can't change the capture")
        check(Capture.isOneWindow(style: .window, windows: 1), "one window is floated")
        check(!Capture.isOneWindow(style: .window, windows: 2), "two windows at once are not (only one picture floats)")
        check(!Capture.isOneWindow(style: .display, windows: 1) && !Capture.isOneWindow(style: .application, windows: 1),
              "a whole screen or app is not (it would need the Screen Recording permission)")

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

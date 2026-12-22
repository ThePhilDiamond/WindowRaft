import AppKit

/// Watches whether the floating window is the one in front: the front ordinary window (layer 0)
/// of the frontmost app, passing over that app's fully transparent windows and its small windows
/// sitting wholly on the floating window. While a window is captured and its app is in front,
/// macOS puts a 66 x 20 point window of that app over its close, minimize, and zoom buttons
/// (measured on macOS 26, 20 December 2026); nothing in the window list but its size and place
/// tells it from a real window, and the same goes for the indicator beside a text cursor. Any
/// larger window of the app in front counts, even one inside the floating window's edges (a
/// popped-out chat). The window list gives each window's number, owner, layer, bounds, and
/// opacity without the Screen Recording permission. It
/// looks when an app comes to the front or the Space changes, and, while the window's own app is
/// in front, four times a second, to see a switch between that app's windows (macOS announces no
/// such switch to other apps). While Window Raft itself is in front (its window picker, its
/// menu), a look tells nothing either way.
final class FrontWatch {
    /// Called on main after each look: whether the window is in front now, or nil when the look
    /// tells nothing (Window Raft itself in front).
    var onCheck: ((Bool?) -> Void)?

    private var windowID: CGWindowID?
    private var ownerPID: pid_t?
    private var observers: [NSObjectProtocol] = []
    private var poll: Timer?
    private let frontPID: () -> pid_t?
    private let windowList: () -> [[String: Any]]
    private let ownPID: pid_t

    init(frontPID: @escaping () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
         windowList: @escaping () -> [[String: Any]] = {
             CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
         },
         ownPID: pid_t = getpid()) {
        self.frontPID = frontPID
        self.windowList = windowList
        self.ownPID = ownPID
    }

    deinit { stop() }

    /// Starts watching `id` (owned by the app with process `pid`), or switches to it.
    func watch(window id: CGWindowID, owner pid: pid_t) {
        windowID = id
        ownerPID = pid
        if observers.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
                observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.check()
                    // the window order settles a moment after the app comes forward
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.check() }
                })
            }
        }
        check()
    }

    /// Stops all watching: no observers, no timer.
    func stop() {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        poll?.invalidate()
        poll = nil
        windowID = nil
        ownerPID = nil
    }

    var isWatching: Bool { windowID != nil }
    var isPolling: Bool { poll != nil }

    func check() {
        guard let id = windowID, let pid = ownerPID else { return }
        let front = frontPID()
        if front == pid {
            if poll == nil {
                poll = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.check() }
            }
        } else {
            poll?.invalidate()
            poll = nil
        }
        if front == ownPID { onCheck?(nil); return }
        onCheck?(front == pid && Self.isFront(id, owner: pid, in: windowList()))
    }

    /// The largest a window of the app sitting on the floating window can be, in points each way,
    /// and still be passed over as part of it (its button badge is 66 x 20).
    static let smallOnWindow: CGFloat = 100

    /// Whether `id` is the front ordinary window of the app with process `pid` in a front-to-back
    /// window list, passing over that app's fully transparent windows and its small windows wholly
    /// on `id`.
    static func isFront(_ id: CGWindowID, owner pid: pid_t, in list: [[String: Any]]) -> Bool {
        func windowNumber(_ e: [String: Any]) -> CGWindowID? { (e[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
        func bounds(_ e: [String: Any]) -> CGRect? {
            (e[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
        }
        let own = list.filter {
            ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
                && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
                && (($0[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0
        }
        let area = own.first { windowNumber($0) == id }.flatMap(bounds)
        for e in own {
            if windowNumber(e) == id { return true }
            if let area, let b = bounds(e), area.contains(b), b.width <= smallOnWindow, b.height <= smallOnWindow { continue }
            return false
        }
        return false
    }
}

/// When the picture hides because its window is in front. It hides when the window comes to the
/// front after another window was in front, not when the picture first shows over a window that
/// is already in front (so picking a window always shows its picture), and shows again as soon as
/// another window is in front. A look that tells nothing (nil) changes nothing. Choosing another
/// window starts over.
struct FrontHiding {
    private(set) var hidden = false
    private var window: CGWindowID?
    private var seenBehind = false

    /// One look at `id`; `canHide` is false while the picture can't hide now (not showing yet, or
    /// being dragged), and the next look tries again. Returns whether `hidden` changed.
    mutating func update(window id: CGWindowID, inFront: Bool?, canHide: Bool) -> Bool {
        let was = hidden
        if id != window {
            window = id
            seenBehind = false
            hidden = false
        }
        if inFront == false {
            seenBehind = true
            hidden = false
        } else if inFront == true && seenBehind && canHide {
            hidden = true
        }
        return hidden != was
    }
}

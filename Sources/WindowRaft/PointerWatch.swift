import AppKit

/// Watches the pointer's moves, over this app's windows and others', and says when it moved; the
/// button card needs that while a picture floats, because the card's place beside a small picture
/// is transparent until the card slides out, and macOS gives pointer events there to the window
/// behind. Every move anywhere wakes the app, so it is on only between `start` and `stop`: while a
/// picture shows. (Watching mouse moves needs no permission; only the position is read.)
final class PointerWatch {
    private let install: (@escaping () -> Void) -> [Any]
    private let remove: (Any) -> Void
    private var monitors: [Any] = []
    /// The pointer moved (or a button went up, the end of a drag in another app).
    var onMove: (() -> Void)?

    /// - Parameters: how the watching is put in place and taken away (the selftest gives its own).
    init(install: @escaping (@escaping () -> Void) -> [Any] = PointerWatch.systemMonitors,
         remove: @escaping (Any) -> Void = { NSEvent.removeMonitor($0) }) {
        self.install = install
        self.remove = remove
    }

    var isOn: Bool { !monitors.isEmpty }

    func start() {
        guard !isOn else { return }      // a picture hidden and shown again must not watch twice
        monitors = install { [weak self] in self?.onMove?() }
    }

    func stop() {
        monitors.forEach(remove)
        monitors = []
    }

    static func systemMonitors(_ moved: @escaping () -> Void) -> [Any] {
        [NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseUp]) { _ in moved() },
         NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { e in moved(); return e }].compactMap { $0 }
    }
}

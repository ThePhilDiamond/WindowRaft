import AppKit
import ScreenCaptureKit
import CoreMedia

protocol CaptureDelegate: AnyObject {
    /// The captured window's aspect ratio is known or changed: lay the panel
    /// out for it and return the capture size in pixels. Called on main.
    func captureLayout(forAspect aspect: CGFloat) -> CGSize
    /// A new picture. Called on main.
    func captureDidReceive(_ surface: IOSurfaceRef)
    /// Capture ended; `reason` is nil when Window Raft stopped it. Called on main.
    func captureDidEnd(reason: String?)
    /// Whether the window `id` is in front, after each look while it floats, or nil when a look
    /// tells nothing (also sent when a new window is chosen). Called on main.
    func captureWindow(_ id: CGWindowID, inFront: Bool?)
}

/// One window, chosen in macOS's own window picker, captured live.
///
/// The system picker (SCContentSharingPicker) is used, not a list of our own:
/// it shows live window previews, it handles single windows directly, and a
/// window chosen in it may be captured without granting Window Raft the Screen
/// Recording permission, so nothing in System Settings has to change.
final class Capture: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput {
    weak var delegate: CaptureDelegate?
    /// Called on main when the window picker closes: a window chosen, cancelled, or failed.
    var onPickerClosed: (() -> Void)?

    private let picker = SCContentSharingPicker.shared
    private var stream: SCStream?
    private var windowID: CGWindowID?
    private var aspect: CGFloat = 16.0 / 9.0
    private var pixelSize = CGSize(width: 640, height: 360)
    /// The window's size in points and its points-to-pixels scale, to cap the capture size.
    private var windowPoints = CGSize.zero
    private var windowScale: CGFloat = 2
    /// While the picture steps aside, the capture slows to a frame a second, so the picture is
    /// ready to come back without capturing at full speed meanwhile.
    var slowed = false {
        didSet {
            guard slowed != oldValue else { return }
            stream?.updateConfiguration(makeConfiguration()) { _ in }
        }
    }
    private let frameQueue = DispatchQueue(label: "WindowRaft.frames", qos: .userInteractive)
    private var watch: Timer?
    /// From showing the window picker until it closes, and the first look after a window is chosen.
    private var picking = false
    private let front = FrontWatch()
    /// The one-window choice now floating, put back if macOS changes the capture to something else.
    private var current: SCContentFilter?

    var isRunning: Bool { stream != nil }

    override init() {
        super.init()
        picker.defaultConfiguration = Self.pickerConfiguration(leavingOut: nil)
        picker.maximumStreamCount = 1
        picker.add(self)
        front.onCheck = { [weak self] inFront in
            guard let self, let id = self.windowID else { return }
            // a look while the window picker is up tells nothing (it may be its own app in front)
            self.delegate?.captureWindow(id, inFront: self.picking ? nil : inFront)
        }
        // Not active yet: while the picker is active, macOS lists Window Raft in its screen-sharing
        // menu and keeps that indicator in the menu bar, so it is on only while picking or floating.
    }

    /// Shows the system window picker; a choice starts capture. While a window floats (Switch
    /// Window), it stops first: the picker attached to a running capture lets a window be added
    /// to it (two in one picture, and macOS asks for the Screen Recording permission).
    func showPicker() {
        // the window floating now isn't offered again: choosing it would only start it over
        picker.defaultConfiguration = Self.pickerConfiguration(leavingOut: stream == nil ? nil : windowID)
        if stream != nil { end(reason: nil) }
        picking = true
        NSApp.activate()
        picker.isActive = true
        picker.present(using: .window)
    }

    func stop() { end(reason: nil) }

    /// Called whenever the panel's size or shape changes.
    func setPixelSize(_ size: CGSize) {
        let capped = capToWindow(size)
        let new = CGSize(width: Self.roundToEven(capped.width), height: Self.roundToEven(capped.height))
        guard new != pixelSize else { return }
        pixelSize = new
        stream?.updateConfiguration(makeConfiguration()) { error in
            if let error { NSLog("Window Raft: could not resize the capture: \(error.localizedDescription)") }
        }
    }

    // MARK: Picker

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async {
            self.picking = false
            self.onPickerClosed?()
            if self.stream == nil { self.picker.isActive = false }   // nothing floating: leave macOS's menu
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async {
            self.onPickerClosed?()
            // One picture of one window: macOS's screen-sharing menu also offers adding windows or a
            // whole screen, which would need the Screen Recording permission (macOS asks for it).
            // Anything but one window is ignored (a floating picture keeps its window).
            guard Self.isOneWindow(style: filter.style, windows: filter.includedWindows.count) else {
                self.picking = false
                if let stream = self.stream, let current = self.current {
                    stream.updateContentFilter(current) { _ in }   // in case macOS changed it anyway
                } else if self.stream == nil {
                    self.picker.isActive = false
                }
                return
            }
            if self.stream != nil { self.end(reason: nil) }   // the old window stops before the new one starts
            self.picking = true
            self.picker.isActive = true
            self.beginCapture(filter)
        }
    }

    /// The picker's settings: one window, never Window Raft's own, and not `window` (the one
    /// floating when Switch Window is chosen).
    static func pickerConfiguration(leavingOut window: CGWindowID?, bundleID: String? = Bundle.main.bundleIdentifier)
        -> SCContentSharingPickerConfiguration {
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        // macOS's own screen-sharing menu may not change the capture: switching is Window Raft's
        // Switch Window, which stops the old window first, so two are never captured at once.
        config.allowsChangingSelectedContent = false
        if let bundleID { config.excludedBundleIDs = [bundleID] }
        if let window { config.excludedWindowIDs = [Int(window)] }
        return config
    }

    /// The floating window and its bounds from the window list (top-left origin), nil when nothing floats.
    func floatingWindow() -> (id: CGWindowID, bounds: CGRect)? {
        guard stream != nil, let id = windowID,
              let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let dict = list.first?[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: dict) else { return nil }
        return (id, bounds)
    }

    /// Whether a choice is a single window, the only thing Window Raft floats.
    static func isOneWindow(style: SCShareableContentStyle, windows: Int) -> Bool { style == .window && windows == 1 }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async {
            self.picking = false
            self.onPickerClosed?()
            self.end(reason: "The window picker could not start: \(error.localizedDescription)")
        }
    }

    private func beginCapture(_ filter: SCContentFilter) {
        current = filter
        windowID = filter.includedWindows.first?.windowID
        if let id = windowID { delegate?.captureWindow(id, inFront: nil) }   // a new window starts over
        if let window = filter.includedWindows.first, let app = window.owningApplication {
            front.watch(window: window.windowID, owner: app.processID)
        } else {
            front.stop()
        }
        picking = false   // later looks follow an app coming forward, so they tell which window is in front
        let size = filter.contentRect.size
        if size.width > 0 && size.height > 0 { aspect = size.width / size.height; windowPoints = size }
        if filter.pointPixelScale > 0 { windowScale = CGFloat(filter.pointPixelScale) }
        pixelSize = Self.roundSizeToEven(capToWindow(delegate?.captureLayout(forAspect: aspect) ?? pixelSize))

        let s = SCStream(filter: filter, configuration: makeConfiguration(), delegate: self)
        do {
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: frameQueue)
        } catch {
            end(reason: "Capture could not start: \(error.localizedDescription)")
            return
        }
        stream = s
        s.startCapture { error in
            if let error { DispatchQueue.main.async { self.end(reason: "Capture could not start: \(error.localizedDescription)") } }
        }
        startWatching()
    }

    private func makeConfiguration() -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = Int(pixelSize.width)
        c.height = Int(pixelSize.height)
        c.minimumFrameInterval = Self.frameInterval(slowed: slowed)
        c.queueDepth = 5
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.showsCursor = false
        c.scalesToFit = true
        c.preservesAspectRatio = true
        c.ignoreShadowsSingleWindow = true
        c.capturesAudio = false
        return c
    }

    // MARK: Stream

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
        else { return }
        switch status {
        case .complete:
            guard let buffer = sampleBuffer.imageBuffer,
                  let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return }
            DispatchQueue.main.async {
                guard self.stream === stream else { return }
                self.delegate?.captureDidReceive(surface)
            }
        case .stopped:
            DispatchQueue.main.async {
                guard self.stream === stream else { return }
                self.end(reason: "The window's capture stopped.")
            }
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            guard self.stream === stream else { return }
            self.end(reason: "Capture stopped: \(error.localizedDescription)")
        }
    }

    // MARK: Watching the window

    /// Once a second: stop when the window has closed, and follow its shape
    /// when it is resized. The window list gives a window's existence and
    /// bounds without the Screen Recording permission.
    private func startWatching() {
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkWindow() }
    }

    /// At most 30 frames a second, or one while the picture steps aside.
    static func frameInterval(slowed: Bool) -> CMTime { CMTime(value: 1, timescale: slowed ? 1 : 30) }

    /// Looks at the window now: ends the capture if it has closed. Returns whether it still floats.
    func confirmWindow() -> Bool {
        checkWindow()
        return isRunning
    }

    private func checkWindow() {
        guard isRunning, let id = windowID else { return }
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]] ?? []
        guard let entry = list.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }) else {
            end(reason: "The window closed.")
            return
        }
        guard let dict = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: dict),
              bounds.width > 0, bounds.height > 0 else { return }
        windowPoints = bounds.size
        let a = bounds.width / bounds.height
        if abs(a - aspect) / aspect > 0.01 {
            aspect = a
            if let size = delegate?.captureLayout(forAspect: a) { setPixelSize(size) }
        }
    }

    private func end(reason: String?) {
        watch?.invalidate()
        watch = nil
        front.stop()
        picking = false
        windowID = nil
        current = nil
        let old = stream
        stream = nil
        slowed = false
        old?.stopCapture { _ in }
        picker.isActive = false   // macOS's screen-sharing indicator goes away with the picture
        delegate?.captureDidEnd(reason: reason)
    }

    /// No larger than the window's own pixels: capturing more only adds work, not detail.
    private func capToWindow(_ size: CGSize) -> CGSize {
        guard windowPoints.width > 0, windowPoints.height > 0, size.width > 0, size.height > 0 else { return size }
        let limit = min(windowPoints.width * windowScale / size.width, windowPoints.height * windowScale / size.height, 1)
        return CGSize(width: size.width * limit, height: size.height * limit)
    }

    private static func roundToEven(_ x: CGFloat) -> CGFloat { max(2, (x / 2).rounded() * 2) }
    private static func roundSizeToEven(_ s: CGSize) -> CGSize { CGSize(width: roundToEven(s.width), height: roundToEven(s.height)) }
}

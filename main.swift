import AppKit
import Carbon.HIToolbox

let systemDefined = CGEventType(rawValue: 14)!  // NX_SYSDEFINED has no CGEventType case

/// Media, brightness and volume keys arrive as system-defined events of
/// subtype 8, and the power key as subtype 1. Other subtypes carry mouse
/// button state, which must pass or the unlock button stops working.
func shouldBlock(_ type: CGEventType, _ event: CGEvent) -> Bool {
    switch type {
    case .keyDown, .keyUp, .flagsChanged:
        return true
    case systemDefined:
        guard let subtype = NSEvent(cgEvent: event)?.subtype.rawValue else { return false }
        return subtype == 8 || subtype == 1
    default:
        return false
    }
}

/// Owns the event tap. The tap belongs to this process, so macOS removes it
/// when the app quits or crashes and nothing persists on the system.
final class KeyboardBlocker {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    func start() -> Bool {
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, systemDefined]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                let blocker = Unmanaged<KeyboardBlocker>.fromOpaque(info!).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = blocker.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                return shouldBlock(type, event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return false }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }
}

/// Black cover with a press-and-hold unlock button. A hold is required because
/// wiping the trackpad produces stray clicks.
final class CoverView: NSView {
    static let holdSeconds = 2.0
    var secondsLeft = 0 { didSet { needsDisplay = true } }
    var onUnlock: () -> Void = {}
    private var holdStart: Date?
    private var holdTimer: Timer?

    private var button: NSRect {
        NSRect(x: bounds.midX - 150, y: bounds.midY - 36, width: 300, height: 72)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard button.contains(convert(event.locationInWindow, from: nil)) else { return }
        holdStart = Date()
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            guard let self, let start = self.holdStart else { return }
            self.needsDisplay = true
            if Date().timeIntervalSince(start) >= Self.holdSeconds {
                self.cancelHold()
                self.onUnlock()
            }
        }
        holdTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func mouseDragged(with event: NSEvent) {
        if !button.contains(convert(event.locationInWindow, from: nil)) { cancelHold() }
    }

    override func mouseUp(with event: NSEvent) { cancelHold() }

    func cancelHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        holdStart = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()

        let shape = NSBezierPath(roundedRect: button, xRadius: 16, yRadius: 16)
        NSColor(white: 0.14, alpha: 1).setFill()
        shape.fill()
        if let holdStart {
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            var progress = button
            progress.size.width *= min(1, Date().timeIntervalSince(holdStart) / Self.holdSeconds)
            NSColor(white: 0.36, alpha: 1).setFill()
            progress.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        text("Press and hold to unlock", size: 18, white: 0.9, centerY: button.midY)
        let time = String(format: "%d:%02d", secondsLeft / 60, secondsLeft % 60)
        text("Keyboard locked. Unlocks by itself in \(time)", size: 14, white: 0.55,
             centerY: button.minY - 32)
    }

    private func text(_ string: String, size: CGFloat, white: CGFloat, centerY: CGFloat) {
        let label = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium),
            .foregroundColor: NSColor(white: white, alpha: 1),
        ])
        let box = label.size()
        label.draw(at: NSPoint(x: bounds.midX - box.width / 2, y: centerY - box.height / 2))
    }
}

/// Swallows keys that reach the app when another app's secure input hides
/// them from the event tap.
final class CoverWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {}
    override func performKeyEquivalent(with event: NSEvent) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let blocker = KeyboardBlocker()
    private var window: NSWindow!
    private var covers: [CoverWindow] = []
    private var ticker: Timer?
    private var deadline = Date()
    private var watchdog: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var permissionPoll: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        window.title = "Wipedown"
        window.isReleasedWhenClosed = false
        show(makeStartView())
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if !AXIsProcessTrusted() { requestPermission() }

        // The login screen needs the keyboard, so never stay locked into it.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(unlock), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(unlock), name: .init("com.apple.screenIsLocked"), object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        covers.isEmpty
    }

    private func show(_ view: NSView) {
        window.contentView = view
        window.setContentSize(view.fittingSize)
    }

    private func makeStartView() -> NSView {
        let lock = NSButton(title: "Lock for 5 minutes", target: self, action: #selector(lockFull))
        lock.controlSize = .large
        lock.keyEquivalent = "\r"
        let test = NSButton(title: "Try for 10 seconds", target: self, action: #selector(lockTest))
        test.controlSize = .large
        return makePanel(
            "Locks the keyboard and turns the screen black so you can wipe both. "
            + "To unlock, press and hold the button in the middle of the screen for 2 seconds.",
            [test, lock])
    }

    private func makePanel(_ message: String, _ buttons: [NSButton]) -> NSView {
        let info = NSTextField(wrappingLabelWithString: message)
        info.preferredMaxLayoutWidth = 340
        info.widthAnchor.constraint(equalToConstant: 340).isActive = true
        let stack = NSStackView(views: [info, NSStackView(views: buttons)])
        stack.orientation = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
        ])
        return content
    }

    @objc private func lockFull() { lock(seconds: 300) }
    @objc private func lockTest() { lock(seconds: 10) }

    private func lock(seconds: Int) {
        guard covers.isEmpty else { return }
        guard AXIsProcessTrusted() else {
            requestPermission()
            return
        }
        guard !IsSecureEventInputEnabled() else {
            alert("Another app is protecting a password field",
                  "macOS hides key presses from Wipedown while that is on. "
                  + "Close the password field or quit that app, then try again.")
            return
        }
        guard blocker.start() else {
            alert("The keyboard could not be locked",
                  "Remove Wipedown from \(permissionName) in System Settings, "
                  + "add it again with full access, then reopen it.")
            return
        }

        deadline = Date().addingTimeInterval(Double(seconds))
        startWatchdog(after: Double(seconds) + 5)
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Cleaning the screen")
        for screen in NSScreen.screens {
            let view = CoverView()
            view.secondsLeft = seconds
            view.onUnlock = { [weak self] in self?.unlock() }
            let cover = CoverWindow(contentRect: screen.frame, styleMask: .borderless,
                                    backing: .buffered, defer: false)
            cover.isReleasedWhenClosed = false
            cover.level = .screenSaver
            cover.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            cover.contentView = view
            cover.makeKeyAndOrderFront(nil)
            covers.append(cover)
        }
        window.orderOut(nil)
        NSApp.activate()
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching]

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        ticker = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Hiding the Dock can also send this notification, so only a real change
    /// of displays unlocks.
    @objc private func screensChanged() {
        if covers.map(\.frame) != NSScreen.screens.map(\.frame) { unlock() }
    }

    private func tick() {
        let left = Int(deadline.timeIntervalSinceNow.rounded(.up))
        guard left > 0 else { return unlock() }
        covers.forEach { ($0.contentView as? CoverView)?.secondsLeft = left }
    }

    /// Exits the process if the main thread hangs past the deadline, which
    /// releases the keyboard.
    private func startWatchdog(after seconds: Double) {
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + seconds)
        timer.setEventHandler { exit(1) }
        timer.resume()
        watchdog = timer
    }

    @objc private func unlock() {
        guard !covers.isEmpty else { return }
        blocker.stop()
        watchdog?.cancel()
        watchdog = nil
        ticker?.invalidate()
        ticker = nil
        NSApp.presentationOptions = []
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        window.makeKeyAndOrderFront(nil)
        covers.forEach {
            ($0.contentView as? CoverView)?.cancelHold()
            $0.orderOut(nil)
        }
        covers = []
    }

    private var permissionName: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    /// macOS 27.3 shows no dialog for this request, but it puts the app under
    /// Recently Requested in the + menu of the settings page for a few minutes.
    @objc private func requestPermission() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        guard !AXIsProcessTrustedWithOptions(prompt as CFDictionary) else { return permissionGranted() }
        show(makePermissionView())
        window.level = .floating  // stays readable over System Settings
        if let screen = window.screen?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: screen.minX + 20, y: screen.maxY - 20))
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:"
            + "com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!)
        permissionPoll?.invalidate()
        permissionPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            if AXIsProcessTrusted() { self?.permissionGranted() }
        }
    }

    private func permissionGranted() {
        permissionPoll?.invalidate()
        permissionPoll = nil
        show(makeStartView())
        window.level = .normal
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func makePermissionView() -> NSView {
        let steps: String
        if #available(macOS 27.3, *) {
            steps = """
                1. Click + under the list and pick Wipedown under Recently Requested. \
                If it is not there, choose it from Applications.
                2. Click Override System Protections, not Choose Apps.
                3. Click OK on each of the five warnings, then Allow.
                4. Confirm with Touch ID or your password.
                """
        } else {
            steps = "Switch on Wipedown in the list. If it is not there, add it with +."
        }
        let again = NSButton(title: "Open Settings Again", target: self,
                             action: #selector(requestPermission))
        again.controlSize = .large
        return makePanel(
            "Wipedown needs \(permissionName) to block keys.\n\n\(steps)\n\n"
            + "This window changes by itself once the permission is on.", [again])
    }

    private func alert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}

/// Checks the filter on synthetic events, without installing the tap.
func selfTest() -> Bool {
    func system(_ subtype: Int16) -> CGEvent {
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                           windowNumber: 0, context: nil, subtype: subtype, data1: 0, data2: 0)!.cgEvent!
    }
    let key = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
    let mouse = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                        mouseCursorPosition: .zero, mouseButton: .left)!
    let checks: [(String, Bool)] = [
        ("key down blocked", shouldBlock(.keyDown, key)),
        ("key up blocked", shouldBlock(.keyUp, key)),
        ("modifier blocked", shouldBlock(.flagsChanged, key)),
        ("media key blocked", shouldBlock(systemDefined, system(8))),
        ("power key event blocked", shouldBlock(systemDefined, system(1))),
        ("mouse button state passes", !shouldBlock(systemDefined, system(7))),
        ("mouse click passes", !shouldBlock(.leftMouseDown, mouse)),
    ]
    for (name, passed) in checks { print(passed ? "ok  " : "FAIL", name) }
    return checks.allSatisfy(\.1)
}

let app = NSApplication.shared
if CommandLine.arguments.contains("--self-test") {
    exit(selfTest() ? 0 : 1)
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()

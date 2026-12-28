import AppKit

@MainActor
final class Preferences {
    private let defaults = UserDefaults.standard
    var onUpdate: (() -> Void)?
    var model: RemoteModel = RemoteModel(rawValue: UserDefaults.standard.string(forKey: "model") ?? "") ?? .clickpad {
        didSet { defaults.set(model.rawValue, forKey: "model"); onUpdate?() }
    }
    var floating = UserDefaults.standard.object(forKey: "floating") as? Bool ?? true {
        didSet { defaults.set(floating, forKey: "floating"); onUpdate?() }
    }
    var directTrackpad = UserDefaults.standard.object(forKey: "directTrackpad") as? Bool ?? true {
        didSet { defaults.set(directTrackpad, forKey: "directTrackpad"); onUpdate?() }
    }
    var trackpadUnavailable = false
    var width: CGFloat = UserDefaults.standard.object(forKey: "width") as? CGFloat ?? 170 {
        didSet { defaults.set(width, forKey: "width"); onUpdate?() }
    }
}

private final class RemoteWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@main
@MainActor final class TVRemoteApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let remote = Remote()
    private let settings = Preferences()
    private lazy var menus = RemoteMenu(remote: remote, settings: settings)
    private lazy var panel = RemoteWindow(contentRect: .zero, styleMask: [.borderless, .miniaturizable],
                                          backing: .buffered, defer: false)
    private lazy var face = HardwareView(remote: remote, controls: menus, settings: settings)
    private var statusItem: NSStatusItem?
    private var scanner: Task<Void, Never>?

    static func main() {
        let app = NSApplication.shared
        let delegate = TVRemoteApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.title = "TV Remote"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.delegate = self
        panel.contentView = face
        panel.acceptsMouseMovedEvents = true
        NotificationCenter.default.addObserver(self, selector: #selector(menuOpened),
            name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuClosed),
            name: NSMenu.didEndTrackingNotification, object: nil)
        NSApp.mainMenu = menus.mainMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "av.remote", accessibilityDescription: "TV Remote")
            ?? NSImage(systemSymbolName: "tv", accessibilityDescription: "TV Remote")
        item.menu = menus.controlsMenu()
        statusItem = item
        settings.onUpdate = { [weak self] in self?.layout() }
        layout(initial: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(face)
        NSApp.activate()
        scanner = Task {
            while !Task.isCancelled {
                await remote.scan()
                item.button?.toolTip = remote.ready ? remote.target?.name : remote.status
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // Keep the saved position relative to the hardware, excluding hover controls.
    private func anchor(for model: RemoteModel) -> CGPoint {
        let bodyWidth = (panel.frame.width * model.size.width / model.canvasWidth).rounded()
        return CGPoint(x: panel.frame.minX + bodyWidth / 2, y: panel.frame.maxY)
    }

    private func layout(initial: Bool = false) {
        face.cancel()
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let design = settings.model.size
        let scale = min(settings.width / design.width, (visible.height - 24) / design.height)
        let bodyWidth = (design.width * scale).rounded()
        let size = CGSize(width: (settings.model.canvasWidth * scale).rounded(), height: (design.height * scale).rounded())
        var anchor = anchor(for: face.model)
        if initial {
            anchor = CGPoint(x: visible.maxX - size.width + bodyWidth / 2 - 32, y: visible.midY + size.height / 2)
            if let saved = UserDefaults.standard.string(forKey: "origin") {
                let point = NSPointFromString(saved)
                if NSScreen.screens.contains(where: { $0.visibleFrame.contains(point) }) { anchor = point }
            }
        }
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) }?.visibleFrame ?? visible
        let x = min(max(screen.minX, anchor.x - bodyWidth / 2), screen.maxX - size.width)
        let y = min(max(screen.minY, anchor.y - size.height), screen.maxY - size.height)
        panel.level = settings.floating ? .floating : .normal
        panel.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: true)
        face.model = settings.model
        face.updateTrackpad()
        panel.invalidateShadow()
    }

    func windowDidMove(_ notification: Notification) {
        UserDefaults.standard.set(NSStringFromPoint(anchor(for: settings.model)), forKey: "origin")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.makeKeyAndOrderFront(nil)
        return true
    }

    @objc private func menuOpened(_ notification: Notification) { face.menuTracking(true) }
    @objc private func menuClosed(_ notification: Notification) { face.menuTracking(false) }
    func windowDidBecomeKey(_ notification: Notification) { face.updateTrackpad() }
    func applicationDidBecomeActive(_ notification: Notification) { face.updateTrackpad() }
    func windowDidResignKey(_ notification: Notification) { face.deactivate() }
    func applicationWillResignActive(_ notification: Notification) { face.deactivate() }

    func applicationWillTerminate(_ notification: Notification) {
        scanner?.cancel()
        face.deactivate()
        remote.shutdown()
    }
}

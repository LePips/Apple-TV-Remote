import AppKit

@MainActor
final class RemoteMenu: NSObject, NSMenuDelegate {
    private let remote: Remote
    private let settings: Preferences

    init(remote: Remote, settings: Preferences) {
        self.remote = remote
        self.settings = settings
    }

    func mainMenu() -> NSMenu {
        let bar = NSMenu()
        let app = bar.addSubmenu("TV Remote")
        app.addItem(withTitle: "About TV Remote", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide TV Remote", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit TV Remote", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let controls = controlsMenu()
        bar.addItem(withTitle: controls.title, action: nil, keyEquivalent: "").submenu = controls
        menuNeedsUpdate(controls)
        let window = bar.addSubmenu("Window")
        add(window, "Minimize", #selector(minimize), key: "m")
        add(window, "Show Remote", #selector(showRemote))
        return bar
    }

    func controlsMenu() -> NSMenu {
        let menu = NSMenu(title: "Remote")
        menu.delegate = self
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let standalone = menu.supermenu == nil
        if standalone && window?.isKeyWindow != true {
            add(menu, "Show Remote", #selector(showRemote))
            menu.addItem(.separator())
        }

        addConnection(to: menu)
        menu.addItem(.separator())
        add(menu, RemoteModel.clickpad.displayName, #selector(changeModel), key: "1",
            checked: settings.model == .clickpad, value: RemoteModel.clickpad)
        add(menu, RemoteModel.touch.displayName, #selector(changeModel), key: "2",
            checked: settings.model == .touch, value: RemoteModel.touch)
        let sizes = menu.addSubmenu("Size")
        for (name, width) in [("Small", 140), ("Medium", 170), ("Large", 200)] {
            add(sizes, "\(name)  ·  \(width) pt", #selector(changeSize),
                checked: settings.width == CGFloat(width), value: width)
        }
        add(menu, "Keep on Top", #selector(toggleFloating), checked: settings.floating)
        add(menu, "Use Mac Trackpad", #selector(toggleTrackpad), key: "t", checked: settings.directTrackpad)
        if settings.directTrackpad && settings.trackpadUnavailable {
            menu.addItem(.sectionHeader(title: "Mac trackpad unavailable"))
        }

        menu.addItem(.separator())
        add(menu, "App Switcher", #selector(appSwitcher), enabled: remote.ready)
        add(menu, "Control Center", #selector(controlCenter), enabled: remote.ready)
        let swipes = menu.addSubmenu("Swipe")
        for direction in SwipeDirection.allCases {
            let arrow: NSEvent.SpecialKey = switch direction {
            case .up: .upArrow
            case .down: .downArrow
            case .left: .leftArrow
            case .right: .rightArrow
            }
            add(swipes, "Swipe \(direction.rawValue.capitalized)", #selector(swipe),
                key: String(arrow.unicodeScalar), modifiers: .shift,
                enabled: remote.ready && remote.trackpad, value: direction)
        }
        let extra = menu.addSubmenu("More Buttons")
        for button in [RemoteButton.pageUp, .pageDown, .guide, .provider, .numbers, .colors] {
            add(extra, button.rawValue, #selector(press), enabled: remote.ready, value: button)
        }
        menu.addItem(.separator())
        add(menu, "Keyboard & Gestures…", #selector(help))
        if standalone {
            menu.addItem(withTitle: "Hide TV Remote", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h").target = NSApp
            menu.addItem(withTitle: "Quit TV Remote", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        }
    }

    private func addConnection(to menu: NSMenu) {
        let status: String
        if remote.problem != nil { status = "Connection failed" }
        else if remote.ready { status = remote.trackpad ? "Connected" : "Connected · Buttons only" }
        else if remote.target != nil { status = "Connecting…" }
        else if remote.searching { status = "Looking for simulators…" }
        else { status = remote.devices.isEmpty ? "No tvOS simulator running" : "Choose a simulator" }
        menu.addItem(.sectionHeader(title: status))

        if !remote.devices.isEmpty {
            let simulators = menu.addSubmenu(remote.target.map(label) ?? "Simulators")
            for device in remote.devices {
                add(simulators, label(device), #selector(choose),
                    checked: device == remote.target, value: device)
            }
        }
        if let problem = remote.problem {
            let summary = problem.count <= 48 ? problem : String(problem.prefix(47)) + "…"
            add(menu, summary, #selector(showError), value: problem)
        }
        add(menu, "Reconnect", #selector(retry), key: "r")
        add(menu, "Open Device Hub", #selector(openDeviceHub))
    }

    private func label(_ device: Destination) -> String {
        let name = "\(device.name) · tvOS \(device.version)"
        let duplicate = remote.devices.contains {
            $0.id != device.id && $0.name == device.name && $0.version == device.version
        }
        return duplicate ? "\(name) · \(device.id.prefix(6))" : name
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "",
                     modifiers: NSEvent.ModifierFlags = .command,
                     checked: Bool = false, enabled: Bool = true, value: Any? = nil) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        item.state = checked ? .on : .off
        item.isEnabled = enabled
        item.representedObject = value
    }

    private var window: NSWindow? {
        NSApp.windows.first { $0.canBecomeKey && !($0 is NSPanel) }
    }

    @objc private func showRemote() {
        NSApp.unhide(nil)
        NSApp.activate()
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func minimize() { window?.miniaturize(nil) }
    @objc private func retry() { remote.retry() }
    @objc private func toggleFloating() { settings.floating.toggle() }
    @objc private func toggleTrackpad() { settings.directTrackpad.toggle() }
    @objc private func appSwitcher() { remote.tap(.home, count: 2) }
    @objc private func controlCenter() { remote.tap(.home, milliseconds: 1150) }

    @objc private func choose(_ item: NSMenuItem) {
        if let device = item.representedObject as? Destination { remote.choose(device) }
    }

    @objc private func changeModel(_ item: NSMenuItem) {
        if let model = item.representedObject as? RemoteModel { settings.model = model }
    }

    @objc private func changeSize(_ item: NSMenuItem) {
        if let width = item.representedObject as? Int { settings.width = CGFloat(width) }
    }

    @objc private func press(_ item: NSMenuItem) {
        if let button = item.representedObject as? RemoteButton { remote.tap(button) }
    }

    @objc private func swipe(_ item: NSMenuItem) {
        if let direction = item.representedObject as? SwipeDirection { remote.swipe(direction) }
    }

    @objc private func openDeviceHub() {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.dt.Devices"),
              workspace.open(url) else {
            alert("Couldn’t open Device Hub", "In Xcode, choose Xcode → Open Developer Tool → Device Hub.")
            return
        }
    }

    @objc private func showError(_ item: NSMenuItem) {
        if let message = item.representedObject as? String { alert("Connection failed", message) }
    }

    @objc private func help() {
        alert("Keyboard & Gestures", """
        Click a button or hold it for a long press. Double-click TV for the app switcher or hold it for Control Center.

        With TV Remote focused, slide one finger on your Mac trackpad to control the touch surface from anywhere. Press Return to select. Press ⌘T to toggle direct control.

        Hold Option and move the pointer across the on-screen pad to swipe without clicking. Release Option or leave the pad to lift. You can also click and drag.

        Move the pointer over the silver remote to reveal the microphone button beside it. Click or hold it for Siri.

        Press Shift and an arrow key to swipe in that direction, or right-click and choose Swipe.

        With the remote active, use the arrow keys to move, Return to select, Escape to go back, Space to play or pause, and H for TV/Home.

        Drag the blank grip to move the remote. Right-click for settings.

        Volume, power and Siri depend on simulator support. The remote never uses your microphone or changes Mac volume.
        """)
    }

    private func alert(_ title: String, _ message: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

private extension NSMenu {
    func addSubmenu(_ title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        return menu
    }
}

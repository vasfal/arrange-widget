import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var arrangeView: ArrangeView!
    private var lastDisplayCount = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // menu-bar only, no dock icon

        setupStatusItem()
        buildPopover()
        lastDisplayCount = DisplayManager.current().count
        registerForDisplayChanges()
    }

    /// (Re)create the menu-bar status item. macOS places a status item on the
    /// active display's menu bar; when a display is connected/disconnected the
    /// item can fail to appear on the new menu bar until it is recreated, so we
    /// rebuild it on display changes.
    private func setupStatusItem() {
        if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "rectangle.on.rectangle.angled",
                                   accessibilityDescription: "Arrange Displays")
            button.image?.isTemplate = true
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
    }

    // MARK: - Popover content

    private func buildPopover() {
        let width: CGFloat = 360
        let content = NSViewController()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 340))
        content.view = root

        // Title
        let title = label("Arrange Displays", size: 14, weight: .bold)
        title.frame = NSRect(x: 16, y: 308, width: width - 32, height: 20)
        root.addSubview(title)

        // Help text
        let help = label("Drag a display to reposition it. Double-click a display to make it the main display (moves the menu bar). Changes apply instantly.",
                         size: 11, weight: .regular, color: NSColor.secondaryLabelColor)
        help.frame = NSRect(x: 16, y: 262, width: width - 32, height: 42)
        help.maximumNumberOfLines = 3
        help.lineBreakMode = .byWordWrapping
        root.addSubview(help)

        // Canvas
        arrangeView = ArrangeView(frame: NSRect(x: 12, y: 52, width: width - 24, height: 200))
        arrangeView.wantsLayer = true
        arrangeView.layer?.backgroundColor = NSColor(white: 0.10, alpha: 1).cgColor
        arrangeView.layer?.cornerRadius = 10
        arrangeView.layer?.borderWidth = 1
        arrangeView.layer?.borderColor = NSColor(white: 0.3, alpha: 1).cgColor
        arrangeView.onCommit = { [weak self] layout, mainID in
            self?.applyArrangement(layout, mainID: mainID)
        }
        root.addSubview(arrangeView)

        // Footer buttons
        let settings = textButton("Display Settings…", action: #selector(openDisplaySettings))
        settings.frame = NSRect(x: 12, y: 14, width: 140, height: 24)
        root.addSubview(settings)

        let quit = textButton("Quit", action: #selector(quit))
        quit.frame = NSRect(x: width - 70, y: 14, width: 58, height: 24)
        root.addSubview(quit)

        popover.contentViewController = content
        popover.contentSize = root.frame.size
        popover.behavior = .transient
    }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight,
                       color: NSColor = .labelColor) -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color
        return f
    }

    private func textButton(_ title: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .small
        b.font = .systemFont(ofSize: 11)
        return b
    }

    // MARK: - Actions

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            refreshDisplays()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Display sync

    private func refreshDisplays() {
        let displays = DisplayManager.current()
        arrangeView.setDisplays(displays)
        // A display was connected or disconnected: rebuild the status item so it
        // reliably shows up on the (possibly new) display's menu bar.
        if displays.count != lastDisplayCount {
            lastDisplayCount = displays.count
            setupStatusItem()
        }
    }

    private func applyArrangement(_ layout: [(id: CGDirectDisplayID, origin: CGPoint)],
                                  mainID: CGDirectDisplayID) {
        let ok = DisplayManager.apply(layout: layout, mainID: mainID)
        if !ok { NSSound.beep() }
        // Re-read truth from the system shortly after, so the canvas reflects
        // whatever the window server actually settled on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshDisplays()
        }
    }

    private func registerForDisplayChanges() {
        let callback: CGDisplayReconfigurationCallBack = { _, flags, userInfo in
            // Ignore the "begin" pass; act on the settled "end" pass.
            guard !flags.contains(.beginConfigurationFlag) else { return }
            guard let userInfo else { return }
            let me = Unmanaged<AppDelegate>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async { me.refreshDisplays() }
        }
        CGDisplayRegisterReconfigurationCallback(callback, Unmanaged.passUnretained(self).toOpaque())
    }
}

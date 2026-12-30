import AppKit
import ServiceManagement
import ZoneCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = ConfigStore()
    private let mover = WindowMover()
    private var drag: DragMonitor?
    private var hotKeys: HotKeys?
    private var hotKeysFailed = false
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.split.3x1", accessibilityDescription: "Masume")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        let store = self.store
        let drag = DragMonitor(config: { store.config }, mover: mover)
        drag.start()
        self.drag = drag

        // Carbon hot keys always arrive on the main thread
        let hotKeys = HotKeys { [weak self] direction in
            DispatchQueue.main.async { self?.move(direction) }
        }
        hotKeysFailed = !hotKeys.register()
        self.hotKeys = hotKeys

        NotificationCenter.default.addObserver(
            self, selector: #selector(environmentChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(environmentChanged), name: name, object: nil)
        }
        if !WindowMover.isTrusted { WindowMover.requestTrust() }
    }

    @objc private func environmentChanged() { drag?.cancel() }

    private func move(_ direction: Direction) {
        guard WindowMover.isTrusted else { return WindowMover.requestTrust() }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let config = store.config
        let displays = Screens.current()
        mover.moveFocused(pid: pid) { frame in
            Geometry.move(window: frame, direction, displays: displays) { d in
                Geometry.rects(for: config.layout(for: d.id), in: d.visible, gap: config.gap)
            }.map { (rect: $0.rect, visible: $0.display.visible) }
        }
    }

    // MARK: - Menu (rebuilt each time it opens)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !WindowMover.isTrusted {
            add(menu, "⚠️ Accessibility permission required…", #selector(openAccessibility))
            menu.addItem(.separator())
        }
        if let error = store.error {
            add(menu, "⚠️ Config error: \(error)", nil)
            menu.addItem(.separator())
        }
        if hotKeysFailed {
            add(menu, "⚠️ Some hot keys could not be registered", nil)
            menu.addItem(.separator())
        }
        for display in Screens.current() {
            let current = store.config.layout(for: display.id).id
            let submenu = NSMenu()
            for layout in store.config.layouts {
                let item = add(submenu, layout.name, #selector(selectLayout(_:)))
                item.representedObject = [display.id, layout.id]
                item.state = layout.id == current ? .on : .off
            }
            add(menu, display.name, nil).submenu = submenu
        }
        menu.addItem(.separator())
        add(menu, "Open Config File", #selector(openConfig))
        add(menu, "Reload Config", #selector(reloadConfig))
        add(menu, "Launch at Login", #selector(toggleLogin)).state =
            SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(menu, "Quit Masume", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = action == nil ? nil : self
        menu.addItem(item)
        return item
    }

    @objc private func selectLayout(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? [String], ids.count == 2 else { return }
        store.assign(layout: ids[1], to: ids[0])
    }
    @objc private func openAccessibility() {
        WindowMover.requestTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
    @objc private func openConfig() { NSWorkspace.shared.open(store.url) }
    @objc private func reloadConfig() { store.reload() }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

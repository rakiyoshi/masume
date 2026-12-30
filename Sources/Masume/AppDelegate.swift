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
    private var editor: LayoutEditorWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.split.3x1", accessibilityDescription: "Masume")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        NSApp.mainMenu = makeMainMenu()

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

    @objc private func environmentChanged() {
        drag?.cancel()
        editor?.screensChanged()
    }

    /// Never visible, but without it Command-Z, Command-C and so on do nothing in the layout editor.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
        ] {
            edit.addItem(NSMenuItem(title: title, action: Selector((action)), keyEquivalent: key))
        }
        let main = NSMenu()
        main.addItem(NSMenuItem()) // the application menu always comes first
        let item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }

    private func move(_ direction: Direction) {
        guard WindowMover.isTrusted else { return WindowMover.requestTrust() }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != getpid() else { return } // never move the layout editor itself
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
            let assigned = store.config.layout(for: display.id)
            let submenu = NSMenu()
            for layout in store.config.layouts {
                let item = add(submenu, layout.name, #selector(selectLayout(_:)))
                item.representedObject = [display.id, layout.id]
                item.state = layout.id == assigned.id ? .on : .off
            }
            submenu.addItem(.separator())
            add(submenu, "Edit “\(assigned.name)”…", #selector(editLayout(_:))).representedObject = display.id
            add(submenu, "New Layout…", #selector(newLayout(_:))).representedObject = display.id
            if store.config.layouts.count > 1 {
                add(submenu, "Delete “\(assigned.name)”…", #selector(deleteLayout(_:))).representedObject = assigned.id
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
        store.update { $0.assignments[ids[0]] = ids[1] }
    }
    @objc private func editLayout(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        openEditor(store.config.layout(for: id), isNew: false, displayID: id)
    }
    @objc private func newLayout(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        openEditor(Layout(id: "", name: "New Layout", zones: [Zone(0, 0, 1, 1)]), isNew: true, displayID: id)
    }
    private func openEditor(_ layout: Layout, isNew: Bool, displayID: String) {
        // One editor at a time. Bring the open one forward instead of dropping its changes.
        if let editor { return editor.show() }
        guard let display = Screens.current().first(where: { $0.id == displayID }) else { return }
        drag?.cancel()
        let editor = LayoutEditorWindow(
            layout: layout, isNew: isNew, display: display, gap: store.config.gap,
            save: { [store] edited, asNew in
                let saved = store.update { config in
                    var edited = edited
                    if isNew || asNew { edited.id = config.newLayoutID() }
                    config.store(edited)
                    config.assignments[displayID] = edited.id
                }
                return saved ? nil : store.error ?? "Unknown error"
            },
            onClose: { [weak self] in self?.editor = nil })
        self.editor = editor
        editor.show()
    }
    @objc private func deleteLayout(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let layout = store.config.layouts.first(where: { $0.id == id }) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Delete “\(layout.name)”?"
        alert.informativeText = "Displays that use it will switch to the default layout."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.update { $0.removeLayout(id: id) }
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

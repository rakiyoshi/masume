import AppKit
import ZoneCore

/// Full-screen layout editor for one display. Every decision about zones is made by ZoneCore's `LayoutEditor`.
@MainActor
final class LayoutEditorWindow: NSObject {
    /// Returns an error message if the layout could not be saved
    typealias Save = (_ layout: Layout, _ asNew: Bool) -> String?

    private let layout: Layout
    private let save: Save
    private let onClose: () -> Void
    private let window: EditorPanel
    private let canvas: EditorCanvas
    private let nameField = NSTextField()
    private let undoButton = NSButton()
    private let redoButton = NSButton()
    private var displayID: String

    init(layout: Layout, isNew: Bool, display: Display, gap: Double,
         save: @escaping Save, onClose: @escaping () -> Void) {
        self.layout = layout
        self.save = save
        self.onClose = onClose
        displayID = display.id
        canvas = EditorCanvas(editor: LayoutEditor(zones: layout.zones), gap: gap)
        window = EditorPanel(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()

        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = canvas

        nameField.stringValue = layout.name
        nameField.placeholderString = "Layout name"
        addToolbar(isNew: isNew)
        canvas.onChange = { [weak self] in self?.updateButtons() }
        updateButtons()
        place(on: display)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    /// Keeps the editor and its unsaved changes when displays change, moving it if its display is gone.
    func screensChanged() {
        let displays = Screens.current()
        guard let display = displays.first(where: { $0.id == displayID }) ?? displays.first else { return }
        displayID = display.id
        place(on: display)
    }

    private func place(on display: Display) {
        window.setFrame(display.frame.flipped(primaryHeight: Screens.primaryHeight), display: true)
        canvas.visible = display.visible.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    }

    private func addToolbar(isNew: Bool) {
        let help = NSTextField(labelWithString:
            "Click to split (hold Shift for a horizontal split)  ·  Drag a border to resize  ·  Drag across zones to merge")
        help.textColor = .secondaryLabelColor
        help.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        configure(undoButton, "Undo", #selector(undo))
        configure(redoButton, "Redo", #selector(redo))
        let cancelButton = configure(NSButton(), "Cancel", #selector(cancel))
        cancelButton.keyEquivalent = "\u{1b}"
        let saveButton = configure(NSButton(), "Save", #selector(saveLayout))
        saveButton.keyEquivalent = "\r"
        nameField.widthAnchor.constraint(equalToConstant: 200).isActive = true

        var controls: [NSView] = [nameField, undoButton, redoButton, cancelButton]
        if !isNew { controls.append(configure(NSButton(), "Save as New", #selector(saveAsNew))) }
        controls.append(saveButton)
        let row = NSStackView(views: controls)
        row.spacing = 8
        let stack = NSStackView(views: [help, row])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let bar = ToolbarView()
        bar.material = .popover
        bar.state = .active
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 12
        bar.layer?.masksToBounds = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(stack)
        canvas.addSubview(bar)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bar.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            bar.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            bar.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -110), // clear of the Dock
        ])
    }

    @discardableResult
    private func configure(_ button: NSButton, _ title: String, _ action: Selector) -> NSButton {
        button.title = title
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        return button
    }

    private func updateButtons() {
        undoButton.isEnabled = canvas.editor.canUndo
        redoButton.isEnabled = canvas.editor.canRedo
    }

    @objc private func undo() { canvas.undo(nil) }
    @objc private func redo() { canvas.redo(nil) }
    @objc private func saveLayout() { finish(asNew: false) }
    @objc private func saveAsNew() { finish(asNew: true) }

    private func finish(asNew: Bool) {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let edited = Layout(id: layout.id, name: name.isEmpty ? "Untitled" : name, zones: canvas.editor.zones)
        if let message = save(edited, asNew) {
            // Stay open so the work is not lost
            let alert = NSAlert()
            alert.messageText = "The layout could not be saved"
            alert.informativeText = message
            alert.beginSheetModal(for: window)
            return
        }
        close()
    }

    @objc private func cancel() {
        guard canvas.editor.hasChanges || nameField.stringValue != layout.name else { return close() }
        let alert = NSAlert()
        alert.messageText = "Discard your changes?"
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Keep Editing")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.close() }
        }
    }

    private func close() {
        window.orderOut(nil)
        onClose()
    }
}

/// Borderless windows refuse keyboard input unless they say otherwise
private final class EditorPanel: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Swallows clicks between the controls so they do not split the zone behind the toolbar
private final class ToolbarView: NSVisualEffectView {
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
}

private final class EditorCanvas: NSView, NSMenuItemValidation {
    private enum Gesture {
        case divider(LayoutEditor.Divider)
        case zone(Int, start: CGPoint)
        case merge(from: Int, selection: Set<Int>)
    }

    private(set) var editor: LayoutEditor
    var onChange: () -> Void = {}
    /// Usable area of the display, in this view's coordinates
    var visible: CGRect = .zero { didSet { refresh() } }
    private let gap: Double
    private var gesture: Gesture?
    private var hover: LayoutEditor.Target?

    init(editor: LayoutEditor, gap: Double) {
        self.editor = editor
        self.gap = gap
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true } // top-left origin, like ZoneCore
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Input

    private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private func fraction(_ p: CGPoint) -> CGPoint { Geometry.fraction(of: p, in: visible, gap: gap) }
    private func tolerance(_ points: CGFloat) -> CGSize {
        CGSize(width: points / max(visible.width, 1), height: points / max(visible.height, 1))
    }

    private func target(at p: CGPoint, _ modifiers: NSEvent.ModifierFlags) -> LayoutEditor.Target? {
        editor.target(at: fraction(p), splitting: modifiers.contains(.shift) ? .y : .x,
                      grab: tolerance(max(6, CGFloat(gap) / 2 + 2)), snap: tolerance(8))
    }

    private func updateHover(at p: CGPoint, _ modifiers: NSEvent.ModifierFlags) {
        // Over the toolbar, there is nothing to split
        let onCanvas = superview.map { hitTest(convert(p, to: $0)) === self } ?? true
        hover = onCanvas ? target(at: p, modifiers) : nil
        if case .divider(let d)? = hover {
            (d.axis == .x ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
        } else {
            NSCursor.arrow.set()
        }
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { updateHover(at: location(event), event.modifierFlags) }
    override func mouseExited(with event: NSEvent) {
        hover = nil
        needsDisplay = true
    }
    override func flagsChanged(with event: NSEvent) {
        guard gesture == nil, let window else { return }
        updateHover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil), event.modifierFlags)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self) // ends editing of the name
        let p = location(event)
        if case .divider(let d)? = target(at: p, event.modifierFlags) {
            gesture = .divider(d)
        } else if let zone = editor.zone(at: fraction(p)) {
            gesture = .zone(zone, start: p)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = location(event)
        switch gesture {
        case .divider(let d):
            let f = fraction(p)
            editor.drag(d, to: Double(d.axis == .x ? f.x : f.y), snap: tolerance(8))
        case .zone(let zone, let start):
            // Small movements during a click still count as a click
            guard hypot(p.x - start.x, p.y - start.y) > 5 else { return }
            gesture = .merge(from: zone, selection: [zone])
        case .merge(let from, _):
            guard let zone = editor.zone(at: fraction(p)) else { return }
            gesture = .merge(from: from, selection: editor.mergeSelection(from: from, to: zone))
        case nil:
            return
        }
        hover = nil
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let p = location(event)
        switch gesture {
        case .divider:
            editor.endDrag()
        case .zone(_, let start):
            if case .split(let zone, let axis, let position)? = target(at: start, event.modifierFlags) {
                editor.split(zone: zone, axis: axis, at: position)
            }
        case .merge(_, let selection):
            editor.merge(selection)
        case nil:
            return
        }
        gesture = nil
        refresh()
        updateHover(at: p, event.modifierFlags)
    }

    // Reached from the Edit menu (Command-Z and Shift-Command-Z) and from the toolbar.
    // Ignored in the middle of a drag, because zone numbers would no longer match.
    @objc func undo(_ sender: Any?) {
        guard gesture == nil else { return }
        editor.undo()
        refresh()
    }
    @objc func redo(_ sender: Any?) {
        guard gesture == nil else { return }
        editor.redo()
        refresh()
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): return editor.canUndo
        case #selector(redo(_:)): return editor.canRedo
        default: return true
        }
    }

    private func refresh() {
        hover = nil
        needsDisplay = true
        onChange()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        // Fully transparent areas would let clicks through to the windows below
        NSColor.black.withAlphaComponent(0.45).setFill()
        bounds.fill()

        var selected: Set<Int> = []
        if case .merge(_, let selection)? = gesture { selected = selection }
        let layout = Layout(id: "", name: "", zones: editor.zones)
        let rects = Geometry.rects(for: layout, in: visible, gap: gap)
        for (i, rect) in rects.enumerated() {
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
            path.lineWidth = 2
            NSColor.controlAccentColor.withAlphaComponent(selected.contains(i) ? 0.65 : 0.25).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.8).setStroke()
            path.stroke()
            drawSize(of: rect)
        }

        guard gesture == nil, let hover else { return }
        let area = visible.insetBy(dx: CGFloat(gap) / 2, dy: CGFloat(gap) / 2)
        switch hover {
        case .divider(let d):
            NSColor.controlAccentColor.setFill()
            line(d.axis, at: d.position, from: d.start, to: d.end, in: area).fill()
        case .split(let i, let axis, let position):
            guard editor.zones.indices.contains(i) else { return }
            let z = editor.zones[i]
            NSColor.white.withAlphaComponent(0.9).setFill()
            let (start, end) = axis == .x ? (z.y, z.y + z.height) : (z.x, z.x + z.width)
            line(axis, at: position, from: start, to: end, in: area).fill()
        }
    }

    private func line(_ axis: Axis, at p: Double, from start: Double, to end: Double, in area: CGRect) -> CGRect {
        let thickness: CGFloat = 4
        if axis == .x {
            return CGRect(x: area.minX + area.width * CGFloat(p) - thickness / 2,
                          y: area.minY + area.height * CGFloat(start),
                          width: thickness, height: area.height * CGFloat(end - start))
        }
        return CGRect(x: area.minX + area.width * CGFloat(start),
                      y: area.minY + area.height * CGFloat(p) - thickness / 2,
                      width: area.width * CGFloat(end - start), height: thickness)
    }

    private func drawSize(of rect: CGRect) {
        let text = NSAttributedString(string: "\(Int(rect.width)) × \(Int(rect.height))", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let size = text.size()
        guard size.width < rect.width, size.height < rect.height else { return }
        text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }
}

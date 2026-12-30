# Masume

FancyZones-style window snapping for macOS 13 and later.

> **Status:** early development. The app builds and starts in CI, but has not yet been tried on a real Mac.

## Build and run

Requires Xcode 15 or later, or the equivalent Command Line Tools.

```bash
./scripts/bundle.sh && open dist/Masume.app
```

On first launch, allow Masume under System Settings → Privacy & Security → Accessibility.
You don't need to restart it. Quit MacsyZones, Rectangle and similar apps first so they don't conflict.

If you rebuild without a signing certificate, the permission can stop working even though it still looks enabled.
In that case, reset it and allow Masume again:

```bash
tccutil reset Accessibility dev.masume.app
```

## Usage

| Action | Result |
|---|---|
| Hold Shift while dragging | Shows the zones and snaps the window where you drop it |
| Drop near a border between zones | Merges the neighboring zones |
| Hold Shift + Control while dragging | Selects the zones from where you pressed Control to the current one |
| Control + Option + arrow keys | Moves the window to the next zone, or to the next display at the edge |

Choose a layout for each display from the menu bar icon.

## Layout editor

From the menu bar icon, open the submenu for a display and choose "Edit …" or "New Layout…".

| Action | Result |
|---|---|
| Click a zone | Splits it at the line shown. Hold Shift for a horizontal split |
| Drag a border | Resizes the zones on both sides |
| Drag from one zone to another | Merges them, along with any zones needed to form a rectangle |
| Command + Z / Shift + Command + Z | Undo / redo |
| Return / Esc | Save / cancel |

Splits and borders snap to halves, thirds, quarters and the edges of other zones.
Saving assigns the layout to that display. Editing changes the layout on every display that uses it; choose "Save as New" to keep the original.

## Editing layouts as JSON

Choose "Open Config File" from the menu, add your layout to `layouts`, then choose "Reload Config".
Values are fractions (0 to 1) of the usable screen area, measured from the top left.

```json
{ "id": "wide", "name": "7:3", "zones": [
  { "x": 0,   "y": 0, "width": 0.7, "height": 1 },
  { "x": 0.7, "y": 0, "width": 0.3, "height": 1 }
] }
```

## Troubleshooting

```bash
log stream --level info --predicate 'subsystem == "dev.masume.app"'
```

## Project structure

- `Sources/ZoneCore`: decision logic. Independent of the OS and testable with `swift test`
- `Sources/Masume`: the part that calls macOS APIs

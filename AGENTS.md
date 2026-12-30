# Masume

An app that brings the features of FancyZones (Windows PowerToys) to macOS.
It exists because MacsyZones was not stable enough. **Reliable placement matters more than the number of features.**

The bug to avoid above all: after a snap, the window reaches the zone's size and then its position drifts (seen in MacsyZones).

Write code comments, UI text and docs in English.

PR titles use Conventional Commits, such as `fix: correct position drift`. Read [.agents/pull-requests.md](.agents/pull-requests.md) before opening or editing a PR.

## Commands

- Test: `swift test` (needs Xcode on macOS)
- Build the app: `./scripts/bundle.sh` (macOS only; creates `dist/Masume.app`)
- Logs: `log stream --level info --predicate 'subsystem == "dev.masume.app"'`

On Linux, Package.swift leaves out the app and builds only ZoneCore. To check with Docker:

    docker run --rm -v "$PWD":/w -w /w swift:6.0 swift test --scratch-path /tmp/b
    docker run --rm -v "$PWD":/w -w /w swift:6.0 sh -c 'swiftc -frontend -parse Sources/Masume/*.swift'

The second command checks syntax only and does not find type errors. CI compiles the app on macOS. Checking how it behaves requires a real Mac.

## Structure

- `Sources/ZoneCore`: decision logic, independent of the OS. Put anything that makes a decision here, and test it
- `Sources/Masume`: a thin layer that calls macOS APIs (AppKit / Accessibility / Carbon)

All coordinates use a top-left origin, like AX and CG. Convert to and from Cocoa coordinates only at the boundary, in `Screens` and `Overlay`.

## Design decisions to keep

- **Always send the position last** (size, then position), because resizing moves the window in some apps. When only the position is off, do not resend the size
- **Keep watching after placement** (`Settler`). A placement is done only after matching for about 0.3 s in a row. Correct any drift, and give up after about 1.5 s
- **Stop correcting when a new operation starts** (`WindowMover.supersede`). Never fight the user
- **Do not rely on mouseUp events**. Only mouseDown comes from an event; after that, check the actual state at 60 Hz (`DragMonitor`)
- **Make AX calls only on the dedicated queue**, so an unresponsive app cannot stall the main thread
- During a drag, read the position from `CGWindowList`. It does not talk to the target app, so it never waits for it
- Do not cache screen information. Remember layout assignments by display UUID
- Do not use private APIs
- Never silently overwrite a broken config file. Change the config only through `ConfigStore.update`, which rereads the file first so edits made by hand survive
- **Layout edits keep the zones tiled**, with no gaps or overlaps (`LayoutEditor`). Nearly touching edges are lined up once, when editing starts. Do not compare edges with a loose tolerance after that: small errors build up

MacsyZones (`resizeAndMoveWindow` in `Macsy.swift`, as of 2d5ce44) sends position, then size, up to 10 times.
It does not check the final position and does not cancel scheduled retries. We suspect this causes the drift, but have not verified it on a Mac.
Reading its code for reference is fine. None of it has been copied.

## Current status

- CI (`.github/workflows/ci.yml`) runs all 34 ZoneCore tests on macOS, builds the app and checks that it starts
- **Nobody has used the app on a real Mac yet.** Snapping, hot keys and the layout editor are unverified, because CI has no Accessibility permission
- "Masume" and the bundle ID `dev.masume.app` are provisional. Changing the bundle ID means granting the Accessibility permission again

## Next steps

1. Try snapping and hot keys on a Mac
2. Check for position drift with the apps that drifted under MacsyZones
3. Try the layout editor on a Mac: splitting, resizing, merging, undo, saving, and unplugging a display while editing

Update these last two sections whenever things change.

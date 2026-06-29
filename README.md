# Arrange Displays

A macOS menu-bar widget that lets you rearrange your displays without opening
System Settings every time. Click the menu-bar icon, drag the display tiles
(just like the native *Arrange Displays* panel), and your real displays
reposition instantly.

## Why

The native panel lives several clicks deep in System Settings. If you move your
screens around a lot, this puts the exact same drag-to-arrange canvas one click
away in the menu bar.

## Features

- Drag-to-arrange canvas that mirrors the native panel, with edge **snapping**.
- **Double-click** a display to make it the main display (moves the menu bar).
- Changes apply **instantly** via CoreGraphics — no Settings round-trip.
- Live refresh when displays are connected or disconnected.
- Runs as a background menu-bar agent (no Dock icon).
- No accessibility / screen-recording permissions required.

## Build & run

```sh
./build.sh            # builds ArrangeDisplays.app (release)
open ArrangeDisplays.app
```

For console logs while developing:

```sh
swift run             # runs the agent in the foreground
```

## Launch at login

Drag `ArrangeDisplays.app` into **System Settings → General → Login Items**, or
keep it in `/Applications`.

## How it works

| Concern            | API |
|--------------------|-----|
| Enumerate displays | `CGGetActiveDisplayList`, `CGDisplayBounds`, `CGMainDisplayID` |
| Names              | `NSScreen.localizedName` (matched by `NSScreenNumber`) |
| Reposition / set main | `CGBeginDisplayConfiguration` → `CGConfigureDisplayOrigin` → `CGCompleteDisplayConfiguration(.permanently)` |
| Live updates       | `CGDisplayRegisterReconfigurationCallback` |

All geometry is kept in the global display "points" coordinate space (origin
top-left, y down) so it maps 1:1 to what `CGConfigureDisplayOrigin` expects. On
commit, the layout is translated so the chosen main display sits at `(0,0)`; the
WindowServer then snaps everything edge-to-edge.

## Notes

- With a single display connected there's nothing to arrange — the value shows
  up with 2+ displays.
- `.permanently` persists the arrangement across reboots, same as the native UI.

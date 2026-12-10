# Building Window Raft

You need macOS 26 or later on Apple silicon, and the Xcode Command Line Tools. Xcode itself is not needed. To install the tools, open Terminal (it's in Applications ▸ Utilities) and run:

```bash
xcode-select --install
```

## The app

From the folder you downloaded or cloned Window Raft into:

```bash
scripts/build-app.sh
```

This builds `build/Window Raft.app`, ad-hoc signed, with its icon. Open it from Finder; it appears in the menu bar, not the Dock. Because the build is not notarized by Apple, macOS may ask you to confirm the first time you open it.

## The selftest

```bash
swift build -c release
```

```bash
.build/release/WindowRaft --selftest
```

The selftest checks the floating picture's layout (corners, sizes, shapes, margins, shadows, and capture size), the remembered options, updates, the menu's Stop Floating item, and the pointer watching, without showing or capturing anything on screen. CI runs it on every pull request.

## The icon

The icon is drawn in code. To see the options side by side (`build/icon/sheet.png`):

```bash
swift scripts/make-icon.swift build/icon sheet
```

To redraw the chosen icon and the README's logo:

```bash
swift scripts/make-icon.swift build/icon app
```

```bash
iconutil -c icns build/icon/AppIcon.iconset -o Resources/AppIcon.icns
```

```bash
sips -z 512 512 build/icon/logo.png --out docs/images/logo.png
```

The menu bar icon is the small picture and its ripples from the same drawing, without the window (`menubob`), as a template image that macOS colors for light and dark menu bars:

```bash
swift scripts/make-icon.swift build/icon menu menubob
```

A number after `menubob` caps its width in points (for example `menu menubob 28`), for a narrower icon.

```bash
cp build/icon/MenuIcon.png build/icon/MenuIcon@2x.png Resources/
```

## Layout

- `Sources/WindowRaft/main.swift`: the menu bar item, its menu, and the glue between the picture and the capture.
- `Sources/WindowRaft/Capture.swift`: macOS's window picker and the live capture of the chosen window (ScreenCaptureKit).
- `Sources/WindowRaft/PiPPanel.swift`: the floating window, its shape, shadows, and hairline, and dragging.
- `Sources/WindowRaft/Layout.swift`: where the picture goes and how big it is.
- `Sources/WindowRaft/Settings.swift`: the remembered options.
- `Sources/WindowRaft/Selftest.swift`: `--selftest`.
- `Info.plist`: the app's bundle information; its version is `VERSION`'s.

<p align="center">
  <img src="docs/icon.png" width="128" alt="WheelScroll icon">
</p>

<h1 align="center">WheelScroll</h1>

<p align="center">
  Windows-style autoscroll for macOS.<br>
  Press the wheel, move the mouse, and the page glides.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift, AppKit and SwiftUI">
</p>

---

## Use it

| Do this | What happens |
| --- | --- |
| Click the wheel, then move | Scrolls until you click again |
| Hold the wheel and move | Scrolls until you let go |
| Move farther from where you pressed | Scrolls faster |
| Click the wheel on a link or tab | Normal middle click |
| Press <kbd>Esc</kbd> | Stops |

## Features

- **Feels like Chrome on Windows.** It uses the same speed curve and updates in step with your display.
- **Adjustable.** Set the speed, direction, still area, and how scrolling starts.
- **A marker that follows the mouse.** You can also pin it in place or hide it.
- **Per-app off switch.** The wheel button works normally in the apps you choose.
- **Private.** No logging, no network access.

## Install

You need Xcode or its command line tools.

```bash
git clone https://github.com/farukkandemir/wheelscroll.git
cd wheelscroll
./build.sh --install
```

When macOS asks, allow WheelScroll in **System Settings → Privacy & Security → Accessibility**. It needs this permission to see the wheel button and scroll for you.

Without an Apple Development certificate, the build still works, but macOS may ask for the permission again after each rebuild.

## Develop

`./build.sh` runs the tests and builds the app without installing it.

| Path | What it holds |
| --- | --- |
| `Sources/Core.swift` | Speed curve and press rules, covered by `Tests/` |
| `Sources/main.swift` | Mouse events, scrolling, and the menu |
| `Sources/Indicator.swift` | The marker |
| `Sources/Settings*.swift` | Options and their window |
| `Sources/Glyph.swift`, `Icon/` | Menu bar and app icons |

[The spec](docs/spec.md) explains the behavior and where the numbers come from.

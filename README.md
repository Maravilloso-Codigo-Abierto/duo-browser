# Duo Browser

A native macOS web browser built with Swift, SwiftUI, and `WKWebView`.
It shows a Desktop view and a Mobile view side by side in one window.

## Requirements

- macOS 14 or later
- Xcode 15 or later

## How to Run

### Open the Swift package in Xcode

1. Open Xcode.
2. Choose **File > Open**.
3. Select the folder that contains `Package.swift`.
4. Press **Run** (or `Cmd + R`).

The app opens one window with the Desktop pane on the left and the Mobile pane on the right.

### Build from the terminal

```sh
swift build
.build/debug/DuoBrowser
```

### Build the .app bundle

```sh
./Scripts/build-app.sh
open dist/DuoBrowser.app
```

The bundle uses `Resources/AppIcon.icns` through `CFBundleIconFile`.

## Run the UI Checks

```sh
swift test
```

The checks use real `WKWebView` views and a local test server. They cover tabs, sync navigation, scroll sync, and session restore.

## Notes

- No third-party packages are used.
- Use the toolbar to navigate, change the mobile device preset, toggle the mobile pane, sync navigation, sync scrolling, and use separate sessions.

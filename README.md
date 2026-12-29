# Duo Browser

A native macOS web browser built with Swift, SwiftUI, and `WKWebView`.
It shows a Desktop view and a Mobile view side by side in one window.

## Requirements

- macOS 14 or later
- Xcode 15 or later

## How to Run

### Option A: Open the Swift package in Xcode (recommended)

1. Open Xcode.
2. Choose **File > Open**.
3. Select the folder that contains `Package.swift`.
4. Press **Run** (or `Cmd + R`).

### Option B: Create a new Xcode app project

1. Open Xcode.
2. Choose **File > New > Project**.
3. Pick **macOS > App**, then set the interface to **SwiftUI** and the language to **Swift**.
4. Name the project `DuoBrowser` and save it.
5. Delete the default `ContentView.swift` and app file that Xcode created.
6. Drag these files into the project navigator:
   - `App.swift`
   - `ContentView.swift`
   - `DualWebViewStore.swift`
   - `WebViewWrapper.swift`
7. Make sure each file is added to the app target.
8. Press **Run** (or `Cmd + R`).

The app opens one window with the Desktop pane on the left and the Mobile pane on the right.

### Build from the terminal

```sh
swift build
.build/debug/DuoBrowser
```

## Notes

- No third-party packages are used.
- Use the toolbar to navigate, change the mobile device preset, toggle the mobile pane, sync navigation, sync scrolling, and use separate sessions.
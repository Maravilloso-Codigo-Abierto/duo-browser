# Duo Browser

![Duo Browser](Resources/screenshot.png)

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
The version comes from the latest git tag (for example `v1.2.0` gives version `1.2.0`).
You can also set it with `APP_VERSION=1.2.0 BUILD_NUMBER=5 ./Scripts/build-app.sh`.

### Make a DMG and zip

```sh
./Scripts/package-app.sh
```

This writes `dist/DuoBrowser-<version>.zip` and `dist/DuoBrowser-<version>.dmg`.

### Install the app

Open the DMG, then drag `DuoBrowser.app` into `Applications`.
You can also install from the terminal:

```sh
./Scripts/install.sh
```

The script copies the app into `/Applications`.
Use `DEST_DIR=~/Applications ./Scripts/install.sh` to install for one user only.
The app is signed with a local (ad-hoc) signature and is not notarized.
If macOS blocks the first launch, right-click `DuoBrowser.app` and choose **Open**.

## Software Updates

Duo Browser checks GitHub Releases for a new version once a day.
Choose **Check for Updates…** in the Options menu to check now.
On a new version, choose **Install and Relaunch**.
The app downloads the release zip, replaces itself, and opens again.
If the app is in a folder that you cannot write to, the update fails and shows a message.

## Releases and Versioning

GitHub Actions runs the tests and builds `DuoBrowser.app` on every push and pull request.
To make a release, push a tag that starts with `v`:

```sh
git tag v1.0.0
git push origin v1.0.0
```

The workflow sets the app version from the tag and attaches `DuoBrowser-<version>.dmg` (to install) and `DuoBrowser-<version>.zip` (to update) to a GitHub release.

## Run the UI Checks

```sh
swift test
```

The checks use real `WKWebView` views and a local test server. They cover tabs, sync navigation, scroll sync, and session restore.

## Notes

- No third-party packages are used.
- Use the toolbar to navigate, change the mobile device preset, toggle the mobile pane, sync navigation, sync scrolling, and use separate sessions.

## License

Duo Browser is licensed under the GNU General Public License v3.0. See [LICENSE](LICENSE).

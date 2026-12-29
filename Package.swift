// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DuoBrowser",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DuoBrowser",
            path: ".",
            sources: [
                "App.swift",
                "ContentView.swift",
                "DualWebViewStore.swift",
                "WebViewWrapper.swift"
            ]
        )
    ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DuoBrowser",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DuoBrowser",
            path: ".",
            exclude: [
                "README.md",
                "AGENTS.md",
                "LICENSE",
                ".github",
                ".cloud-attachments",
                "Scripts",
                "dist",
                "Tests"
            ],
            sources: [
                "App.swift",
                "ContentView.swift",
                "DualWebViewStore.swift",
                "WebViewWrapper.swift",
                "UpdateChecker.swift"
            ],
            resources: [
                .copy("Resources/AppIcon.png"),
                .copy("Resources/AppIcon.icns")
            ]
        ),
        .testTarget(
            name: "DuoBrowserTests",
            dependencies: ["DuoBrowser"],
            path: "Tests/DuoBrowserTests"
        )
    ]
)

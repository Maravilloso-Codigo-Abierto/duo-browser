import SwiftUI
import AppKit
import ObjectiveC

/// Shared tab-bar frame in window (AppKit) coordinates; consulted by the
/// swizzled `mouseDownCanMoveWindow` / `performWindowDragWithEvent:` and the
/// title-bar hit test.
var tabBarFrameWindow: CGRect = .zero
var tabBarInteractiveFrameWindow: CGRect = .zero

extension NSWindow {
    @objc dynamic func _duoPerformWindowDrag(with event: NSEvent) {
        if tabBarFrameWindow.contains(event.locationInWindow) {
            return
        }
        self._duoPerformWindowDrag(with: event)
    }
}

extension NSView {
    @objc dynamic var _duoMouseDownCanMoveWindow: Bool {
        if let window = self.window {
            let mouseInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            if tabBarFrameWindow.contains(mouseInWindow) || tabBarInteractiveFrameWindow.contains(mouseInWindow) {
                return false
            }
        }
        return self._duoMouseDownCanMoveWindow
    }

    @objc dynamic func _duoHitTest(_ point: NSPoint) -> NSView? {
        if NSStringFromClass(type(of: self)) == "NSTitlebarView" {
            if let window = self.window {
                let inWindow = self.convert(point, to: nil)
                if tabBarInteractiveFrameWindow.contains(inWindow) {
                    return nil
                }
            }
        }
        return self._duoHitTest(point)
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        var hostingClass: AnyClass? = nil
        for name in ["SwiftUI.NSHostingView", "SwiftUI.NSHostingFlippedView"] {
            if let c = NSClassFromString(name) { hostingClass = c; break }
        }
        if hostingClass == nil, let cv = NSApp.windows.first?.contentView {
            hostingClass = type(of: cv)
        }
        if let hostingClass = hostingClass {
            let original = #selector(getter: NSView.mouseDownCanMoveWindow)
            let swizzled = #selector(getter: NSView._duoMouseDownCanMoveWindow)
            if let originalMethod = class_getInstanceMethod(hostingClass, original),
               let swizzledMethod = class_getInstanceMethod(hostingClass, swizzled) {
                method_exchangeImplementations(originalMethod, swizzledMethod)
            }
        }

        let pwOriginal = NSSelectorFromString("performWindowDragWithEvent:")
        let pwSwizzled = #selector(NSWindow._duoPerformWindowDrag(with:))
        if let m1 = class_getInstanceMethod(NSWindow.self, pwOriginal),
           let m2 = class_getInstanceMethod(NSWindow.self, pwSwizzled) {
            method_exchangeImplementations(m1, m2)
        }

        if let titlebarClass = NSClassFromString("NSTitlebarView") {
            let htOriginal = #selector(NSView.hitTest(_:))
            let htSwizzled = #selector(NSView._duoHitTest(_:))
            if let m1 = class_getInstanceMethod(titlebarClass, htOriginal),
               let m2 = class_getInstanceMethod(titlebarClass, htSwizzled) {
                method_exchangeImplementations(m1, m2)
            }
            let mdOriginal = #selector(getter: NSView.mouseDownCanMoveWindow)
            let mdSwizzled = #selector(getter: NSView._duoMouseDownCanMoveWindow)
            if let m1 = class_getInstanceMethod(titlebarClass, mdOriginal),
               let m2 = class_getInstanceMethod(titlebarClass, mdSwizzled) {
                method_exchangeImplementations(m1, m2)
            }
        }

        for window in NSApplication.shared.windows {
            window.isMovableByWindowBackground = false
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowBecameKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        (notification.object as? NSWindow)?.isMovableByWindowBackground = false
    }
}

@main
struct DuoBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = icon
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1200, height: 800)
        .windowStyle(.hiddenTitleBar)
    }
}

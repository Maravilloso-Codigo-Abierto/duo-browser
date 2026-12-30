import XCTest
import WebKit
@testable import DuoBrowser

final class DuoBrowserUITests: XCTestCase {
    private var server: LocalHTTPServer!

    private let savedKeys = ["duoSavedTabs", "duoSavedSelectedTab", "duoSavedSettings"]

    override func setUpWithError() throws {
        server = try LocalHTTPServer()
        clearSavedState()
    }

    override func tearDown() {
        clearSavedState()
        server?.stop()
        server = nil
    }

    // MARK: - Tabs

    func testTabsStayIndependentAndSwitch() {
        let store = makeStore(startingAt: "/index")
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))
        XCTAssertEqual(store.tabs.count, 1)
        let firstTabID = store.selectedTabID
        let firstDesktop = store.desktopWebView

        store.addTab()
        XCTAssertEqual(store.tabs.count, 2)
        XCTAssertNotEqual(store.selectedTabID, firstTabID)
        XCTAssertEqual(store.urlText, "")
        XCTAssertNil(store.desktopWebView.url)

        store.urlText = server.url("/page2")
        store.loadAddressBar()
        XCTAssertTrue(waitForPaths(store, desktop: "/page2", mobile: "/page2"))

        store.selectTab(firstTabID)
        XCTAssertTrue(store.desktopWebView === firstDesktop)
        XCTAssertEqual(path(store.desktopWebView), "/index")
        XCTAssertEqual(store.urlText, server.url("/index"))

        let secondTabID = store.tabs.first(where: { $0.id != firstTabID })?.id
        XCTAssertNotNil(secondTabID)
        if let secondTabID = secondTabID {
            store.closeTab(secondTabID)
        }
        XCTAssertEqual(store.tabs.count, 1)
        XCTAssertEqual(store.selectedTabID, firstTabID)
    }

    // MARK: - Tab order

    func testTabsCanBeReordered() {
        let store = makeStore(startingAt: "/index")
        let firstID = store.selectedTabID
        store.addTab()
        let secondID = store.selectedTabID
        store.urlText = server.url("/page2")
        store.loadAddressBar()
        XCTAssertTrue(waitForPaths(store, desktop: "/page2", mobile: "/page2"))

        XCTAssertEqual(store.tabs.map(\.id), [firstID, secondID])

        store.moveTab(from: IndexSet(integer: 1), to: 0)
        XCTAssertEqual(store.tabs.map(\.id), [secondID, firstID])

        store.moveTab(from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(store.tabs.map(\.id), [firstID, secondID])
    }

    // MARK: - Sync navigation

    func testSyncNavigationFromDesktopAndMobile() {
        let store = makeStore(startingAt: "/index")
        store.syncNavigation = true
        store.syncScroll = false
        store.syncAll = false
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))

        click(store.desktopWebView, selector: "#next")
        XCTAssertTrue(waitForPaths(store, desktop: "/page2", mobile: "/page2"))

        click(store.mobileWebView, selector: "#home")
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))
    }

    func testSyncAllEnablesNavigationAndScrollSync() {
        let store = makeStore(startingAt: "/index")
        store.syncAll = true
        store.applySyncAll()
        XCTAssertTrue(store.syncNavigation)
        XCTAssertTrue(store.syncScroll)
        XCTAssertFalse(store.separateSessions)
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))

        click(store.desktopWebView, selector: "#next")
        XCTAssertTrue(waitForPaths(store, desktop: "/page2", mobile: "/page2"))
    }

    // MARK: - Scroll sync

    func testScrollSyncMovesOtherPane() {
        let store = makeStore(startingAt: "/scroll")
        store.syncScroll = true
        XCTAssertTrue(waitForPaths(store, desktop: "/scroll", mobile: "/scroll"))
        XCTAssertTrue(waitUntil {
            self.evalNumber(store.desktopWebView, "document.documentElement.scrollHeight - window.innerHeight") ?? 0 > 500
        })

        XCTAssertEqual(evalNumber(store.desktopWebView, "window.__duoScrollInstalled ? 1 : 0"), 1, "Scroll script missing on desktop")
        XCTAssertEqual(evalNumber(store.mobileWebView, "typeof window.__duoApplyScroll === 'function' ? 1 : 0"), 1, "Scroll apply function missing on mobile")
        _ = evalNumber(store.desktopWebView, "window.scrollTo(0, 1500); window.scrollY")

        let synced = waitUntil(timeout: 5) {
            (self.evalNumber(store.mobileWebView, "window.scrollY") ?? 0) > 0
        }
        XCTAssertTrue(synced, "Mobile pane did not scroll after desktop scrolled")

        let desktopMax = evalNumber(store.desktopWebView, "document.documentElement.scrollHeight - window.innerHeight") ?? 1
        let mobileMax = evalNumber(store.mobileWebView, "document.documentElement.scrollHeight - window.innerHeight") ?? 1
        let desktopY = evalNumber(store.desktopWebView, "window.scrollY") ?? 0
        let mobileY = evalNumber(store.mobileWebView, "window.scrollY") ?? 0

        XCTAssertGreaterThan(desktopY, 0)
        XCTAssertGreaterThan(mobileY, 0)
        XCTAssertEqual(desktopY / desktopMax, mobileY / mobileMax, accuracy: 0.03)
    }

    // MARK: - Session restore

    func testSessionRestoreReopensTabsAndSettings() {
        let store = makeStore(startingAt: "/index")
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))

        store.addTab()
        store.urlText = server.url("/page2")
        store.loadAddressBar()
        XCTAssertTrue(waitForPaths(store, desktop: "/page2", mobile: "/page2"))

        store.devicePreset = .iPhoneSE
        store.showDeviceFrame = true
        store.swapPanes = false
        store.syncAll = true
        store.applySyncAll()
        store.saveNow()

        let selectedIndex = store.tabs.firstIndex(where: { $0.id == store.selectedTabID }) ?? 0
        let savedPaths = store.tabs.map { path($0.desktopWebView) ?? $0.urlString }
        XCTAssertEqual(savedPaths, ["/index", "/page2"])

        let restored = DualWebViewStore()
        XCTAssertEqual(restored.tabs.count, 2)
        XCTAssertEqual(restored.tabs.map { path($0.desktopWebView) ?? $0.urlString }, savedPaths)
        let restoredIndex = restored.tabs.firstIndex(where: { $0.id == restored.selectedTabID })
        XCTAssertEqual(restoredIndex, selectedIndex)
        XCTAssertEqual(restored.devicePreset, .iPhoneSE)
        XCTAssertTrue(restored.showDeviceFrame)
        XCTAssertFalse(restored.swapPanes)
        XCTAssertTrue(restored.syncAll)
        XCTAssertTrue(restored.syncNavigation)
        XCTAssertTrue(restored.syncScroll)
        XCTAssertFalse(restored.separateSessions)
        XCTAssertTrue(waitForPaths(restored, desktop: "/page2", mobile: "/page2"))
    }

    // MARK: - Loading state

    func testLoadingStateShowsWhileLoadingAndClearsOnFinish() {
        let store = makeStore(startingAt: "/index")
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))
        XCTAssertFalse(store.isActiveTabLoading)

        store.urlText = server.url("/slow")
        store.loadAddressBar()

        XCTAssertTrue(waitUntil(timeout: 2) { store.isActiveTabLoading }, "Store did not report loading during page load")

        XCTAssertTrue(waitForPaths(store, desktop: "/slow", mobile: "/slow"))
        XCTAssertTrue(waitUntil { !store.isActiveTabLoading }, "Store did not clear loading after page finished")
    }

    func testLoadingStateClearsOnFailure() {
        let store = makeStore(startingAt: "/index")
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))

        store.urlText = "http://127.0.0.1:1/"
        store.loadAddressBar()

        XCTAssertTrue(waitUntil(timeout: 5) { !store.isActiveTabLoading }, "Store did not clear loading after page failed")
        XCTAssertTrue(waitUntil(timeout: 5) { !store.desktopWebView.isLoading && !store.mobileWebView.isLoading })
        XCTAssertFalse(store.isActiveTabLoading)
    }

    func testBackgroundTabShowsLoadingWhenNotSelected() {
        let store = makeStore(startingAt: "/index")
        XCTAssertTrue(waitForPaths(store, desktop: "/index", mobile: "/index"))
        let firstTabID = store.selectedTabID

        store.addTab()
        let backgroundTabID = store.selectedTabID
        XCTAssertNotEqual(backgroundTabID, firstTabID)
        store.urlText = server.url("/slow")
        store.loadAddressBar()

        store.selectTab(firstTabID)
        XCTAssertEqual(store.selectedTabID, firstTabID)

        XCTAssertTrue(waitUntil(timeout: 2) {
            guard let tab = store.tabs.first(where: { $0.id == backgroundTabID }) else { return false }
            return store.isTabLoading(tab)
        }, "Background tab did not report loading")

        let backgroundFinished = waitUntil(timeout: 8) {
            guard let tab = store.tabs.first(where: { $0.id == backgroundTabID }) else { return false }
            return !store.isTabLoading(tab) && self.path(tab.desktopWebView) == "/slow"
        }
        XCTAssertTrue(backgroundFinished, "Background tab did not clear loading after finish")
        XCTAssertEqual(store.selectedTabID, firstTabID)
        XCTAssertFalse(store.isActiveTabLoading)
    }

    // MARK: - Helpers

    private func clearSavedState() {
        for key in savedKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func makeStore(startingAt path: String) -> DualWebViewStore {
        clearSavedState()
        let saved = [SavedTab(url: server.url(path))]
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: "duoSavedTabs")
        }
        UserDefaults.standard.set(0, forKey: "duoSavedSelectedTab")
        return DualWebViewStore()
    }

    private func path(_ webView: WKWebView) -> String? {
        guard let url = webView.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        return components.path
    }

    private func click(_ webView: WKWebView, selector: String) {
        var finished = false
        var message = ""
        webView.evaluateJavaScript("document.querySelector('\(selector)').click()") { _, error in
            if let error = error { message = "\(error)" }
            finished = true
        }
        _ = waitUntil(timeout: 2) { finished }
        if !message.isEmpty { print("CLICK ERROR \(selector): \(message)") }
    }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return condition()
    }

    private func waitForPaths(_ store: DualWebViewStore, desktop: String, mobile: String, timeout: TimeInterval = 8) -> Bool {
        let matches = {
            !store.desktopWebView.isLoading &&
            !store.mobileWebView.isLoading &&
            self.path(store.desktopWebView) == desktop &&
            self.path(store.mobileWebView) == mobile
        }
        guard waitUntil(timeout: timeout, matches) else {
            print("WAIT FAILED want d=\(desktop) m=\(mobile) got d=\(path(store.desktopWebView) ?? "nil") m=\(path(store.mobileWebView) ?? "nil") loading d=\(store.desktopWebView.isLoading) m=\(store.mobileWebView.isLoading)")
            return false
        }
        // Let didFinish callbacks run so sync marks are cleared before the next action.
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return matches()
    }

    private func evalNumber(_ webView: WKWebView, _ script: String, timeout: TimeInterval = 3) -> Double? {
        var result: Double?
        var finished = false
        webView.evaluateJavaScript(script) { value, _ in
            if let number = value as? NSNumber {
                result = number.doubleValue
            } else if let double = value as? Double {
                result = double
            }
            finished = true
        }
        _ = waitUntil(timeout: timeout) { finished }
        return result
    }
}

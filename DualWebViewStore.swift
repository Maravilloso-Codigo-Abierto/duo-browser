import SwiftUI
import WebKit
import AppKit

enum DeviceCutout {
    case dynamicIsland
    case punchHole
    case none
}

enum DevicePreset: String, CaseIterable, Identifiable {
    case iPhone17ProMax = "iPhone 17 Pro Max"
    case iPhone17Pro = "iPhone 17 Pro"
    case iPhone17 = "iPhone 17"
    case iPhoneAir = "iPhone Air"
    case iPhone16ProMax = "iPhone 16 Pro Max"
    case iPhone16Pro = "iPhone 16 Pro"
    case iPhone16Plus = "iPhone 16 Plus"
    case iPhone16 = "iPhone 16"
    case iPhone16e = "iPhone 16e"
    case iPhone15ProMax = "iPhone 15 Pro Max"
    case iPhone15Pro = "iPhone 15 Pro"
    case iPhone15 = "iPhone 15"
    case iPhoneSE = "iPhone SE"
    case pixel9ProXL = "Pixel 9 Pro XL"
    case pixel9Pro = "Pixel 9 Pro"
    case pixel9 = "Pixel 9"
    case pixel8Pro = "Pixel 8 Pro"
    case pixel8 = "Pixel 8"
    case galaxyS25Ultra = "Galaxy S25 Ultra"
    case galaxyS25 = "Galaxy S25"
    case galaxyS24 = "Galaxy S24"
    case iPadPro13 = "iPad Pro 13\""
    case iPadAir11 = "iPad Air 11\""
    case iPadMini = "iPad Mini"

    var id: String { rawValue }

    var size: CGSize {
        switch self {
        case .iPhoneSE: return CGSize(width: 375, height: 667)
        case .iPhone15, .iPhone15Pro, .iPhone16, .iPhone16e: return CGSize(width: 393, height: 852)
        case .iPhone15ProMax, .iPhone16Plus: return CGSize(width: 430, height: 932)
        case .iPhone16Pro, .iPhone17, .iPhone17Pro: return CGSize(width: 402, height: 874)
        case .iPhone16ProMax, .iPhone17ProMax: return CGSize(width: 440, height: 956)
        case .iPhoneAir: return CGSize(width: 420, height: 912)
        case .pixel8: return CGSize(width: 412, height: 915)
        case .pixel8Pro, .pixel9ProXL: return CGSize(width: 448, height: 998)
        case .pixel9: return CGSize(width: 412, height: 923)
        case .pixel9Pro: return CGSize(width: 427, height: 960)
        case .galaxyS24, .galaxyS25: return CGSize(width: 360, height: 780)
        case .galaxyS25Ultra: return CGSize(width: 384, height: 832)
        case .iPadMini: return CGSize(width: 744, height: 1133)
        case .iPadAir11: return CGSize(width: 820, height: 1180)
        case .iPadPro13: return CGSize(width: 1032, height: 1376)
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .iPhoneSE: return 20
        case .iPhone15, .iPhone15Pro, .iPhone16, .iPhone16e, .iPhone16Plus: return 46
        case .iPhone15ProMax, .iPhoneAir: return 52
        case .iPhone16Pro, .iPhone16ProMax, .iPhone17, .iPhone17Pro, .iPhone17ProMax: return 55
        case .pixel8: return 34
        case .pixel8Pro: return 36
        case .pixel9, .pixel9Pro: return 38
        case .pixel9ProXL, .galaxyS24, .galaxyS25: return 40
        case .galaxyS25Ultra: return 44
        case .iPadMini: return 22
        case .iPadAir11, .iPadPro13: return 26
        }
    }

    var bezel: CGFloat {
        switch self {
        case .iPhoneSE: return 12
        case .iPhone15, .iPhone15Pro, .iPhone15ProMax,
             .iPhone16, .iPhone16Plus, .iPhone16Pro, .iPhone16ProMax, .iPhone16e,
             .iPhone17, .iPhone17Pro, .iPhone17ProMax, .iPhoneAir:
            return 10
        case .pixel8, .pixel8Pro, .pixel9, .pixel9Pro, .pixel9ProXL,
             .galaxyS24, .galaxyS25, .galaxyS25Ultra:
            return 9
        case .iPadMini, .iPadAir11, .iPadPro13:
            return 14
        }
    }

    var cutout: DeviceCutout {
        switch self {
        case .iPhoneSE, .iPadMini, .iPadAir11, .iPadPro13:
            return .none
        case .iPhone15, .iPhone15Pro, .iPhone15ProMax,
             .iPhone16, .iPhone16Plus, .iPhone16Pro, .iPhone16ProMax, .iPhone16e,
             .iPhone17, .iPhone17Pro, .iPhone17ProMax, .iPhoneAir:
            return .dynamicIsland
        case .pixel8, .pixel8Pro, .pixel9, .pixel9Pro, .pixel9ProXL,
             .galaxyS24, .galaxyS25, .galaxyS25Ultra:
            return .punchHole
        }
    }
}

enum Pane {
    case desktop
    case mobile
}

struct BrowserTab: Identifiable {
    let id: UUID
    var desktopWebView: WKWebView
    var mobileWebView: WKWebView
    var title: String
    var urlString: String
}

struct SavedTab: Codable {
    let url: String
}

struct SavedSettings: Codable {
    var showMobile: Bool
    var syncNavigation: Bool
    var syncScroll: Bool
    var separateSessions: Bool
    var showDeviceFrame: Bool
    var swapPanes: Bool
    var devicePreset: String
    var syncAll: Bool?
}

final class DualWebViewStore: ObservableObject {
    @Published var urlText: String = ""
    @Published var syncNavigation: Bool = true
    @Published var showMobile: Bool = true
    @Published var separateSessions: Bool = false
    @Published var syncScroll: Bool = false
    @Published var devicePreset: DevicePreset = .galaxyS25
    @Published var activePane: Pane = .desktop
    @Published var swapPanes: Bool = true
    @Published var showDeviceFrame: Bool = false
    @Published var syncAll: Bool = false

    @Published var tabs: [BrowserTab] = []
    @Published var selectedTabID: UUID = UUID()
    @Published private var loadingWebViews: Set<ObjectIdentifier> = []

    var addressBarFocused: Bool = false

    private let coordinator: WebViewCoordinator
    private var saveWorkItem: DispatchWorkItem?
    private var scrollInFlight: Set<ObjectIdentifier> = []
    private var pendingScroll: [ObjectIdentifier: Double] = [:]
    private var syncTargets: [ObjectIdentifier: DispatchWorkItem] = [:]

    private static let tabsKey = "duoSavedTabs"
    private static let selectedKey = "duoSavedSelectedTab"
    private static let settingsKey = "duoSavedSettings"
    private static let defaultURL = "https://www.apple.com"

    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    static let scrollScript = """
    (function() {
      if (window.__duoScrollInstalled) return;
      window.__duoScrollInstalled = true;
      window.__duoProgrammatic = false;
      var sendScheduled = false;
      var lastSent = -1;
      function maxScroll() {
        return Math.max(document.documentElement.scrollHeight - window.innerHeight, 1);
      }
      function emit() {
        sendScheduled = false;
        if (window.__duoProgrammatic) return;
        var p = window.scrollY / maxScroll();
        if (Math.abs(p - lastSent) < 0.0005) return;
        lastSent = p;
        try { window.webkit.messageHandlers.duoScroll.postMessage({ percent: p }); } catch (e) {}
      }
      function scheduleEmit() {
        if (sendScheduled) return;
        sendScheduled = true;
        var fired = false;
        function run() {
          if (fired) return;
          fired = true;
          emit();
        }
        requestAnimationFrame(run);
        setTimeout(run, 50);
      }
      window.addEventListener('scroll', function() {
        if (window.__duoProgrammatic) return;
        scheduleEmit();
      }, { passive: true });
      window.__duoApplyScroll = function(p) {
        window.__duoProgrammatic = true;
        var y = p * (document.documentElement.scrollHeight - window.innerHeight);
        window.scrollTo(0, y);
        var clear = function() { window.__duoProgrammatic = false; };
        requestAnimationFrame(function() {
          requestAnimationFrame(clear);
        });
        setTimeout(clear, 80);
      };
    })();
    """

    init() {
        coordinator = WebViewCoordinator()
        coordinator.store = self

        loadSettings()
        let saved = Self.loadSavedTabs()
        let savedIndex = UserDefaults.standard.integer(forKey: Self.selectedKey)

        if saved.isEmpty {
            let tab = makeTab(urlString: Self.defaultURL)
            tabs = [tab]
            selectedTabID = tab.id
            urlText = Self.defaultURL
        } else {
            let restored = saved.map { makeTab(urlString: $0.url) }
            tabs = restored
            let idx = min(max(savedIndex, 0), restored.count - 1)
            selectedTabID = restored[idx].id
            urlText = restored[idx].urlString
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillTerminate),
            name: NSApplication.willTerminateNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func appWillTerminate() {
        saveNow()
    }

    // MARK: - Tabs

    var activeTab: BrowserTab {
        if let tab = tabs.first(where: { $0.id == selectedTabID }) {
            return tab
        }
        return tabs.first ?? makeTab(urlString: Self.defaultURL)
    }

    private var activeTabIndex: Int? {
        tabs.firstIndex(where: { $0.id == selectedTabID })
    }

    var desktopWebView: WKWebView { activeTab.desktopWebView }
    var mobileWebView: WKWebView { activeTab.mobileWebView }

    private func makeTab(urlString: String) -> BrowserTab {
        let dataStore: WKWebsiteDataStore = separateSessions ? .nonPersistent() : .default()
        let desktop = Self.makeWebView(dataStore: .default(), ua: Self.desktopUA, coordinator: coordinator)
        let mobile = Self.makeWebView(dataStore: dataStore, ua: Self.mobileUA, coordinator: coordinator)
        if let dw = desktop as? TrackingWebView {
            dw.onFocus = { [weak self] in self?.activePane = .desktop }
        }
        if let mw = mobile as? TrackingWebView {
            mw.onFocus = { [weak self] in self?.activePane = .mobile }
        }
        let url = URL(string: urlString)
        if let url = url, url.scheme != "about" {
            markSynced(desktop)
            markSynced(mobile)
            desktop.load(URLRequest(url: url))
            mobile.load(URLRequest(url: url))
        }
        let title = url?.host ?? "New Tab"
        return BrowserTab(
            id: UUID(),
            desktopWebView: desktop,
            mobileWebView: mobile,
            title: title,
            urlString: urlString
        )
    }

    func addTab() {
        let tab = makeTab(urlString: "")
        tabs.append(tab)
        selectedTabID = tab.id
        urlText = ""
        scheduleSave()
    }

    func moveTab(from source: IndexSet, to destination: Int) {
        guard !source.isEmpty, destination >= 0, destination <= tabs.count else { return }
        tabs.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        selectedTabID = id
        urlText = tab.desktopWebView.url?.absoluteString ?? tab.urlString
        scheduleSave()
    }

    func closeTab(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removed = tabs.remove(at: idx)
        forgetWebView(removed.desktopWebView)
        forgetWebView(removed.mobileWebView)
        if tabs.isEmpty {
            let tab = makeTab(urlString: "")
            tabs = [tab]
            selectedTabID = tab.id
            urlText = ""
        } else if selectedTabID == id {
            let newIdx = min(idx, tabs.count - 1)
            selectedTabID = tabs[newIdx].id
            urlText = tabs[newIdx].urlString
        }
        scheduleSave()
    }

    private func tabIndex(for webView: WKWebView) -> Int? {
        tabs.firstIndex(where: { $0.desktopWebView === webView || $0.mobileWebView === webView })
    }

    // MARK: - Persistence

    private static func loadSavedTabs() -> [SavedTab] {
        guard let data = UserDefaults.standard.data(forKey: tabsKey),
              let saved = try? JSONDecoder().decode([SavedTab].self, from: data),
              !saved.isEmpty else {
            return []
        }
        return saved
    }

    private func loadSettings() {
        guard let data = UserDefaults.standard.data(forKey: Self.settingsKey),
              let s = try? JSONDecoder().decode(SavedSettings.self, from: data) else {
            return
        }
        showMobile = s.showMobile
        syncNavigation = s.syncNavigation
        syncScroll = s.syncScroll
        separateSessions = s.separateSessions
        showDeviceFrame = s.showDeviceFrame
        swapPanes = s.swapPanes
        if let preset = DevicePreset(rawValue: s.devicePreset) {
            devicePreset = preset
        }
        syncAll = s.syncAll ?? false
    }

    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    func saveNow() {
        let savedTabs = tabs.map { tab in
            SavedTab(url: tab.desktopWebView.url?.absoluteString ?? tab.urlString)
        }
        if let data = try? JSONEncoder().encode(savedTabs) {
            UserDefaults.standard.set(data, forKey: Self.tabsKey)
        }
        if let idx = activeTabIndex {
            UserDefaults.standard.set(idx, forKey: Self.selectedKey)
        }
        let settings = SavedSettings(
            showMobile: showMobile,
            syncNavigation: syncNavigation,
            syncScroll: syncScroll,
            separateSessions: separateSessions,
            showDeviceFrame: showDeviceFrame,
            swapPanes: swapPanes,
            devicePreset: devicePreset.rawValue,
            syncAll: syncAll
        )
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }

    // MARK: - Web views

    private static func makeWebView(dataStore: WKWebsiteDataStore, ua: String, coordinator: WebViewCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        let wv = TrackingWebView(frame: .zero, configuration: config)
        wv.customUserAgent = ua
        wv.isInspectable = true
        let uc = wv.configuration.userContentController
        uc.add(coordinator, name: "duoScroll")
        uc.addUserScript(WKUserScript(source: Self.scrollScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        wv.navigationDelegate = coordinator
        return wv
    }

    func applySyncAll() {
        guard syncAll else { return }
        if !syncNavigation { syncNavigation = true }
        if !syncScroll { syncScroll = true }
        if separateSessions { separateSessions = false }
    }

    func rebuildMobile() {
        guard let idx = activeTabIndex else { return }
        let currentURL = tabs[idx].mobileWebView.url
        let dataStore: WKWebsiteDataStore = separateSessions ? .nonPersistent() : .default()
        let newMobile = Self.makeWebView(dataStore: dataStore, ua: Self.mobileUA, coordinator: coordinator)
        if let mw = newMobile as? TrackingWebView {
            mw.onFocus = { [weak self] in self?.activePane = .mobile }
        }
        forgetWebView(tabs[idx].mobileWebView)
        tabs[idx].mobileWebView = newMobile
        if let url = currentURL {
            markSynced(newMobile)
            newMobile.load(URLRequest(url: url))
        }
    }

    var activeWebView: WKWebView {
        activePane == .desktop ? desktopWebView : mobileWebView
    }

    static func resolvedAddress(_ input: String) -> String {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return s }
        let lower = s.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("about:") {
            return s
        }
        if s.contains(" ") {
            return searchURL(for: s)
        }
        if s.contains(".") || lower == "localhost" || s.contains(":") {
            return "https://" + s
        }
        return searchURL(for: s)
    }

    private static func searchURL(for query: String) -> String {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        return "https://duckduckgo.com/?q=\(encoded)"
    }

    func loadAddressBar() {
        let s = Self.resolvedAddress(urlText)
        guard !s.isEmpty else { return }
        urlText = s
        guard let url = URL(string: s), let idx = activeTabIndex else { return }
        if syncNavigation {
            markSynced(tabs[idx].desktopWebView)
            markSynced(tabs[idx].mobileWebView)
            tabs[idx].desktopWebView.load(URLRequest(url: url))
            tabs[idx].mobileWebView.load(URLRequest(url: url))
        } else if activePane == .desktop {
            tabs[idx].desktopWebView.load(URLRequest(url: url))
        } else {
            tabs[idx].mobileWebView.load(URLRequest(url: url))
        }
        tabs[idx].urlString = s
        scheduleSave()
    }

    func goBack() {
        if syncNavigation {
            for webView in [desktopWebView, mobileWebView] where webView.canGoBack {
                markSynced(webView)
                webView.goBack()
            }
        } else {
            activeWebView.goBack()
        }
    }

    func goForward() {
        if syncNavigation {
            for webView in [desktopWebView, mobileWebView] where webView.canGoForward {
                markSynced(webView)
                webView.goForward()
            }
        } else {
            activeWebView.goForward()
        }
    }

    func reload() {
        if syncNavigation {
            for webView in [desktopWebView, mobileWebView] {
                guard let url = webView.url, url.absoluteString != "about:blank" else { continue }
                markSynced(webView)
                webView.reload()
            }
        } else {
            activeWebView.reload()
        }
    }

    private func markSynced(_ webView: WKWebView, timeout: TimeInterval = 5) {
        let key = ObjectIdentifier(webView)
        syncTargets[key]?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.syncTargets.removeValue(forKey: key)
        }
        syncTargets[key] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: item)
    }

    private func unmarkSynced(_ webView: WKWebView) {
        let key = ObjectIdentifier(webView)
        syncTargets[key]?.cancel()
        syncTargets.removeValue(forKey: key)
    }

    private func forgetWebView(_ webView: WKWebView) {
        unmarkSynced(webView)
        let key = ObjectIdentifier(webView)
        scrollInFlight.remove(key)
        pendingScroll.removeValue(forKey: key)
        loadingWebViews.remove(key)
    }

    func isLoading(_ webView: WKWebView) -> Bool {
        loadingWebViews.contains(ObjectIdentifier(webView))
    }

    func isTabLoading(_ tab: BrowserTab) -> Bool {
        isLoading(tab.desktopWebView) || isLoading(tab.mobileWebView)
    }

    var isActiveTabLoading: Bool {
        isLoading(desktopWebView) || (showMobile && isLoading(mobileWebView))
    }

    private func setLoading(_ loading: Bool, for webView: WKWebView) {
        let key = ObjectIdentifier(webView)
        if loading {
            loadingWebViews.insert(key)
        } else {
            loadingWebViews.remove(key)
        }
    }

    private func updateTab(for webView: WKWebView, idx: Int, updateTitle: Bool) {
        if let url = webView.url {
            let string = url.absoluteString
            if string != "about:blank" {
                if !addressBarFocused && tabs[idx].id == selectedTabID {
                    urlText = string
                }
                tabs[idx].urlString = string
            }
        }
        if updateTitle, let title = webView.title, !title.isEmpty {
            tabs[idx].title = title
        }
    }

    func handleDidStart(_ webView: WKWebView) {
        guard tabIndex(for: webView) != nil else { return }
        setLoading(true, for: webView)
    }

    func handleDidCommit(_ webView: WKWebView) {
        guard let idx = tabIndex(for: webView) else { return }
        updateTab(for: webView, idx: idx, updateTitle: false)
        if syncNavigation, syncTargets[ObjectIdentifier(webView)] == nil,
           let url = webView.url, url.absoluteString != "about:blank" {
            let other = (webView === tabs[idx].desktopWebView) ? tabs[idx].mobileWebView : tabs[idx].desktopWebView
            if other.url?.absoluteString != url.absoluteString {
                markSynced(other)
                other.load(URLRequest(url: url))
            }
        }
        scheduleSave()
    }

    func handleDidFinish(_ webView: WKWebView) {
        unmarkSynced(webView)
        setLoading(false, for: webView)
        guard let idx = tabIndex(for: webView) else { return }
        updateTab(for: webView, idx: idx, updateTitle: true)
        scheduleSave()
    }

    func handleWebContentTerminated(_ webView: WKWebView) {
        setLoading(false, for: webView)
        unmarkSynced(webView)
    }

    func handleDidFail(_ webView: WKWebView, error: Error) {
        if (error as NSError).code == NSURLErrorCancelled {
            if !webView.isLoading {
                setLoading(false, for: webView)
            }
            return
        }
        setLoading(false, for: webView)
        unmarkSynced(webView)
    }

    func handleScriptMessage(_ message: WKScriptMessage) {
        guard syncScroll else { return }
        guard message.name == "duoScroll" else { return }
        guard let body = message.body as? [String: Any] else { return }
        let percent: Double
        if let n = body["percent"] as? NSNumber {
            percent = n.doubleValue
        } else if let d = body["percent"] as? Double {
            percent = d
        } else {
            return
        }
        guard let source = message.webView, let idx = tabIndex(for: source) else { return }
        let target = (source === tabs[idx].desktopWebView) ? tabs[idx].mobileWebView : tabs[idx].desktopWebView
        guard target !== source else { return }
        applyScroll(percent, to: target)
    }

    private func applyScroll(_ percent: Double, to target: WKWebView) {
        let key = ObjectIdentifier(target)
        if scrollInFlight.contains(key) {
            pendingScroll[key] = percent
            return
        }
        scrollInFlight.insert(key)
        let js = "window.__duoApplyScroll && window.__duoApplyScroll(\(percent));"
        target.evaluateJavaScript(js) { [weak self, weak target] _, _ in
            guard let self = self else { return }
            self.scrollInFlight.remove(key)
            guard let target = target else { return }
            if let next = self.pendingScroll.removeValue(forKey: key) {
                self.applyScroll(next, to: target)
            }
        }
    }
}

final class WebViewCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    weak var store: DualWebViewStore?

    override init() {
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        store?.handleScriptMessage(message)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        store?.handleDidStart(webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        store?.handleDidCommit(webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        store?.handleDidFinish(webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        store?.handleDidFail(webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        store?.handleDidFail(webView, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        store?.handleWebContentTerminated(webView)
    }
}

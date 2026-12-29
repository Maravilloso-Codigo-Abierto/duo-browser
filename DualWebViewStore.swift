import SwiftUI
import WebKit

enum DevicePreset: String, CaseIterable, Identifiable {
    case iPhone15Pro = "iPhone 15 Pro"
    case pixel8 = "Pixel 8"
    case iPadMini = "iPad Mini"

    var id: String { rawValue }

    var size: CGSize {
        switch self {
        case .iPhone15Pro: return CGSize(width: 393, height: 852)
        case .pixel8: return CGSize(width: 412, height: 915)
        case .iPadMini: return CGSize(width: 744, height: 1133)
        }
    }
}

enum Pane {
    case desktop
    case mobile
}

final class DualWebViewStore: ObservableObject {
    @Published var urlText: String = "https://www.apple.com"
    @Published var syncNavigation: Bool = true
    @Published var showMobile: Bool = true
    @Published var separateSessions: Bool = false
    @Published var syncScroll: Bool = false
    @Published var devicePreset: DevicePreset = .iPhone15Pro
    @Published var activePane: Pane = .desktop
    @Published var swapPanes: Bool = false
    var addressBarFocused: Bool = false

    @Published var desktopWebView: WKWebView
    @Published var mobileWebView: WKWebView

    private let coordinator: WebViewCoordinator
    private var isSyncingNavigation = false
    private var syncTarget: WKWebView?

    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    static let scrollScript = """
    (function() {
      if (window.__duoScrollInstalled) return;
      window.__duoScrollInstalled = true;
      window.__duoProgrammatic = false;
      function scrollHeight() {
        return Math.max(document.documentElement.scrollHeight - window.innerHeight, 1);
      }
      window.__duoApplyScroll = function(p) {
        window.__duoProgrammatic = true;
        window.scrollTo(0, p * (document.documentElement.scrollHeight - window.innerHeight));
        setTimeout(function() { window.__duoProgrammatic = false; }, 120);
      };
      var last = -1;
      window.addEventListener('scroll', function() {
        if (window.__duoProgrammatic) return;
        var p = window.scrollY / scrollHeight();
        if (Math.abs(p - last) < 0.002) return;
        last = p;
        try { window.webkit.messageHandlers.duoScroll.postMessage({ percent: p }); } catch (e) {}
      }, { passive: true });
    })();
    """

    init() {
        let coord = WebViewCoordinator()
        let desktop = Self.makeWebView(dataStore: .default(), ua: Self.desktopUA, coordinator: coord)
        let mobile = Self.makeWebView(dataStore: .default(), ua: Self.mobileUA, coordinator: coord)
        self.coordinator = coord
        self.desktopWebView = desktop
        self.mobileWebView = mobile
        coord.store = self
        if let dw = desktop as? TrackingWebView {
            dw.onFocus = { [weak self] in self?.activePane = .desktop }
        }
        if let mw = mobile as? TrackingWebView {
            mw.onFocus = { [weak self] in self?.activePane = .mobile }
        }
        desktopWebView.load(URLRequest(url: URL(string: "https://www.apple.com")!))
        mobileWebView.load(URLRequest(url: URL(string: "https://www.apple.com")!))
    }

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

    func rebuildMobile() {
        let currentURL = mobileWebView.url
        let dataStore: WKWebsiteDataStore = separateSessions ? .nonPersistent() : .default()
        let newMobile = Self.makeWebView(dataStore: dataStore, ua: Self.mobileUA, coordinator: coordinator)
        if let mw = newMobile as? TrackingWebView {
            mw.onFocus = { [weak self] in self?.activePane = .mobile }
        }
        mobileWebView = newMobile
        if let url = currentURL {
            mobileWebView.load(URLRequest(url: url))
        }
    }

    var activeWebView: WKWebView {
        activePane == .desktop ? desktopWebView : mobileWebView
    }

    func loadAddressBar() {
        var s = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        urlText = s
        guard let url = URL(string: s) else { return }
        if syncNavigation {
            isSyncingNavigation = true
            desktopWebView.load(URLRequest(url: url))
            mobileWebView.load(URLRequest(url: url))
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.isSyncingNavigation = false
                self?.syncTarget = nil
            }
        } else if activePane == .desktop {
            desktopWebView.load(URLRequest(url: url))
        } else {
            mobileWebView.load(URLRequest(url: url))
        }
    }

    func goBack() {
        if syncNavigation {
            desktopWebView.goBack()
            mobileWebView.goBack()
        } else {
            activeWebView.goBack()
        }
    }

    func goForward() {
        if syncNavigation {
            desktopWebView.goForward()
            mobileWebView.goForward()
        } else {
            activeWebView.goForward()
        }
    }

    func reload() {
        if syncNavigation {
            desktopWebView.reload()
            mobileWebView.reload()
        } else {
            activeWebView.reload()
        }
    }

    func handleDidCommit(_ webView: WKWebView, navigation: WKNavigation!) {
        if let url = webView.url, !addressBarFocused {
            urlText = url.absoluteString
        }
        guard syncNavigation, !isSyncingNavigation else { return }
        let other = (webView === desktopWebView) ? mobileWebView : desktopWebView
        guard let url = webView.url else { return }
        guard other.url != url else { return }
        isSyncingNavigation = true
        syncTarget = other
        other.load(URLRequest(url: url))
    }

    func handleDidFinish(_ webView: WKWebView, navigation: WKNavigation!) {
        if isSyncingNavigation, let target = syncTarget, webView === target {
            isSyncingNavigation = false
            syncTarget = nil
        }
        if let url = webView.url, !addressBarFocused {
            urlText = url.absoluteString
        }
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
        let source = message.webView
        let target = (source === desktopWebView) ? mobileWebView : desktopWebView
        guard target !== source else { return }
        let js = "window.__duoApplyScroll && window.__duoApplyScroll(\(percent));"
        target.evaluateJavaScript(js, completionHandler: nil)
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

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        store?.handleDidCommit(webView, navigation: navigation)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        store?.handleDidFinish(webView, navigation: navigation)
    }
}

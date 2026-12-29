import SwiftUI

struct ContentView: View {
    @StateObject private var store = DualWebViewStore()
    @FocusState private var addressBarFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: store.goBack) {
                    Image(systemName: "chevron.left")
                }
                Button(action: store.goForward) {
                    Image(systemName: "chevron.right")
                }
                Button(action: store.reload) {
                    Image(systemName: "arrow.clockwise")
                }

                TextField("URL", text: $store.urlText)
                    .textFieldStyle(.roundedBorder)
                    .focused($addressBarFocused)
                    .onChange(of: addressBarFocused) { _, focused in
                        store.addressBarFocused = focused
                    }
                    .onSubmit { store.loadAddressBar() }

                Picker("Device", selection: $store.devicePreset) {
                    ForEach(DevicePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .frame(width: 150)

                Toggle("Mobile", isOn: $store.showMobile)
                Toggle("Sync Nav", isOn: $store.syncNavigation)
                Toggle("Sync Scroll", isOn: $store.syncScroll)
                Toggle("Separate Sessions", isOn: $store.separateSessions)
                Button("Swap") { store.swapPanes.toggle() }
            }
            .padding(8)

            Divider()

            HSplitView {
                if store.showMobile && store.swapPanes {
                    ZStack {
                        Color.black
                        WebViewWrapper(webView: store.mobileWebView)
                            .frame(width: store.devicePreset.size.width)
                            .frame(maxHeight: .infinity)
                    }
                    .frame(minWidth: store.devicePreset.size.width)
                } else {
                    WebViewWrapper(webView: store.desktopWebView)
                        .frame(minWidth: 300)
                }

                if store.showMobile && !store.swapPanes {
                    ZStack {
                        Color.black
                        WebViewWrapper(webView: store.mobileWebView)
                            .frame(width: store.devicePreset.size.width)
                            .frame(maxHeight: .infinity)
                    }
                    .frame(minWidth: store.devicePreset.size.width)
                } else if store.showMobile && store.swapPanes {
                    WebViewWrapper(webView: store.desktopWebView)
                        .frame(minWidth: 300)
                }
            }
        }
        .onChange(of: store.separateSessions) { _, _ in
            store.rebuildMobile()
        }
    }
}

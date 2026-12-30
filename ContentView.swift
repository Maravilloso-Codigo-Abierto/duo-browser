struct NoWindowDrag: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        NoWindowDragNSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

final class NoWindowDragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
}

struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window { onWindow(window) }
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window { onWindow(window) }
        }
    }
}

import SwiftUI
import AppKit

private struct TabBarFrameReporter: NSViewRepresentable {
    func makeNSView(context: Context) -> TabBarFrameView {
        TabBarFrameView()
    }
    func updateNSView(_ nsView: TabBarFrameView, context: Context) {}
}

final class TabBarFrameView: NSView {
    override func layout() {
        super.layout()
        report()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        report()
    }
    private func report() {
        guard self.window != nil else { return }
        let inWindow = convert(bounds, to: nil)
        tabBarFrameWindow = inWindow
        var interactive = inWindow
        interactive.origin.x += 80
        interactive.size.width = max(0, inWindow.width - 88)
        tabBarInteractiveFrameWindow = interactive
    }
}

struct ContentView: View {
    @StateObject private var store = DualWebViewStore()
    @FocusState private var addressBarFocused: Bool
    @State private var mobileWidth: CGFloat?
    @State private var draggedTabID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            tabBar

            Divider()

            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    toolbarButton("chevron.left", help: "Back", action: store.goBack)
                    toolbarButton("chevron.right", help: "Forward", action: store.goForward)
                    toolbarButton("arrow.clockwise", help: "Reload", action: store.reload)
                }
                .padding(3)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

                HStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(addressBarFocused ? Color.accentColor : Color.secondary)

                    TextField("Search or enter a website", text: $store.urlText)
                        .textFieldStyle(.plain)
                        .focused($addressBarFocused)
                        .onChange(of: addressBarFocused) { _, focused in
                            store.addressBarFocused = focused
                        }
                        .onSubmit { store.loadAddressBar() }

                    if store.isActiveTabLoading {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.8)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(addressBarFocused ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: addressBarFocused ? 1.5 : 1)
                )

                HStack(spacing: 8) {
                    Text("Device")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    Picker("Device", selection: $store.devicePreset) {
                        ForEach(DevicePreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                Menu {
                    Toggle("Mobile", isOn: $store.showMobile)
                    Toggle("Frame", isOn: $store.showDeviceFrame)
                    Divider()
                    Toggle("Sync All", isOn: $store.syncAll)
                    Toggle("Sync Nav", isOn: $store.syncNavigation)
                        .disabled(store.syncAll)
                    Toggle("Sync Scroll", isOn: $store.syncScroll)
                        .disabled(store.syncAll)
                    Toggle("Separate Sessions", isOn: $store.separateSessions)
                        .disabled(store.syncAll)
                    Divider()
                    Toggle("Swap", isOn: $store.swapPanes)
                    Divider()
                    Button("Check for Updates…") {
                        UpdateChecker.shared.checkForUpdates(silent: false)
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 28, height: 26)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Options")
                .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            if store.showMobile {
                SplitLayout(store: store, mobileWidth: $mobileWidth)
            } else {
                WebViewWrapper(webView: store.desktopWebView)
            }
        }
        .onAppear {
            UpdateChecker.shared.checkForUpdatesIfNeeded()
            DispatchQueue.main.async {
                NSApp.keyWindow?.isMovableByWindowBackground = false
                for window in NSApp.windows {
                    window.isMovableByWindowBackground = false
                }
            }
        }
        .onChange(of: store.separateSessions) { _, _ in
            store.rebuildMobile()
        }
        .onChange(of: store.syncAll) { _, _ in
            store.applySyncAll()
            store.scheduleSave()
        }
        .onChange(of: store.showMobile) { _, _ in store.scheduleSave() }
        .onChange(of: store.syncNavigation) { _, _ in store.scheduleSave() }
        .onChange(of: store.syncScroll) { _, _ in store.scheduleSave() }
        .onChange(of: store.swapPanes) { _, _ in store.scheduleSave() }
        .onChange(of: store.showDeviceFrame) { _, _ in
            mobileWidth = nil
            store.scheduleSave()
        }
        .onChange(of: store.devicePreset) { _, _ in
            mobileWidth = nil
            store.scheduleSave()
        }
        .background(WindowAccessor { $0.isMovableByWindowBackground = false })
    }

    private func toolbarButton(_ systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(store.tabs) { tab in
                    TabItemView(
                        tab: tab,
                        isSelected: tab.id == store.selectedTabID,
                        isLoading: store.isTabLoading(tab),
                        isDragging: draggedTabID == tab.id,
                        onSelect: { store.selectTab(tab.id) },
                        onClose: { store.closeTab(tab.id) }
                    )
                    .onDrag {
                        draggedTabID = tab.id
                        return NSItemProvider(object: tab.id.uuidString as NSString)
                    } preview: {
                        TabDragPreview(title: tab.title)
                    }
                    .onDrop(of: [.plainText], delegate: TabDropDelegate(tab: tab, store: store, draggedTabID: $draggedTabID))
                }

                Button {
                    store.addTab()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
            }
            .onDrop(of: [.plainText], delegate: TabBarBackgroundDropDelegate(draggedTabID: $draggedTabID))
            .padding(.horizontal, 8)
            .padding(.leading, 72)
            .padding(.vertical, 6)
            .background(TabBarFrameReporter())
        }
        .background(WindowAccessor { $0.isMovableByWindowBackground = false })
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.container, edges: .top)
    }
}

private struct SplitLayout: View {
    @ObservedObject var store: DualWebViewStore
    @Binding var mobileWidth: CGFloat?
    @State private var dragStartWidth: CGFloat?

    private let dividerWidth: CGFloat = 8
    private let minDesktopWidth: CGFloat = 300

    var body: some View {
        GeometryReader { geo in
            let bezel = store.showDeviceFrame ? store.devicePreset.bezel : 0
            let minMobile = store.devicePreset.size.width + bezel * 2
            let maxMobile = max(minMobile, geo.size.width - minDesktopWidth - dividerWidth)
            let width = min(max(mobileWidth ?? minMobile, minMobile), maxMobile)

            HStack(spacing: 0) {
                if store.swapPanes {
                    mobilePane(width: width)
                    divider(width: width, minMobile: minMobile, maxMobile: maxMobile)
                    desktopPane
                } else {
                    desktopPane
                    divider(width: width, minMobile: minMobile, maxMobile: maxMobile)
                    mobilePane(width: width)
                }
            }
        }
    }

    private var desktopPane: some View {
        WebViewWrapper(webView: store.desktopWebView)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func mobilePane(width: CGFloat) -> some View {
        MobilePaneView(store: store)
            .frame(width: width)
    }

    private func divider(width: CGFloat, minMobile: CGFloat, maxMobile: CGFloat) -> some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .frame(width: dividerWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStartWidth == nil { dragStartWidth = width }
                        let start = dragStartWidth ?? width
                        let delta = store.swapPanes ? value.translation.width : -value.translation.width
                        mobileWidth = min(max(start + delta, minMobile), maxMobile)
                    }
                    .onEnded { _ in
                        dragStartWidth = nil
                    }
            )
    }
}

private struct MobilePaneView: View {
    @ObservedObject var store: DualWebViewStore

    private var preset: DevicePreset { store.devicePreset }
    private var framed: Bool { store.showDeviceFrame }
    private var screenWidth: CGFloat { preset.size.width }
    private var screenHeight: CGFloat { preset.size.height }
    private var bezel: CGFloat { framed ? preset.bezel : 0 }
    private var topBezel: CGFloat {
        guard framed else { return 0 }
        switch preset.cutout {
        case .dynamicIsland: return 46
        case .punchHole: return 34
        case .none: return bezel
        }
    }
    private var paneWidth: CGFloat { screenWidth + bezel * 2 }
    private var deviceHeight: CGFloat { screenHeight + topBezel + bezel }

    var body: some View {
        GeometryReader { geo in
            let scale = min(1, geo.size.height / deviceHeight)

            ZStack {
                Color.black

                ZStack {
                    if framed {
                        RoundedRectangle(cornerRadius: preset.cornerRadius + bezel, style: .continuous)
                            .fill(Color(white: 0.12))
                            .overlay(
                                RoundedRectangle(cornerRadius: preset.cornerRadius + bezel, style: .continuous)
                                    .stroke(Color(white: 0.35), lineWidth: 1)
                            )
                            .frame(width: paneWidth, height: deviceHeight)
                    }

                    WebViewWrapper(webView: store.mobileWebView)
                        .frame(width: screenWidth, height: screenHeight)
                        .clipShape(RoundedRectangle(cornerRadius: framed ? preset.cornerRadius : 0, style: .continuous))
                        .offset(y: (topBezel - bezel) / 2)
                }
                .frame(width: paneWidth, height: deviceHeight)
                .overlay(alignment: .top) {
                    if framed {
                        deviceCutout
                    }
                }
                .scaleEffect(scale, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private var deviceCutout: some View {
        switch preset.cutout {
        case .dynamicIsland:
            Capsule()
                .fill(Color.black)
                .frame(width: 110, height: 32)
                .padding(.top, (topBezel - 32) / 2)
        case .punchHole:
            Circle()
                .fill(Color.black)
                .frame(width: 16, height: 16)
                .padding(.top, (topBezel - 16) / 2)
        case .none:
            EmptyView()
        }
    }
}

private struct TabItemView: View {
    let tab: BrowserTab
    let isSelected: Bool
    let isLoading: Bool
    let isDragging: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    private var background: Color {
        if isSelected { return Color.accentColor.opacity(0.25) }
        if isHovered { return Color.primary.opacity(0.08) }
        return .clear
    }

    var body: some View {
        HStack(spacing: 4) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.6)
                    .frame(width: 12, height: 12)
            }
            Text(tab.title)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160, alignment: .leading)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(background)
        )
        .contentShape(Rectangle())
        .opacity(isDragging ? 0.45 : 1)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .simultaneousGesture(TapGesture().onEnded {
            onSelect()
        })
    }
}

private struct TabDragPreview: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12))
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .windowBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accentColor.opacity(0.5), lineWidth: 1)
            )
            .frame(maxWidth: 180)
    }
}

struct TabDropDelegate: DropDelegate {
    let tab: BrowserTab
    let store: DualWebViewStore
    @Binding var draggedTabID: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggedTabID, draggedID != tab.id,
              let from = store.tabs.firstIndex(where: { $0.id == draggedID }),
              let to = store.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            store.moveTab(from: IndexSet(integer: from), to: from < to ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedTabID = nil
        return true
    }
}

struct TabBarBackgroundDropDelegate: DropDelegate {
    @Binding var draggedTabID: UUID?

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedTabID = nil
        return true
    }
}

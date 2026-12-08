// QuietDM for iPhone — your chats on Instagram and Douyin, without the feeds,
// reels, explore or recommended videos. Each service is a WebKit view locked
// to its chat page; a switch in the bottom bar flips between them.

import SwiftUI
import WebKit
import UserNotifications

@main
struct QuietDMApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

// MARK: - App state

@MainActor
final class AppModel: ObservableObject {
    @Published var selectedID: String {
        didSet { UserDefaults.standard.set(selectedID, forKey: "SelectedService"); page(for: selected) }
    }
    @Published var blurVideos: Bool {
        didSet { UserDefaults.standard.set(blurVideos, forKey: "BlurVideos"); pages.values.forEach { $0.blurVideos = blurVideos } }
    }
    @Published private(set) var unread: [String: Int] = [:]
    @Published private(set) var pages: [String: ServicePage] = [:]

    var selected: ChatService { ChatService.with(id: selectedID) }

    init() {
        selectedID = UserDefaults.standard.string(forKey: "SelectedService") ?? ChatService.instagram.id
        blurVideos = UserDefaults.standard.object(forKey: "BlurVideos") as? Bool ?? true
        UNUserNotificationCenter.current().requestAuthorization(options: [.badge]) { _, _ in }
        page(for: selected)
        // Load Instagram too, so its unread badge works even while Douyin is shown.
        page(for: .instagram)
    }

    /// Pages are created the first time a service is shown, then kept alive
    /// so switching back is instant and you stay in the same chat.
    @discardableResult
    func page(for service: ChatService) -> ServicePage {
        if let p = pages[service.id] { return p }
        let p = ServicePage(service: service, blurVideos: blurVideos) { [weak self] count in
            self?.setUnread(count, for: service.id)
        }
        pages[service.id] = p
        return p
    }

    private func setUnread(_ count: Int, for id: String) {
        unread[id] = count
        UNUserNotificationCenter.current().setBadgeCount(unread.values.reduce(0, +))
    }
}

// MARK: - Screen

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(ChatService.all) { service in
                    if let page = model.pages[service.id] {
                        WebView(webView: page.webView)
                            .opacity(service.id == model.selectedID ? 1 : 0)
                            .allowsHitTesting(service.id == model.selectedID)
                    }
                }
            }
            Divider()
            HStack(spacing: 0) {
                Button { model.page(for: model.selected).goHome() } label: {
                    Image(systemName: "bubble.left.and.bubble.right")
                }
                .accessibilityLabel("Chats")
                .frame(maxWidth: .infinity)

                ServiceSwitch(model: model)

                Button { model.page(for: model.selected).webView.reload() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Reload")
                .frame(maxWidth: .infinity)

                Button { model.blurVideos.toggle() } label: {
                    Image(systemName: model.blurVideos ? "eye.slash" : "eye")
                }
                .accessibilityLabel(model.blurVideos ? "Videos blurred" : "Videos shown")
                .frame(maxWidth: .infinity)
            }
            .font(.title3)
            .padding(.vertical, 8)
        }
    }
}

/// Two-option capsule switch; a dot marks unread chats on the hidden service.
struct ServiceSwitch: View {
    @ObservedObject var model: AppModel
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ChatService.all) { service in
                let isOn = service.id == model.selectedID
                Button {
                    withAnimation(.spring(duration: 0.3, bounce: 0.15)) { model.selectedID = service.id }
                } label: {
                    HStack(spacing: 4) {
                        Text(service.name).font(.subheadline.weight(isOn ? .semibold : .regular))
                        if !isOn, (model.unread[service.id] ?? 0) > 0 {
                            Circle().fill(.red).frame(width: 7, height: 7)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                    .background {
                        if isOn { Capsule().fill(Color.accentColor).matchedGeometryEffect(id: "pill", in: pill) }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color(.secondarySystemBackground)))
        .fixedSize()
    }
}

struct WebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - One service's web view + navigation lock

@MainActor
final class ServicePage: NSObject, WKNavigationDelegate, WKUIDelegate {
    let service: ChatService
    let webView: WKWebView
    private var titleObserver: NSKeyValueObservation?
    private var autoHomeLoads: [Date] = []

    var blurVideos: Bool { didSet { applyBlur() } }

    init(service: ChatService, blurVideos: Bool, onUnread: @escaping (Int) -> Void) {
        self.service = service
        self.blurVideos = blurVideos

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()                     // stay logged in
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all   // nothing autoplays
        // Present as mobile Safari so sites serve their normal mobile pages.
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        service.userScripts(forPhone: true).forEach(config.userContentController.addUserScript)

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        webView.isInspectable = true   // lets Safari's Web Inspector attach while developing
        #endif
        if let ua = service.phoneUserAgent { webView.customUserAgent = ua }

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        titleObserver = webView.observe(\.title, options: [.new]) { wv, _ in
            let count = unreadCount(fromTitle: wv.title)
            Task { @MainActor in onUnread(count) }
        }

        webView.load(URLRequest(url: service.homeURL))
    }

    func goHome() { webView.load(URLRequest(url: service.homeURL)) }

    /// Go to the chat page after an automatic redirect was blocked (e.g. a
    /// login that ends on the feed), at most 3 times in 10 s to avoid loops.
    private func autoGoHome() {
        let now = Date()
        autoHomeLoads = autoHomeLoads.filter { now.timeIntervalSince($0) < 10 }
        guard autoHomeLoads.count < 3 else { return }
        autoHomeLoads.append(now)
        goHome()
    }

    @objc private func pullToRefresh(_ sender: UIRefreshControl) {
        webView.reload()
        sender.endRefreshing()
    }

    private func applyBlur() {
        webView.evaluateJavaScript("window.__quietDMSetBlur && window.__quietDMSetBlur(\(blurVideos))")
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.allow); return }

        // instagram://, snssdk1128:// (Douyin), itms-apps:// …: never bounce you
        // into the real apps or the App Store.
        let scheme = url.scheme?.lowercased() ?? ""
        guard ["https", "http", "about", "blob", "data"].contains(scheme) else {
            decisionHandler(.cancel); return
        }
        // Images, videos and iframes (login helpers, captchas) load normally.
        guard action.targetFrame?.isMainFrame ?? true else { decisionHandler(.allow); return }

        let clicked = action.navigationType == .linkActivated || action.targetFrame == nil
        let decision = service.decide(url, userClickedLink: clicked)
        #if DEBUG
        NSLog("[QDM] %@ nav %@ -> %@", service.id, url.absoluteString, String(describing: decision))
        #endif
        switch decision {
        case .allow:
            decisionHandler(.allow)
        case .openInBrowser:
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        case .block:
            decisionHandler(.cancel)
            if !clicked || webView.url.map(service.isAllowedPath) != true { autoGoHome() }
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            switch service.decide(url, userClickedLink: true) {
            case .allow: webView.load(action.request)
            case .openInBrowser where url.scheme == "https" || url.scheme == "http": UIApplication.shared.open(url)
            default: break
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyBlur()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("[QDM] %@ load failed: %@", service.id, error.localizedDescription)
    }

    // If the web content process crashes, WebKit shows a blank page: reload instead.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("[QDM] %@ web content process terminated, reloading", service.id)
        webView.reload()
    }

    // Camera / microphone for calls and voice messages.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(service.ownsHost(origin.host) ? .prompt : .deny)
    }
}


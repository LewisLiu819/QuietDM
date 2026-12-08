// QuietDM for Mac — your chats on Instagram and Douyin, without the feeds,
// reels, explore or recommended videos. One window; a toolbar switch (⌘1 / ⌘2)
// flips between services, each a WebKit view locked to its chat page.

import AppKit
import WebKit
import UserNotifications

let desktopSafariUA = macSafariUserAgent

// MARK: - One service's web view + navigation lock

final class ServicePage: NSObject, WKNavigationDelegate, WKUIDelegate {
    let service: ChatService
    let webView: WKWebView
    weak var window: NSWindow?
    var onUnread: ((Int) -> Void)?
    private var titleObserver: NSKeyValueObservation?
    private var autoHomeLoads: [Date] = []

    var blurVideos: Bool { didSet { applyBlur() } }

    init(service: ChatService, blurVideos: Bool) {
        self.service = service
        self.blurVideos = blurVideos
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()                     // stay logged in
        config.mediaTypesRequiringUserActionForPlayback = .all   // nothing autoplays
        service.userScripts(forPhone: false).forEach(config.userContentController.addUserScript)
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.customUserAgent = desktopSafariUA
        titleObserver = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            self?.onUnread?(unreadCount(fromTitle: wv.title))
        }
        webView.load(URLRequest(url: service.homeURL))
    }

    func goHome() { webView.load(URLRequest(url: service.homeURL)) }

    private func autoGoHome() {
        let now = Date()
        autoHomeLoads = autoHomeLoads.filter { now.timeIntervalSince($0) < 10 }
        guard autoHomeLoads.count < 3 else { return }
        autoHomeLoads.append(now)
        goHome()
    }

    func applyBlur() {
        webView.evaluateJavaScript("window.__quietDMSetBlur && window.__quietDMSetBlur(\(blurVideos))")
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.allow); return }
        let scheme = url.scheme?.lowercased() ?? ""
        guard ["https", "http", "about", "blob", "data"].contains(scheme) else {
            decisionHandler(.cancel); return       // no jumping into other apps
        }
        guard action.targetFrame?.isMainFrame ?? true else { decisionHandler(.allow); return }

        let clicked = action.navigationType == .linkActivated || action.targetFrame == nil
        switch service.decide(url, userClickedLink: clicked) {
        case .allow:
            decisionHandler(.allow)
        case .openInBrowser:
            NSWorkspace.shared.open(url)            // links friends send open in your browser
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
            case .openInBrowser where url.scheme == "https" || url.scheme == "http": NSWorkspace.shared.open(url)
            default: break
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { applyBlur() }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        if let window { panel.beginSheetModal(for: window) { completionHandler($0 == .OK ? panel.urls : nil) } }
        else { completionHandler(panel.runModal() == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(service.ownsHost(origin.host) ? .prompt : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert(); alert.messageText = message
        if let window { alert.beginSheetModal(for: window) { _ in completionHandler() } }
        else { alert.runModal(); completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = message
        alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Cancel")
        if let window { alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) } }
        else { completionHandler(alert.runModal() == .alertFirstButtonReturn) }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSToolbarDelegate {
    var window: NSWindow!
    var container: NSView!
    var pages: [String: ServicePage] = [:]
    var unread: [String: Int] = [:]
    var switcher: NSSegmentedControl!
    var blurItem: NSMenuItem!
    var serviceItems: [NSMenuItem] = []

    var selectedID: String {
        get { UserDefaults.standard.string(forKey: "SelectedService") ?? ChatService.instagram.id }
        set { UserDefaults.standard.set(newValue, forKey: "SelectedService") }
    }
    var blurVideos: Bool {
        get { UserDefaults.standard.object(forKey: "BlurVideos") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "BlurVideos") }
    }
    var current: ServicePage { page(for: ChatService.with(id: selectedID)) }

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()

        container = NSView()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "QuietDM"
        window.minSize = NSSize(width: 480, height: 420)
        window.contentView = container

        switcher = NSSegmentedControl(labels: ChatService.all.map(\.name), trackingMode: .selectOne,
                                      target: self, action: #selector(switcherChanged(_:)))
        let toolbar = NSToolbar(identifier: "QuietDMToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        window.setFrameAutosaveName("QuietDMWindow")
        if !window.setFrameUsingName("QuietDMWindow") { window.center() }

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }

        page(for: .instagram)        // always loaded, so its unread count keeps updating
        show(ChatService.with(id: selectedID))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil); return true
    }

    @discardableResult
    func page(for service: ChatService) -> ServicePage {
        if let p = pages[service.id] { return p }
        let p = ServicePage(service: service, blurVideos: blurVideos)
        p.window = window
        p.onUnread = { [weak self] count in self?.unreadChanged(count, service: service) }
        pages[service.id] = p
        return p
    }

    func show(_ service: ChatService) {
        selectedID = service.id
        let p = page(for: service)
        container.subviews.forEach { $0.removeFromSuperview() }
        p.webView.frame = container.bounds
        p.webView.autoresizingMask = [.width, .height]
        container.addSubview(p.webView)
        window.makeFirstResponder(p.webView)
        let index = ChatService.all.firstIndex(of: service) ?? 0
        switcher.selectedSegment = index
        for (i, item) in serviceItems.enumerated() { item.state = i == index ? .on : .off }
        window.subtitle = service.name
    }

    // MARK: Unread badge + notifications

    func unreadChanged(_ count: Int, service: ChatService) {
        let previous = unread[service.id] ?? 0
        unread[service.id] = count
        let total = unread.values.reduce(0, +)
        NSApp.dockTile.badgeLabel = total > 0 ? String(total) : nil
        if count > previous && !(NSApp.isActive && selectedID == service.id) {
            let content = UNMutableNotificationContent()
            content.title = "New \(service.name) message"
            content.body = count == 1 ? "You have 1 unread chat." : "You have \(count) unread chats."
            content.sound = .default
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    // MARK: Toolbar

    static let switcherID = NSToolbarItem.Identifier("ServiceSwitcher")

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.switcherID]
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.switcherID, .flexibleSpace]
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.switcherID else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.view = switcher
        item.label = "Service"
        return item
    }

    // MARK: Menu actions

    @objc func switcherChanged(_ sender: NSSegmentedControl) { show(ChatService.all[sender.selectedSegment]) }
    @objc func selectService(_ sender: NSMenuItem) { show(ChatService.all[sender.tag]) }
    @objc func goHome(_ sender: Any?) { current.goHome() }
    @objc func reload(_ sender: Any?) { current.webView.reload() }
    @objc func goBack(_ sender: Any?) { if current.webView.canGoBack { current.webView.goBack() } }
    @objc func toggleBlur(_ sender: Any?) {
        blurVideos.toggle()
        pages.values.forEach { $0.blurVideos = blurVideos }
        blurItem.state = blurVideos ? .on : .off
    }

    func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About QuietDM", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide QuietDM", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit QuietDM", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // Without an Edit menu, Cmd-C / Cmd-V / Cmd-A don't work in the chat box.
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let viewItem = NSMenuItem(); main.addItem(viewItem)
        let view = NSMenu(title: "View")
        for (i, service) in ChatService.all.enumerated() {
            let item = view.addItem(withTitle: service.name, action: #selector(selectService(_:)), keyEquivalent: "\(i + 1)")
            item.target = self
            item.tag = i
            serviceItems.append(item)
        }
        view.addItem(.separator())
        view.addItem(withTitle: "Chats", action: #selector(goHome(_:)), keyEquivalent: "i").target = self
        view.addItem(withTitle: "Back", action: #selector(goBack(_:)), keyEquivalent: "[").target = self
        view.addItem(withTitle: "Reload", action: #selector(reload(_:)), keyEquivalent: "r").target = self
        view.addItem(.separator())
        blurItem = view.addItem(withTitle: "Blur Videos in Chats (hover to watch)", action: #selector(toggleBlur(_:)), keyEquivalent: "b")
        blurItem.target = self
        blurItem.state = blurVideos ? .on : .off
        viewItem.submenu = view

        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        NSApp.windowsMenu = win

        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()

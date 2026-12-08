// The chat services QuietDM can show, and the rules that keep each one
// limited to its messages. Shared by the iPhone and Mac apps.

import Foundation
import WebKit

let macSafariUserAgent =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

struct ChatService: Identifiable, Equatable {
    let id: String
    let name: String
    let homeURL: URL
    /// Path prefix of the chat pages themselves.
    let chatPrefix: String
    /// Base domain, e.g. "instagram.com". Paths on it and on "www." are restricted.
    let domain: String
    /// Path prefixes allowed on `domain` (chats, login, settings, legal…).
    let allowedPrefixes: [String]
    /// Subdomains that must never be opened as a page (e.g. live streams).
    let blockedHosts: [String]
    /// Outgoing-link redirectors: links through them open in the normal browser.
    let linkShimHosts: [String]
    /// CSS selectors for buttons that lead to the feed / reels / explore.
    let hiddenSelectors: [String]
    /// Viewport to force on iPhone (nil = the site's own).
    let phoneViewport: String?
    /// Full user agent to use on iPhone (nil = normal mobile Safari). Douyin's
    /// chat page never finishes loading for mobile browsers, so it gets a Mac one.
    var phoneUserAgent: String? = nil
    /// Wider viewport used on iPhone while `loginSelector` matches (a login
    /// dialog too wide for the phone screen).
    var phoneLoginViewport: String? = nil
    var loginSelector: String? = nil

    static let instagram = ChatService(
        id: "instagram", name: "Instagram",
        homeURL: URL(string: "https://www.instagram.com/direct/inbox/")!,
        chatPrefix: "/direct", domain: "instagram.com",
        allowedPrefixes: ["/direct", "/accounts", "/challenge", "/two_factor", "/auth_platform",
                          "/session", "/oauth", "/privacy/checks", "/legal", "/email", "/call", "/rtc"],
        blockedHosts: [],
        linkShimHosts: ["l.instagram.com"],
        hiddenSelectors: ["a[href=\"/\"]", "a[href^=\"/explore\"]", "a[href^=\"/reels\"]",
                          "a[href^=\"/stories\"]", "a[href=\"/notifications/\"]"],
        phoneViewport: nil)

    static let douyin = ChatService(
        id: "douyin", name: "抖音",
        homeURL: URL(string: "https://www.douyin.com/chat")!,
        chatPrefix: "/chat", domain: "douyin.com",
        allowedPrefixes: ["/chat", "/passport", "/login", "/agreements", "/aweme/v1/web/sso", "/verify"],
        blockedHosts: ["live.douyin.com", "v.douyin.com", "iesdouyin.com", "www.iesdouyin.com"],
        linkShimHosts: [],
        hiddenSelectors: ["a[href=\"/\"]", "a[href^=\"/discover\"]", "a[href^=\"/jingxuan\"]",
                          "a[href^=\"/follow\"]", "a[href^=\"/friend\"]", "a[href^=\"/user\"]",
                          "a[href^=\"/live\"]", "a[href*=\"live.douyin.com\"]"],
        // The page asks phones to zoom out to 50%, which makes text unreadable.
        phoneViewport: "width=device-width,initial-scale=0.8,minimum-scale=0.5,maximum-scale=3,user-scalable=yes,viewport-fit=cover",
        phoneUserAgent: macSafariUserAgent,
        // The login dialog is about 680 px wide; zoom out until it fits.
        phoneLoginViewport: "width=720,user-scalable=yes,viewport-fit=cover",
        loginSelector: "input[placeholder*='手机号'], input[placeholder*='Phone number'], input[placeholder*='phone number'], input[type='tel']")

    static let all: [ChatService] = [.instagram, .douyin]

    static func with(id: String) -> ChatService { all.first { $0.id == id } ?? .instagram }

    // MARK: Rules

    func isAllowedPath(_ url: URL) -> Bool {
        let path = url.path.isEmpty ? "/" : url.path
        return allowedPrefixes.contains { path == $0 || path.hasPrefix($0 + "/") || path.hasPrefix($0 + "s/") }
    }

    /// True for this service's own family of hosts (instagram.com, *.instagram.com…).
    func ownsHost(_ host: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

    /// The main site, where paths are restricted.
    func isMainHost(_ host: String) -> Bool { host == domain || host == "www." + domain }

    enum Decision { case allow, block, openInBrowser }

    /// What to do with a page (main-frame) navigation.
    func decide(_ url: URL, userClickedLink: Bool) -> Decision {
        guard let host = url.host?.lowercased() else { return .allow }
        if blockedHosts.contains(host) { return .block }
        if linkShimHosts.contains(host) { return .openInBrowser }
        if isMainHost(host) { return isAllowedPath(url) ? .allow : .block }
        if ownsHost(host) { return .allow }        // login / account subdomains
        // Other sites: links you tap open in the normal browser; automatic
        // redirects (logins via partner sites) stay in the app.
        return userClickedLink ? .openInBrowser : .allow
    }

    // MARK: Page script

    /// Scripts injected at document start: the config, then the shared guard.
    func userScripts(forPhone: Bool) -> [WKUserScript] {
        var config: [String: Any] = [
            "home": homeURL.path,
            "chatPrefix": chatPrefix,
            "allowed": allowedPrefixes,
            "hosts": [domain],
            "linkShims": linkShimHosts,
            "hide": hiddenSelectors,
        ]
        if forPhone, let vp = phoneViewport { config["viewport"] = vp }
        if forPhone, let vp = phoneLoginViewport, let sel = loginSelector {
            config["loginViewport"] = vp
            config["loginSelector"] = sel
        }
        let json = String(data: try! JSONSerialization.data(withJSONObject: config), encoding: .utf8)!
        var scripts = [WKUserScript(source: "window.__QDM_CONFIG = \(json);",
                                    injectionTime: .atDocumentStart, forMainFrameOnly: true)]
        if forPhone, phoneUserAgent != nil {
            // Look like a Mac to the page, not just in the user agent: some sites
            // detect phones by touch support / platform and stall if they see one.
            scripts.append(WKUserScript(source: """
                (function(){
                  try { Object.defineProperty(Navigator.prototype, 'platform', { get: function(){ return 'MacIntel'; } }); } catch(e) {}
                  try { Object.defineProperty(Navigator.prototype, 'maxTouchPoints', { get: function(){ return 0; } }); } catch(e) {}
                  try { delete window.ontouchstart; delete Document.prototype.ontouchstart; delete HTMLElement.prototype.ontouchstart; } catch(e) {}
                  try { Object.defineProperty(window, 'orientation', { get: function(){ return undefined; } }); } catch(e) {}
                })();
                """, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if let url = Bundle.main.url(forResource: "guard", withExtension: "js"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            scripts.append(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        return scripts
    }
}

/// Reads an unread count like "(3) Inbox • Chats" from a page title.
func unreadCount(fromTitle title: String?) -> Int {
    guard let title, let m = title.range(of: #"^\((\d+)\+?\)"#, options: .regularExpression) else { return 0 }
    return Int(title[m].filter(\.isNumber)) ?? 0
}

// QuietDM page guard — injected at document start into the chat page of each
// service (Instagram, Douyin…). The app first injects window.__QDM_CONFIG:
//   home         path of the chat page, e.g. "/direct/inbox/" or "/chat"
//   chatPrefix   path prefix of chat pages, e.g. "/direct" or "/chat"
//   allowed      path prefixes you may visit (chats, login, settings…)
//   hosts        host names whose links are checked (e.g. ["instagram.com"])
//   linkShims    hosts that are outgoing-link redirectors (left alone)
//   hide         CSS selectors to hide (feed / reels / explore buttons)
//   viewport     optional viewport meta content to force
//   loginViewport / loginSelector  wider viewport while the selector matches (login dialog)
// Anything outside `allowed` (feed, reels, explore, profiles, videos…) is
// bounced back to the chat page.
(function () {
  var C = window.__QDM_CONFIG;
  if (!C || window.__quietDMGuard) return;
  window.__quietDMGuard = true;

  var HOME = C.home;
  var chatRe = new RegExp("^" + C.chatPrefix.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "(/|$)");

  function allowed(path) {
    for (var i = 0; i < C.allowed.length; i++) {
      var p = C.allowed[i];
      if (path === p || path.indexOf(p + "/") === 0 || path.indexOf(p + "s/") === 0) return true;
    }
    return false;
  }

  function guardedHost(host) {
    if (C.linkShims.indexOf(host) >= 0) return false;
    for (var i = 0; i < C.hosts.length; i++) {
      var h = C.hosts[i];
      if (host === h || host === "www." + h) return true;
    }
    return false;
  }

  function pathOf(url) {
    try { return new URL(url, location.href).pathname; } catch (e) { return location.pathname; }
  }

  // Reload into the chat page, but at most 3 times in 10 seconds so a stubborn
  // redirect can never turn into an endless reload loop.
  function bounceHome() {
    var now = Date.now(), recent = [];
    try { recent = JSON.parse(sessionStorage.getItem("qdmBounces") || "[]"); } catch (e) {}
    recent = recent.filter(function (t) { return now - t < 10000; });
    if (recent.length >= 3) return;
    recent.push(now);
    try { sessionStorage.setItem("qdmBounces", JSON.stringify(recent)); } catch (e) {}
    location.replace(HOME);
  }

  function check() {
    if (!allowed(location.pathname)) bounceHome();
  }

  // These sites are single-page apps: route changes go through the History
  // API instead of real page loads, so intercept those.
  ["pushState", "replaceState"].forEach(function (name) {
    var original = history[name];
    history[name] = function (state, title, url) {
      if (url != null && !allowed(pathOf(url))) {
        // Refuse the route change. Inside chats, just stay put. Anywhere else
        // (e.g. right after logging in, when the site heads for the feed)
        // go to the chat page, otherwise the page is left blank.
        if (!chatRe.test(location.pathname)) bounceHome();
        return;
      }
      return original.apply(this, arguments);
    };
  });
  window.addEventListener("popstate", check);

  // Swallow clicks on links that lead out of chats before the site handles them.
  document.addEventListener("click", function (e) {
    var a = e.target && e.target.closest ? e.target.closest("a[href]") : null;
    if (!a) return;
    var url;
    try { url = new URL(a.getAttribute("href"), location.href); } catch (err) { return; }
    if (guardedHost(url.hostname) && !allowed(url.pathname)) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  }, true);

  // Safety net in case some navigation slips past the hooks above.
  setInterval(function () { check(); updateViewport(); }, 400);
  check();

  var css = (C.hide.length ? C.hide.join(",") + "{display:none !important}" : "") +
    // Optional: blur videos (shared reels / videos) until you hover (Mac) or tap (iPhone) them.
    "html.qdm-blur video:not(.qdm-revealed){filter:blur(28px) !important;transition:filter .2s}" +
    "html.qdm-blur video:hover{filter:none !important}";

  function addStyle() {
    if (!document.getElementById("qdm-style")) {
      var s = document.createElement("style");
      s.id = "qdm-style";
      s.textContent = css;
      (document.head || document.documentElement).appendChild(s);
    }
    updateViewport();
  }

  // Forced viewport (iPhone): a readable zoom for chats, and a wider one while
  // a login dialog that would not fit is on screen.
  function updateViewport() {
    if (!C.viewport || !document.head) return;
    var metas = document.querySelectorAll('meta[name="viewport"]');
    for (var i = 0; i < metas.length; i++) if (metas[i].id !== "qdm-viewport") metas[i].remove();
    var m = document.getElementById("qdm-viewport");
    if (!m) {
      m = document.createElement("meta");
      m.name = "viewport"; m.id = "qdm-viewport";
      document.head.appendChild(m);
    }
    var want = (C.loginViewport && C.loginSelector && document.querySelector(C.loginSelector))
      ? C.loginViewport : C.viewport;
    if (m.content !== want) m.content = want;
  }
  addStyle();
  // Some sites rewrite <head> after loading; keep our style and viewport in
  // place. Only <html> and <head> are watched (not the whole page) to stay cheap.
  var headObserver = new MutationObserver(addStyle);
  headObserver.observe(document.documentElement, { childList: true });
  document.addEventListener("DOMContentLoaded", function () {
    addStyle();
    if (document.head) headObserver.observe(document.head, { childList: true });
  });

  // Tap on a blurred video to reveal it. Sites cover videos with overlay
  // elements, so find the video under the tap point instead of using e.target.
  document.addEventListener("click", function (e) {
    if (!document.documentElement.classList.contains("qdm-blur")) return;
    var vids = document.getElementsByTagName("video");
    for (var i = 0; i < vids.length; i++) {
      var r = vids[i].getBoundingClientRect();
      if (e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom) {
        vids[i].classList.add("qdm-revealed");
      }
    }
  }, true);

  window.__quietDMSetBlur = function (on) {
    document.documentElement.classList.toggle("qdm-blur", !!on);
  };
})();

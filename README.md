<p align="center">
  <img src="assets/icon-1024.png" width="128" alt="QuietDM icon">
</p>

<h1 align="center">QuietDM</h1>

<p align="center">Your Instagram and Douyin chats, without the feeds.</p>

---

I mostly use Instagram to talk to friends, but opening the app means walking past Reels and the feed first. QuietDM is a small Mac and iPhone app that only shows the messages part.

It loads the official websites (`instagram.com/direct` and `douyin.com/chat`) and blocks every other page: feed, Reels, Explore, profiles, stories, Douyin's 推荐/精选, videos and live streams. If something tries to go there, you end up back in your inbox.

## What it does

- **Instagram and 抖音 in one app.** A switch flips between them (bottom bar on iPhone, toolbar or ⌘1 / ⌘2 on Mac). Both stay open, so you don't lose your place.
- **Blocks the feeds.** Uses a list of allowed pages, not a list of blocked ones, so new feed pages are blocked by default.
- **Shared reels and videos are blurred** until you hover over them (Mac) or tap them (iPhone). You can turn this off.
- **Links friends send** open in your normal browser.
- **Unread count** on the app icon, and a notification on Mac while the app is running.

## What it doesn't do

- It never sees your password. You log in on Instagram's and Douyin's own login pages, and the app talks only to them. No servers, no analytics.
- No push notifications on iPhone when the app is closed. Instagram and Douyin only send those to their official apps.
- It isn't a new client. It's the regular website with some doors locked, so features and limits are the same as on the web.

## Install

### Mac

1. Download `QuietDM-x.y.z-mac.dmg` from the [latest release](../../releases/latest) and drag QuietDM into Applications.
2. The app isn't notarized (that needs a paid Apple developer account), so macOS blocks it the first time you open it:
   - Open QuietDM and click **Done** on the warning.
   - Go to **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to QuietDM, and confirm.

   Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/QuietDM.app`

Needs macOS 13 or later. Works on Apple silicon and Intel Macs.

### iPhone

There's no download for iPhone yet. Apple doesn't allow installing apps from outside the App Store without signing them first. You can build it onto your own phone for free:

1. Install [Xcode](https://apps.apple.com/app/xcode/id497799835) and open `iOS/QuietDM.xcodeproj`.
2. **Xcode → Settings → Accounts**: sign in with your Apple ID.
3. Select the **QuietDM** target → **Signing & Capabilities** → choose your Personal Team.
4. Plug in your iPhone, turn on **Settings → Privacy & Security → Developer Mode**, select your phone at the top of Xcode and press **Run**.
5. The first time, trust yourself on the phone: **Settings → General → VPN & Device Management**.

With a free Apple ID the app stops opening after 7 days. Plug the phone in and press Run again; you stay logged in.

**Logging in to Douyin on iPhone:** use phone number + SMS code. The QR option needs a second phone to scan it.

## Building

```bash
scripts/package.sh 1.0.0          # → dist/QuietDM-1.0.0-mac.dmg
scripts/package.sh 1.0.0 --ipa    # also builds an unsigned .ipa (for AltStore / SideStore)
```

To avoid re-picking your team in Xcode every time, create `iOS/Local.xcconfig` (it's git-ignored):

```
DEVELOPMENT_TEAM = ABCDE12345
```

The icon is drawn by `tools/make_icon.swift`.

## How it works

```
Shared/Services.swift   which sites, which pages are allowed, what to hide
Shared/guard.js         runs inside the page: blocks in-app navigation, hides buttons, blurs videos
Mac/main.swift          Mac app (AppKit + WebKit)
iOS/QuietDM/            iPhone app (SwiftUI + WebKit)
```

Blocking happens in two places. The app refuses real page loads to anything not on the allow list. Both sites are single-page apps that change pages without reloading, so `guard.js` also intercepts those in-page route changes.

Adding another service is mostly a new entry in `Services.swift`: its chat URL and the paths it's allowed to visit.

## Known issues

- If Instagram or Douyin redesign their sites, a hidden button can reappear. The page blocking keeps working because it's based on addresses, not on layout.
- Douyin's chat page is built for computers. On iPhone it's zoomed to fit and can feel cramped.
- On iPhone, Douyin is told it's a Mac browser, because its chat page doesn't load when it sees a phone.

## Disclaimer

Not affiliated with Instagram, Meta, Douyin or ByteDance. QuietDM shows their public websites in a restricted view, signed in with your own account. Using it is up to you and subject to their terms.

## License

[MIT](LICENSE)

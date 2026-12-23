# Token Monitor Viewer for iOS (unofficial)

[![Star this project](https://img.shields.io/badge/Star_this_project-f0b429?style=for-the-badge&logo=github&logoColor=1f2328)](https://github.com/Mikaela0127/token-monitor-ios)

[![CI](https://github.com/Mikaela0127/token-monitor-ios/actions/workflows/ci.yml/badge.svg)](https://github.com/Mikaela0127/token-monitor-ios/actions/workflows/ci.yml)

An iPhone app that shows what a [Token Monitor](https://github.com/Javis603/token-monitor)
hub has collected: token usage and cost for today, this month and in total, broken down
by tool and model, plus your plan limits, in the app and in home-screen and lock-screen
widgets.

The phone only reads. It collects no usage of its own; it fetches the numbers from your
hub.

> **Not an official Token Monitor app.** It is a SwiftUI port of the
> [Android viewer](https://github.com/Mikaela0127/token-monitor-android), which started
> from the community pull request
> [Javis603/token-monitor#1241](https://github.com/Javis603/token-monitor/pull/1241)
> by [@1010628593](https://github.com/1010628593).

| Home | Analysis | Widgets |
|---|---|---|
| <img src="docs/screenshots/01-home.jpg" width="220" alt="Home: today's usage and plan limits"> | <img src="docs/screenshots/02-analysis.jpg" width="220" alt="Analysis: totals, streak and daily trend"> | <img src="docs/screenshots/03-widgets.jpg" width="220" alt="Home-screen widgets"> |

Screenshots use the app's built-in sample data, not real usage.

## Status

Early. There is no App Store or TestFlight build; you build and install it yourself
with Xcode (see [Build and install](#build-and-install)).

## What you need

- An iPhone on iOS 18 or later, and a Mac with Xcode 16 or later (built and tested with
  Xcode 27.2).
- A running Token Monitor hub: the desktop app's Settings → Multi-device Sync, or the
  Cloudflare Worker hub.
  - **Manual setup** (hub address and shared secret) works with released Token Monitor
    versions.
  - **Pairing with a code** needs the hub side of PR #1241, so for now it only works
    with a desktop app built from that pull request.

## Connect

**Manual setup.** On first launch, enter the hub address and the shared secret from the
desktop app's Settings → Multi-device Sync.

- Cloudflare Worker: `https://<name>.workers.dev`
- Node hub on your network: `http://<host>:17321`

**Pair with a desktop on the same network** (needs a desktop app built from PR #1241).
In the desktop app open Settings → Multi-device Sync → **Pair a phone**; it shows a
6-digit code and a `tokenmonitor://pair` link. In the app open Settings, pick the
desktop under **Nearby devices** and enter the code, or open the link. The phone then
holds a read-only device token instead of the hub's shared secret. iOS asks once for
Local Network access; discovery uses Bonjour (`_tokenmonitor._tcp`) and is
same-network only.

## How the app handles the shared secret

With manual setup the phone holds the hub's shared secret, which on the hub also allows
writes and deletes. The app itself only reads, and limits where the secret goes:

- **Read requests only**, with the secret in the `Authorization` header, never in the
  URL.
- **No clear text over the internet.** The secret goes over `https`, or over plain
  `http` only to a local-network address (private ranges, the `100.64.0.0/10` range
  Tailscale uses, `.local`, `.ts.net`, single-label names such as `http://nas:17321`).
  For plain `http` the app resolves the name itself, refuses anything that is not a
  local address, and connects to that address without a proxy, so a DNS answer pointing
  a "local" name at a public address does not get the secret. Redirects are never
  followed.
- **Plain `http` trusts the network.** It is unencrypted and does not prove who
  answers: on another Wi-Fi, whatever device holds that address or name receives the
  secret, and `100.64.0.0/10` is also carrier-grade NAT space when Tailscale is off. Use
  plain `http` only on networks you trust, and `https` otherwise.
- **Kept in the Keychain** (this device only, available after first unlock). The secret
  is stored together with the hub address it was entered for, and changing the address
  asks for it again. The device token is kept there too, with its hub binding in the
  app's settings. A reinstall
  starts unconfigured.
- **Pairing trusts the local network.** Bonjour records and pair links are not
  authenticated. A `tokenmonitor://pair` link shows the hub's name and every address
  pairing will try, and waits for you to confirm; pairing requests go only to local
  addresses. A paired phone tries the address that last answered before any Bonjour
  record, but a device on the same network can still pose as the hub while the real
  one is unreachable, and would then receive the read-only device token.

## Features

- **Home, Tools, Models and Analysis** pages with today, this month and all-time
  figures, and a share poster of your usage.
- **Home limits**: one card per limit account; long-press and drag to reorder, and hide
  accounts or pick windows in Settings.
- **Widgets**: small and medium home-screen widgets, and rectangular and circular
  lock-screen widgets. They show the data the app last fetched, shared through an App
  Group.
- English, 简体中文, 繁體中文 and 日本語, following the system language. Light and
  dark appearance.

## Build and install

`scripts/build.sh` runs the core package's tests and builds the app for the Simulator,
with build output in the git-ignored `.build/` folder. CI runs the same script on every
push and pull request:

```sh
scripts/build.sh test   # swift test for Core/
scripts/build.sh app    # unsigned Simulator build
```

To install on your iPhone:

1. Open `TokenMonitor.xcodeproj`. For both targets (`TokenMonitor` and
   `TokenMonitorWidgets`), choose your team under Signing & Capabilities. A free
   Personal Team works; its installs expire after 7 days.
2. Bundle identifiers and App Groups belong to one team, so pick your own: change the
   app's bundle identifier, set the widget's to the app's plus `.widgets`, and replace
   `group.io.github.mikaela0127.tokenmonitor` in both `.entitlements` files and in
   `Core/Sources/TokenMonitorCore/Store/AppGroup.swift`.
3. Turn on Developer Mode on the iPhone, select it as the run destination and run.

Debug builds launched with the argument `-TMScreenshotDemo` show the sample data instead
of connecting to a hub; that is how the screenshots above were taken.

## Layout

- `Core/`: Swift package with the models, JSON parsing, the credential rules, the
  network client, Keychain storage and the hub repository. No UI; `swift test` covers
  it.
- `App/`: the SwiftUI app (screens, UI kit, strings).
- `Widgets/`: the WidgetKit extension.

## Credits and license

The Android client this port follows was written by
[@1010628593](https://github.com/1010628593) in
[Javis603/token-monitor#1241](https://github.com/Javis603/token-monitor/pull/1241) for
[Token Monitor](https://github.com/Javis603/token-monitor) by Javis. MIT licensed, like
the upstream project; see [LICENSE](LICENSE).

# Unslop

Cleans up Viber on iOS: no ads, no bloat tabs, no promo nags.

Unslop is a small runtime tweak (a plain dylib, no Substrate or jailbreak needed) that you inject into a decrypted Viber IPA and sign with your own certificate.

> Unaffiliated with Viber or Rakuten. Contains no Viber code. For personal use on your own device. Use at your own risk; modified apps may break at any update, and Viber's terms may restrict modification.

## What it does

| Area | Effect |
|---|---|
| Ads | Disables chat-list, business-inbox and in-view ads, and the ad-placement feature flags |
| Tabs | Hides Explore, Stories, Marketplace, ChatGPT, Dating and Viber Pay tabs. Chats, Calls and More stay |
| Promos | Blocks remote promo banners and the ChatGPT login footer |
| Typing | Hides incoming typing / recording indicators (display only) |
| Native Look | System bars, SF Pro fonts and SF Symbols in place of Viber's fonts and icons, system colors (Light/Dark aware) |
| Native Chat | Flat, borderless bubbles in the accent color / neutral gray (gradients removed), plain system background, rounded capsule input field |
| Accent Color | Viber purple, any iOS system color or a custom color for buttons, links, badges and icons |
| Settings | Native settings, grouped by category like the iOS Settings app |

Unslop controls what your own Viber client sends and shows, including privacy options Viber sells in Viber Plus (planned, see [FEATURES.md](FEATURES.md)). It does not fake a paid subscription or unlock paid content that Viber delivers from its servers, such as sticker packs, Viber Out or eSIM.

Tested target: Viber 29.6.0 (iOS 16.4+). Other versions may work, but class names can change.

## Settings

Open Viber's own Settings (More > Settings) and tap **Unslop** at the end of the list. Features are grouped into categories, each with its own switches; changes apply after you relaunch Viber (the first screen has a Quit button).

[FEATURES.md](FEATURES.md) lists every feature, built and planned, with how well each one works.

<p>
  <img src="docs/settings-light.png" width="300" alt="Settings, light">
  <img src="docs/settings-dark.png" width="300" alt="Settings, dark">
</p>

`make preview` opens the settings screen in a booted iOS Simulator, so you can work on it without a device.

## Build

Requires macOS with Xcode. `ldid` is optional.

```bash
make            # builds build/Unslop.dylib
```

## Install

You need a decrypted Viber IPA (obtain it from your own app install) and a way to sign for your device.

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/inject.py Viber.ipa build/Unslop.dylib build/Viber-Unslop.ipa
```

Then sign and install with your own tooling, or from the command line. You need a development provisioning profile for your device; a wildcard profile (`TEAMID.*`) is enough.

```bash
scripts/resign.sh build/Viber-Unslop.ipa build/Viber-signed.ipa \
  embedded.mobileprovision "Apple Development: Your Name (TEAMID)"
xcrun devicectl device install app --device <UDID> build/Viber-signed.ipa
```

Like Watusi for WhatsApp, Unslop installs as a **duplicate with its own bundle ID** (`dev.unslop.viber` by default), next to the App Store app. Pass a different ID as the 5th argument, or `com.viber` to replace the App Store app (iOS only allows that after uninstalling it, which deletes its local data, including chats).

Viber stores data in an app group that a re-signed copy cannot hold. Unslop redirects the app group container into the app's own sandbox, and `resign.sh` updates the keychain group prefix, so no special capabilities are needed. App extensions are removed (they need their own profiles), and push notifications are unavailable with a development profile.

### Chats: back up and restore by hand

Viber's iCloud backup is locked to Viber's team, so a duplicate cannot read it. Unslop can instead save the app's data to one file and load it back, the same way Watusi handles WhatsApp:

- **Back Up Chats** (Unslop settings, long-press the tab bar): creates a `.unslopbak` file and opens the share sheet. Save it to Files, iCloud Drive or AirDrop it to yourself.
- **Restore Chats**: pick the file; Viber closes, and the restore is applied the next time it opens, before Viber loads its data.

Restore works on the same phone and Apple ID: Viber's keychain items are not part of the file. `make test-backup` runs a round-trip test in the iOS Simulator.

**One number, one phone.** Viber links an account to one phone. Signing in to the duplicate with the same number moves the account to it and signs the App Store copy out. History from the App Store copy cannot be exported to Unslop, so the duplicate starts empty (the chat list returns, messages do not). Start with a fresh Unslop install, and use Back Up Chats from then on.

## Limitations of sideloading

Re-signing with your own certificate is a platform limit, not an Unslop bug. A development certificate cannot grant entitlements that belong to Viber's team, so a re-signed Viber has:

- **No iCloud restore.** Viber's backup lives in Viber's iCloud container. A re-signed copy cannot read or write it, so a fresh install shows chats with no history. Back up, restore and back up again only in stock Viber.
- **No push notifications.**
- **Companion / linked-device sync.** Unlike Watusi with WhatsApp, Viber offers no way to link an iPhone copy as a second device, so there is no live sync with the App Store copy.

**Before you install:** make a Viber backup in stock Viber, and turn off Viber auto-backup while the re-signed app is installed. An empty backup would overwrite a good one.

Installs that keep Viber's original signature and entitlements avoid these limits. Unslop itself is a plain dylib, so it works with anything that can load one (a jailbreak, or tools that inject a dylib without re-signing the app).

## Debug

Unslop logs with the prefix `[Unslop]` in the device console. A line like `missing <Class> -<selector>` means a hook target was not found in your Viber version.

## How it works

On load, Unslop replaces methods through the Objective-C runtime:

- ad manager getters (`isFeatureEnabled`, `currentAdUpdates`, ...) return empty/off
- `FeatureSwitcherImpl.isEnabled` is forced off for ad-placement flags
- `UITabBarController setViewControllers:animated:` drops blocked tabs, matched by tab provider class name
- the remote-banner presenter and typing-manager handlers become no-ops

All targets live in `Sources/Unslop.m`; edit the lists at the top to change behavior.

## Contributing

Viber updates rename things. If a hook breaks, open an issue with your Viber version and the `[Unslop]` log lines, or send a PR updating the class names. Do not attach Viber binaries or class dumps.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

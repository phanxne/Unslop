# Features

The current state of every Unslop feature: what is built, what is planned, and how
well each one works. Names in the **Name** column match the Unslop settings screen
exactly. Features without a switch (buttons, build steps, background fixes) are
listed too.

Status key:

- **Works**: verified on a device signed into a real account.
- **Partial**: works, but some cases are not covered yet (see notes).
- **Untested**: built, not yet verified on a signed-in device.
- **Broken**: built, but does not work right now.
- **Planned**: not built yet. The name is the one it will get in settings.

Last updated: 2026-11-30

## Clean up

| Name | Status | Notes |
|---|---|---|
| Remove ads | Untested | Chat list ad managers and ad feature flags are off. Fix for the sponsored row on the More screen is built, not yet verified: the More tab ad manager never loads or reports an ad, and a More row that still holds an ad view is collapsed. |
| Remove promos | Untested | Remote banners and the ChatGPT login footer are hidden. Fix for the "Your News" card at the top of Chats is built, not yet verified: AI bot banner cards are hidden and closed through their own close button, so Viber removes the slot. |
| Hide typing indicators | Untested | Hides *incoming* typing and recording indicators only. |
| Hide ChatGPT | Untested | Hides the ChatGPT chat in Chats (pinned or suggested, matched by its name), the search entry point and the "Ask ChatGPT" banner and button, the "ChatGPT is now in Viber" launch screen and its tab variant, the campaign that opens the ChatGPT chat, the "Connect ChatGPT" footer, and ChatGPT rows on the More screen. The tab itself is dropped by the tab bar code. |
| Hide Viber Dating | Untested | Dating availability checks answer no, so the More row, the heart button in the Chats top bar, the Chats empty state item and dating badges are not built. The heart button view and the More row are also hidden directly as a fallback. The tab itself is dropped by the tab bar code. |
| Hide Viber Out | Untested | Collapses the More screen row, the free-call campaign item in Chats and Viber Out rows in Calls and contacts. Hides the Viber Out banner in contacts and the keypad promo. |
| Hide Viber Plus | Untested | Collapses the More screen row, skips the Viber Plus offer screen at launch and hides the sticker market promo banner. |
| Hide Viber eSIM | Untested | eSIM availability answers no, so the More screen is built without the row. The row is also collapsed if it still appears. |
| Hide Business Account | Untested | Collapses the business account rows (create and manage) on the More screen. |
| Skip profile prompt | Untested | Viber's launch sequence is told not to show the "Profile info / Enter your details" screen. Nothing is filled in or sent and profile data is unchanged. Not yet known whether the screen right after sign-in takes the same path. |

## Tabs

| Name | Status | Notes |
|---|---|---|
| Edit tab bar… | Planned | Row is in settings, opens an empty screen for now. Reorder, remove and add tabs (any Viber screen, e.g. Contacts, My Notes, Viber settings, Communities), pick the start tab, hide tab labels, rename and re-icon tabs. Replaces the old per-tab switches (Explore, Stories, Marketplace, ChatGPT, Dating, Viber Pay), which are no longer in settings; their stored values still apply until the editor lands. |

## Confirmations

| Name | Status | Notes |
|---|---|---|
| Confirm calls | Planned | Switch is in settings, no effect yet. Ask before starting a voice call. |
| Confirm video calls | Planned | Switch is in settings, no effect yet. Ask before starting a video call. |
| Confirm sending messages | Planned | Switch is in settings (on by default), no effect yet. Ask before a message is sent. |
| Confirm reactions | Planned | Switch is in settings, no effect yet. Ask before a reaction is sent. |

## Privacy

| Name | Status | Notes |
|---|---|---|
| Don't send typing | Planned | Switch is in settings, no effect yet. Others do not see you typing. |
| Hide online status | Planned | Switch is in settings, no effect yet. Others do not see you online or your last seen. |
| Don't send seen | Planned | Switch is in settings, no effect yet. Read messages without sending seen receipts. |
| Viber Plus privacy features | Planned | Find every Plus feature that is client-side only and add each one here by name. Paid server content (sticker packs, Viber Out, eSIM, subscription status) stays out of scope. |

## Appearance

| Name | Status | Notes |
|---|---|---|
| Native look | Untested | System bars and chat list fonts and colors. |
| Native chat | Untested | Flat system-style bubbles, rounded input field. |
| System accent | Untested | System blue instead of Viber purple. |

## Chats

| Name | Status | Notes |
|---|---|---|
| Back up chats… | Partial | Round-trip test passes in the Simulator (`make test-backup`). Not re-tested on a device since the WAL fix. |
| Restore chats… | Partial | Same as above. Staged and applied on the next launch, before Viber opens its data. |

## Settings

| Name | Status | Notes |
|---|---|---|
| Export settings… | Planned | Row is in settings, no effect yet. Save Unslop settings, including the tab bar layout, to a file. |
| Import settings… | Planned | Row is in settings, no effect yet. Load Unslop settings from a file. |

## Other buttons

| Name | Status | Notes |
|---|---|---|
| Quit Viber | Works | Settings changes apply on the next launch. |
| Source code | Works | Opens the GitHub repository. |

## Built-in functionality (no switch)

| Feature | Status | Notes |
|---|---|---|
| Settings button | Works | Gear button floating above the tab bar opens Unslop settings. |
| Sign-in / activation | Works | Needs the push-enabled signing below. Without it, Viber refuses to activate. |
| Push-enabled signing (`APS_ENV`) | Works | `resign.sh` adds `aps-environment` when `APS_ENV` is set. Needs an explicit App ID profile with Push. Activation works with it; whether message notifications arrive is not verified. |
| App group fallback | Works | Redirects Viber's shared container into the app's own sandbox. |
| Siri stub | Works | Stops the "Add to Siri" long-press crash in re-signed builds. |
| Pinned signing (`make install`) | Works | Keeps the keychain group stable between builds so the login survives updates. |
| Touch lock (development) | Works | Ignores the real touchscreen inside Viber while UI automation drives it, for phones with ghost touches. Off unless a fresh `Library/unslop-touchlock` heartbeat file (expires after 10 minutes) or the `-unslop.touchblock` launch argument names the touchscreen's sender ID. |
| Companion mode | Broken | Launch argument `-unslop.companion YES` only, never stored. Linking needs a live camera QR scan, so it cannot pair. |

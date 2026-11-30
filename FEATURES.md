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
| Remove ads | Partial | Chat list ad managers and ad feature flags are off. The More tab ad manager never loads an ad, so the sponsored More row is gone (verified on a signed-in device). The ad / Viber Out slot above the Calls / Contacts list and the space reserved for it are gone (verified on a signed-in device). |
| Remove promos | Partial | Remote banners and the ChatGPT login footer are hidden. Verified on a signed-in device: no AI bot card at the top of Chats ("Your News"), no "Your News" row on the More screen, Braze marketing banners are never loaded and their slot collapses. The Sticker Market row and its section on the More screen are gone (verified on a signed-in device). Not yet verified: Braze in-app pop-ups are dropped before they are shown. |
| Hide typing indicators | Untested | Hides *incoming* typing and recording indicators only. |
| Hide ChatGPT | Partial | Verified on a signed-in device: no ChatGPT chat in Chats (pinned or suggested, matched by its name), no "ChatGPT is now in Viber" launch screen, no ChatGPT rows on the More screen, no "Make the most of ChatGPT in Viber" card at the top of More (a Braze banner, never loaded, slot collapsed). Not yet verified: the search entry point and "Ask ChatGPT" banner and button, the tab variant of the launch screen, the campaign that opens the ChatGPT chat, the "Connect ChatGPT" footer. The tab itself is dropped by the tab bar code. |
| Hide Viber Dating | Partial | Dating availability checks answer no, and the heart button view and More row are also hidden directly. Verified on a signed-in device: no More row, no heart button in the Chats top bar. Not yet verified: the "Viber Dating is here!" pop-up at launch (dropped if it is a Braze in-app message that mentions Dating; dating splash, intro, pop-up and promo screens are never presented), Chats empty state item and dating badges. The tab itself is dropped by the tab bar code. |
| Hide Viber Out | Partial | Verified on a signed-in device: no More screen row, the banner box above the Calls / Contacts list and the space reserved for it are gone. Not yet verified: the Contacts screen shows only the Invite Friends header, without the "Viber Out Credit / Buy Credit" block or the Viber Out search header; the free-call campaign item in Chats, Viber Out rows in Calls and contacts, and the keypad promo. |
| Hide Viber Plus | Partial | Verified on a signed-in device: no More row, no Caller ID row, no Viber Plus offer screen at launch. Not yet verified: the sticker market promo banner is hidden. |
| Hide Viber eSIM | Works | eSIM availability answers no, so the More screen is built without the row. The row is also collapsed if it still appears. |
| Hide Business Account | Works | Collapses the business account rows (create and manage) on the More screen. |
| Skip profile prompt | Partial | Viber's launch sequence is told not to show the "Profile info / Enter your details" screen (no prompt at launch, verified on a signed-in device). Nothing is filled in or sent and profile data is unchanged. Not yet verified for the screen right after a fresh sign-in. |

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

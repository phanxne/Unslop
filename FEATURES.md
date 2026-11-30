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
| Remove ads | Partial | Chat list ad managers and ad feature flags are off. A sponsored row still showed on the More screen. |
| Remove promos | Partial | Remote banners and the ChatGPT login footer are hidden. The "Your News" card at the top of Chats still shows. |
| Hide typing indicators | Untested | Hides *incoming* typing and recording indicators only. |
| Hide ChatGPT | Planned | Switch is in settings, no effect yet. Remove ChatGPT everywhere: tab, pinned chat, search entry, banners, Connect card, the "ChatGPT is now in Viber" popup. Also keeps it out of Edit tab bar…. |
| Hide Viber Dating | Planned | Switch is in settings, no effect yet. Tab, More screen row, chat list heart button, dating banners. Also keeps it out of Edit tab bar…. |
| Hide Viber Out | Planned | Switch is in settings, no effect yet. More screen row and call upsells. |
| Hide Viber Plus | Planned | Switch is in settings, no effect yet. More screen row and premium upsells. |
| Hide Viber eSIM | Planned | Switch is in settings, no effect yet. More screen row. |
| Hide Business Account | Planned | Switch is in settings, no effect yet. More screen row. |
| Skip profile prompt | Planned | The "Profile info / Enter your details" screen that opens on sign-in and sometimes on launch. |

## Tabs

| Name | Status | Notes |
|---|---|---|
| Edit tab bar… | Untested | Simulator only (fake tab bar): reorder, remove, add, rename, re-icon (SF Symbols picker), start tab, hide tab labels, reset; applies when leaving the editor. Chats and More cannot be removed; up to 5 tabs. Viber's own tabs can be re-added; extra tabs: Contacts (Viber's contacts list in its own tab), Viber Settings and My Notes (shortcut tabs that open the screen where Viber shows it). ChatGPT and Dating stay out while Hide ChatGPT / Hide Viber Dating is on. The old per-tab switches seed the first layout. Not yet tried inside Viber. |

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
| Export settings… | Untested | Simulator only: saves every Unslop switch and the tab bar layout to `Unslop Settings.json` and opens the share sheet. Leaves out companion mode, touch lock and backup state. |
| Import settings… | Untested | Simulator only: picks a JSON file, checks format, version, known keys and types, asks "Import settings?" with a count, writes them and offers to quit Viber. Unknown or excluded keys are skipped. |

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

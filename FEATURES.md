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

Last updated: 2026-11-29

## Clean up

| Name | Status | Notes |
|---|---|---|
| Remove ads | Partial | Chat list ad managers and ad feature flags are off. A sponsored row still showed on the More screen. |
| Remove promos | Partial | Remote banners and the ChatGPT login footer are hidden. The "Your News" card at the top of Chats still shows. |
| Hide typing indicators | Untested | Hides *incoming* typing and recording indicators only. |

## Tabs

Turn a tab off to remove it from the tab bar.

| Name | Status | Notes |
|---|---|---|
| Explore | Untested | |
| Stories | Untested | |
| Marketplace | Untested | |
| ChatGPT | Untested | |
| Dating | Untested | |
| Viber Pay | Untested | |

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
| Companion mode | Broken | Launch argument `-unslop.companion YES` only, never stored. Linking needs a live camera QR scan, so it cannot pair. |

## Planned

| Name | Section | Notes |
|---|---|---|
| Hide ChatGPT | Clean up | Remove ChatGPT everywhere: tab, pinned chat, search entry, banners, Connect card. |
| Hide Viber Dating | Clean up | More screen row, chat list heart button, dating banners. |
| Hide Viber Out | Clean up | More screen row and call upsells. |
| Hide Viber Plus | Clean up | More screen row and premium upsells. |
| Hide Viber eSIM | Clean up | More screen row. |
| Hide Business Account | Clean up | More screen row. |
| Confirm calls | Confirmations | Ask before starting a voice call. |
| Confirm video calls | Confirmations | Ask before starting a video call. |
| Confirm sending messages | Confirmations | Ask before a message is sent. |
| Confirm reactions | Confirmations | Ask before a reaction is sent. |
| Don't send typing | Privacy | Others do not see you typing. Client-side: stop sending the typing event. |
| Hide online status | Privacy | Others do not see you online or your last seen. |
| Don't send seen | Privacy | Read messages without sending seen receipts. |
| Viber Plus privacy features | Privacy | Find every Plus feature that is client-side only and add each one here by name. Paid server content (sticker packs, Viber Out, eSIM, subscription status) stays out of scope. |
| Export settings… | Settings | Save Unslop settings to a file. |
| Import settings… | Settings | Load Unslop settings from a file. |

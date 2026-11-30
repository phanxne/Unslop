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
| Edit tab bar… | Planned | Row is in settings, opens an empty screen for now. Reorder, remove and add tabs (any Viber screen, e.g. Contacts, My Notes, Viber settings, Communities), pick the start tab, hide tab labels, rename and re-icon tabs. Replaces the old per-tab switches (Explore, Stories, Marketplace, ChatGPT, Dating, Viber Pay), which are no longer in settings; their stored values still apply until the editor lands. |

## Confirmations

| Name | Status | Notes |
|---|---|---|
| Confirm calls | Untested | Asks "Start voice call?" (Cancel / Call) before Viber dials. Hooks Viber's call service, which every call button goes through: chat header, contact info, Calls tab, call-back buttons, keypad, group calls, "call again", system call intents, and joining an ongoing group call ("Join group call?"). Viber Out calls are asked too. |
| Confirm video calls | Untested | Asks "Start video call?" (Cancel / Call) before Viber dials a video call. Same entry points as Confirm calls. |
| Confirm sending messages | Untested | Asks "Send message?" (Cancel / Send). Covers the composer's send button and Enter key (text, edits, and photos or videos picked in the composer gallery), silent send, and stickers, GIFs and Bitmoji. Cancel leaves the typed text untouched. Not covered yet: voice and video messages, the send button inside the media editor, AI reply suggestions, forwarding, sharing from other apps. |
| Confirm reactions | Untested | Asks "Send reaction?" (Cancel / React) on every reaction tap in a chat (reaction menu, double tap, reaction capsule, media viewer), before Viber changes anything. Removing a reaction is asked too. For the "more reactions" emoji picker in 1:1 chats it asks before the picker opens. |

## Privacy

| Name | Status | Notes |
|---|---|---|
| Don't send typing | Untested | Drops outgoing typing and voice/video recording events, 1:1 and groups, at the last step before Viber's network library. Incoming indicators are unchanged. This is the same thing Viber Plus "Hide typing" does, which is client-side only. Viber itself sends no typing in bot chats (nothing to block there). Temporary `priv: typing diag` log lines show each layer of the typing path. |
| Hide online status | Untested | Always tells the server the app is in the background (Viber shows you online only while the app reports foreground), at sign-in and on every app state change. The connection is not touched. Last seen can still update when you connect or disconnect; Viber Plus "Invisible mode" is a server setting tied to the subscription and is not used. Needs a second account to confirm the effect, and a check that messages still arrive live while the app is open. First device test: the blocked line never appeared, so the foreground report does not reach these methods on the tested paths. Temporary `priv: online diag` log lines trace the app-mode path to find the real one. |
| Don't send seen | Untested | Blocks the read sync Viber sends when you read a 1:1 or group chat, which is what shows "Seen" to the sender. Chats still show as read on this device. Side effect: your other devices (desktop, tablet) do not learn that a chat was read. Not covered: business chat previews, seen events for disappearing media. |
| Delete without trace | Planned | Viber Plus feature. Deleting a message sends a "silent" flag so no "message deleted" notice is shown. The flag is set by the client; whether the server accepts it without Plus must be checked in a test chat first. |
| Leave groups silently | Planned | Viber Plus feature. Leaving a group sends a "silent" flag. Same server check as above. |
| Edit without trace | Planned | Viber Plus feature. Edits a message without the "edited" label. Needs recon of how the flag is sent and whether the server accepts it without Plus. |

## Appearance

| Name | Status | Notes |
|---|---|---|
| Native look | Untested | System bars and chat list fonts and colors. |
| Native chat | Untested | Flat system-style bubbles, rounded input field. |
| System accent | Untested | System blue instead of Viber purple. |
| App icon… | Planned | Viber Plus "unique app icons". The alternate icons already ship inside Viber (AppIcon2 to AppIcon11), so Unslop can switch them itself. |

## Chats

| Name | Status | Notes |
|---|---|---|
| Back up chats… | Partial | Round-trip test passes in the Simulator (`make test-backup`). Not re-tested on a device since the WAL fix. |
| Restore chats… | Partial | Same as above. Staged and applied on the next launch, before Viber opens its data. |
| Transcribe voice messages | Planned | Viber Plus "voice to text" uses Viber's server. Unslop can do its own on-device transcription with Apple's Speech framework. |
| Voice changer | Planned | Viber Plus voice effects for voice messages. Needs recon of whether the effects are applied on the device. |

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

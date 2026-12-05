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

Last updated: 2026-12-05

## General

| Name | Status | Notes |
|---|---|---|
| Unslop enabled | Works | Master switch, on by default. Off: from the next launch Viber runs unchanged; only the Unslop row in Viber's Settings (and the development touch lock) is installed, so Unslop can be turned back on. The Siri stub and app group fallback still run, since a re-signed Viber cannot start without them. Verified on a signed-in device: while off, Viber looks and behaves as stock with only the Unslop row in its Settings, which still opens Unslop; switching it back on brings every hook back at the next launch. |

## Clean Up

| Name | Status | Notes |
|---|---|---|
| Remove ads | Works | Chat list ad managers and ad feature flags are off. The More tab ad manager never loads an ad, so the sponsored More row is gone. The ad / Viber Out slot above the Calls / Contacts list and the space Viber reserves for it are removed. Verified on a signed-in device. |
| Remove promos | Partial | Remote banners and the ChatGPT login footer are hidden. Verified on a signed-in device: no AI bot card at the top of Chats ("Your News"), no "Your News" row on the More screen, Braze marketing banners are never loaded and their slot collapses. The Sticker Market row on the More screen is collapsed with its section (verified). Not yet verified: Braze in-app pop-ups are dropped before they are shown. |
| Hide typing indicators | Untested | Hides *incoming* typing and recording indicators only. |
| Hide ChatGPT | Partial | Verified on a signed-in device: no ChatGPT chat in Chats (pinned or suggested, matched by its name), no "ChatGPT is now in Viber" launch screen, no ChatGPT rows on the More screen, no "Make the most of ChatGPT in Viber" card at the top of More (a Braze banner, never loaded, slot collapsed). Not yet verified: the search entry point and "Ask ChatGPT" banner and button, the tab variant of the launch screen, the campaign that opens the ChatGPT chat, the "Connect ChatGPT" footer. The tab itself is dropped by the tab bar code. Verified on a signed-in device: no ChatGPT row in Viber's Settings screen. AI Remix in the media editor is turned off: no "Create your own Remix Image" sheet and no "Perfect it, powered by ChatGPT" bar (verified on a signed-in device). |
| Hide Viber Dating | Partial | Dating availability checks answer no, and the heart button view and More row are also hidden directly. Verified on a signed-in device: no More row, no heart button in the Chats top bar. Not yet verified: the "Viber Dating is here!" pop-up at launch (dropped if it is a Braze in-app message that mentions Dating; dating splash, intro, pop-up and promo screens are never presented), Chats empty state item and dating badges. The tab itself is dropped by the tab bar code. Verified on a signed-in device: no Viber Dating row in Viber's Settings screen. ||
| Hide Viber Out | Partial | Verified on a signed-in device: no More screen row, the banner box above the Calls / Contacts list is hidden. The empty space left by that box is removed too (verified). The "Viber Out Credit / Buy Credit" header on the Contacts screen is gone (verified). On the Calls screen, contacts who are not on Viber no longer show the green Viber Out call button or the "Viber Out call" subtitle; Viber users keep their free call and video buttons (verified). The "Viber Out Call" row in the menu that opens when you tap a chat's name is removed, and the menu closes up with no empty space; the other rows still open the right screens (verified). Not yet verified: the free-call campaign item in Chats and the keypad promo. |
| Hide Viber Plus | Partial | Verified on a signed-in device: no More row, no Caller ID row, no Viber Plus offer screen at launch. Not yet verified: the sticker market promo banner is hidden. Verified on a signed-in device: no Viber Plus row in Viber's Settings screen. ||
| Hide Viber eSIM | Works | eSIM availability answers no, so the More screen is built without the row. The row is also collapsed if it still appears. |
| Hide Business Account | Works | Collapses the business account rows (create and manage) on the More screen. |
| Hide call buttons | Works | Takes the voice, video and group call buttons out of the chat header before Viber lays it out, so the title uses the space. Any call button that reaches the header another way is hidden (no gap). The group call tip that points at the button is not shown. Calls from the contact info screen and the Calls tab are unchanged. Verified on a signed-in device: 1:1 and group chat headers show no call buttons. |
| Hide camera button | Works | Hides the camera button at the top of Chats (hidden bar item, no gap, no camera tip) and removes the camera button from the chat input bar (both input field designs). Verified on a signed-in device: no camera button at the top of Chats or in the chat input bar. Not yet checked whether Viber then lists the camera in the input bar's + menu. |
| Skip profile prompt | Partial | Viber's launch sequence is told not to show the "Profile info / Enter your details" screen (no prompt at launch, verified on a signed-in device). Nothing is filled in or sent and profile data is unchanged. Not yet verified for the screen right after a fresh sign-in. |

## Tab Bar

| Name | Status | Notes |
|---|---|---|
| Edit tab bar… | Works | Reorder, remove, add, rename, re-icon (SF Symbols picker), start tab, hide tab labels, reset; applies live when leaving the editor. Chats and More cannot be removed; up to 5 tabs. Viber's own tabs can be re-added; extra tabs: Contacts (Viber's contacts list in its own tab), Viber Settings and My Notes (shortcut tabs that open the screen on the More tab). ChatGPT and Dating stay out while Hide ChatGPT / Hide Viber Dating is on. The old per-tab switches seed the first layout. Start tab Automatic reopens the tab used last, by tab rather than by position, so it stays right after a reorder. Verified on a signed-in device: reorder, rename, icon, hidden labels, start tab, Automatic, adding and removing tabs (Contacts, My Notes, Viber Settings shortcuts open their screens), reset back to Viber's order, names and icons, all kept after relaunch. |

## Confirmations

| Name | Status | Notes |
|---|---|---|
| Confirm calls | Untested | Asks "Start voice call?" (Cancel / Call) before Viber dials. Hooks Viber's call service, which every call button goes through: chat header, contact info, Calls tab, call-back buttons, keypad, group calls, "call again", system call intents, and joining an ongoing group call ("Join group call?"). Viber Out calls are asked too. Hooks install on a signed-in device; the dialog itself is not yet tried there. |
| Confirm video calls | Untested | Asks "Start video call?" (Cancel / Call) before Viber dials a video call. Same entry points as Confirm calls. Hooks install on a signed-in device; the dialog itself is not yet tried there. |
| Confirm sending messages | Partial | Asks "Send message?" (Cancel / Send). Covers the composer's send button and Enter key (text, edits, and photos or videos picked in the composer gallery), silent send, stickers, GIFs and Bitmoji, voice and video messages (asked once the recording ends; Cancel drops the recording), the media editor's send button, AI reply suggestions and sharing a contact card. Forwarding asks "Forward message?" (Cancel / Forward); after Cancel the chat picker stays open with Done working again. Cancel leaves the typed text untouched. Verified on a signed-in device in My Notes: typed text, a voice message, the media editor and a forward each ask once, Cancel sends nothing and the allowed action sends once; a photo picked in the composer gallery asks once, not twice. Not covered yet: sharing from other apps. Not yet tried on a device: AI reply suggestions, contact cards, stickers, GIFs. |
| Confirm reactions | Untested | Asks "Send reaction?" (Cancel / React) on every reaction tap in a chat (reaction menu, double tap, reaction capsule, media viewer), before Viber changes anything. Removing a reaction is asked too. For the "more reactions" emoji picker in 1:1 chats it asks before the picker opens. Hooks install on a signed-in device; the dialog itself is not yet tried there. |

## Privacy

| Name | Status | Notes |
|---|---|---|
| Allow screenshots | Untested | In disappearing-message chats Viber tells the other person when you take a screenshot or record the screen. Unslop stops this inside Viber's chat screen and disappearing-messages code, so no notice is built, stored for retry or sent, and nothing appears in the chat; the system screenshot notification is left alone for the rest of the app. Viber does not black out chats while capturing. Viber Pay card details and Viber Dating keep their own capture protection. Logs show "priv: blocked screenshot notice" in a disappearing chat; needs a disappearing chat with a second account to confirm. |
| Don't send typing | Works | Drops outgoing typing and voice/video recording events, 1:1 and groups, at the last step before Viber's network library. Incoming indicators are unchanged. This is the same thing Viber Plus "Hide typing" does, which is client-side only. Verified on a signed-in device: typing in a 1:1 chat reached Viber's network step and was dropped every time. Bot chats and My Notes never send typing at all. |
| Hide online status | Partial | Always tells the server the app is in the background (Viber shows you online only while the app reports foreground), at sign-in and on every app state change. The connection is not touched. Last seen can still update when you connect or disconnect; Viber Plus "Invisible mode" is a server setting tied to the subscription and is not used. Needs a second account to confirm the effect, and a check that messages still arrive live while the app is open. On a signed-in device every foreground report is replaced with background, on a cold launch, at sign-in and when the app comes back from the background (verified in logs). Not yet checked from a second account: that you never show online, and that messages still arrive live while the app is open. |
| Don't send seen | Partial | Blocks the read sync Viber sends when you read a 1:1 or group chat, which is what shows "Seen" to the sender. Chats still show as read on this device. Side effect: your other devices (desktop, tablet) do not learn that a chat was read. Not covered: business chat previews, seen events for disappearing media. Verified on a signed-in device from logs: opening a chat with unread messages blocked the read sync. Not yet confirmed from the sender's side. The switch is now read live by the hook; per-chat exceptions and Send seen when I reply build on it (rows below, untested). |
| Send seen when I reply | Partial | While Don't send seen is on, sending or reacting in a chat lets that chat's held read receipt go out. A cancelled confirmation sends nothing. Verified on a signed-in device: the hook runs after a confirmed send (My Notes, nothing held there). Not yet verified: a real chat with an unread message. |
| Seen exceptions… | Partial | Chats that always send seen while Don't send seen is on, or never send seen while it is off. Added with a switch at the bottom of Viber's Chat Info & Settings screen; listed in Unslop with swipe to remove. Verified on a signed-in device: the switch appears, the empty lists show, a blocked read in a 1:1 chat matches the open chat, a group on the Always list sends seen when opened while Don't send seen is on, and swiping a chat off the list removes it. Not yet verified: a chat on the Never list blocking seen while Don't send seen is off. |
| Delete without trace | Planned | Viber Plus feature. Deleting a message sends a "silent" flag so no "message deleted" notice is shown. The flag is set by the client; whether the server accepts it without Plus must be checked in a test chat first. |
| Leave groups silently | Planned | Viber Plus feature. Leaving a group sends a "silent" flag. Same server check as above. |
| Edit without trace | Planned | Viber Plus feature. Edits a message without the "edited" label. Needs recon of how the flag is sent and whether the server accepts it without Plus. |

## Messages

Kept on this phone only (`Library/Application Support/Unslop/History.plist`, included in chat backups). Nothing is sent, resent or acknowledged differently.

| Name | Status | Notes |
|---|---|---|
| Keep deleted messages | Untested | When a contact or group member deletes a message for everyone, the incoming delete event is noted, and Viber's step that applies it to the local database is told the message does not exist, so it changes nothing. The message stays, with "🗑 Deleted" before the time in its bubble. Only messages you received are kept; your own messages and your own deletions behave normally. Viber still acknowledges the delete to the server as usual. Tied to Viber 29.6.0: the apply step is matched by its exact code location and the feature turns itself off (logged as missing) on any other build. Not covered: communities and channels. Not yet verified on a device: that the message stays and the marker shows (it may need the chat to be reopened). |
| Keep edit history | Untested | Before Viber replaces the text of a received message with an edited one, the earlier text is saved. Long-press the message and choose "Edit history" to see earlier versions with times. Edits of your own messages are not recorded. Not yet verified on a device: that edits are recorded and the menu item appears and opens. |
| Keep disappearing messages | Untested | Viber deletes expired timed messages after looking up messages whose timer has passed. That lookup leaves out received messages, so they stay, with "⏱ Expired" before the time in their bubble. Your own timed messages still disappear. Not covered: secret chats. Not yet verified on a device: that expired messages stay visible in the chat (Viber's bubble may still hide them) and the marker shows. |
| Transcribe voice messages | Planned | Viber Plus "voice to text" uses Viber's server. Unslop can do its own on-device transcription with Apple's Speech framework. |
| Voice changer | Planned | Viber Plus voice effects for voice messages. Needs recon of whether the effects are applied on the device. |

## Appearance

| Name | Status | Notes |
|---|---|---|
| Native look | Works | System bars and chat list colors. The tab bar shrinks to a small glass capsule while a list scrolls down (iOS 26 and later). Viber's settings-type screens (Settings and every page under it, More, chat info) are inset grouped lists with the system grouped colors, like the iOS Settings app; Viber's divider strips between groups are hidden. The icons of Viber's Settings and More rows are iOS Settings tiles (a white SF Symbol on a rounded square of a system color), and so is the Unslop row. Chats: the folder chips give way to a filter button in the navigation bar with a menu of the folders (and New Folder), as in Messages and Mail; the folder in use shows under the title and fills the button. Chat rows are laid out like Messages: an accent dot for unread chats instead of counts, the name in semibold, the time and a chevron at the top right, two lines of preview, separators under the text; the last message's check marks, the call back button and AI Remix badges are hidden. Every font Viber asks for by name becomes SF Pro (SF Mono for monospaced fonts) at the same size and weight; emoji and icon fonts are left alone. Viber's icons are replaced by the matching SF Symbol in the original icon's size, so layouts stay as they were: about 1,500 icons, with their pressed, selected and dark-theme copies (hand-tuned table in `Native.m`, the rest in `Symbols.m`). Plain icons keep their color; Viber's colored circle icons keep the circle and its color with a white SF Symbol inside. Verified on a signed-in device: tab bar, Chats header and chat list, Calls (contacts, recent, header buttons), More screen, Viber's Settings screen, chat header, chat bar and attachment menu, message menu, chat info, media viewer and media gallery. Message status: sent is a checkmark, delivered a circled checkmark, seen a filled circled checkmark in the accent color (verified in the chat list). Left as Viber draws them: brand logos, flags and currency badges, emoji reactions, photos and illustrations, animation frames, unread count badges, and web content in Explore. Most newly mapped icons sit on screens not opened on the device yet (Viber Pay, business, dating, Viber Out, sticker creator, calls in progress). The launch argument `-unslop.iconlog YES` lists icons that have no symbol yet, in the console and in `Library/Caches/unslop-icons.txt`. |
| Native chat | Works | Flat system-style bubbles, rounded input field, plain system background instead of Viber's chat wallpapers. Verified on a signed-in device. |
| Accent color | Works | Viber (its own purple, unchanged), the iOS system colors (Blue, the default, Indigo, Purple, Pink, Red, Orange, Yellow, Green, Mint, Teal, Cyan, Graphite) or any color from the system color picker. Viber's purples are built in code, so Unslop moves every color in Viber's purple range to the accent as it is created (Viber's main purple lands on the accent, other shades keep their distance), recolors small icons whose purple is baked into the image, and hue-shifts the animated camera button on Chats. Large images such as illustrations and photos are left alone. Replaces the old System accent switch: off there becomes Viber, on becomes Blue. Verified on a signed-in device: Blue, Green, a custom color and Viber after relaunch (Chats header, camera button, tab bar, More screen icons, switches). |
| App icon… | Works | Viber Plus "unique app icons". The alternate icons ship inside Viber and are listed in its Info.plist, so Unslop shows them all (Default plus each named icon, with real-color previews) and switches with the system alternate-icon API; iOS shows its own short notice. Nothing is downloaded. Verified on a signed-in device: changed to another icon and back to Default. |

## Backup & Restore

| Name | Status | Notes |
|---|---|---|
| Back up chats… | Partial | Round-trip test passes in the Simulator (`make test-backup`). Not re-tested on a device since the WAL fix. |
| Restore chats… | Partial | Same as above. Staged and applied on the next launch, before Viber opens its data. |
| Export settings… | Works | Saves every Unslop switch, the accent color and the tab bar layout to `Unslop Settings.json` and opens the share sheet. Leaves out companion mode, touch lock and backup state. Verified on a signed-in device: saved to Files. |
| Import settings… | Works | Picks a JSON file, checks format, version, known keys and types, asks "Import settings?" with a count, writes them, refreshes the settings screen and offers to quit Viber. Unknown or excluded keys are skipped. Verified on a signed-in device: a changed switch came back from the exported file. |

## Other buttons

| Name | Status | Notes |
|---|---|---|
| Quit Viber | Works | Settings changes apply on the next launch. |
| Source code | Works | Opens the GitHub repository. |

## Built-in functionality (no switch)

| Feature | Status | Notes |
|---|---|---|
| Unslop row in Settings | Works | An "Unslop" row at the end of Viber's own Settings screen opens Unslop's settings inside Viber's navigation. Installed even when Unslop is off or in safe mode. Only if Viber's Settings screen is not found (a Viber update renamed it) does a floating gear button above the tab bar appear instead. Verified on a signed-in device: the row is there and opens Unslop, with Unslop on and off. |
| Settings categories | Works | Unslop's settings are grouped like the iOS Settings app: Clean Up, Tab Bar, Confirmations, Privacy, Messages, Appearance and Backup & Restore, each with an SF Symbol icon, plus the master switch, Quit Viber and About on the first screen. The screens are SwiftUI (inset grouped `List`, `Toggle`, `NavigationLink`, `ColorPicker`, system alerts and file importer) pushed onto Viber's navigation stack. Verified on a signed-in device: every category opens, switches save, Accent color picks and shows its checkmark, the Tab Bar editor opens inside the SwiftUI page. |
| UI dump (development) | Works | Launch argument `-unslop.uidump YES` writes each screen's view controller and the view classes it is built from to `Library/Caches/unslop-ui.txt` (class names and sizes only), to tell Viber's own controls from UIKit ones for the native makeover. With it, `-unslop.uitree <view controller class>` adds that screen's view tree with frames (one cell of each kind in full), and `-unslop.classinfo <class>` a class's ivars, properties and methods. Names, frames and types only, never text. Verified on a signed-in device. |
| Safe mode | Works | Crash-loop protection. Each launch is counted and the count is cleared after 15 seconds in the foreground, when you leave Viber, or after a background launch. After 3 launches in a row that end before that, the next launch switches Unslop off, installs no hooks (the Unslop row in Settings only) and asks "Turn Unslop back on" / "Keep off". Test with the launch argument `-unslop.safemode YES`. Verified on a signed-in device with that argument: Viber starts stock with the alert; "Keep off" keeps Unslop off on later launches without asking again. |
| Sign-in / activation | Works | Needs the push-enabled signing below. Without it, Viber refuses to activate. |
| Push-enabled signing (`APS_ENV`) | Works | `resign.sh` adds `aps-environment` when `APS_ENV` is set. Needs an explicit App ID profile with Push. Activation works with it; whether message notifications arrive is not verified. |
| App group fallback | Works | Redirects Viber's shared container into the app's own sandbox. |
| Siri stub | Works | Stops the "Add to Siri" long-press crash in re-signed builds. |
| Pinned signing (`make install`) | Works | Keeps the keychain group stable between builds so the login survives updates. |
| Touch lock (development) | Works | Ignores the real touchscreen inside Viber while UI automation drives it, for phones with ghost touches. Off unless a fresh `Library/unslop-touchlock` heartbeat file (expires after 10 minutes) or the `-unslop.touchblock` launch argument names the touchscreen's sender ID. |
| Companion mode | Broken | Launch argument `-unslop.companion YES` only, never stored. Linking needs a live camera QR scan, so it cannot pair. |

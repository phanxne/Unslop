# Native rebuild plan

Follows [native-review.md](native-review.md) and its decisions. Goal: every screen copies its
Apple counterpart and is built only from stock SwiftUI and UIKit components, filled with
Viber's data. Restyling Viber's views is not enough.

## How a rebuilt screen works

- **Viber's controller stays, its view goes.** Unslop hooks the screen's view controller,
  hides Viber's views and adds a `UIHostingController` child that fills the screen. Navigation,
  presentation and lifecycle stay Viber's, so pushes, back swipes, deep links and state
  restoration keep working.
- **Data in, actions out.** A small Objective-C adapter per screen reads Viber's own model
  (its view model, data source or Core Data objects) into plain values for SwiftUI, and
  observes changes. Every action (open chat, call, mute, block, send) calls the same Viber
  method its old button called, never a reimplementation. That keeps encryption, sync and
  server rules Viber's.
- **Shared parts** live in one Swift file: monogram avatars, Contacts-style action buttons,
  Settings-style rows and tiles, the switch color, and accessibility helpers.
- **One switch per screen** under Appearance while it is being built ("Native Chat Info",
  "Native Calls", ...), so a screen can be turned off without losing the rest. The switches
  fold into Native Look and Native Chat once each screen works on the device.
- **Discovery first.** For each screen: `-unslop.uidump` and `-unslop.uitree` for its views,
  the controller's methods and its data source for the model, before writing any UI.

## Phase 0: Critical fixes on today's screens

1. **Glass off the content layer.** Native Chat hides the forward and like circles beside
   media, as Messages has none; forwarding and reacting stay in the message menu. Remove the
   `MessageViewForwardIcon` and side action glass from `Buttons.m`.
2. **Scroll edge effect.** Find what blocks the system top edge effect on Chats, chat info,
   Settings and the conversation (Viber's fade and background views, opaque bar appearance in
   `Theme.m`), remove it, and give grouped lists their top inset.
3. **Tab bar expands at the top.** Find why the minimized tab bar stays minimized
   (`Theme.m` `minimizeTabBar`): likely the tracked scroll view is not the list. Set the
   content scroll view for each tab and check that the tab buttons keep their labels for
   VoiceOver.
4. **Dynamic Type.** Map Viber's font sizes to the nearest text style and scale them with
   `UIFontMetrics` (`Native.m`, `ChatRows.m`, `ChatChrome.m`). Check every screen at the
   largest accessibility size and fix clipping in Viber's fixed-height cells.
5. **Monochrome.** Back chevron, bar glyphs, subtitles and icons in label colors; accent only
   for send, the unread dot, the selected tab, links and selection. New setting
   Appearance > "Switch Color", default system green, applied to every `UISwitch` and other
   action colors. The More tab badge shows a count or nothing.

Item 5 of the review (small unlabeled chat info buttons) is fixed by phase 1 instead of on
Viber's view.

*Done (2026-12-06):* forward shortcut and empty reaction hearts hidden, banner-only glass;
Switch Color; label-colored back chevrons (Viber's back picture dropped), bar glyphs, plain
icons and non-control accent text; badge as a number or nothing; Dynamic Type through
`UIFontMetrics` for every fixed size from the app's own code (Viber already scales some fonts
itself, so those are passed through unscaled first, or UIKit throws); each screen's main list
named as its content scroll view, so the tab bar minimizes and expands on Calls and More too;
a gap above Viber's first group when it has no header. Findings: the minimized tab bar was not
stuck on Chats (it expands on scrolling up and on selecting a tab), and Chats already had the
soft top edge effect.

## Phase 1: Chat info as a Contacts card

Large photo (or monogram) and name, a row of labeled action buttons (message, call, video,
mute, more) at least 44 pt, then grouped rows: number, media, links and files, settings
(notifications, disappearing messages, hide), and red actions at the bottom (block, delete).
Groups add members with a disclosure row. The chat header opens this screen directly; Viber's
pop-up panel goes, with Search and Create Group moved into the card.

*Done (2026-12-06):* `ChatInfo.m` reads Viber's rows through its controller's own table data
source and forwards taps (`didSelectRowAtIndexPath:`, the row's switch, the header's
buttons); `ChatInfoUI.swift` draws a stock `UICollectionView` list with a SwiftUI card in a
`UIHostingConfiguration`. Viber's view model is pure Swift, so the data source is the seam.
`-unslop.infodump YES` writes every row to the UI dump file.

## Phase 2: Calls as the iOS 26 Phone app

One list of recent calls with a filter menu (All, Missed, Viber, Viber Out), contacts and the
keypad as toolbar buttons, rows that open call details (with an info button) instead of
calling. No call buttons on rows. Calls in progress stay Viber's.

*In progress (2026-12-06):* `Calls.m` reads Viber's recents through the Recent list's own
table data source, selects Viber's Recent segment on appearing and forwards the row tap
(Viber's split view code: it opens the details pane), the swipe action, the keypad and the
contacts switch; `CallsUI.swift` draws a plain `UICollectionView` list and sets the bar items
while recents show. `-unslop.tabledump <controller class>` writes any such table's rows and
swipe action titles to the UI dump file without running anything. `-unslop.devscript` drives
checks from inside the app (select a tab, set a filter, save screenshots to the Caches
folder) when UI automation is not available.

## Phase 3: More becomes a Settings tab

Tab named Settings with the gear symbol. A profile card row on top (opens Viber's own profile
editor), then grouped rows for Viber's settings, folders, My Notes, the remaining Viber
features and Unslop. Viber's Settings pages become the same SwiftUI rows, with system
disclosure indicators, footers for descriptions and one capitalization style.

*Done (2026-12-06):* the More screen is done: `More.m` reads Viber's rows (minus the
ones Unslop hides) and its profile header and forwards taps; `MoreUI.swift` draws the list;
`Tabs.m` names the tab. `SettingsPages.m` and `SettingsPagesUI.swift` do the same for
Viber's Settings screen and its pages: rows, switches, values, headers and footers are read
through each page's table, switches flip Viber's own, rows of option buttons become
checkmark rows (Appearance), footer links call Viber's link label, and Storage's status view
becomes value rows and a Clear Cache button row. Language opens the system's own page for
the app, so it stays as it is. Left: per-chat storage files and the chat theme picker are
Viber's own screens (later phases).

## Phase 4: Chats list

Rows rebuilt as Messages rows in a SwiftUI `List` (monogram avatars, swipe actions, context
menu), the folder filter menu kept, search in the bottom search position, compose and camera
as toolbar buttons. Full-width separators under the large title go.

*In progress (2026-12-07):* `Chats.m` reads Viber's chat rows through its table (name, preview,
time, unread, muted, verified, picture) and forwards taps, swipe actions and loading older
chats; `ChatsUI.swift` draws a plain `UICollectionView` list of SwiftUI Messages rows. Viber's
list has no context menu, so the long press menu offers its swipe actions. Search is the iOS 26
`UISearchTab`, holding Viber's own search controller. Converting the tab bar to `UITab`s makes
`viewControllers` empty, so Unslop maps selection by screen or index (for callers outside
UIKit) to the tabs, reuses one `UITab` per screen (UIKit asserts otherwise) and answers
`tabBarController:shouldSelectTab:` for shortcut tabs and the last tab. Left: the search
results are Viber's views until phase 8.

## Phase 5: Attachments

Every type in the + menu (Camera, Photos, Files, Location, Contact, Poll, Stickers and GIFs,
bots and the rest of Viber's drawer). Stickers and GIFs open in a native sheet with detents.
Viber's drawer and the emoji and gallery buttons in the field go.

*In progress (2026-12-07):* `Attach.m` builds the + menu from system pickers (Camera,
Photos), Viber's own Files, Location and Contact, and the rest of Viber's drawer for the
chat. The drawer (`PlusMenuInputViewImpl`) is made ahead through the chat's input field
factory, laid out off screen and read for its item titles; a menu item selects the drawer
cell as a tap does. Stickers asks Viber for its sticker panel and catches
`openCustomInputWithInputView:` to show the panel in a sheet with medium and large detents
instead of the keyboard's place. Left: Poll and the other group items checked on the
device, and a native look for Viber's Apps panel.

## Phase 6: Conversation

A SwiftUI transcript fed by Viber's message model, one view per message type: text, links
with previews, photos and videos (no bubble), voice, files, location, contact, stickers and
GIFs, polls, calls, system and service messages, replies, forwarded, edited and deleted
messages. Times stay inside bubbles. Reactions are tapback badges, "Edited" sits under the
bubble, "Forwarded" is a small gray label above it, delivery status shows only under the last
sent message. The message menu stays the system context menu. Sending, the field and the
+ menu keep calling Viber. Tested only in My Notes and the ChatGPT chat; real chats only
viewed, with Confirm Sending Messages on.

*In progress (2026-12-09):* on a signed-in device the transcript shows text, photos, videos,
voice messages, files, stickers, large emoji, replies, tapbacks and link cards, with day
headers, sender names, Forwarded and Edited, and the status under the last sent message, also
at the largest text sizes. `Transcript.m` reads each message through the chat's data controller
(`mvdForIndexPath:` gives Viber's message view data, with its reply metadata, reactions view
model and URL preview data) and watches Viber's list for updates and inset changes;
`TranscriptUI.swift` draws a plain `UICollectionView` list of SwiftUI rows right above Viber's
list, which stays underneath to load and send. Only taps that open something (media, files,
voice messages, link cards, locations) go to Viber's message view (`handleTapAtPoint:` inside
the bubble, or at the play button for voice messages); the chat's `PTTPlayer:didChangeState:`
callback tells the transcript what is playing. The menu is the one Viber's list delegate gives for the cell, asked at the bubble's
center and shown as the system context menu. Left: the Sending and Sent states, reactions
other than the heart, the bubble-only lift under the menu, hearing VoiceOver, polls, location
and contact messages, loading older messages and opening at the first unread message.
Files open in Quick Look (`QLPreviewController` over a link named after the file, editing off)
and show a progress ring while they upload or download (2026-12-10).

## Phase 7: Accessibility and polish pass

Every screen in light mode, with Reduce Transparency, Increase Contrast, Bold Text, the
largest text size and VoiceOver. Remaining Medium items: capitalization, titles, separators,
monogram avatars everywhere.

*In progress (2026-12-09):* done: Title Case for Unslop's own settings (every switch and action
row, the Seen Exceptions screen, the backup and settings import/export alerts), the tab bar
editor and the + menu's items; accent helpers in `Theme.m` (Apple's Increase Contrast values, a
text-safe shade at 4.5:1, white or black content on accent fills); the Contacts monogram
(`Monogram.swift`) in Chats, chat info, Calls and the Settings tab; VoiceOver actions, a
"Verified" label and a capped picture size in the chat list; two-column buttons, a header and
one shared media element in chat info; four icons a row in the tab icon picker at accessibility
sizes; a light mode pass on a signed-in device over Chats, search, conversations, the sticker
sheet, chat info, Calls and Settings (tab icons, microphone, placeholders, chat info buttons,
received bubbles and the selected tab on Yellow fixed). Since (2026-12-10): Increase Contrast
and Bold Text checked on a signed-in device in light and dark (forced for the app with
`-unslop.devtraits`); the hairline under Explore's large title and the search screen's empty ad
card removed; Reduce Transparency checked on a signed-in device (2026-12-11, switched on and
off again through Settings with WebDriverAgent): bars, the field, sheets and lists turn solid
and stay readable in light and dark. VoiceOver checked on a signed-in device (2026-12-12) through the
accessibility tree WebDriverAgent reports: the chat header is one button with the chat name, chat
info reads its name, switches and capitalized Info and Edit buttons, and the Settings tab's
profile row is a button. Then heard with VoiceOver switched on (2026-12-12, its caption panel
read through WebDriverAgent screenshots) across Chats, a conversation, chat info and the Settings
tab: Viber's list and Settings screen underneath were hidden from VoiceOver, the Chats camera got
a label, the microphone a short label and hint, action rows the button trait, labels lost their
extra pauses, and the tab bar reports only the real selection.

## Phase 8: Search

The search tab as Messages search: results in a stock list with section headers, the scopes
(Chats, Messages) as a segmented control, rows with the picture, name and the found text with
the match in bold, no call buttons; the system's loading and No Results views; with the field
empty, recent chats as a row of pictures and recent searches with Clear.

*Done (2026-12-12):* `Search.m` reads Viber's results screen
(`ChatsListSearchResultsViewControllerImpl`): its tab strip for the scope titles and the shown
page, the shown page's table through its data source (both pages use the same contact and
conversation cells, plus channel and View More cells), each section's header and the match
Viber colors, and its no-content view for loading and empty. The suggestions screen
(`ChatsListSearchSuggestionsViewControllerImpl`) is one table of title rows, a row holding a
collection of recent chats and the recent searches, read the same way. `SearchUI.swift` draws
both over Viber's screens, which keep searching; taps go to Viber's row or the recent chat's
item, scope changes to Viber's tab strip, Clear to Viber's button. `-unslop.devscript`
`search:` steps switch scopes, log counts and tap rows of the new lists; `find:` opens the
search tab with a query. The largest text sizes are checked.

*VoiceOver (2026-12-13):* heard on a signed-in device. Fixed: the No Results text was skipped
by swiping (it sat in the list's background view), and the suggestions headings said Button
(both heard again after the fix, on 2026-12-14). Still open: more results loading as the list scrolls.

## For every step

Device check under the device rules (view only in real chats; no sending, calling or
profile edits), a FEATURES.md row updated in the same commit, and a scan of the diff and
commit message for personal data before pushing.

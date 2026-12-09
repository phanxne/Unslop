# Native makeover plan

Goal: Viber looks and behaves like an app built only from Apple's own UIKit components on
iOS 26 and later (Liquid Glass), with nothing drawn by Viber where Apple has a component.

## What the audit found

Viber 29.6.0 is built with the iOS 27 SDK, so every *system* component already gets Liquid
Glass. Screens were mapped with `-unslop.uidump YES` (class names only).

| Already UIKit | Viber's own |
|---|---|
| Tab bar (`UITabBar`, glass) | Chats list cells, header buttons, folder chips |
| Navigation bars | Chat bubbles, date stamps, check circles |
| Search bars | Message input bar, send button (gradient), attachment grid |
| Message long-press menu (`UIContextMenu`) | Chat header pop-up menu (colored discs) |
| Alerts (`UIAlertController`) | More screen header and rows |
| Switches, Calls segmented control | Settings, Privacy, chat info rows (full-width plain lists) |
| | Banners (reminders, promos), bottom drawers, buttons |
| | Explore (React Native web content) |

## Decisions

- Everything Viber draws is replaced where Apple has a component; everything Unslop draws is
  SwiftUI, hosted in Viber's UIKit app. Viber's camera and photo picker give way to the system ones.
- Bubbles like Messages: accent outgoing, gray incoming, 18 pt corners, a tail on the last
  bubble of a run.
- Attachments: a glass `+` button with a SwiftUI `Menu`; Photos opens `PhotosPicker`, Camera the
  system camera, Files the document picker.
- Chats folders: a filter menu button in the navigation bar, as in Messages and Mail.
- Chat rows exactly like Messages: unread is an accent dot, no counts.
- Viber's settings, Privacy, chat info and More: inset grouped lists, iOS Settings icon tiles.

## Phases

1. **Chrome.** Bar buttons become `UIBarButtonItem`s (glass capsules), large titles where
   Apple uses them, scroll edge effect, tab bar minimizes on scroll, glass floating buttons.
2. **Lists.** Settings, Privacy, chat info and More use inset grouped tables with
   `UIListContentConfiguration` cells, iOS Settings icon tiles, system chevrons and switches.
   *Done:* inset grouped tables, system grouped colors and Settings tiles (`Lists.m`, tiles in
   `Native.m`); the tab bar from phase 1 minimizes on scroll. Viber's own cells stay.
3. **Chat list.** Messages-style rows (name, preview, time, unread dot), native swipe
   actions, folders as a native control.
   *Done:* filter menu for folders (`Folders.m`), Messages rows (`ChatRows.m`).
4. **Conversation.** System-colored bubbles, glass input capsule, `+` button with a
   `UIMenu` instead of the attachment grid, header menu as a `UIMenu`, glass scroll button.
   *Done:* Messages bubbles with tails and borderless photos (`Bubbles.m`), `+` menu with
   the system camera and photo picker (`Attach.m`), glass field, plus and microphone with the
   system scroll edge effect (`Input.m`), plain day headers and a glass jump button
   (`ChatChrome.m`), the header with the avatar in the middle and the name on a glass capsule
   (`ChatChrome.m`). Viber's message menu is already the system context menu.
5. **Sheets and dialogs.** Bottom drawers become sheets with detents and a grabber;
   custom dialogs become `UIAlertController`s; banners hidden or replaced.
   *Found:* Viber's alerts are already `UIAlertController`s and its custom bottom sheets
   belong to Viber Pay and Viber Plus, which are hidden. *Done:* first-use tip banners and
   tooltips (Settings > Hide Tips).
6. **Buttons.** Call-to-action buttons use `UIButton.Configuration` glass styles.
   *Done:* system symbols in bar buttons, the system camera symbol on Chats, the system back
   chevron in chats, glass forward shortcuts beside media, and glass behind Viber's pill
   buttons (`Buttons.m`).

Each phase ships behind Appearance > Native Look, gets a device check, and its own row in
FEATURES.md. Calls in progress, the camera, the media editor and Explore's web content are
last: they are either untestable under the device rules or not UIKit.

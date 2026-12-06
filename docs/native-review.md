# Native design review (2026-12-06)

Strict review of Viber 29.6.0 with Unslop's Native look and Native chat on, against Apple's
Human Interface Guidelines (iOS 26/27, Liquid Glass). Walked on a signed-in iPhone 11, dark
appearance: Chats, a conversation, chat info, the header menu, the attachment drawer, Calls,
Explore, More, Settings, Privacy and Unslop's own settings.

**Rating: Critical issues.** Viber's structure shows through everywhere. Unslop restyles Viber's
views, but the screens still behave and are laid out the way Viber builds them, so no screen
reads as an Apple app. Recurring themes: glass in the content layer, no scroll edge effect, three
kinds of chevrons, two switch colors, two icon tile shapes and accent color on too many controls.

## Critical

1. **Glass in the content layer.** The forward and like circles beside media bubbles are Liquid
   Glass (the forward one added by Unslop). `materials.md › Liquid Glass`: "Don't use Liquid Glass
   in the content layer." Fix: plain `secondarySystemFill` circles, or remove them and rely on the
   context menu, as Messages does.
2. **No scroll edge effect under the top bars.** Scrolled chat rows and conversation media collide
   with the bar buttons; Settings' first group is cut off under the bar. `layout.md › Visual
   hierarchy`: "use a scroll edge effect to visually elevate controls above content." Fix: let the
   system top edge effect run (Viber's own fade views and backgrounds block it) and give grouped
   lists their top content inset.
3. **The tab bar stays minimized at the top of the list.** It does not expand after scrolling
   back up. `tab-bars.md`: "A person can exit the minimized state by tapping a tab or scrolling to
   the top of the view." The tabs also stop being reachable by their labels for accessibility while
   in this state.
4. **Text does not follow Dynamic Type.** Native look maps Viber's fonts to SF at fixed sizes, so
   no text scales with the system text size (not yet tested at the largest sizes).
   `typography.md`, `accessibility.md`. Fix: map Viber's sizes to the nearest text style and scale
   with `UIFontMetrics`.
5. **Small unlabeled targets.** In chat info the call, video and share buttons are about 32 pt
   circles with no labels. `accessibility.md`: 44 by 44 pt default. Fix: Contacts-style action
   buttons with a symbol and a label, at least 44 pt.

## High

6. **Chat header opens Viber's custom panel** (dimmed screen, colored discs, "Chat Info &
   Settings"). Messages opens the contact details directly. Fix: open chat info on tap; move
   Search and Create Group into chat info or a `UIMenu`.
7. **The attachment "More" drawer** is Viber's grid of colored circles replacing the keyboard.
   Fix: put every remaining item (Apps and others) into the + menu, and drop the drawer.
8. **Three kinds of chevrons.** Settings rows use a bold white chevron, More rows have none, value
   rows in chat info have tiny ones, and the Unslop row has the system one.
   `lists-and-tables.md`: drill-in rows use a disclosure indicator. Fix: the system
   `disclosureIndicator` on every navigating row.
9. **Grouping.** Privacy puts every row in its own group; chat info has leftover full-width
   hairlines between groups; More has a large empty gap above the list. Fix: group related rows
   the way Settings does, with footers for descriptions.
10. **Two icon tile shapes.** Circles in chat info, rounded squares in Settings and More. Fix:
    rounded-square tiles everywhere, or no tiles in chat info, as in Contacts.
11. **Accent color on too many controls.** For example, the keypad glyph is accent next to a
    white add-contact glyph in the same capsule, "Free Viber call" subtitles are accent, and
    Viber's switches are accent while Unslop's are green. `liquid-glass.md › Color on glass`:
    "Apply your app's accent color judiciously." `toggles.md`: "Change the default color of a
    switch only if necessary." Fix: monochrome bar glyphs, secondary-label subtitles, one switch
    color.
12. **Tab badge** on More is a red circle with a white dot. `tab-bars.md`: a badge is "a red oval
    containing white text and either a number or an exclamation point." Fix: hide it or show a count.
13. **Calls list.** Call and video buttons on every contact row (dense, and easy to call someone
    by accident) and a "Viber / All" text switch in the section header. The Phone app uses an info
    button and a filter control. Fix: rows open the contact; a single filter control.
14. **Bubbles are still Viber's.** Every bubble shows its time, forwarded messages carry a
    "Forwarded" label, and received photos sit in a padded gray bubble. Messages shows photos
    without a bubble and times on a swipe.
15. **My Notes check circles** on every message.

## Medium

16. **Capitalization is mixed.** Examples: "Hide This Chat" next to "Block this Contact", and
    "Control Who Can Add You To Groups". `writing.md`: "Choose a style for each UI element type and
    use it consistently."
17. **Full-width separators** under the large titles of Chats and Explore.
18. **Default avatars** are gray silhouettes; Messages shows monograms.
19. **Titles are inconsistent:** Chats uses a large title, Settings an inline one. Unslop's
    "About" header is styled unlike its other section headers.
20. **The message field** holds emoji and gallery buttons, which duplicate the + menu.
21. **Explore** is web content and ads that cannot be native.

## Not checked

Light appearance, the largest text sizes, Reduce Transparency and Increase Contrast, iPad.

## What works

The glass tab bar and bars, the bar glyphs, the + menu, the system photo and camera pickers,
Messages-shaped bubbles with tails, the inset grouped lists, the Settings tiles, the native
message context menu, and Unslop's own SwiftUI settings.

## Decisions (grill, 2026-12-06)

- **What native means.** Each screen copies its Apple counterpart (Messages, Phone, Contacts,
  Settings) and is built only from stock SwiftUI/UIKit components that Unslop fills with Viber's
  data. No restyled Viber views and no hand-made replicas of Apple components.
- **Conversation.** Rebuilt in SwiftUI for every message type. Times stay inside bubbles.
  Reactions are tapback badges, "Edited" sits under the bubble, "Forwarded" is a small gray
  label above it, and delivery status shows only under your last message.
- **Color.** Strictly monochrome: bar glyphs, back chevrons, subtitles and icons use label
  colors. The accent is kept for send, the unread dot, the selected tab, links and selection.
  Switches and other action colors default to system green, with a setting to change them.
- **Viber-only features** (Explore, stickers, Communities, bots, Viber Out) stay, rebuilt from
  Apple components. Explore's web content stays in a web view.
- **Calls.** The iOS 26 Phone layout: one list of recent calls with a filter menu, contacts and
  the keypad as toolbar buttons, and rows that open details instead of calling.
- **Chat info.** A Contacts card: a large photo and name, a row of labeled action buttons, then
  grouped rows.
- **Chat header.** Tapping it opens chat info directly, with no pop-up panel.
- **Chats.** Search in the bottom search position.
- **More.** Becomes a Settings tab: a profile card row on top, then Viber's settings, folders,
  My Notes and Unslop.
- **Attachments.** Every type is in the + menu, with stickers and GIFs in a native sheet. Viber's
  drawer goes.
- **Accessibility.** Dynamic Type, light mode, Reduce Transparency, Increase Contrast and
  VoiceOver labels everywhere.
- **Order.** Fix the 5 critical items first, then rebuild screen by screen: chat info, Calls,
  Settings, the chat list, and the conversation last.

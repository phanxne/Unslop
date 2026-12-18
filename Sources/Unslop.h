// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

#import <os/log.h>
// Public os_log so formatted values are readable in the device console
// (NSLog redacts them as <private>). Never log user data through this.
// Logged to the device console and, while the UI dump is on, to its file as well (the
// console is not always readable from a computer).
#define ULOG(fmt, ...) do { \
    NSString *_ulog = [NSString stringWithFormat:fmt, ##__VA_ARGS__]; \
    os_log(OS_LOG_DEFAULT, "[Unslop] %{public}@", _ulog); \
    UDevLog(_ulog); \
} while (0)

// Preferences (all default ON). Stored in standard defaults under "unslop.<key>".
void UPrefsRegister(void);
BOOL UPref(NSString *key);
void UPrefSet(NSString *key, BOOL value);
NSString *UPrefString(NSString *key);              // nil when unset
void UPrefSetString(NSString *key, NSString *value);

// Runtime method replacement helper (instance or class method).
BOOL UReplace(Class c, SEL s, BOOL meta, id block);

// Settings screen.
void UPresentSettings(void);
NSArray *USettingsSpec(void);   // the rows of Unslop's settings, drawn by SettingsUI.swift
void UInstallSettingsGesture(UITabBarController *tbc);   // fallback only, when the Settings row is missing
void UInstallSettingsRow(void);    // "Unslop" row at the end of Viber's Settings screen

// Falls back to an in-sandbox folder when the app-group entitlement is missing.
void UInstallAppGroupFallback(void);

// Stubs INPreferences so a missing com.apple.developer.siri entitlement doesn't crash the app.
void UInstallSiriStub(void);

// Development aid: ignore real touchscreen input during UI automation (launch arguments only).
void UInstallTouchLock(void);
// Development aid: writes which view classes each screen uses (launch argument only).
void UInstallUIDump(void);
void UDevLog(NSString *line);   // a note in the same file, only while the UI dump is on
void UDevTree(UIView *v, NSString *title);   // a view tree there, same condition

// Master switch and crash-loop protection (Safe.m).
void USafeModeRecordLaunch(void);   // very first thing at launch: counts launches
BOOL USafeModeSkipHooks(void);      // after UPrefsRegister: YES when Unslop is off or in safe mode
void UInstallSettingsEntry(void);   // the settings button alone, for when hooks are skipped

// Experimental companion (iPad) mode.
void UInstallCompanionMode(void);

// Manual chat backup and restore (Watusi style).
NSURL *UCreateBackup(NSError **err);               // writes a .unslopbak into tmp
BOOL UStageRestore(NSURL *picked, NSError **err);  // applied at next launch
BOOL UHasPendingRestore(void);
BOOL UVerifyBackup(NSURL *file, NSUInteger *count, NSError **err);  // checks structure and SHA-256
void UApplyPendingRestore(void);                   // call first thing at launch

// Tab bar (Tabs.m): blocked tabs, settings button, "Edit tab bar…" screen.
void UInstallTabs(void);
UIViewController *UTabEditorController(void);
UIViewController *UAppIconController(void);
UIImage *UKeepImageColors(UIImage *img);   // never recolored by System accent

// Clean up hides (Hide.m), confirmations (Confirm.m), privacy (Privacy.m).
void UInstallHide(void);
void UInstallConfirm(void);
void UInstallPrivacy(void);
UIViewController *USeenExceptionsController(void);   // "Seen Exceptions…" screen (Privacy.m)

// Keep Deleted Messages, Keep Edit History and Keep Disappearing Messages (History.m).
void UInstallHistory(void);

// Export Settings… / Import Settings… (PrefsIO.m).
void UExportSettings(UIViewController *from);
void UImportSettings(UIViewController *from);

// Native Look.
void UInstallTheme(void);
void UInstallNativeLists(void);  // inset grouped lists like iOS Settings (Lists.m), part of Native Look
void UInstallFolderMenu(void);   // Native Look: folder chips become a filter menu
void UInstallMessagesRows(void);  // Native Look: chat list rows laid out like Messages
void UMessagesRowLayout(UITableViewCell *cell);
void UInstallMessagesBubbles(void);  // Native Chat: bubble corners and tails as in Messages
void UInstallAttachMenu(void);       // Native Chat: + menu with the system pickers
void UAttachDev(NSString *cmd);
extern NSString *UDevOpenedChat;
BOOL UDevInMyNotes(void);   // dev scripts: My Notes is the chat on top, opened by the script
UIViewController *UDevMyNotesChat(void);   // that My Notes screen, or nil: gated dev ops act on it only
void UTranscriptDev(NSString *cmd);
void UInstallTranscript(void);                 // Native Conversation: SwiftUI transcript over Viber's list
NSArray<NSDictionary *> *UTranscriptRows(UIViewController *chat);
// Both check that the message at section/item is still the one with uid, and act on nothing otherwise.
void UTranscriptSelect(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid, CGFloat fy);   // fy: 0 top of the bubble, 1 bottom
void UTranscriptFooterTap(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid, NSInteger which);   // 0 Translate, 1 thumbs up, 2 down
void UTranscriptViberToEnd(UIViewController *chat);
NSDictionary *UTranscriptViberPosition(UIViewController *chat);   // Viber's list: top visible message, atEnd
UIScrollView *UTranscriptViberList(UIViewController *chat);
void UTranscriptMenuEvent(UIViewController *chat, UIContextMenuConfiguration *config, id animator, BOOL shown);
UIContextMenuConfiguration *UTranscriptMenu(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid);
void UTranscriptLoadOlder(UIViewController *chat);
extern NSString *const UTranscriptChangedNotification;
void UInstallGlassInput(void);       // Native Chat: glass message field and + button
void UInstallChatChrome(void);       // Native Chat: plain day headers, glass jump button
void UInstallNativeButtons(void);   // Native Look: system camera symbol, Viber's buttons on glass (Buttons.m)
void UInstallNativeAssets(void);   // SF fonts and SF Symbols (Native.m), part of Native Look
NSDictionary<NSString *, NSString *> *USymbolTable(void);   // the bulk of the icon map (Symbols.m)
NSString *UImageSourceName(UIImage *img);   // the Viber icon a Native Look image replaced, or nil
UIImage *UPlainSymbolFor(UIImage *img);    // that icon's system symbol, unsized (bar buttons), or nil
UIFont *UScaledFont(UIFont *f);   // Native Look: a fixed-size font scaled with Dynamic Type
UIImage *UTileImage(NSString *spec, CGFloat side);   // "symbol@color": an iOS Settings icon tile
// Accent Color: "viber" (unchanged), a preset ID ("blue", "indigo", ...) or "#RRGGBB".
NSString *UAccentID(void);
NSArray<NSArray *> *UAccentPresets(void);   // @[id, name, UIColor], Viber first
UIColor *UAccentColorFor(NSString *accentID);   // dynamic; follows Increase Contrast
UIColor *UAccentTextColor(void);   // the accent as text or a small indicator: 4.5:1 on grouped backgrounds
UIColor *UOnAccentColor(void);     // content on an accent fill: white unless the accent is very light (under 2:1), as in Messages
BOOL UAccentPrefersDarkContent(void);   // UOnAccentColor is black in light or dark mode
NSString *USwitchID(void);    // Appearance > Switch Color: "green" by default, "accent", a preset or "#RRGGBB"
UIColor *USwitchColor(void);
void UInstallMonochrome(void);
void UInstallChatInfo(void);   // Native Chat Info: Viber's chat info as a Contacts card
// For ChatInfoUI.swift: Viber's chat info rows and header as plain values, and its actions.
NSArray *UChatInfoSections(UIViewController *vc);   // [{title, rows: [{class, texts, icons, pictures, switch, section, row}]}]
NSDictionary *UChatInfoHeader(UIViewController *vc);   // {name, status, avatar, actions}
void UChatInfoSelect(UIViewController *vc, NSInteger section, NSInteger row);
void UChatInfoToggle(UIViewController *vc, NSInteger section, NSInteger row, BOOL on);
void UChatInfoHeaderAction(UIViewController *vc, NSString *name);
void UChatInfoHideViber(UIViewController *vc, UIView *card);
extern NSString *const UChatInfoChangedNotification;
void UWatchTable(UITableView *tv, UIViewController *owner);   // its changes post UChatInfoChangedNotification for owner
void UInstallCalls(void);   // Native Calls: the Calls tab as the Phone app's recents
// For CallsUI.swift: Viber's recent calls and their actions.
BOOL UCallsShowingRecents(UIViewController *calls);   // Viber's Recent segment is the one shown
void UCallsOpen(UIViewController *calls, NSInteger section, NSInteger row);   // Viber's own row tap: call details
BOOL UCallsCanDelete(UIViewController *calls, NSInteger section, NSInteger row);
void UCallsDelete(UIViewController *calls, NSInteger section, NSInteger row);
void UCallsKeypad(UIViewController *calls);
void UCallsShowContacts(UIViewController *calls);
UIViewController *UCallsRecentsController(UIViewController *calls);
UIImage *UCallsAvatar(UIViewController *calls, NSInteger section, NSInteger row);
void UCallsDev(NSString *command);   // for -unslop.devscript
void UInstallDevScript(void);
BOOL UHideMoreCell(UITableViewCell *c);   // a More row Unslop hides
void UInstallMore(void);   // Native Settings Tab: More as the Settings app
// For MoreUI.swift: Viber's More rows and profile, and their actions.
NSArray *UMoreSections(UIViewController *more);   // [[{title, subtitle, value, icon, section, row}]]
NSDictionary *UMoreProfile(UIViewController *more);   // {name, detail, avatar}
void UMoreSelect(UIViewController *more, NSInteger section, NSInteger row);
void UMoreOpenProfile(UIViewController *more);
void UMoreQR(UIViewController *more);
void UMoreDev(NSString *command);
void UInstallChats(void);   // Native Chat List: Chats as the Messages list
NSInteger UChatsCount(UIViewController *vc);
NSDictionary *UChatsRow(UIViewController *vc, NSInteger index);   // {name, preview, date, unread, muted, verified, avatar, hidden, section, row}
NSDictionary *UChatsLoadedAvatars(void);
void UChatsOpen(UIViewController *vc, NSInteger section, NSInteger row);
UISwipeActionsConfiguration *UChatsSwipe(UIViewController *vc, NSInteger section, NSInteger row, BOOL leading);
UIContextMenuConfiguration *UChatsMenu(UIViewController *vc, NSInteger section, NSInteger row);
void UChatsDev(NSString *command);
void UChatsLoadMore(UIViewController *vc);
void UChatsSearchTab(UITabBarController *t);   // after the tab layout is set
void UChatsShowChats(void);
void UInstallSearch(void);   // Native Search: Viber's chat search results as Messages search results
NSArray<NSString *> *USearchScopes(UIViewController *results);   // Viber's page titles (Chats, Messages)
NSInteger USearchScope(UIViewController *results);
void USearchSetScope(UIViewController *results, NSInteger index);
void USearchDev(NSString *command);
// For SearchUI.swift: the shown page's results as plain values, and Viber's actions.
NSArray *USearchSections(UIViewController *results);   // [{title, more, section, rows: [{name, detail, detailMarks, verified, avatar, kind, section, row}]}]
NSDictionary *USearchState(UIViewController *results);   // {query, loading, empty}
NSString *USearchShape(UIViewController *results);   // changes when Viber fills or empties the shown page
NSDictionary *USearchLoadedAvatars(void);   // pictures that loaded since, by "name|detail"
void USearchOpen(UIViewController *results, NSInteger section, NSInteger row);
void USearchShowMore(UIViewController *results, NSInteger section);
void USearchLoadMore(UIViewController *results);
NSArray *USuggestGroups(UIViewController *suggestions);   // [{title, action, section, row, kind: chats|rows, rows: [{name, detail, avatar, section, row, item}]}]
NSString *USuggestShape(UIViewController *suggestions);
void USuggestOpen(UIViewController *suggestions, NSInteger section, NSInteger row, NSInteger item);
void USuggestAction(UIViewController *suggestions, NSInteger section, NSInteger row);
UISwipeActionsConfiguration *USuggestSwipe(UIViewController *suggestions, NSInteger section, NSInteger row);
void UInstallSettingsPages(void);   // Native Settings Pages: Viber's Settings pages as stock rows
NSArray *USettingsPageSections(UIViewController *vc);   // [{header, footer, rows: [{title, subtitle, value, icon, switch, enabled, section, row}]}]
void USettingsPageSelect(UIViewController *vc, NSInteger section, NSInteger row);
void USettingsPageToggle(UIViewController *vc, NSInteger section, NSInteger row, BOOL on);
void USettingsPageChoose(UIViewController *vc, NSInteger section, NSInteger row, NSInteger index);
void USettingsPageFooterLink(UIViewController *vc, NSInteger section);
NSArray *USettingsPageExtra(UIViewController *vc);   // sections above the page's rows (Storage)
void USettingsPageAction(UIViewController *vc, NSString *action);
BOOL UIsAccentColor(UIColor *c);   // the accent or Viber's purple   // Native Look: one switch color, monochrome bar glyphs and text
NSString *UAccentNameFor(NSString *accentID);
UIColor *UMapBubbleColor(UIColor *c);   // exposed for tests

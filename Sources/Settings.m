// SPDX-License-Identifier: GPL-3.0-or-later
// Unslop settings: what the rows are (the spec below) and how Unslop is reached (an
// "Unslop" row in Viber's own Settings screen). The screens are SwiftUI (SettingsUI.swift).
#import "Unslop.h"
#import <objc/runtime.h>

static NSString *const kRepoURL = @"https://github.com/phanxne/Unslop";

@interface USection : NSObject
@property NSString *title, *footer;
@property NSArray<NSDictionary *> *rows;
@end
@implementation USection @end

// Row kinds:
//   switch:   @{title, detail, key}
//   action:   @{title, action}
//   category: @{title, symbol, tint, sections}  (pushes a list of its own)
//   info:     @{title, value}
static USection *sec(NSString *t, NSString *f, NSArray *rows) {
    USection *s = USection.new; s.title = t; s.footer = f; s.rows = rows; return s;
}
static NSDictionary *tog(NSString *t, NSString *d, NSString *k) { return @{@"title": t, @"detail": d ?: @"", @"key": k}; }
static NSDictionary *act(NSString *t, NSString *a) { return @{@"title": t, @"action": a}; }
static NSDictionary *cat(NSString *t, NSString *sym, UIColor *tint, NSArray *sections) {
    return @{@"title": t, @"symbol": sym, @"tint": tint, @"sections": sections};
}
static NSDictionary *catAction(NSString *t, NSString *sym, UIColor *tint, NSString *a) {
    return @{@"title": t, @"symbol": sym, @"tint": tint, @"action": a};
}

static NSString *const kApplyNote = @"Changes apply the next time Viber launches.";

static NSArray<USection *> *rootSections(void) {
    NSArray *cleanUp = @[
        sec(@"Ads and Promos", nil, @[
            tog(@"Remove Ads", @"Chat list, inbox and in-view ads", @"ads"),
            tog(@"Remove Promos", @"Banners and upsell nags", @"promos"),
            tog(@"Hide Tips", @"First-use banners and tooltips", @"tips"),
            tog(@"Skip Profile Prompt", @"Don't ask for profile details at launch", @"skipprofile")]),
        sec(@"Viber Features", @"Hidden from tabs, menus, Settings and banners.", @[
            tog(@"Hide ChatGPT", @"Tab, chats, search and banners", @"hide.chatgpt"),
            tog(@"Hide Viber Dating", @"Tab, More row, heart button, banners", @"hide.dating"),
            tog(@"Hide Viber Out", @"More row and call upsells", @"hide.out"),
            tog(@"Hide Viber Plus", @"More row and premium upsells", @"hide.plus"),
            tog(@"Hide Viber eSIM", @"More row", @"hide.esim"),
            tog(@"Hide Business Account", @"More row", @"hide.business")]),
        sec(@"Chats", kApplyNote, @[
            tog(@"Hide Call Buttons", @"Voice and video call buttons in chats", @"hide.callbuttons"),
            tog(@"Hide Camera Button", @"Camera button in the chat bar and Chats", @"hide.camerabutton"),
            tog(@"Hide Typing Indicators", @"Incoming typing and recording", @"typing")])];
    NSArray *confirm = @[
        sec(nil, [@"Ask before the action happens. " stringByAppendingString:kApplyNote], @[
            tog(@"Confirm Calls", nil, @"confirm.call"),
            tog(@"Confirm Video Calls", nil, @"confirm.video"),
            tog(@"Confirm Sending Messages", nil, @"confirm.send"),
            tog(@"Confirm Reactions", nil, @"confirm.react")])];
    NSArray *privacy = @[
        sec(@"What Others See", @"Changes what your contacts see. Your own app still shows everything.", @[
            tog(@"Allow Screenshots", @"No screenshot notice in disappearing chats", @"priv.screenshots"),
            tog(@"Don't Send Typing", @"Others don't see you typing", @"priv.typing"),
            tog(@"Hide Online Status", @"Others don't see you online or your last seen", @"priv.online")]),
        sec(@"Seen", kApplyNote, @[
            tog(@"Don't Send Seen", @"Read messages without seen receipts", @"priv.seen"),
            tog(@"Send Seen When I Reply", @"Mark a chat seen when you send or react in it", @"priv.seen.onreply"),
            act(@"Seen Exceptions…", @"seenexceptions")])];
    NSArray *messages = @[
        sec(nil, [@"Kept on this phone only. Nothing is sent. " stringByAppendingString:kApplyNote], @[
            tog(@"Keep Deleted Messages", @"Messages others delete stay, marked as deleted", @"keep.deleted"),
            tog(@"Keep Edit History", @"See earlier versions of edited messages", @"keep.edits"),
            tog(@"Keep Disappearing Messages", @"Timed messages stay on this phone", @"keep.disappearing")])];
    NSArray *appearance = @[
        sec(nil, @"System fonts, SF Symbols, system bars and colors, so Viber follows Light, Dark and the rest of iOS.", @[
            tog(@"Native Look", @"System fonts, icons, bars and buttons", @"theme.native"),
            tog(@"Native Chat", @"Messages bubbles, glass message field, + menu", @"theme.chat"),
            tog(@"Native Chat Info", @"Chat info as a Contacts card", @"theme.chatinfo"),
            tog(@"Native Calls", @"Calls as the Phone app's recents", @"theme.calls"),
            tog(@"Native Settings Tab", @"More as a Settings tab", @"theme.more"),
            tog(@"Native Settings Pages", @"Viber's Settings pages as Settings app rows", @"theme.settingspages"),
            tog(@"Native Chat List", @"Chats as the Messages list", @"theme.chats"),
            tog(@"Native Search", @"Search results as Messages search", @"theme.search"),
            tog(@"Native Conversation", @"Messages drawn as the Messages transcript", @"theme.transcript")]),
        sec(nil, kApplyNote, @[
            act(@"Accent Color", @"accent"),
            act(@"Switch Color", @"switch"),
            act(@"App Icon…", @"appicon")])];
    NSArray *backup = @[
        sec(@"Chats", @"A re-signed Viber cannot use Viber's iCloud backup. Save a backup file to Files, iCloud Drive or AirDrop, and restore it after a reinstall. Restore works on the same phone and Apple ID.", @[
            act(@"Back Up Chats…", @"backup"),
            act(@"Restore Chats…", @"restore")]),
        sec(@"Unslop Settings", nil, @[
            act(@"Export Settings…", @"export"),
            act(@"Import Settings…", @"import")])];
    return @[
        sec(nil, @"Off: Viber runs unchanged and only the Unslop row in Settings stays. Applies the next time Viber launches.", @[
            tog(@"Unslop Enabled", nil, @"enabled")]),
        sec(nil, nil, @[
            cat(@"Clean Up", @"sparkles", UIColor.systemOrangeColor, cleanUp),
            catAction(@"Tab Bar", @"dock.rectangle", UIColor.systemBlueColor, @"edittabs"),
            cat(@"Confirmations", @"checkmark.circle.fill", UIColor.systemGreenColor, confirm),
            cat(@"Privacy", @"hand.raised.fill", UIColor.systemIndigoColor, privacy),
            cat(@"Messages", @"bubble.left.and.bubble.right.fill", UIColor.systemTealColor, messages),
            cat(@"Appearance", @"paintbrush.fill", UIColor.systemPinkColor, appearance)]),
        sec(nil, nil, @[
            cat(@"Backup & Restore", @"externaldrive.fill", UIColor.systemGrayColor, backup)]),
        sec(nil, kApplyNote, @[
            act(@"Quit Viber", @"quit")]),
        sec(@"About", nil, @[
            @{@"title": @"Version", @"value": @"1.0"},
            act(@"Source Code", @"source")]),
    ];
}

// The spec as plain dictionaries for SettingsUI.swift: sections of @{title, footer, rows},
// a category's "sections" converted the same way.
static NSArray *specOf(NSArray<USection *> *sections) {
    NSMutableArray *out = [NSMutableArray array];
    for (USection *s in sections) {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *r in s.rows) {
            if (!r[@"sections"]) { [rows addObject:r]; continue; }
            NSMutableDictionary *m = [r mutableCopy];
            m[@"sections"] = specOf(r[@"sections"]);
            [rows addObject:m];
        }
        NSMutableDictionary *d = [@{@"rows": rows} mutableCopy];
        if (s.title) d[@"title"] = s.title;
        if (s.footer) d[@"footer"] = s.footer;
        [out addObject:d];
    }
    return out;
}

NSArray *USettingsSpec(void) { return specOf(rootSections()); }

UIViewController *USwiftSettings(BOOL modal);   // SettingsUI.swift

#pragma mark - presentation

static UIViewController *topController(void) {
    UIWindow *w = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive)
            for (UIWindow *x in ((UIWindowScene *)s).windows) if (x.isKeyWindow) w = x;
    UIViewController *v = w.rootViewController;
    while (v.presentedViewController) v = v.presentedViewController;
    return v;
}

static __weak UIViewController *gSheet;   // the settings sheet while it is open

void UPresentSettings(void) {
    UIViewController *top = topController();
    if (!top || gSheet) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:USwiftSettings(YES)];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    gSheet = nav;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    [top presentViewController:nav animated:YES completion:nil];
}

#pragma mark - "Unslop" row in Viber's Settings

// One extra section at the end of Viber's Settings list, with a single "Unslop" row
// that pushes Unslop's settings onto Viber's navigation stack. Viber's own sections
// keep their numbers, so its code never sees an index it does not know; every table
// method answers the extra section itself and passes the rest through.
static BOOL gRowInstalled;

static IMP hookTable(Class c, SEL s, id block) {
    Method m = class_getInstanceMethod(c, s);
    if (!m) return NULL;
    IMP old = method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(block);
    // Add on the class itself so a method inherited from SettingsVC is not changed for its other screens.
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    return old;
}

static NSInteger viberSections(id vc, UITableView *tv);
static NSInteger (*oSections)(id, SEL, UITableView *);
static NSInteger viberSections(id vc, UITableView *tv) {
    return oSections(vc, @selector(numberOfSectionsInTableView:), tv);
}

static UITableViewCell *unslopCell(UITableView *tv) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = cell.defaultContentConfiguration;
    cfg.text = @"Unslop";
    // Like the icons of Viber's own rows: a tile under Native look, else a plain symbol
    // in the text color.
    UIImage *tile = UPref(@"theme.native") ? UTileImage(@"puzzlepiece.extension.fill@indigo", 28) : nil;
    cfg.image = tile ?: [UIImage systemImageNamed:@"puzzlepiece.extension"];
    if (!tile) cfg.imageProperties.tintColor = UIColor.labelColor;
    cell.contentConfiguration = cfg;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    // Match Viber's row background in its light and dark themes.
    for (UITableViewCell *v in tv.visibleCells)
        if (v.backgroundColor && v != cell) { cell.backgroundColor = v.backgroundColor; break; }
    return cell;
}

void UInstallSettingsRow(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class c = NSClassFromString(@"Viber.SettingsRootVC");
        if (!c || !class_getInstanceMethod(c, @selector(numberOfSectionsInTableView:)) ||
            !class_getInstanceMethod(c, @selector(tableView:cellForRowAtIndexPath:))) {
            ULOG(@"settings row: Viber's Settings screen not found, using the floating button");
            return;
        }
        oSections = (void *)hookTable(c, @selector(numberOfSectionsInTableView:), ^NSInteger(id me, UITableView *tv) {
            return viberSections(me, tv) + 1;
        });

        SEL sRows = @selector(tableView:numberOfRowsInSection:);
        __block NSInteger (*oRows)(id, SEL, id, NSInteger);
        oRows = (void *)hookTable(c, sRows, ^NSInteger(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? 1 : oRows(me, sRows, tv, s);
        });

        SEL sCell = @selector(tableView:cellForRowAtIndexPath:);
        __block id (*oCell)(id, SEL, id, id);
        oCell = (void *)hookTable(c, sCell, ^id(id me, UITableView *tv, NSIndexPath *ip) {
            return ip.section == viberSections(me, tv) ? unslopCell(tv) : oCell(me, sCell, tv, ip);
        });

        SEL sSel = @selector(tableView:didSelectRowAtIndexPath:);
        __block void (*oSel)(id, SEL, id, id);
        oSel = (void *)hookTable(c, sSel, ^(UIViewController *me, UITableView *tv, NSIndexPath *ip) {
            if (ip.section != viberSections(me, tv)) { if (oSel) oSel(me, sSel, tv, ip); return; }
            [tv deselectRowAtIndexPath:ip animated:YES];
            UIViewController *s = USwiftSettings(NO);
            if (me.navigationController) [me.navigationController pushViewController:s animated:YES];
            else UPresentSettings();
        });

        SEL sWill = @selector(tableView:willDisplayCell:forRowAtIndexPath:);
        __block void (*oWill)(id, SEL, id, id, id);
        oWill = (void *)hookTable(c, sWill, ^(id me, UITableView *tv, id cell, NSIndexPath *ip) {
            if (ip.section != viberSections(me, tv) && oWill) oWill(me, sWill, tv, cell, ip);
        });

        SEL sHRow = @selector(tableView:heightForRowAtIndexPath:);
        __block CGFloat (*oHRow)(id, SEL, id, id);
        oHRow = (void *)hookTable(c, sHRow, ^CGFloat(id me, UITableView *tv, NSIndexPath *ip) {
            return ip.section == viberSections(me, tv) ? UITableViewAutomaticDimension : oHRow(me, sHRow, tv, ip);
        });

        // Header and footer: no view, and the spacing of an untitled grouped section.
        SEL sVH = @selector(tableView:viewForHeaderInSection:), sVF = @selector(tableView:viewForFooterInSection:);
        __block id (*oVH)(id, SEL, id, NSInteger), (*oVF)(id, SEL, id, NSInteger);
        oVH = (void *)hookTable(c, sVH, ^id(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? nil : oVH(me, sVH, tv, s);
        });
        oVF = (void *)hookTable(c, sVF, ^id(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? nil : oVF(me, sVF, tv, s);
        });
        SEL sHH = @selector(tableView:heightForHeaderInSection:), sHF = @selector(tableView:heightForFooterInSection:);
        __block CGFloat (*oHH)(id, SEL, id, NSInteger), (*oHF)(id, SEL, id, NSInteger);
        oHH = (void *)hookTable(c, sHH, ^CGFloat(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? 8 : oHH(me, sHH, tv, s);
        });
        oHF = (void *)hookTable(c, sHF, ^CGFloat(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? 24 : oHF(me, sHF, tv, s);
        });
        gRowInstalled = YES;
        ULOG(@"settings row installed");
    });
}

#pragma mark - fallback button

@interface UGestureTarget : NSObject
+ (instancetype)shared;
- (void)handle;
@end
@implementation UGestureTarget
+ (instancetype)shared { static UGestureTarget *t; static dispatch_once_t o; dispatch_once(&o, ^{ t = UGestureTarget.new; }); return t; }
- (void)handle { UPresentSettings(); }
@end

// Only when the "Unslop" row could not be added to Viber's Settings (a Viber update
// renamed the screen): a small floating button above the tab bar opens Unslop instead,
// so Unslop can always be reached.
void UInstallSettingsGesture(UITabBarController *tbc) {
    if (gRowInstalled) return;
    const NSInteger kUnslopButtonTag = 0x05104057;
    for (UIView *v in tbc.view.subviews) if (v.tag == kUnslopButtonTag) return;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = kUnslopButtonTag;
    b.frame = CGRectMake(tbc.view.bounds.size.width - 52, tbc.tabBar.frame.origin.y - 52, 36, 36);
    b.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    b.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.12];
    b.layer.cornerRadius = 18;
    b.tintColor = UIColor.labelColor;
    b.accessibilityLabel = @"Unslop settings";
    [b setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
    [b addTarget:UGestureTarget.shared action:@selector(handle) forControlEvents:UIControlEventTouchUpInside];
    [tbc.view addSubview:b];
    ULOG(@"settings button installed (fallback)");
}

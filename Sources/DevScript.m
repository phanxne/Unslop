// SPDX-License-Identifier: GPL-3.0-or-later
// Development aid (launch argument -unslop.devscript "step;step;..."): drives the app from
// inside, for checks on a device when no UI automation is available. Steps:
//   wait:S        pause S seconds
//   tab:N         select tab N
//   snap:NAME     save the screen to Library/Caches/unslop-snap-NAME.png
//   calls:CMD     Native Calls: filter=All|Missed|Viber|Viber Out, contacts, recents
//   more:CMD      Native Settings Tab: open=<row title>, profile (view only), back
//   chats:CMD     Native Chat List: rows (count and timing only), scroll=Y
//   row:TITLE     open the row with this title in the top screen's table (navigation rows only)
//   pop           go back one screen
//   info          open the open chat's info, as a tap on its title does (view only)
//   toggle:T=on|off  Native Settings Pages: flip the switch of row T (local settings only)
//   state:T       log the switch state of row T as Viber's own page has it
//   footlink:T    open the link in the description under row T (view only)
//   pick:T        open row T through the native settings page (as a tap in it does)
//   rows          log the rows the native settings page reads (titles and kinds only)
//   langreset     drop the app's own language override (follow the phone's language again)
//   unslop        open Unslop's own settings as a sheet, as its settings button does (view only)
//   conv:CMD      Native Conversation: see UTranscriptDev in Transcript.m
//   attach:CMD    + menu and sticker sheet: see UAttachDev in Attach.m
//   alert:TITLE   answer a shown alert with button TITLE
// Steps never call, react, forward or edit the profile. The few that type, send or run a message
// action (conv:type=, conv:send, conv:act=, attach:select=, attach:tapsticker) work only while My
// Notes is the open chat (UDevMyNotesChat in Chats.m), and so does alert: for any answer other
// than the harmless ones in safeAnswer below.
// Launch argument -unslop.devstyle light|dark (with or without a script): forces that appearance
// on every window of the app for this launch only, also on windows made later and when the app
// sets its own style. Launch arguments are not saved; the phone's setting is not touched.
// Launch argument -unslop.devtraits contrast,bold (either or both): Increase Contrast and Bold
// Text on every window, for what follows the trait collection, also for this launch only.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static UIWindow *keyWindow(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) if (w.isKeyWindow) return w;
    }
    return nil;
}

static UITabBarController *tabs(UIViewController *vc) {
    if ([vc isKindOfClass:UITabBarController.class]) return (UITabBarController *)vc;
    for (UIViewController *c in vc.childViewControllers) { UITabBarController *t = tabs(c); if (t) return t; }
    return nil;
}

static void snap(NSString *name) {
    UIWindow *w = keyWindow();
    if (!w) return;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithBounds:w.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:YES];
    }];
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    [UIImagePNGRepresentation(img) writeToURL:[dir URLByAppendingPathComponent:[NSString stringWithFormat:@"unslop-snap-%@.png", name]] atomically:YES];
    UDevLog([NSString stringWithFormat:@"devscript: snap %@", name]);
}

static UIViewController *topVC(void) {
    UIViewController *t = tabs(keyWindow().rootViewController).selectedViewController;
    if ([t isKindOfClass:UINavigationController.class]) t = ((UINavigationController *)t).topViewController;
    return t;
}

static UITableView *tableIn(UIView *v) {
    if ([v isKindOfClass:UITableView.class]) return (UITableView *)v;
    for (UIView *s in v.subviews) { UITableView *t = tableIn(s); if (t) return t; }
    return nil;
}

static BOOL hasText(UIView *v, NSString *t) {
    if ([v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:t]) return YES;
    for (UIView *s in v.subviews) if (hasText(s, t)) return YES;
    return NO;
}

static void logButtons(UIView *v) {
    if ([v isKindOfClass:UIButton.class]) {
        UIButton *b = (UIButton *)v;
        UDevLog([NSString stringWithFormat:@"devscript: button '%@' sel=%d en=%d bg=%@ cfgbg=%@ title=%@ tint=%@", b.currentTitle ?: b.configuration.title,
                 b.isSelected, b.isEnabled, b.backgroundColor, b.configuration.background.backgroundColor, b.currentTitleColor, b.tintColor]);
    }
    for (UIView *s in v.subviews) logButtons(s);
}

static void openRow(NSString *title) {
    // Language leaves the app (the system's language page) and has changed the app's language before.
    if ([title isEqual:@"Language"]) { UDevLog(@"devscript: Language is not opened by scripts"); return; }
    UITableView *tv = tableIn(topVC().view);
    if (!tv) { UDevLog(@"devscript: no table"); return; }
    for (NSInteger s = 0; s < tv.numberOfSections; s++)
        for (NSInteger r = 0; r < [tv numberOfRowsInSection:s]; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            UITableViewCell *c = [tv.dataSource tableView:tv cellForRowAtIndexPath:ip];
            if (!hasText(c, title)) continue;
            if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
            return;
        }
    UDevLog(@"devscript: no such row");
}

static void toggleRow(NSString *arg, BOOL change) {
    NSArray *kv = [arg componentsSeparatedByString:@"="];
    UIViewController *vc = topVC();
    for (NSDictionary *sec in USettingsPageSections(vc)) for (NSDictionary *r in sec[@"rows"]) {
        if (![r[@"title"] isEqual:kv[0]] || !r[@"switch"]) continue;
        if (change && kv.count > 1) USettingsPageToggle(vc, [r[@"section"] integerValue], [r[@"row"] integerValue], [kv[1] isEqual:@"on"]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            for (NSDictionary *s2 in USettingsPageSections(vc)) for (NSDictionary *r2 in s2[@"rows"])
                if ([r2[@"title"] isEqual:kv[0]]) UDevLog([NSString stringWithFormat:@"devscript: switch %@ = %@", kv[0], r2[@"switch"]]);
        });
        return;
    }
    UDevLog(@"devscript: no such switch");
}

static void run(NSArray<NSString *> *steps, NSUInteger i) {
    if (i >= steps.count) { UIApplication.sharedApplication.idleTimerDisabled = NO; UDevLog(@"devscript: done"); return; }
    UIApplication.sharedApplication.idleTimerDisabled = YES;   // no auto-lock halfway through a script
    NSString *step = [steps[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSRange colon = [step rangeOfString:@":"];
    NSString *op = colon.location == NSNotFound ? step : [step substringToIndex:colon.location];
    NSString *arg = colon.location == NSNotFound ? @"" : [step substringFromIndex:colon.location + 1];
    double delay = 0.6;
    if ([op isEqual:@"wait"]) delay = arg.doubleValue;
    else if ([op isEqual:@"tab"]) {
        UITabBarController *t = tabs(keyWindow().rootViewController);
        NSUInteger n = (NSUInteger)arg.integerValue;
        if (t && n < t.viewControllers.count) {
            UIViewController *target = t.viewControllers[n];
            if (![t.delegate respondsToSelector:@selector(tabBarController:shouldSelectViewController:)] || [t.delegate tabBarController:t shouldSelectViewController:target]) {
                t.selectedViewController = target;
                if ([t.delegate respondsToSelector:@selector(tabBarController:didSelectViewController:)]) [t.delegate tabBarController:t didSelectViewController:target];
            }
        }
    } else if ([op isEqual:@"find"]) {   // opens the search tab and types arg into its field; empty arg shows suggestions
        UITabBarController *t = tabs(keyWindow().rootViewController);
        UIViewController *host = nil;
        if (@available(iOS 18, *)) {
            for (UITab *tab in t.tabs) if ([tab isKindOfClass:UISearchTab.class]) { t.selectedTab = tab; host = tab.viewController; }
        }
        if ([host isKindOfClass:UINavigationController.class]) host = ((UINavigationController *)host).topViewController;
        UISearchController *sc = host.navigationItem.searchController;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            sc.active = YES;
            [sc.searchBar becomeFirstResponder];
            sc.searchBar.text = arg;
            id<UISearchBarDelegate> d = sc.searchBar.delegate;
            if ([d respondsToSelector:@selector(searchBar:textDidChange:)]) [d searchBar:sc.searchBar textDidChange:arg];
            [sc.searchResultsUpdater updateSearchResultsForSearchController:sc];
        });
        UDevLog([NSString stringWithFormat:@"devscript: find host=%@ sc=%@ chars=%lu", NSStringFromClass(host.class), sc ? @"yes" : @"no", (unsigned long)arg.length]);
    } else if ([op isEqual:@"snap"]) snap(arg);
    else if ([op isEqual:@"calls"]) UCallsDev(arg);
    else if ([op isEqual:@"more"]) UMoreDev(arg);
    else if ([op isEqual:@"row"]) openRow(arg);
    else if ([op isEqual:@"chats"]) UChatsDev(arg);
    else if ([op isEqual:@"search"]) USearchDev(arg);
    else if ([op isEqual:@"attach"]) UAttachDev(arg);
    else if ([op isEqual:@"conv"]) UTranscriptDev(arg);
    else if ([op isEqual:@"toggle"]) toggleRow(arg, YES);
    else if ([op isEqual:@"state"]) toggleRow(arg, NO);
    else if ([op isEqual:@"footlink"]) {
        for (NSDictionary *sec in USettingsPageSections(topVC())) for (NSDictionary *r in sec[@"rows"])
            if ([r[@"title"] isEqual:arg]) { UDevLog([NSString stringWithFormat:@"devscript: link %@", sec[@"footerLink"]]); USettingsPageFooterLink(topVC(), [sec[@"section"] integerValue]); }
    }
    else if ([op isEqual:@"alert"]) {   // answers a shown alert with the named button
        static NSSet *safeAnswer;   // answers that can't send, call or change anything
        static dispatch_once_t once;
        dispatch_once(&once, ^{ safeAnswer = [NSSet setWithArray:@[@"Cancel", @"OK", @"Not Now", @"Close", @"Later", @"Don't Allow", @"Turn Unslop back on"]]; });
        BOOL allowed = [safeAnswer containsObject:arg] || UDevInMyNotes();
        if (!allowed) UDevLog([NSString stringWithFormat:@"devscript: alert %@ refused outside My Notes", arg]);
        UIAlertAction *hit = nil; UIViewController *shown = nil;
        if (allowed) for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) if ([sc isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                for (UIViewController *p = w.rootViewController.presentedViewController; p; p = p.presentedViewController)
                    if ([p isKindOfClass:UIAlertController.class])
                        for (UIAlertAction *a in ((UIAlertController *)p).actions) if ([a.title isEqual:arg]) { hit = a; shown = p; }
            }
        void (^h)(UIAlertAction *) = hit ? [hit valueForKey:@"handler"] : nil;
        if (hit) [shown dismissViewControllerAnimated:YES completion:^{ if (h) h(hit); }];
        if (allowed) UDevLog(hit ? [NSString stringWithFormat:@"devscript: alert %@", arg] : @"devscript: no such alert");
    }
    else if ([op isEqual:@"pick"]) {
        for (NSDictionary *sec in USettingsPageSections(topVC())) for (NSDictionary *r in sec[@"rows"])
            if ([r[@"title"] isEqual:arg] && !r[@"switch"] && !r[@"button"]) USettingsPageSelect(topVC(), [r[@"section"] integerValue], [r[@"row"] integerValue]);
    }
    else if ([op isEqual:@"rows"]) {
        for (NSDictionary *sec in USettingsPageSections(topVC())) {
            NSMutableArray *t = [NSMutableArray array];
            for (NSDictionary *r in sec[@"rows"]) [t addObject:[NSString stringWithFormat:@"%@%@", r[@"title"], r[@"button"] ? @"(choice)" : r[@"switch"] ? @"(switch)" : @""]];
            UDevLog([NSString stringWithFormat:@"devscript: [%@] %@ | %@", sec[@"section"], sec[@"header"] ?: @"", [t componentsJoinedByString:@", "]]);
        }
    }
    else if ([op isEqual:@"buttons"]) logButtons(topVC().view);
    else if ([op isEqual:@"langreset"]) {
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        UDevLog([NSString stringWithFormat:@"devscript: languages were %@", [[d persistentDomainForName:NSBundle.mainBundle.bundleIdentifier][@"AppleLanguages"] componentsJoinedByString:@","]]);
        [d removeObjectForKey:@"AppleLanguages"];
        [d synchronize];
    }
    else if ([op isEqual:@"unslop"]) UPresentSettings();
    else if ([op isEqual:@"pop"]) [topVC().navigationController popViewControllerAnimated:NO];
    else if ([op isEqual:@"info"]) {   // opens the open chat's info, as a tap on its title does (view only)
        UIViewController *t = topVC();
        SEL s = NSSelectorFromString(@"handleNavigationTitleViewTap");
        if ([t isKindOfClass:NSClassFromString(@"VIBConversationDetailVC")] && [t respondsToSelector:s]) ((void (*)(id, SEL))objc_msgSend)(t, s);
        else UDevLog(@"devscript: info needs an open chat");
    }
    UIViewController *shown = tabs(keyWindow().rootViewController).presentedViewController;
    if ([shown isKindOfClass:UINavigationController.class]) shown = ((UINavigationController *)shown).topViewController;
    UDevLog([NSString stringWithFormat:@"devscript: %@ top=%@%@", step, NSStringFromClass(topVC().class),
             shown ? [@" presented=" stringByAppendingString:NSStringFromClass(shown.class)] : @""]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ run(steps, i + 1); });
}

// -unslop.devstyle light|dark: the appearance of every window for this launch only.
static UIUserInterfaceStyle gDevStyle;

static void styleWindow(UIWindow *w) {
    if (w.overrideUserInterfaceStyle != gDevStyle) w.overrideUserInterfaceStyle = gDevStyle;
}

static void installDevStyle(void) {
    NSString *name = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.devstyle"];
    gDevStyle = [name isEqual:@"light"] ? UIUserInterfaceStyleLight : [name isEqual:@"dark"] ? UIUserInterfaceStyleDark : UIUserInterfaceStyleUnspecified;
    if (gDevStyle == UIUserInterfaceStyleUnspecified) return;
    // The app's own theme sets a window's style too: every later setting keeps the forced one.
    SEL sel = @selector(setOverrideUserInterfaceStyle:);
    Method m = class_getInstanceMethod(UIWindow.class, sel);
    void (*set)(id, SEL, UIUserInterfaceStyle) = (void (*)(id, SEL, UIUserInterfaceStyle))method_getImplementation(m);
    UReplace(UIWindow.class, sel, NO, ^(UIWindow *w, UIUserInterfaceStyle style) {
        if (style != gDevStyle) UDevLog([NSString stringWithFormat:@"devstyle: %@ asked for style %ld, kept %@", NSStringFromClass(w.class), (long)style, name]);
        set(w, sel, gDevStyle);
    });
    void (^all)(NSNotification *) = ^(NSNotification *n) {
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
            if ([sc isKindOfClass:UIWindowScene.class]) for (UIWindow *w in ((UIWindowScene *)sc).windows) styleWindow(w);
    };
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:all];
    [nc addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:all];
    [nc addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        if ([n.object isKindOfClass:UIWindow.class]) styleWindow(n.object);
    }];
    UDevLog([NSString stringWithFormat:@"devstyle: %@ on every window", name]);
}

static void installDevTraits(void) {
    NSString *names = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.devtraits"];
    if (!names.length) return;
    if (@available(iOS 17, *)) {
        BOOL contrast = [names containsString:@"contrast"], bold = [names containsString:@"bold"];
        void (^set)(UIWindow *) = ^(UIWindow *w) {
            if (contrast) w.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
            if (bold) w.traitOverrides.legibilityWeight = UILegibilityWeightBold;
        };
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        for (NSNotificationName n in @[UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification])
            [nc addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *x) { if ([x.object isKindOfClass:UIWindow.class]) set(x.object); }];
        UDevLog([NSString stringWithFormat:@"devtraits: %@", names]);
    }
}

void UInstallDevScript(void) {
    installDevStyle();
    installDevTraits();
    NSString *script = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.devscript"];
    if (!script.length) return;
    NSArray *steps = [script componentsSeparatedByString:@";"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ run(steps, 0); });
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat List: Viber's Chats list drawn as the Messages conversation list by
// ChatsUI.swift.
//
// Viber's Chats controller stays with its table, folders, search and bar buttons. Unslop
// reads each row from Viber's own cell (name, preview, time, unread, muted, picture), covers
// the list with a stock list and forwards every action: a tap opens the chat through Viber's
// row tap, swipe actions and the context menu are Viber's own.
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static UITableView *tableOf(UIViewController *vc) {
    static const void *key = &key;
    UITableView *t = objc_getAssociatedObject(vc, key);
    if (t || !vc.isViewLoaded) return t;
    Ivar iv = class_getInstanceVariable(object_getClass(vc), "tableView");
    id x = iv ? object_getIvar(vc, iv) : nil;
    if ([x isKindOfClass:UITableView.class]) t = x;
    for (UIView *s in vc.view.subviews) if (!t && [s isKindOfClass:UITableView.class]) t = (UITableView *)s;
    if (t) objc_setAssociatedObject(vc, key, t, OBJC_ASSOCIATION_ASSIGN);
    return t;
}

static id prop(id o, NSString *k) {
    @try { return [o respondsToSelector:NSSelectorFromString(k)] ? [o valueForKey:k] : nil; } @catch (NSException *e) { return nil; }
}

static BOOL shown(UIView *v) {
    if (![v isKindOfClass:UIView.class] || !v.superview) return NO;
    for (UIView *p = v; p && ![p isKindOfClass:UITableViewCell.class]; p = p.superview) if (p.hidden || p.alpha < 0.01) return NO;
    return YES;
}

// Rows in order, as {section, row} pairs over every section of Viber's list.
NSInteger UChatsCount(UIViewController *vc) {
    UITableView *tv = tableOf(vc);
    id<UITableViewDataSource> ds = tv.dataSource;
    if (!ds) return 0;
    NSInteger ns = [ds respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [ds numberOfSectionsInTableView:tv] : 1, n = 0;
    for (NSInteger s = 0; s < ns; s++) n += [ds tableView:tv numberOfRowsInSection:s];
    return n;
}

static NSIndexPath *pathAt(UITableView *tv, NSInteger index) {
    id<UITableViewDataSource> ds = tv.dataSource;
    NSInteger ns = [ds respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [ds numberOfSectionsInTableView:tv] : 1;
    for (NSInteger s = 0; s < ns; s++) {
        NSInteger nr = [ds tableView:tv numberOfRowsInSection:s];
        if (index < nr) return [NSIndexPath indexPathForRow:index inSection:s];
        index -= nr;
    }
    return nil;
}

static NSString *plain(id label) {
    if (![label isKindOfClass:UILabel.class]) return nil;
    NSString *t = ((UILabel *)label).attributedText.string ?: ((UILabel *)label).text;
    t = [t stringByReplacingOccurrencesOfString:@"￼" withString:@""];
    t = [[t componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    return [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// One flat color: the empty circle Viber shows until the picture is there.
static BOOL isBlank(UIImage *img) {
    enum { n = 16 };
    uint8_t px[n * n * 4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, n, n, 8, n * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, n, n), img.CGImage);
    CGContextRelease(ctx);
    for (int y = 4; y < 12; y++) for (int x = 4; x < 12; x++) for (int c = 0; c < 4; c++)   // inside the circle
        if (abs(px[(y * n + x) * 4 + c] - px[(4 * n + 4) * 4 + c]) > 4) return NO;
    return YES;
}

static UIImage *avatarOf(UITableViewCell *cell) {
    UIView *a = prop(cell, @"avatarView");
    if (![a isKindOfClass:UIView.class] || a.bounds.size.width < 8) return nil;
    // Only once Viber has its picture: an image view inside with an image.
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:a];
    BOOL loaded = NO;
    for (NSUInteger i = 0; i < q.count && i < 40; i++) {
        if ([q[i] isKindOfClass:UIImageView.class] && ((UIImageView *)q[i]).image && !q[i].hidden) { loaded = YES; break; }
        [q addObjectsFromArray:q[i].subviews];
    }
    if (!loaded) return nil;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithBounds:a.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [a.layer renderInContext:c.CGContext];
    }];
    return isBlank(img) ? nil : img;
}

// Cells read for rows Viber has not shown yet keep loading their picture; a few are kept so
// the picture can be read once it is there.
static NSMutableDictionary<NSString *, UITableViewCell *> *gPending;

// {name, preview, date, unread, muted, verified, avatar, hidden, key}
NSDictionary *UChatsRow(UIViewController *vc, NSInteger index) {
    UITableView *tv = tableOf(vc);
    NSIndexPath *ip = tv ? pathAt(tv, index) : nil;
    if (!ip) return nil;
    UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
    if (!cell) {
        @try { cell = [tv.dataSource tableView:tv cellForRowAtIndexPath:ip]; } @catch (NSException *e) { return nil; }
        if (cell) { cell.frame = CGRectMake(0, 0, tv.bounds.size.width ?: 390, 82); [cell layoutIfNeeded]; }
    }
    if (!cell) return nil;
    NSMutableDictionary *d = [@{@"section": @(ip.section), @"row": @(ip.row)} mutableCopy];
    if (cell.hidden) { d[@"hidden"] = @YES; return d; }
    NSString *name = plain(prop(cell, @"nameLabel"));
    if (!name.length) { d[@"hidden"] = @YES; return d; }
    d[@"name"] = name;
    NSString *text = plain(prop(cell, @"messageTextLabel")), *date = plain(prop(cell, @"dateLabel"));
    if (text.length) d[@"preview"] = text;
    if (date.length) d[@"date"] = date;
    d[@"unread"] = @(shown(prop(cell, @"badgeView")) || shown(prop(cell, @"badgeMarkedAsUnreadView")));
    d[@"muted"] = @(shown(prop(cell, @"mutedSignImageView")) || shown(prop(cell, @"snoozedIcon")));
    d[@"verified"] = @(shown(prop(cell, @"verifiedMarkImageView")));
    UIImage *img = avatarOf(cell);
    if (img) d[@"avatar"] = img;
    else {
        if (!gPending) gPending = [NSMutableDictionary dictionary];
        if (gPending.count > 60) [gPending removeAllObjects];
        gPending[name] = cell;
    }
    return d;
}

// Pictures that finished loading in cells read earlier, by chat name.
NSDictionary *UChatsLoadedAvatars(void) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *name in gPending.allKeys) {
        UIImage *img = avatarOf(gPending[name]);
        if (img) { out[name] = img; [gPending removeObjectForKey:name]; }
    }
    return out;
}

static NSIndexPath *viberPath(UIViewController *vc, NSInteger section, NSInteger row, UITableView **table) {
    UITableView *tv = tableOf(vc);
    if (table) *table = tv;
    if (!tv || section >= tv.numberOfSections || row >= [tv numberOfRowsInSection:section]) return nil;
    return [NSIndexPath indexPathForRow:row inSection:section];
}

void UChatsOpen(UIViewController *vc, NSInteger section, NSInteger row) {
    UITableView *tv = nil;
    NSIndexPath *ip = viberPath(vc, section, row, &tv);
    if (!ip || ![tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) return;
    [tv selectRowAtIndexPath:ip animated:NO scrollPosition:UITableViewScrollPositionNone];
    [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [tv deselectRowAtIndexPath:ip animated:NO];
    });
}

// Viber's own swipe actions for a row, run against Viber's table.
UISwipeActionsConfiguration *UChatsSwipe(UIViewController *vc, NSInteger section, NSInteger row, BOOL leading) {
    UITableView *tv = nil;
    NSIndexPath *ip = viberPath(vc, section, row, &tv);
    SEL s = leading ? @selector(tableView:leadingSwipeActionsConfigurationForRowAtIndexPath:)
                    : @selector(tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:);
    if (!ip || ![tv.delegate respondsToSelector:s]) return nil;
    UISwipeActionsConfiguration *cfg = nil;
    @try { cfg = ((id (*)(id, SEL, id, id))objc_msgSend)(tv.delegate, s, tv, ip); } @catch (NSException *e) { return nil; }
    if (!cfg.actions.count) return nil;
    NSMutableArray *actions = [NSMutableArray array];
    for (UIContextualAction *a in cfg.actions) {
        UIContextualAction *b = [UIContextualAction contextualActionWithStyle:a.style title:a.title
            handler:^(UIContextualAction *me, UIView *view, void (^done)(BOOL)) {
                if (a.handler) a.handler(a, tv, done); else done(NO);
            }];
        b.image = a.image;
        b.backgroundColor = a.backgroundColor;
        [actions addObject:b];
    }
    UISwipeActionsConfiguration *out = [UISwipeActionsConfiguration configurationWithActions:actions];
    out.performsFirstActionWithFullSwipe = cfg.performsFirstActionWithFullSwipe;
    return out;
}

// Viber's own context menu for a row, if it has one.
UIContextMenuConfiguration *UChatsMenu(UIViewController *vc, NSInteger section, NSInteger row) {
    UITableView *tv = nil;
    NSIndexPath *ip = viberPath(vc, section, row, &tv);
    SEL s = @selector(tableView:contextMenuConfigurationForRowAtIndexPath:point:);
    if (!ip || ![tv.delegate respondsToSelector:s]) return nil;
    @try { return [tv.delegate tableView:tv contextMenuConfigurationForRowAtIndexPath:ip point:CGPointZero]; } @catch (NSException *e) { return nil; }
}

// Viber fetches older chats as its own list nears the end: scroll it there.
void UChatsLoadMore(UIViewController *vc) {
    UITableView *tv = tableOf(vc);
    if (!tv) return;
    CGFloat bottom = MAX(tv.contentSize.height + tv.adjustedContentInset.bottom - tv.bounds.size.height, -tv.adjustedContentInset.top);
    if (tv.contentOffset.y >= bottom - 1) return;
    [tv setContentOffset:CGPointMake(0, bottom) animated:NO];
    [tv layoutIfNeeded];
    if ([tv.delegate respondsToSelector:@selector(scrollViewDidScroll:)]) [tv.delegate scrollViewDidScroll:tv];
}

NSString *UDevOpenedChat;   // the chat a dev script opened last
static __weak UIViewController *gDevChat;   // its conversation screen, once pushed
static NSUInteger gDevOpenCount;   // each open's number: only the latest one may set gDevChat

static void devOpen(UIViewController *vc, NSDictionary *r) {
    UDevOpenedChat = r[@"name"];
    gDevChat = nil;
    NSUInteger mine = ++gDevOpenCount;
    UINavigationController *nav = vc.navigationController;
    UIViewController *before = nav.topViewController;
    UChatsOpen(vc, [r[@"section"] integerValue], [r[@"row"] integerValue]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != gDevOpenCount) return;   // a later open owns the gate
        UIViewController *top = nav.topViewController;
        if (top != before && [top isKindOfClass:NSClassFromString(@"VIBConversationDetailVC")]) gDevChat = top;
    });
}

// Viber's own flag for the chat a conversation screen shows: 1 My Notes, 0 another chat,
// -1 when the model can't be read (then only the name and the screen identity count).
static int myNotesFlag(UIViewController *chat) {
    SEL flag = NSSelectorFromString(@"isMyNotes");
    for (NSString *key in @[@"conversation", @"conversationModel", @"currentConversation"]) {
        if (![chat respondsToSelector:NSSelectorFromString(key)]) continue;
        id model = nil;
        @try { model = [chat valueForKey:key]; } @catch (id e) {}
        if ([model respondsToSelector:flag]) return ((BOOL (*)(id, SEL))objc_msgSend)(model, flag) ? 1 : 0;
    }
    return -1;
}

// Dev actions that send or change messages run only in My Notes: the chat a script opened by
// that name, while that very screen is on top and Viber's model (when readable) agrees.
UIViewController *UDevMyNotesChat(void) {
    UIViewController *c = gDevChat;
    if (!c || ![UDevOpenedChat isEqual:@"My Notes"] || c.navigationController.topViewController != c || !c.view.window) return nil;
    int flag = myNotesFlag(c);
    static int logged = 2;
    if (flag != logged) { logged = flag; UDevLog([NSString stringWithFormat:@"dev gate: My Notes check by %@", flag < 0 ? @"name only" : (flag ? @"Viber's model" : @"Viber's model: NOT My Notes")]); }
    return flag == 0 ? nil : c;
}

BOOL UDevInMyNotes(void) { return UDevMyNotesChat() != nil; }

#pragma mark - search tab

// Search as the iOS 26 search tab (a separate button at the end of the tab bar that turns
// into a search field at the bottom), with Viber's own search controller in it.
UIViewController *UChatsSearchHost(UIViewController *chats);   // ChatsUI.swift
static const void *kTabKey = &kTabKey;
static __weak UITabBarController *gSearchBar;
static __weak UIViewController *gSearchChats;
static NSArray<UIViewController *> *gTabVCs;   // the tab bar's screens: it lists none once it has tabs

static UIViewController *chatsIn(UITabBarController *t) {
    for (UIViewController *vc in t.viewControllers.count ? t.viewControllers : gTabVCs) {
        UIViewController *root = [vc isKindOfClass:UINavigationController.class] ? ((UINavigationController *)vc).viewControllers.firstObject : vc;
        if ([NSStringFromClass(root.class) containsString:@"ChatsListViewController"]) return root;
    }
    return nil;
}

void UChatsSearchTab(UITabBarController *t) {
    if (!UPref(@"theme.native") || !UPref(@"theme.chats")) return;
    if (@available(iOS 26, *)) {
        UIViewController *chats = chatsIn(t);
        NSArray<UIViewController *> *vcs = t.viewControllers;
        static const void *hostKey = &hostKey;
        UIViewController *host = chats ? objc_getAssociatedObject(chats, hostKey) : nil;
        if (!chats || vcs.count < 2 || (!host && !chats.navigationItem.searchController)) return;
        if (!host) {
            host = UChatsSearchHost(chats);
            objc_setAssociatedObject(chats, hostKey, host, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // A screen belongs to one tab for good: UIKit asserts if a new tab offers it again.
        static NSMapTable<UIViewController *, UITab *> *made;
        static UISearchTab *search;
        if (!made) made = [NSMapTable weakToStrongObjectsMapTable];
        if (gSearchBar == t && [gTabVCs isEqualToArray:vcs] && t.tabs.count == vcs.count + 1) return;
        UIViewController *selected = t.selectedViewController;
        NSMutableArray<UITab *> *tabs = [NSMutableArray array];
        UITab *selTab = nil;
        for (UIViewController *vc in vcs) {
            UITabBarItem *it = vc.tabBarItem;
            UITab *tab = [made objectForKey:vc];
            if (!tab) {
                tab = [[UITab alloc] initWithTitle:it.title ?: @"" image:it.image identifier:[NSString stringWithFormat:@"unslop.%p", vc]
                            viewControllerProvider:^UIViewController *(UITab *x) { return vc; }];
                [made setObject:tab forKey:vc];
            }
            tab.title = it.title ?: @"";
            tab.image = it.image;
            tab.badgeValue = it.badgeValue;
            objc_setAssociatedObject(it, kTabKey, tab, OBJC_ASSOCIATION_ASSIGN);
            if (vc == selected) selTab = tab;
            [tabs addObject:tab];
        }
        if (!search) {
            search = [[UISearchTab alloc] initWithViewControllerProvider:^UIViewController *(UITab *x) { return host; }];
            search.automaticallyActivatesSearch = YES;
        }
        [tabs addObject:search];
        gSearchBar = t;
        gSearchChats = chats;
        gTabVCs = vcs;
        t.tabs = tabs;
        if (selTab) t.selectedTab = selTab;
        ULOG(@"chats: search tab");
    }
}

// Viber opened something from search (a chat): show it on the Chats tab.
void UChatsShowChats(void) {
    UITabBarController *t = gSearchBar;
    UIViewController *chats = gSearchChats;   // the tab bar lists its tabs' screens differently while search shows
    if (!t || !chats) return;
    if (@available(iOS 26, *)) {
        for (UITab *tab in t.tabs) {
            UIViewController *vc = tab.viewController;
            UIViewController *nav = chats.navigationController;
            if (vc == chats || (nav && vc == nav) || [tab.identifier isEqual:[NSString stringWithFormat:@"unslop.%p", nav ?: chats]]) {
                t.selectedTab = tab;
                return;
            }
        }
    }
}

#pragma mark - hosting

UIViewController *UChatsCard(UIViewController *vc);   // ChatsUI.swift

static const void *kCardKey = &kCardKey;
static __weak UIViewController *gChats;

static void syncCard(UIViewController *vc) {
    UIViewController *card = objc_getAssociatedObject(vc, kCardKey);
    if (!card) return;
    UWatchTable(tableOf(vc), vc);
    // Viber's floating folder chips and banners stay under the card; its bars stay on top.
    if (vc.view.subviews.lastObject != card.view) [vc.view bringSubviewToFront:card.view];
    ((void (*)(id, SEL))objc_msgSend)(card, NSSelectorFromString(@"unslopSync"));
}

static void addCard(UIViewController *vc) {
    gChats = vc;
    if (objc_getAssociatedObject(vc, kCardKey) || !tableOf(vc)) return;
    UIViewController *card = UChatsCard(vc);
    if (!card) return;
    objc_setAssociatedObject(vc, kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [vc addChildViewController:card];
    card.view.frame = vc.view.bounds;
    card.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view addSubview:card.view];
    [card didMoveToParentViewController:vc];
}

static void after(Class c, NSString *name, void (^then)(UIViewController *)) {
    SEL s = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(c, s);
    if (!m) return;
    IMP o = method_getImplementation(m);
    IMP imp = [name hasSuffix:@":"]
        ? imp_implementationWithBlock(^(UIViewController *vc, BOOL a) { ((void (*)(id, SEL, BOOL))o)(vc, s, a); then(vc); })
        : imp_implementationWithBlock(^(UIViewController *vc) { ((void (*)(id, SEL))o)(vc, s); then(vc); });
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}


// UIKit's own tab code must see the tab bar as it is: only other callers get the screens.
static BOOL fromUIKit(void *ret) {
    static const void *uikit;
    if (!uikit) { Dl_info i; if (dladdr((void *)method_getImplementation(class_getInstanceMethod(UIView.class, @selector(layoutSubviews))), &i)) uikit = i.dli_fbase; }
    Dl_info i;
    return dladdr(ret, &i) && i.dli_fbase == uikit;
}

static BOOL tabsMode(UITabBarController *t) {
    if (@available(iOS 26, *)) return t == gSearchBar && gTabVCs.count && t.tabs.count > gTabVCs.count;
    return NO;
}

static UITab *tabFor(UITabBarController *t, UIViewController *vc) API_AVAILABLE(ios(18.0)) {
    if (!vc) return nil;
    NSString *tid = [NSString stringWithFormat:@"unslop.%p", vc];
    for (UITab *tab in t.tabs) if ([tab.identifier isEqual:tid]) return tab;
    return nil;
}

static void hookTabSelection(void) {
    Class c = UITabBarController.class;
    SEL gv = @selector(viewControllers), sv = @selector(selectedViewController), si = @selector(selectedIndex);
    SEL ssv = @selector(setSelectedViewController:), ssi = @selector(setSelectedIndex:);
    IMP ogv = method_getImplementation(class_getInstanceMethod(c, gv));
    IMP osv = method_getImplementation(class_getInstanceMethod(c, sv));
    IMP osi = method_getImplementation(class_getInstanceMethod(c, si));
    IMP ossv = method_getImplementation(class_getInstanceMethod(c, ssv));
    IMP ossi = method_getImplementation(class_getInstanceMethod(c, ssi));
    method_setImplementation(class_getInstanceMethod(c, gv), imp_implementationWithBlock(^NSArray *(UITabBarController *me) {
        BOOL ours = !fromUIKit(__builtin_return_address(0));
        NSArray *r = ((NSArray *(*)(id, SEL))ogv)(me, gv);
        return ours && !r.count && tabsMode(me) ? gTabVCs : r;
    }));
    method_setImplementation(class_getInstanceMethod(c, sv), imp_implementationWithBlock(^UIViewController *(UITabBarController *me) {
        BOOL ours = !fromUIKit(__builtin_return_address(0));
        if (@available(iOS 26, *)) if (ours && tabsMode(me)) {
            UITab *sel = me.selectedTab;
            for (UIViewController *vc in gTabVCs) if (tabFor(me, vc) == sel) return vc;
            if ([sel isKindOfClass:UISearchTab.class]) return sel.viewController;
        }
        return ((UIViewController *(*)(id, SEL))osv)(me, sv);
    }));
    method_setImplementation(class_getInstanceMethod(c, si), imp_implementationWithBlock(^NSUInteger(UITabBarController *me) {
        BOOL ours = !fromUIKit(__builtin_return_address(0));
        if (@available(iOS 26, *)) if (ours && tabsMode(me)) {
            UITab *sel = me.selectedTab;
            for (NSUInteger i = 0; i < gTabVCs.count; i++) if (tabFor(me, gTabVCs[i]) == sel) return i;
            return NSNotFound;
        }
        return ((NSUInteger (*)(id, SEL))osi)(me, si);
    }));
    method_setImplementation(class_getInstanceMethod(c, ssv), imp_implementationWithBlock(^(UITabBarController *me, UIViewController *v) {
        BOOL ours = !fromUIKit(__builtin_return_address(0));
        if (@available(iOS 26, *)) if (ours && tabsMode(me)) {
            UITab *tab = tabFor(me, v);
            if (!tab) for (UITab *x in me.tabs) if (x.viewController == v) tab = x;
            if (tab && me.selectedTab != tab) me.selectedTab = tab;
            return;
        }
        ((void (*)(id, SEL, id))ossv)(me, ssv, v);
    }));
    method_setImplementation(class_getInstanceMethod(c, ssi), imp_implementationWithBlock(^(UITabBarController *me, NSUInteger i) {
        BOOL ours = !fromUIKit(__builtin_return_address(0));
        if (@available(iOS 26, *)) if (ours && tabsMode(me)) {
            UITab *tab = i < gTabVCs.count ? tabFor(me, gTabVCs[i]) : nil;
            if (tab && me.selectedTab != tab) me.selectedTab = tab;
            return;
        }
        ((void (*)(id, SEL, NSUInteger))ossi)(me, ssi, i);
    }));
}

void UInstallChats(void) {
    if (!UPref(@"theme.chats")) return;
    Class c = NSClassFromString(@"ViberChatsList.ChatsListViewController");
    if (!c) { ULOG(@"chats: controller missing"); return; }
    after(c, @"viewWillAppear:", ^(UIViewController *vc) {
        addCard(vc);
        syncCard(vc);
        if (!gSearchBar && vc.tabBarController) UChatsSearchTab(vc.tabBarController);
    });
    // Viber sets up its search controller after the list first shows: add the tab once it has.
    after(c, @"viewDidAppear:", ^(UIViewController *vc) {
        for (NSNumber *t in @[@0, @0.5, @1.5, @4]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!gSearchBar && vc.tabBarController) UChatsSearchTab(vc.tabBarController);
            });
        }
    });
    after(c, @"viewDidLayoutSubviews", ^(UIViewController *vc) { syncCard(vc); });
    // Viber (and Unslop) pick and read tabs by screen or position. Once the bar has tabs it
    // lists no screens, so those go through the tabs, in the order the screens had.
    hookTabSelection();
    // Badges Viber sets on its tab items, onto the tabs that show them.
    SEL bs = @selector(setBadgeValue:);
    Method bm = class_getInstanceMethod(UITabBarItem.class, bs);
    void (*orig)(id, SEL, NSString *) = (void *)method_getImplementation(bm);
    method_setImplementation(bm, imp_implementationWithBlock(^(UITabBarItem *me, NSString *v) {
        orig(me, bs, v);
        if (@available(iOS 26, *)) {
            UITab *tab = objc_getAssociatedObject(me, kTabKey);
            if (tab && ![tab.badgeValue isEqual:me.badgeValue]) tab.badgeValue = me.badgeValue;
        }
    }));
    ULOG(@"chats: Messages list on");
}

// For -unslop.devscript: "rows" logs the count and the time to read them (no names).
void UChatsDev(NSString *cmd) {
    UIViewController *vc = gChats;
    if (!vc) { UDevLog(@"chats dev: no screen"); return; }
    if ([cmd isEqual:@"rows"]) {
        CFAbsoluteTime t = CFAbsoluteTimeGetCurrent();
        NSInteger n = UChatsCount(vc), hidden = 0, pics = 0, unread = 0;
        for (NSInteger i = 0; i < n; i++) {
            NSDictionary *r = UChatsRow(vc, i);
            if ([r[@"hidden"] boolValue]) hidden++;
            if (r[@"avatar"]) pics++;
            if ([r[@"unread"] boolValue]) unread++;
        }
        UDevLog([NSString stringWithFormat:@"chats dev: %ld rows, %ld hidden, %ld pictures, %ld unread, %.0f ms", (long)n, (long)hidden, (long)pics,
                 (long)unread, (CFAbsoluteTimeGetCurrent() - t) * 1000]);
    } else if ([cmd hasPrefix:@"search="]) {   // types into the search tab's field (view only)
        if (@available(iOS 26, *)) {
            UITabBarController *t = gSearchBar;
            for (UITab *tab in t.tabs) if ([tab isKindOfClass:UISearchTab.class]) t.selectedTab = tab;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UISearchController *sc = nil;
                for (UITab *tab in t.tabs) if ([tab isKindOfClass:UISearchTab.class]) {
                    UIViewController *v = tab.viewController;
                    if ([v isKindOfClass:UINavigationController.class]) v = ((UINavigationController *)v).viewControllers.firstObject;
                    sc = v.navigationItem.searchController;
                }
                sc.active = YES;
                sc.searchBar.text = [cmd substringFromIndex:7];
                [sc.searchResultsUpdater updateSearchResultsForSearchController:sc];
                if ([sc.searchBar.delegate respondsToSelector:@selector(searchBar:textDidChange:)]) [sc.searchBar.delegate searchBar:sc.searchBar textDidChange:sc.searchBar.text];
                UDevLog([NSString stringWithFormat:@"chats dev: search sc=%@ updater=%@", sc ? @"yes" : @"no", [(NSObject *)sc.searchResultsUpdater class]]);
            });
        }
    } else if ([cmd hasPrefix:@"result="]) {   // opens the first search result showing this text (a chat: view only)
        NSString *want = [cmd substringFromIndex:7];
        UIWindow *w = vc.view.window ?: UIApplication.sharedApplication.windows.firstObject;
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:w];
        for (NSUInteger i = 0; i < q.count && i < 3000; i++) {
            UIView *v = q[i];
            if ([v isKindOfClass:UICollectionView.class] || [v isKindOfClass:UITableView.class]) {
                for (UIView *cell in ([v isKindOfClass:UICollectionView.class] ? (NSArray<UIView *> *)((UICollectionView *)v).visibleCells : (NSArray<UIView *> *)((UITableView *)v).visibleCells)) {
                    NSMutableArray<UIView *> *cq = [NSMutableArray arrayWithObject:cell];
                    BOOL hit = NO;
                    for (NSUInteger j = 0; j < cq.count && j < 200 && !hit; j++) {
                        if ([cq[j] isKindOfClass:UILabel.class] && [((UILabel *)cq[j]).text isEqual:want]) hit = YES;
                        [cq addObjectsFromArray:cq[j].subviews];
                    }
                    if (!hit) continue;
                    if ([v isKindOfClass:UICollectionView.class]) {
                        UICollectionView *cv = (UICollectionView *)v;
                        NSIndexPath *ip = [cv indexPathForCell:(UICollectionViewCell *)cell];
                        if (ip && [cv.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
                    } else {
                        UITableView *tv = (UITableView *)v;
                        NSIndexPath *ip = [tv indexPathForCell:(UITableViewCell *)cell];
                        if (ip && [tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
                    }
                    UDevLog(@"chats dev: result opened");
                    return;
                }
            }
            [q addObjectsFromArray:v.subviews];
        }
        UDevLog(@"chats dev: no such result");
    } else if ([cmd hasPrefix:@"openat="]) {   // opens the Nth chat in the list (view only)
        NSInteger want = [cmd substringFromIndex:7].integerValue, seen = 0;   // counts shown rows only
        for (NSInteger i = 0, n = UChatsCount(vc); want >= 0 && i < n; i++) {
            NSDictionary *r = UChatsRow(vc, i);
            if (!r || [r[@"hidden"] boolValue]) continue;
            if (seen++ == want) { devOpen(vc, r); return; }
        }
        UDevLog(@"chats dev: no such chat");
    } else if ([cmd hasPrefix:@"open="]) {   // opens a chat as a tap on its row does (view only)
        NSString *want = [cmd substringFromIndex:5];
        for (NSInteger i = 0, n = UChatsCount(vc); i < n; i++) {
            NSDictionary *r = UChatsRow(vc, i);
            if ([r[@"name"] isEqual:want]) { devOpen(vc, r); return; }
        }
        UDevLog(@"chats dev: no such chat");
    } else if ([cmd isEqual:@"actions"]) {   // lists the first row's swipe and menu actions without running them
        NSDictionary *r = UChatsCount(vc) ? UChatsRow(vc, 0) : nil;
        NSInteger sec = [r[@"section"] integerValue], row = [r[@"row"] integerValue];
        NSMutableArray *out = [NSMutableArray array];
        for (NSNumber *lead in @[@YES, @NO]) {
            NSMutableArray *t = [NSMutableArray array];
            for (UIContextualAction *a in UChatsSwipe(vc, sec, row, lead.boolValue).actions) [t addObject:a.title ?: @"?"];
            [out addObject:[NSString stringWithFormat:@"%@=[%@]", lead.boolValue ? @"leading" : @"trailing", [t componentsJoinedByString:@","]]];
        }
        UIContextMenuConfiguration *m = nil;   // as the card's list offers it on a long press
        UIViewController *card = objc_getAssociatedObject(vc, kCardKey);
        for (UIView *v in card.view.subviews) if ([v isKindOfClass:UICollectionView.class]) {
            UICollectionView *cv = (UICollectionView *)v;
            m = [cv.delegate collectionView:cv contextMenuConfigurationForItemsAtIndexPaths:@[[NSIndexPath indexPathForItem:0 inSection:0]] point:CGPointZero];
        }
        UIMenu *(^prov)(NSArray *) = m ? [m valueForKey:@"actionProvider"] : nil;
        UIMenu *menu = prov ? prov(@[]) : nil;
        NSMutableArray *t = [NSMutableArray array];
        for (UIMenuElement *e in menu.children) [t addObject:e.title ?: @"?"];
        [out addObject:[NSString stringWithFormat:@"menu=%@[%@]", m ? @"yes" : @"no", [t componentsJoinedByString:@","]]];
        UDevLog([@"chats dev: " stringByAppendingString:[out componentsJoinedByString:@" "]]);
    } else if ([cmd hasPrefix:@"tapbar="]) {   // the tab bar's own tap path for item N
        UITabBarController *t = gSearchBar ?: vc.tabBarController;
        NSArray *items = t.tabBar.items;
        NSUInteger n = (NSUInteger)[cmd substringFromIndex:7].integerValue;
        SEL s = NSSelectorFromString(@"_tabBarDidChangeSelectionToItem:");
        UDevLog([NSString stringWithFormat:@"chats dev: tapbar %lu of %lu", (unsigned long)n, (unsigned long)items.count]);
        if (n < items.count && [t respondsToSelector:s]) ((void (*)(id, SEL, id))objc_msgSend)(t, s, items[n]);
    } else if ([cmd isEqual:@"tabs"]) {
        if (@available(iOS 26, *)) UDevLog([NSString stringWithFormat:@"chats dev: tabs %lu selected=%@ chatsTop=%@ presented=%@", (unsigned long)gSearchBar.tabs.count,
                                            gSearchBar.selectedTab.title, NSStringFromClass(vc.navigationController.topViewController.class),
                                            NSStringFromClass(gSearchBar.presentedViewController.class)]);
    } else if ([cmd hasPrefix:@"scroll="]) {
        UIViewController *card = objc_getAssociatedObject(vc, kCardKey);
        for (UIView *v in card.view.subviews) if ([v isKindOfClass:UIScrollView.class]) {
            UIScrollView *sv = (UIScrollView *)v;
            [sv setContentOffset:CGPointMake(0, [[cmd substringFromIndex:7] doubleValue] - sv.adjustedContentInset.top) animated:NO];
        }
    }
}

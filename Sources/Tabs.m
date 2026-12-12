// SPDX-License-Identifier: GPL-3.0-or-later
// Tab bar: applies the "Edit tab bar…" layout (order, removed and added tabs,
// start tab, names, icons, labels) and installs the Unslop settings button.
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <malloc/malloc.h>

#pragma mark - catalog

// Stored under "unslop.tabs.<key>", plain plist types (Export Settings… saves them):
//   order       array of tab IDs, in tab bar order
//   removed     array of Viber tab IDs the user removed
//   start       tab ID selected on launch (absent: Viber decides)
//   hideLabels  BOOL, icons only
//   titles      dictionary tab ID -> custom name
//   icons       dictionary tab ID -> SF Symbol name
static NSString *TK(NSString *k) { return [@"unslop.tabs." stringByAppendingString:k]; }

typedef NS_ENUM(NSInteger, UTabKind) { UTabViber, UTabScreen, UTabShortcut };

// Viber's own tabs. "match" is checked against the tab provider class name and the
// root view controller class name; the first entry that matches wins.
static NSArray<NSDictionary *> *ViberTabs(void) {
    static NSArray *a;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        a = @[
            @{@"id": @"chats", @"name": @"Chats", @"sym": @"message", @"match": @[@"ChatsList"]},
            @{@"id": @"calls", @"name": @"Calls", @"sym": @"phone", @"match": @[@"Calltacts"]},
            @{@"id": @"explore", @"name": @"Explore", @"sym": @"square.grid.2x2", @"match": @[@"Explore"]},
            @{@"id": @"stories", @"name": @"Stories", @"sym": @"play.rectangle.on.rectangle", @"match": @[@"Shortica"]},
            @{@"id": @"marketplace", @"name": @"Marketplace", @"sym": @"bag", @"match": @[@"Marketplace"]},
            @{@"id": @"chatgpt", @"name": @"ChatGPT", @"sym": @"sparkles", @"match": @[@"ChatGPT"]},
            @{@"id": @"dating", @"name": @"Dating", @"sym": @"heart", @"match": @[@"Dating"]},
            @{@"id": @"pay", @"name": @"Viber Pay", @"sym": @"creditcard", @"match": @[@"ViberPay"]},
            @{@"id": @"more", @"name": @"More", @"sym": @"ellipsis", @"match": @[@"MoreScreen"]},
        ];
    });
    return a;
}

// Other Viber screens that can become a tab. "tab" is the default tab bar title.
static NSArray<NSDictionary *> *ExtraTabs(void) {
    return @[
        @{@"id": @"x.contacts", @"name": @"Contacts", @"tab": @"Contacts", @"sym": @"person.2", @"kind": @(UTabScreen)},
        @{@"id": @"x.settings", @"name": @"Viber Settings", @"tab": @"Settings", @"sym": @"gearshape", @"kind": @(UTabShortcut)},
        @{@"id": @"x.notes", @"name": @"My Notes", @"tab": @"My Notes", @"sym": @"note.text", @"kind": @(UTabShortcut)},
    ];
}

static NSDictionary *InfoFor(NSString *tid) {
    for (NSDictionary *d in ViberTabs()) if ([d[@"id"] isEqual:tid]) return d;
    for (NSDictionary *d in ExtraTabs()) if ([d[@"id"] isEqual:tid]) return d;
    return nil;
}
static BOOL IsExtra(NSString *tid) { return [tid hasPrefix:@"x."]; }
static UTabKind KindOf(NSString *tid) { return IsExtra(tid) ? (UTabKind)[InfoFor(tid)[@"kind"] integerValue] : UTabViber; }
static BOOL Required(NSString *tid) { return [tid isEqual:@"chats"] || [tid isEqual:@"more"]; }

// ChatGPT and Dating stay out of the tab bar (and the editor) while their Clean up switch is on.
static BOOL HiddenByPref(NSString *tid) {
    if ([tid isEqual:@"chatgpt"]) return UPref(@"hide.chatgpt");
    if ([tid isEqual:@"dating"]) return UPref(@"hide.dating");
    return NO;
}

static NSUInteger MaxTabs(void) { return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? 8 : 5; }

#pragma mark - identifying Viber's tabs

static BOOL nameHits(NSString *name, NSArray<NSString *> *needles) {
    for (NSString *n in needles) if ([name containsString:n]) return YES;
    return NO;
}

static NSString *providerClassName(UIViewController *vc) {
    Class lazy = NSClassFromString(@"_TtC20ViberUIComponentsApp28LazyTabBarRootViewController");
    if (!lazy || ![vc isKindOfClass:lazy]) return nil;
    Ivar iv = class_getInstanceVariable(lazy, "tabBarItemProvider");
    if (!iv) return nil;
    void *ptr = *(void **)((char *)(__bridge void *)vc + ivar_getOffset(iv));
    if (!ptr || ((uintptr_t)ptr & 7) || malloc_size(ptr) == 0) return nil;
    Class k = object_getClass((__bridge id)ptr);
    return k ? NSStringFromClass(k) : nil;
}

static const void *kExtraKey = &kExtraKey;

static NSString *tabID(UIViewController *vc) {
    NSString *mine = objc_getAssociatedObject(vc, kExtraKey);
    if (mine) return mine;
    UIViewController *root = vc;
    if ([vc isKindOfClass:UINavigationController.class])
        root = ((UINavigationController *)vc).viewControllers.firstObject ?: vc;
    NSArray *names = @[providerClassName(vc) ?: @"", providerClassName(root) ?: @"",
                       NSStringFromClass(root.class), NSStringFromClass(vc.class)];
    for (NSString *n in names) {
        if (!n.length) continue;
        for (NSDictionary *d in ViberTabs()) if (nameHits(n, d[@"match"])) return d[@"id"];
    }
    return NSStringFromClass(root.class);   // unknown tab: keep it under its class name
}

#pragma mark - layout

@interface ULayout : NSObject
@property NSMutableArray<NSString *> *order, *removed;
@property (copy) NSString *start;
@property BOOL hideLabels, saved;
@property NSMutableDictionary<NSString *, NSString *> *titles, *icons;
@end

static NSMutableArray *stringArray(id v) {
    NSMutableArray *out = [NSMutableArray array];
    if (![v isKindOfClass:NSArray.class]) return out;
    for (id s in v) if ([s isKindOfClass:NSString.class] && [s length] && ![out containsObject:s]) [out addObject:s];
    return out;
}
static NSMutableDictionary *stringMap(id v) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (![v isKindOfClass:NSDictionary.class]) return out;
    [v enumerateKeysAndObjectsUsingBlock:^(id k, id o, BOOL *stop) {
        if ([k isKindOfClass:NSString.class] && [o isKindOfClass:NSString.class] && [o length]) out[k] = o;
    }];
    return out;
}

@implementation ULayout
// viberIDs: the tabs Viber offers, in Viber's order. Used only when nothing is stored yet:
// then the old per-tab switches (YES meant hidden) decide which tabs start out removed.
+ (instancetype)loadWithViberIDs:(NSArray<NSString *> *)viberIDs {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    ULayout *l = ULayout.new;
    id order = [d objectForKey:TK(@"order")];
    l.saved = [order isKindOfClass:NSArray.class];
    l.removed = stringArray([d objectForKey:TK(@"removed")]);
    if (l.saved) {
        l.order = stringArray(order);
    } else {
        NSDictionary *old = @{@"explore": @"tab.explore", @"stories": @"tab.stories",
                              @"marketplace": @"tab.marketplace", @"chatgpt": @"tab.chatgpt",
                              @"dating": @"tab.dating", @"pay": @"tab.pay"};
        l.order = [NSMutableArray array];
        for (NSString *t in viberIDs) {
            if (old[t] && UPref(old[t])) { if (![l.removed containsObject:t]) [l.removed addObject:t]; }
            else [l.order addObject:t];
        }
    }
    id start = [d objectForKey:TK(@"start")];
    l.start = [start isKindOfClass:NSString.class] ? start : nil;
    l.hideLabels = [d boolForKey:TK(@"hideLabels")];
    l.titles = stringMap([d objectForKey:TK(@"titles")]);
    l.icons = stringMap([d objectForKey:TK(@"icons")]);
    return l;
}

- (void)save {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setObject:[self.order copy] forKey:TK(@"order")];
    [d setObject:[self.removed copy] forKey:TK(@"removed")];
    if (self.start.length) [d setObject:self.start forKey:TK(@"start")];
    else [d removeObjectForKey:TK(@"start")];
    [d setBool:self.hideLabels forKey:TK(@"hideLabels")];
    [d setObject:[self.titles copy] forKey:TK(@"titles")];
    [d setObject:[self.icons copy] forKey:TK(@"icons")];
    self.saved = YES;
}
@end

// Which tabs to show, in order. avail: Viber's tabs right now, in Viber's order.
static NSArray<NSString *> *composeIDs(ULayout *l, NSArray<NSString *> *avail, BOOL (^extraOK)(NSString *)) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *t in l.order) {
        if ([out containsObject:t] || HiddenByPref(t)) continue;
        if (IsExtra(t) ? extraOK(t) : [avail containsObject:t]) [out addObject:t];
    }
    // Tabs Viber added since the layout was saved go in before More.
    for (NSString *t in avail) {
        if ([out containsObject:t] || [l.order containsObject:t] || [l.removed containsObject:t] || HiddenByPref(t)) continue;
        NSUInteger more = [out indexOfObject:@"more"];
        if (more == NSNotFound) [out addObject:t]; else [out insertObject:t atIndex:more];
    }
    if ([avail containsObject:@"chats"] && ![out containsObject:@"chats"]) [out insertObject:@"chats" atIndex:0];
    if ([avail containsObject:@"more"] && ![out containsObject:@"more"]) [out addObject:@"more"];
    // Never overflow into UIKit's own "More" tab: drop from the end, keeping Chats and More.
    while (out.count > MaxTabs()) {
        NSUInteger i = out.count;
        while (i-- > 0) if (!Required(out[i])) break;
        if (i >= out.count || Required(out[i])) break;
        [out removeObjectAtIndex:i];
    }
    return out;
}

#pragma mark - tab names and icons

// Per-item state: Viber's own title and images, plus the override shown instead.
@interface UItemState : NSObject
@property (copy) NSString *viberTitle, *title, *icon;
@property UIImage *viberImage, *viberSelected;
@property BOOL hideLabel, active, insetsSet;
@end
@implementation UItemState @end

// The override wanted for a tab, attached to its view controller.
@interface UTabStyle : NSObject
@property (copy) NSString *title, *icon;
@property BOOL hideLabel;
@end
@implementation UTabStyle @end

static const void *kStateKey = &kStateKey, *kStyleKey = &kStyleKey;
static void (*origSetTitle)(id, SEL, NSString *);
static void (*origSetImage)(id, SEL, UIImage *);
static void (*origSetSelected)(id, SEL, UIImage *);
static void (*origSetItem)(id, SEL, UITabBarItem *);

static UIImage *symbol(NSString *name, BOOL fill) {
    if (!name.length) return nil;
    UIImage *img = fill ? [UIImage systemImageNamed:[name stringByAppendingString:@".fill"]] : nil;
    return img ?: [UIImage systemImageNamed:name];
}

static void setTitleRaw(UITabBarItem *it, NSString *t) {
    if (origSetTitle) origSetTitle(it, @selector(setTitle:), t); else it.title = t;
}
static void setImageRaw(UITabBarItem *it, UIImage *i) {
    if (origSetImage) origSetImage(it, @selector(setImage:), i); else it.image = i;
}
static void setSelectedRaw(UITabBarItem *it, UIImage *i) {
    if (origSetSelected) origSetSelected(it, @selector(setSelectedImage:), i); else it.selectedImage = i;
}

static void render(UITabBarItem *it, UItemState *s) {
    NSString *shown = s.title.length ? s.title : s.viberTitle;
    BOOL oldBar = YES;   // before iOS 26, an untitled item needs its icon moved down
    if (@available(iOS 26.0, *)) oldBar = NO;
    if (s.hideLabel) {
        setTitleRaw(it, nil);
        it.accessibilityLabel = shown;
        if (oldBar) { it.imageInsets = UIEdgeInsetsMake(6, 0, -6, 0); s.insetsSet = YES; }
    } else {
        setTitleRaw(it, shown);
        it.accessibilityLabel = nil;
        if (s.insetsSet) { it.imageInsets = UIEdgeInsetsZero; s.insetsSet = NO; }
    }
    UIImage *img = symbol(s.icon, NO);
    setImageRaw(it, img ?: s.viberImage);
    setSelectedRaw(it, img ? symbol(s.icon, YES) : s.viberSelected);
}

static void applyStyle(UITabBarItem *it, UTabStyle *style) {
    if (!it) return;
    UItemState *s = objc_getAssociatedObject(it, kStateKey);
    if (!style) {
        if (!s.active) return;
        s.active = NO;
        setTitleRaw(it, s.viberTitle);
        setImageRaw(it, s.viberImage);
        setSelectedRaw(it, s.viberSelected);
        it.accessibilityLabel = nil;
        if (s.insetsSet) { it.imageInsets = UIEdgeInsetsZero; s.insetsSet = NO; }
        return;
    }
    if (!s) { s = UItemState.new; objc_setAssociatedObject(it, kStateKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (!s.active) {   // capture what Viber shows right now
        s.viberTitle = it.title;
        s.viberImage = it.image;
        s.viberSelected = it.selectedImage;
    }
    s.active = YES;
    s.title = style.title; s.icon = style.icon; s.hideLabel = style.hideLabel;
    render(it, s);
}

// Viber updates tab items on its own (badges, feature changes). Keep the override on top.
static void hookTabItems(void) {
    Class c = UITabBarItem.class;
    Method m = class_getInstanceMethod(c, @selector(setTitle:));
    if (m) {
        origSetTitle = (void *)method_getImplementation(m);
        class_replaceMethod(c, @selector(setTitle:), imp_implementationWithBlock(^(UITabBarItem *it, NSString *t) {
            UItemState *s = objc_getAssociatedObject(it, kStateKey);
            if (s.active) { s.viberTitle = t; render(it, s); }
            else origSetTitle(it, @selector(setTitle:), t);
        }), method_getTypeEncoding(m));
    }
    m = class_getInstanceMethod(c, @selector(setImage:));
    if (m) {
        origSetImage = (void *)method_getImplementation(m);
        class_replaceMethod(c, @selector(setImage:), imp_implementationWithBlock(^(UITabBarItem *it, UIImage *i) {
            UItemState *s = objc_getAssociatedObject(it, kStateKey);
            if (s.active) { s.viberImage = i; render(it, s); }
            else origSetImage(it, @selector(setImage:), i);
        }), method_getTypeEncoding(m));
    }
    m = class_getInstanceMethod(c, @selector(setSelectedImage:));
    if (m) {
        origSetSelected = (void *)method_getImplementation(m);
        class_replaceMethod(c, @selector(setSelectedImage:), imp_implementationWithBlock(^(UITabBarItem *it, UIImage *i) {
            UItemState *s = objc_getAssociatedObject(it, kStateKey);
            if (s.active) { s.viberSelected = i; render(it, s); }
            else origSetSelected(it, @selector(setSelectedImage:), i);
        }), method_getTypeEncoding(m));
    }
    m = class_getInstanceMethod(UIViewController.class, @selector(setTabBarItem:));
    if (m) {
        origSetItem = (void *)method_getImplementation(m);
        class_replaceMethod(UIViewController.class, @selector(setTabBarItem:), imp_implementationWithBlock(^(UIViewController *vc, UITabBarItem *it) {
            origSetItem(vc, @selector(setTabBarItem:), it);
            UTabStyle *st = objc_getAssociatedObject(vc, kStyleKey);
            if (st && it) applyStyle(it, st);
        }), method_getTypeEncoding(m));
    }
}

static void styleTab(UIViewController *vc, NSString *tid, ULayout *l) {
    UTabStyle *st = nil;
    NSString *title = l ? l.titles[tid] : nil, *icon = l ? l.icons[tid] : nil;
    // Native Settings Tab: More is named and drawn as the Settings app unless the layout says otherwise.
    if ([tid isEqual:@"more"] && UPref(@"theme.native") && UPref(@"theme.more")) {
        if (!title.length) title = @"Settings";
        if (!icon.length) icon = @"gearshape";
    }
    // Native Look: the system symbol for Viber's tabs, which takes the tab bar's colors. Viber's
    // own tab pictures are drawn in its theme's color and vanish when the bar is the other way.
    if (!icon.length && UPref(@"theme.native") && KindOf(tid) == UTabViber) icon = InfoFor(tid)[@"sym"];
    if (title.length || icon.length || l.hideLabels) {
        st = UTabStyle.new; st.title = title; st.icon = icon; st.hideLabel = l.hideLabels;
    }
    NSMutableArray *vcs = [NSMutableArray arrayWithObject:vc];
    if ([vc isKindOfClass:UINavigationController.class] && ((UINavigationController *)vc).viewControllers.firstObject)
        [vcs addObject:((UINavigationController *)vc).viewControllers.firstObject];
    for (UIViewController *v in vcs) {
        objc_setAssociatedObject(v, kStyleKey, st, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        applyStyle(v.tabBarItem, st);
    }
}

#pragma mark - added screens

static id uiManager(UITabBarController *tbc) {
    id d = tbc.delegate;
    if ([d respondsToSelector:@selector(openMoreSettings)]) return d;
    Class b = NSClassFromString(@"_TtC5Viber14InjectorBridge");
    SEL s = NSSelectorFromString(@"rootTabBarManager");
    if ([b respondsToSelector:s]) {
        id m = ((id (*)(id, SEL))objc_msgSend)(b, s);
        if ([m respondsToSelector:@selector(openMoreSettings)]) return m;
    }
    return nil;
}

// Shortcut tabs open a Viber screen where Viber normally shows it.
static BOOL runShortcut(NSString *tid, UITabBarController *tbc) {
    id ui = uiManager(tbc);
    BOOL ok = NO;
    if ([tid isEqual:@"x.settings"]) {
        if ([ui respondsToSelector:@selector(openMoreSettings)]) {
            ((void (*)(id, SEL))objc_msgSend)(ui, @selector(openMoreSettings));
            ok = YES;
        }
    } else if ([tid isEqual:@"x.notes"]) {
        SEL rs = NSSelectorFromString(@"moreRouter"), ns = NSSelectorFromString(@"openMyNotesConversationThroughURLScheme");
        id r = [ui respondsToSelector:rs] ? ((id (*)(id, SEL))objc_msgSend)(ui, rs) : nil;
        if ([r respondsToSelector:ns]) {
            // The More router pushes My Notes onto the More tab, so show that tab first.
            NSUInteger more = NSNotFound;
            for (NSUInteger k = 0; k < tbc.viewControllers.count; k++)
                if ([tabID(tbc.viewControllers[k]) isEqual:@"more"]) { more = k; break; }
            if (more != NSNotFound && tbc.selectedIndex != more) {
                SEL s = NSSelectorFromString(@"setSelectedTabIndex:completion:");
                if ([ui respondsToSelector:s]) ((void (*)(id, SEL, long long, id))objc_msgSend)(ui, s, (long long)more, nil);
                else tbc.selectedIndex = more;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ ((void (*)(id, SEL))objc_msgSend)(r, ns); });
            ok = YES;
        }
    }
    ULOG(@"tabs: shortcut %@ %@", tid, ok ? @"opened" : @"unavailable");
    return ok;
}

@interface UShortcutTab : UIViewController
@property (copy) NSString *tabID;
@end
@implementation UShortcutTab
- (void)viewDidLoad { [super viewDidLoad]; self.view.backgroundColor = UIColor.systemBackgroundColor; }
// Only reached if the tab got selected without asking the delegate (see hookDelegate).
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    UITabBarController *tbc = self.tabBarController;
    runShortcut(self.tabID, tbc);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (tbc.selectedViewController == self) tbc.selectedIndex = 0;
    });
}
@end

static BOOL extraAvailable(NSString *tid) {
    if ([tid isEqual:@"x.contacts"])
        return [NSClassFromString(@"VIBContactsTVC") respondsToSelector:NSSelectorFromString(@"allContactsViewController")];
    if ([tid isEqual:@"x.settings"])
        return [NSClassFromString(@"VIBUIManager") instancesRespondToSelector:@selector(openMoreSettings)];
    if ([tid isEqual:@"x.notes"])
        return [NSClassFromString(@"VIBUIManager") instancesRespondToSelector:NSSelectorFromString(@"moreRouter")] &&
               [NSClassFromString(@"_TtC5Viber20MoreScreenRouterImpl") instancesRespondToSelector:NSSelectorFromString(@"openMyNotesConversationThroughURLScheme")];
    return NO;
}

static UIViewController *extraVC(NSString *tid) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    id hit = cache[tid];
    if (hit) return hit == NSNull.null ? nil : hit;
    UIViewController *vc = nil;
    NSDictionary *info = InfoFor(tid);
    if (info && extraAvailable(tid)) {
        if ([tid isEqual:@"x.contacts"]) {
            // Viber's own contacts list: +[VIBContactsTVC allContactsViewController]
            // builds it from Viber's injector, no arguments needed.
            @try {
                id root = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"VIBContactsTVC"), NSSelectorFromString(@"allContactsViewController"));
                if ([root isKindOfClass:UIViewController.class])
                    vc = [[UINavigationController alloc] initWithRootViewController:root];
            } @catch (NSException *e) {
                ULOG(@"tabs: x.contacts failed (%@)", e.name);
            }
        } else if (KindOf(tid) == UTabShortcut) {
            UShortcutTab *s = UShortcutTab.new;
            s.tabID = tid;
            vc = s;
        }
    }
    if (!vc) { ULOG(@"tabs: %@ unavailable", tid); cache[tid] = NSNull.null; return nil; }
    vc.tabBarItem = [[UITabBarItem alloc] initWithTitle:info[@"tab"] image:symbol(info[@"sym"], NO)
                                          selectedImage:symbol(info[@"sym"], YES)];
    objc_setAssociatedObject(vc, kExtraKey, tid, OBJC_ASSOCIATION_COPY_NONATOMIC);
    cache[tid] = vc;
    return vc;
}

// Selecting a shortcut tab runs it instead of switching tabs. Viber's tab bar delegate
// The tab the user last picked, by ID. Viber restores its last tab by position, which
// points at the wrong tab once the order is changed, so Automatic restores it by ID.
static BOOL gUserPicked;
static void UTabsUserPicked(NSString *t) {
    gUserPicked = YES;
    if (t.length) [NSUserDefaults.standardUserDefaults setObject:t forKey:TK(@"last")];
}

// (VIBUIManager) implements tabBarController:shouldSelectViewController:, so wrap that.
static void hookDelegate(UITabBarController *tbc) {
    static NSMutableSet *done;
    id d = tbc.delegate;
    if (!d) return;
    Class k = [d class];
    if (!done) done = [NSMutableSet set];
    if ([done containsObject:k]) return;
    [done addObject:k];
    SEL sel = @selector(tabBarController:shouldSelectViewController:);
    Method m = class_getInstanceMethod(k, sel);
    BOOL (*orig)(id, SEL, id, id) = m ? (void *)method_getImplementation(m) : NULL;
    class_replaceMethod(k, sel, imp_implementationWithBlock(^BOOL(id me, UITabBarController *t, UIViewController *v) {
        if ([v isKindOfClass:UShortcutTab.class]) { runShortcut(((UShortcutTab *)v).tabID, t); return NO; }
        BOOL ok = orig ? orig(me, sel, t, v) : YES;
        if (ok) UTabsUserPicked(tabID(v));
        return ok;
    }), m ? method_getTypeEncoding(m) : "B@:@@");
    // With tabs (the search tab) UIKit asks by tab instead: answer for the tab's screen.
    if (@available(iOS 18, *)) {
        SEL ts = @selector(tabBarController:shouldSelectTab:);
        Method tm = class_getInstanceMethod(k, ts);
        BOOL (*torig)(id, SEL, id, id) = tm ? (void *)method_getImplementation(tm) : NULL;
        class_replaceMethod(k, ts, imp_implementationWithBlock(^BOOL(id me, UITabBarController *t, UITab *tab) {
            if (torig && !torig(me, ts, t, tab)) return NO;
            if ([tab isKindOfClass:UISearchTab.class]) return YES;
            UIViewController *v = tab.viewController;
            return v ? ((BOOL (*)(id, SEL, id, id))objc_msgSend)(me, sel, t, v) : YES;
        }), "B@:@@");
    }
}

#pragma mark - applying

static NSArray<NSString *> *gLiveIDs;                 // Viber's tabs, last time Viber set them
static NSMutableDictionary<NSString *, NSString *> *gViberTitles;
static __weak UITabBarController *gTabBar;
static NSArray<UIViewController *> *gViberVCs;
static void (*gOrigSet)(id, SEL, NSArray *, BOOL);
static CFAbsoluteTime gFirstApply;
static BOOL gStartDone;

static BOOL isMainTabBar(UITabBarController *t) {
    return [NSStringFromClass(t.class) containsString:@"RotatableTabBarController"];
}

static void selectStartTab(NSString *start, int attempt, int stable) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UITabBarController *t = gTabBar;
        if (!t || gUserPicked) return;
        NSUInteger i = NSNotFound;
        for (NSUInteger k = 0; k < t.viewControllers.count; k++)
            if ([tabID(t.viewControllers[k]) isEqual:start]) { i = k; break; }
        BOOL busy = i == NSNotFound || t.presentedViewController;
        UIViewController *cur = t.selectedViewController;
        if ([cur isKindOfClass:UINavigationController.class] && ((UINavigationController *)cur).viewControllers.count > 1)
            busy = YES;
        BOOL there = !busy && t.selectedIndex == i;
        if (!busy && !there) {
            id ui = t.delegate;
            SEL s = NSSelectorFromString(@"setSelectedTabIndex:completion:");
            if ([ui respondsToSelector:s]) ((void (*)(id, SEL, long long, id))objc_msgSend)(ui, s, (long long)i, nil);
            else t.selectedIndex = i;
            ULOG(@"tabs: start tab %@ (attempt %d)", start, attempt);
        }
        // Stop once it has stayed put for about a second, or after about 5 seconds.
        int st = there ? stable + 1 : 0;
        if (attempt < 12 && st < 3) selectStartTab(start, attempt + 1, st);
    });
}

static NSArray *applyLayout(UITabBarController *tbc, NSArray<UIViewController *> *vcs) {
    if (!vcs.count) return vcs;
    NSMutableDictionary<NSString *, UIViewController *> *byID = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    NSMutableArray *viberOnly = [NSMutableArray array];
    for (UIViewController *vc in vcs) {
        if (objc_getAssociatedObject(vc, kExtraKey)) continue;   // ours, from an earlier pass
        [viberOnly addObject:vc];
        NSString *t = tabID(vc);
        if (byID[t]) continue;
        byID[t] = vc;
        [ids addObject:t];
        UItemState *s = objc_getAssociatedObject(vc.tabBarItem, kStateKey);
        NSString *title = s.active ? s.viberTitle : vc.tabBarItem.title;
        if (title.length) {
            if (!gViberTitles) gViberTitles = [NSMutableDictionary dictionary];
            gViberTitles[t] = title;
        }
    }
    // Viber later re-sends its tabs in the order we gave it, so keep the order Viber
    // first used as "Viber's order" (for Reset and for new tabs) and only add new IDs.
    if (gLiveIDs) {
        NSMutableArray *keep = [NSMutableArray array];
        for (NSString *t in gLiveIDs) if ([ids containsObject:t]) [keep addObject:t];
        for (NSString *t in ids) if (![keep containsObject:t]) [keep addObject:t];
        gLiveIDs = [keep copy];
    } else {
        gLiveIDs = [ids copy];
    }
    gViberVCs = [viberOnly copy];
    gTabBar = tbc;
    ULOG(@"tabs: viber %@", [ids componentsJoinedByString:@","]);
    if (!byID[@"chats"] || !byID[@"more"]) {
        ULOG(@"tabs: Chats or More not recognised, keeping Viber's tabs");
        return viberOnly;
    }
    ULayout *l = [ULayout loadWithViberIDs:gLiveIDs];
    NSArray *want = composeIDs(l, gLiveIDs, ^BOOL(NSString *t) { return extraVC(t) != nil; });
    NSMutableArray *out = [NSMutableArray array];
    NSMutableArray *shown = [NSMutableArray array];
    for (NSString *t in want) {
        UIViewController *vc = byID[t] ?: extraVC(t);
        if (!vc || [out containsObject:vc]) continue;
        [out addObject:vc];
        [shown addObject:t];
        styleTab(vc, t, l);
    }
    for (UIViewController *vc in viberOnly) if (![out containsObject:vc]) styleTab(vc, tabID(vc), nil);
    if (out.count < 2) { ULOG(@"tabs: layout too small, keeping Viber's tabs"); return viberOnly; }
    ULOG(@"tabs: layout %@ (%@)", [shown componentsJoinedByString:@","], l.saved ? @"saved" : @"default");

    if (!gFirstApply) gFirstApply = CFAbsoluteTimeGetCurrent();
    // Start tab, or on Automatic the tab used last. Viber selects its remembered tab by
    // position a moment after launch, so keep selecting ours for a few seconds until it
    // sticks, unless the user picks a tab first.
    NSString *start = l.start.length ? l.start : [NSUserDefaults.standardUserDefaults stringForKey:TK(@"last")];
    if (!gStartDone && start.length && [shown containsObject:start] && KindOf(start) != UTabShortcut &&
        CFAbsoluteTimeGetCurrent() - gFirstApply < 10) {
        gStartDone = YES;
        selectStartTab(start, 0, 0);
    }
    return out;
}

// Re-applies the stored layout right away (used when leaving the editor).
static void UTabsApplyNow(void) {
    UITabBarController *t = gTabBar;
    if (!t || !gViberVCs || !gOrigSet) return;
    UIViewController *sel = t.selectedViewController;
    NSArray *out = applyLayout(t, gViberVCs);
    if ([out isEqualToArray:t.viewControllers]) return;
    gOrigSet(t, @selector(setViewControllers:animated:), out, NO);
    if (sel && [out containsObject:sel]) t.selectedViewController = sel;
    hookDelegate(t);
    UInstallSettingsGesture(t);
    UChatsSearchTab(t);
    ULOG(@"tabs: applied live");
}

// VoiceOver: Viber marks the tab it selects as selected on the item itself (with a value of
// "1") and clears it late, so the tab left last was still read as selected. The main tab
// bar's items report the bar's real selection instead.
static BOOL mainItem(UITabBarItem *it) {
    UITabBarController *t = gTabBar;
    return t && [t.tabBar.items indexOfObjectIdenticalTo:it] != NSNotFound;
}

static void hookItemSelection(void) {
    Class c = UITabBarItem.class;
    SEL ts = @selector(accessibilityTraits), vs = @selector(accessibilityValue);
    UIAccessibilityTraits (*traits)(id, SEL) = (void *)class_getMethodImplementation(c, ts);
    NSString *(*value)(id, SEL) = (void *)class_getMethodImplementation(c, vs);
    IMP t = imp_implementationWithBlock(^UIAccessibilityTraits(UITabBarItem *it) {
        UIAccessibilityTraits v = traits(it, ts);
        if (!mainItem(it)) return v;
        v &= ~UIAccessibilityTraitSelected;
        return gTabBar.tabBar.selectedItem == it ? v | UIAccessibilityTraitSelected : v;
    });
    IMP v = imp_implementationWithBlock(^NSString *(UITabBarItem *it) {
        NSString *s = value(it, vs);
        return mainItem(it) && ([s isEqualToString:@"1"] || [s isEqualToString:@"0"]) ? nil : s;
    });
    const char *tt = method_getTypeEncoding(class_getInstanceMethod(c, ts)), *vt = method_getTypeEncoding(class_getInstanceMethod(c, vs));
    if (!class_addMethod(c, ts, t, tt)) class_replaceMethod(c, ts, t, tt);
    if (!class_addMethod(c, vs, v, vt)) class_replaceMethod(c, vs, v, vt);
}

void UInstallTabs(void) {
    static BOOL installed;   // hooking twice would make the saved originals call themselves
    if (installed) return;
    installed = YES;
    Class tb = UITabBarController.class;
    Method m = class_getInstanceMethod(tb, @selector(setViewControllers:animated:));
    if (!m) return;
    gOrigSet = (void *)method_getImplementation(m);
    hookTabItems();
    hookItemSelection();
    // Remember the tab in use, by ID, for Automatic. Selections in the first seconds after
    // launch are Viber restoring its tab by position, or ours, so they are not recorded.
    SEL ss = @selector(setSelectedViewController:);
    Method sm = class_getInstanceMethod(tb, ss);
    if (sm) {
        void (*origSel)(id, SEL, id) = (void *)method_getImplementation(sm);
        class_replaceMethod(tb, ss, imp_implementationWithBlock(^(UITabBarController *s, UIViewController *v) {
            origSel(s, ss, v);
            if (isMainTabBar(s) && v && ![v isKindOfClass:UShortcutTab.class] && gFirstApply &&
                CFAbsoluteTimeGetCurrent() - gFirstApply > 6)
                [NSUserDefaults.standardUserDefaults setObject:tabID(v) forKey:TK(@"last")];
        }), method_getTypeEncoding(sm));
    }
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        UIViewController *v = gTabBar.selectedViewController;
        if (v && ![v isKindOfClass:UShortcutTab.class])
            [NSUserDefaults.standardUserDefaults setObject:tabID(v) forKey:TK(@"last")];
    }];
    class_replaceMethod(tb, @selector(setViewControllers:animated:), imp_implementationWithBlock(
        ^(UITabBarController *s, NSArray<UIViewController *> *vcs, BOOL a) {
            BOOL main = isMainTabBar(s);
            NSArray *out = vcs;
            if (main) {
                @try { out = applyLayout(s, vcs); }
                @catch (NSException *e) { ULOG(@"tabs: layout failed (%@), keeping Viber's tabs", e.name); out = vcs; }
            }
            gOrigSet(s, @selector(setViewControllers:animated:), out, a);
            if (main) { hookDelegate(s); UInstallSettingsGesture(s); UChatsSearchTab(s); }
        }), method_getTypeEncoding(m));
    ULOG(@"tabs hooked");
}

#pragma mark - editor

// Shared by the editor screens. Changes are saved at once and applied to the tab bar
// when an editor screen goes away.
@interface UTabEdit : NSObject
@property ULayout *layout;
@property NSArray<NSString *> *viberIDs;   // Viber's tabs, minus ones hidden by Clean up switches
@property BOOL dirty;
+ (instancetype)fresh;
- (NSString *)nameOf:(NSString *)tid;        // Viber's (or Unslop's) name
- (NSString *)shownNameOf:(NSString *)tid;   // custom name if set
- (UIImage *)iconOf:(NSString *)tid;
- (NSArray<NSString *> *)addable;
- (void)changed;
- (void)changedWithHaptic:(BOOL)haptic;
- (void)commit;
@end
@implementation UTabEdit
+ (instancetype)fresh {
    UTabEdit *e = UTabEdit.new;
    NSArray *live = gLiveIDs;
    if (!live.count) {   // not running inside Viber (Simulator preview): show Viber's usual tabs
        NSMutableArray *a = [NSMutableArray array];
        for (NSDictionary *d in ViberTabs()) [a addObject:d[@"id"]];
        live = a;
    }
    NSMutableArray *ids = [NSMutableArray array];
    for (NSString *t in live) if (!HiddenByPref(t)) [ids addObject:t];
    e.viberIDs = ids;
    e.layout = [ULayout loadWithViberIDs:live];
    // Show exactly what the tab bar would show.
    e.layout.order = [composeIDs(e.layout, ids, ^BOOL(NSString *t) { return extraAvailable(t); }) mutableCopy];
    return e;
}
- (NSString *)nameOf:(NSString *)tid {
    NSDictionary *info = InfoFor(tid);
    if (IsExtra(tid)) return info[@"name"] ?: tid;
    return gViberTitles[tid] ?: info[@"name"] ?: tid;
}
- (NSString *)shownNameOf:(NSString *)tid { return self.layout.titles[tid] ?: [self nameOf:tid]; }
- (UIImage *)iconOf:(NSString *)tid {
    NSString *custom = self.layout.icons[tid];
    return symbol(custom, NO) ?: symbol(InfoFor(tid)[@"sym"], NO) ?: [UIImage systemImageNamed:@"app"];
}
- (NSArray<NSString *> *)addable {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *t in self.viberIDs) if (![self.layout.order containsObject:t]) [a addObject:t];
    for (NSDictionary *d in ExtraTabs())
        if (![self.layout.order containsObject:d[@"id"]] && extraAvailable(d[@"id"])) [a addObject:d[@"id"]];
    return a;
}
- (void)changed { [self changedWithHaptic:YES]; }
- (void)changedWithHaptic:(BOOL)haptic {
    NSMutableArray *removed = [NSMutableArray array];
    for (NSString *t in self.viberIDs) if (![self.layout.order containsObject:t]) [removed addObject:t];
    // Keep tabs hidden by Clean up switches removed, so they stay out when the switch goes off.
    for (NSString *t in self.layout.removed) if (HiddenByPref(t) && ![removed containsObject:t]) [removed addObject:t];
    self.layout.removed = removed;
    if (self.layout.start && ![self.layout.order containsObject:self.layout.start]) self.layout.start = nil;
    [self.layout save];
    self.dirty = YES;
    if (haptic) [[UISelectionFeedbackGenerator new] selectionChanged];
}
- (void)commit {
    if (!self.dirty) return;
    self.dirty = NO;
    UTabsApplyNow();
}
@end

static UITableViewCell *plainCell(void) {
    return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
}

#pragma mark icon picker

@interface UIconCell : UICollectionViewCell
@property UIImageView *icon;
@property (nonatomic) BOOL chosen;   // the tab's current icon
@end
@implementation UIconCell
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.contentView.layer.cornerRadius = 12;
        self.contentView.layer.cornerCurve = @"continuous";   // kCACornerCurveContinuous, without linking QuartzCore
        _icon = [[UIImageView alloc] init];
        _icon.contentMode = UIViewContentModeCenter;
        _icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleTitle2];
        _icon.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_icon];
        [NSLayoutConstraint activateConstraints:@[
            [_icon.centerXAnchor constraintEqualToAnchor:self.contentView.centerXAnchor],
            [_icon.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor]]];
        self.isAccessibilityElement = YES;
        [self paint];
    }
    return self;
}
- (void)setChosen:(BOOL)c { _chosen = c; [self paint]; }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.contentView.alpha = h ? 0.6 : 1; }
- (void)paint {
    self.contentView.backgroundColor = self.chosen ? self.tintColor : UIColor.secondarySystemGroupedBackgroundColor;
    self.icon.tintColor = self.chosen ? UOnAccentColor() : UIColor.labelColor;
    self.accessibilityTraits = UIAccessibilityTraitButton | (self.chosen ? UIAccessibilityTraitSelected : 0);
}
- (void)tintColorDidChange { [super tintColorDidChange]; [self paint]; }
- (void)traitCollectionDidChange:(UITraitCollection *)p { [super traitCollectionDidChange:p]; [self paint]; }
@end

// Curated SF Symbols: [symbol, spoken name].
static NSArray<NSArray<NSString *> *> *IconChoices(void) {
    static NSArray *a;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *all = @[
            @[@"bubble.left.and.bubble.right", @"Chats"], @[@"message", @"Message"], @[@"phone", @"Phone"],
            @[@"video", @"Video"], @[@"person.2", @"People"], @[@"person.crop.circle", @"Person"],
            @[@"person.3", @"Group"], @[@"at", @"At sign"], @[@"safari", @"Compass"], @[@"globe", @"Globe"],
            @[@"play.rectangle.on.rectangle", @"Stories"], @[@"film", @"Film"], @[@"camera", @"Camera"],
            @[@"photo", @"Photo"], @[@"music.note", @"Music"], @[@"newspaper", @"News"],
            @[@"bag", @"Bag"], @[@"cart", @"Cart"], @[@"creditcard", @"Card"], @[@"wallet.pass", @"Wallet"],
            @[@"sparkles", @"Sparkles"], @[@"heart", @"Heart"], @[@"star", @"Star"], @[@"bookmark", @"Bookmark"],
            @[@"note.text", @"Note"], @[@"square.and.pencil", @"Compose"], @[@"list.bullet", @"List"],
            @[@"checkmark.circle", @"Checkmark"], @[@"bell", @"Bell"], @[@"calendar", @"Calendar"],
            @[@"clock", @"Clock"], @[@"tray", @"Tray"], @[@"archivebox", @"Archive"], @[@"folder", @"Folder"],
            @[@"paperplane", @"Paper plane"], @[@"magnifyingglass", @"Search"], @[@"map", @"Map"],
            @[@"location", @"Location"], @[@"qrcode", @"QR code"], @[@"lock", @"Lock"], @[@"shield", @"Shield"],
            @[@"bolt", @"Bolt"], @[@"flame", @"Flame"], @[@"leaf", @"Leaf"], @[@"moon", @"Moon"],
            @[@"sun.max", @"Sun"], @[@"gamecontroller", @"Game controller"], @[@"gearshape", @"Gear"],
            @[@"slider.horizontal.3", @"Sliders"], @[@"ellipsis", @"More"], @[@"square.grid.2x2", @"Grid"],
            @[@"house", @"Home"],
        ];
        NSMutableArray *ok = [NSMutableArray array];
        for (NSArray *p in all) if ([UIImage systemImageNamed:p[0]]) [ok addObject:p];
        a = ok;
    });
    return a;
}

@interface UIconPicker : UICollectionViewController
@property UTabEdit *edit;
@property (copy) NSString *tabID;
@property (copy) NSString *devChosen;   // -unslop.devtabs only: shows a chosen cell without changing the layout
@end

@implementation UIconPicker
// Six icons a row; four at accessibility text sizes, where the title2 glyphs outgrow a sixth.
static NSCollectionLayoutSection *iconSection(id<NSCollectionLayoutEnvironment> env) {
    BOOL big = UIContentSizeCategoryIsAccessibilityCategory(env.traitCollection.preferredContentSizeCategory);
    CGFloat f = 1.0 / (big ? 4 : 6);
    NSCollectionLayoutSize *item = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:f]
                                                                 heightDimension:[NSCollectionLayoutDimension fractionalWidthDimension:f]];
    NSCollectionLayoutItem *it = [NSCollectionLayoutItem itemWithLayoutSize:item];
    it.contentInsets = NSDirectionalEdgeInsetsMake(4, 4, 4, 4);
    NSCollectionLayoutSize *row = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                heightDimension:[NSCollectionLayoutDimension fractionalWidthDimension:f]];
    NSCollectionLayoutGroup *g = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:row subitems:@[it]];
    NSCollectionLayoutSection *sec = [NSCollectionLayoutSection sectionWithGroup:g];
    sec.contentInsets = NSDirectionalEdgeInsetsMake(12, 16, 24, 16);
    NSCollectionLayoutBoundarySupplementaryItem *head = [NSCollectionLayoutBoundarySupplementaryItem
        boundarySupplementaryItemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                                                                          heightDimension:[NSCollectionLayoutDimension estimatedDimension:44]]
                                    elementKind:UICollectionElementKindSectionHeader alignment:NSRectAlignmentTop];
    sec.boundarySupplementaryItems = @[head];
    return sec;
}

- (instancetype)init {
    return [super initWithCollectionViewLayout:[[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger i, id<NSCollectionLayoutEnvironment> env) { return iconSection(env); }]];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Icon";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.collectionView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    [self.collectionView registerClass:UIconCell.class forCellWithReuseIdentifier:@"i"];
    [self.collectionView registerClass:UICollectionViewListCell.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:@"h"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Reset" style:UIBarButtonItemStylePlain
                                                                             target:self action:@selector(reset)];
    self.navigationItem.rightBarButtonItem.enabled = self.edit.layout.icons[self.tabID] != nil;
}
- (void)viewDidDisappear:(BOOL)a { [super viewDidDisappear:a]; [self.edit commit]; }
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return IconChoices().count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    UIconCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"i" forIndexPath:ip];
    NSArray *p = IconChoices()[ip.item];
    c.icon.image = [UIImage systemImageNamed:p[0]];
    c.accessibilityLabel = p[1];
    c.chosen = [p[0] isEqual:self.edit.layout.icons[self.tabID]] || [p[0] isEqual:self.devChosen];
    return c;
}
- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    UICollectionViewListCell *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:@"h" forIndexPath:ip];
    UIListContentConfiguration *cfg = UIListContentConfiguration.groupedFooterConfiguration;
    cfg.text = [NSString stringWithFormat:@"Choose the icon for %@. Reset brings back Viber's icon.", [self.edit shownNameOf:self.tabID]];
    cfg.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 4, 4, 4);
    h.contentConfiguration = cfg;
    h.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    return h;
}
- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    self.edit.layout.icons[self.tabID] = IconChoices()[ip.item][0];
    [self.edit changed];
    self.navigationItem.rightBarButtonItem.enabled = YES;
    [self.navigationController popViewControllerAnimated:YES];
}
- (void)reset {
    [self.edit.layout.icons removeObjectForKey:self.tabID];
    [self.edit changed];
    [self.navigationController popViewControllerAnimated:YES];
}
@end

#pragma mark tab detail

@interface UTabDetail : UITableViewController <UITextFieldDelegate>
@property UTabEdit *edit;
@property (copy) NSString *tabID;
@property UITextField *field;
@end

@implementation UTabDetail
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [self.edit shownNameOf:self.tabID];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    UITextField *f = UITextField.new;
    f.placeholder = [self.edit nameOf:self.tabID];
    f.text = self.edit.layout.titles[self.tabID];
    f.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    f.adjustsFontForContentSizeCategory = YES;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.returnKeyType = UIReturnKeyDone;
    f.autocapitalizationType = UITextAutocapitalizationTypeWords;
    f.accessibilityLabel = @"Name";
    f.delegate = self;
    [f addTarget:self action:@selector(nameChanged) forControlEvents:UIControlEventEditingChanged];
    self.field = f;
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self.tableView reloadData]; }
- (void)viewDidDisappear:(BOOL)a { [super viewDidDisappear:a]; [self.edit commit]; }
- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; return YES; }
- (BOOL)textField:(UITextField *)f shouldChangeCharactersInRange:(NSRange)r replacementString:(NSString *)s {
    return [f.text stringByReplacingCharactersInRange:r withString:s].length <= 24;
}
- (void)nameChanged {
    NSString *t = [self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.length) self.edit.layout.titles[self.tabID] = t; else [self.edit.layout.titles removeObjectForKey:self.tabID];
    [self.edit changedWithHaptic:NO];
    self.title = [self.edit shownNameOf:self.tabID];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Name" : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Leave empty to use Viber's name.";
    switch (KindOf(self.tabID)) {
        case UTabShortcut: return [self.tabID isEqual:@"x.notes"]
            ? @"This tab is a shortcut: it opens My Notes in Chats."
            : @"This tab is a shortcut: it opens Viber's settings in More.";
        case UTabScreen: return @"Shows Viber's contacts list in its own tab.";
        default: return nil;
    }
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = plainCell();
    if (ip.section == 0) {
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        self.field.translatesAutoresizingMaskIntoConstraints = NO;
        [c.contentView addSubview:self.field];
        UILayoutGuide *g = c.contentView.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [self.field.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
            [self.field.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
            [self.field.topAnchor constraintEqualToAnchor:g.topAnchor],
            [self.field.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
            [self.field.heightAnchor constraintGreaterThanOrEqualToConstant:28]]];
        return c;
    }
    UIListContentConfiguration *cfg = [UIListContentConfiguration valueCellConfiguration];
    cfg.text = @"Icon";
    cfg.secondaryText = self.edit.layout.icons[self.tabID] ? @"Custom" : @"Viber's";
    cfg.image = [self.edit iconOf:self.tabID];
    c.contentConfiguration = cfg;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) { [self.field becomeFirstResponder]; return; }
    UIconPicker *p = UIconPicker.new;
    p.edit = self.edit; p.tabID = self.tabID;
    [self.navigationController pushViewController:p animated:YES];
}
@end

#pragma mark start tab

@interface UStartTab : UITableViewController
@property UTabEdit *edit;
@property NSArray<NSString *> *choices;   // first entry @"" = automatic
@end

@implementation UStartTab
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Start Tab";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    NSMutableArray *c = [NSMutableArray arrayWithObject:@""];
    for (NSString *t in self.edit.layout.order) if (KindOf(t) != UTabShortcut) [c addObject:t];
    self.choices = c;
}
- (void)viewDidDisappear:(BOOL)a { [super viewDidDisappear:a]; [self.edit commit]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.choices.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @"The tab Viber shows when it opens. Automatic keeps the tab you used last.";
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = plainCell();
    UIListContentConfiguration *cfg = c.defaultContentConfiguration;
    NSString *t = self.choices[ip.row];
    cfg.text = t.length ? [self.edit shownNameOf:t] : @"Automatic";
    if (t.length) cfg.image = [self.edit iconOf:t];
    c.contentConfiguration = cfg;
    BOOL on = t.length ? [t isEqual:self.edit.layout.start] : !self.edit.layout.start.length;
    c.accessoryType = on ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    c.accessibilityTraits = on ? UIAccessibilityTraitSelected : UIAccessibilityTraitNone;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSString *t = self.choices[ip.row];
    self.edit.layout.start = t.length ? t : nil;
    [self.edit changed];
    [tv reloadData];
    [self.navigationController popViewControllerAnimated:YES];
}
@end

#pragma mark main editor

enum { kSecTabs, kSecAdd, kSecOptions, kSecReset, kSecCount };

@interface UTabEditor : UITableViewController
@property UTabEdit *edit;
@property NSArray<NSString *> *add;
@end

@implementation UTabEditor
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = @"Tab Bar";
        self.edit = [UTabEdit fresh];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.editing = YES;
    self.tableView.allowsSelectionDuringEditing = YES;
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self reload]; }
- (void)viewDidDisappear:(BOOL)a { [super viewDidDisappear:a]; [self.edit commit]; }
- (void)reload { self.add = self.edit.addable; [self.tableView reloadData]; }
- (NSArray<NSString *> *)order { return self.edit.layout.order; }
- (BOOL)full { return self.order.count >= MaxTabs(); }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return kSecCount; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    switch (s) {
        case kSecTabs: return self.order.count;
        case kSecAdd: return MAX(self.add.count, 1);
        case kSecOptions: return 2;
        default: return 1;
    }
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    switch (s) {
        case kSecTabs: return @"Tabs";
        case kSecAdd: return @"More Tabs";
        case kSecOptions: return @"Options";
        default: return nil;
    }
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == kSecTabs)
        return @"Drag to reorder. Tap a tab to rename it or change its icon. Chats and More always stay, so Viber's and Unslop's settings are always reachable.";
    if (s == kSecAdd) {
        NSMutableArray *lines = [NSMutableArray array];
        if (self.full && self.add.count)
            [lines addObject:[NSString stringWithFormat:@"The tab bar holds up to %lu tabs. Remove one to add another.", (unsigned long)MaxTabs()]];
        for (NSString *t in self.add) if (KindOf(t) == UTabShortcut) {
            [lines addObject:@"Viber Settings and My Notes are shortcuts: they open the screen where Viber normally shows it."];
            break;
        }
        NSMutableArray *hidden = [NSMutableArray array];
        if (UPref(@"hide.chatgpt")) [hidden addObject:@"ChatGPT"];
        if (UPref(@"hide.dating")) [hidden addObject:@"Dating"];
        if (hidden.count)
            [lines addObject:[NSString stringWithFormat:@"%@ %@ hidden by the Clean up switches.",
                              [hidden componentsJoinedByString:@" and "], hidden.count > 1 ? @"are" : @"is"]];
        return lines.count ? [lines componentsJoinedByString:@"\n\n"] : nil;
    }
    if (s == kSecOptions) return @"Changes apply when you leave this screen.";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = plainCell();
    UIListContentConfiguration *cfg = c.defaultContentConfiguration;
    if (ip.section == kSecTabs || (ip.section == kSecAdd && self.add.count)) {
        NSString *t = ip.section == kSecTabs ? self.order[ip.row] : self.add[ip.row];
        cfg = [UIListContentConfiguration subtitleCellConfiguration];
        cfg.text = [self.edit shownNameOf:t];
        cfg.image = [self.edit iconOf:t];
        cfg.imageProperties.reservedLayoutSize = CGSizeMake(30, 0);
        cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        NSMutableArray *notes = [NSMutableArray array];
        if (self.edit.layout.titles[t] && ip.section == kSecTabs) [notes addObject:[self.edit nameOf:t]];
        if ([t isEqual:self.edit.layout.start] && ip.section == kSecTabs) [notes addObject:@"Start Tab"];
        if (KindOf(t) == UTabShortcut) [notes addObject:@"Shortcut"];
        cfg.secondaryText = notes.count ? [notes componentsJoinedByString:@" · "] : nil;
        if (ip.section == kSecTabs) {
            c.editingAccessoryType = UITableViewCellAccessoryDisclosureIndicator;
            c.accessibilityHint = @"Opens name and icon settings.";
        } else if (self.full) {
            cfg.textProperties.color = UIColor.secondaryLabelColor;
            cfg.imageProperties.tintColor = UIColor.tertiaryLabelColor;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
        }
    } else if (ip.section == kSecAdd) {
        cfg.text = @"All tabs are in the tab bar.";
        cfg.textProperties.color = UIColor.secondaryLabelColor;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (ip.section == kSecOptions && ip.row == 0) {
        cfg = [UIListContentConfiguration valueCellConfiguration];
        cfg.text = @"Start Tab";
        NSString *s = self.edit.layout.start;
        cfg.secondaryText = s.length ? [self.edit shownNameOf:s] : @"Automatic";
        c.editingAccessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (ip.section == kSecOptions) {
        cfg = [UIListContentConfiguration subtitleCellConfiguration];
        cfg.text = @"Hide Tab Labels";
        cfg.secondaryText = @"Icons only";
        cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        UISwitch *sw = UISwitch.new;
        sw.on = self.edit.layout.hideLabels;
        [sw addAction:[UIAction actionWithHandler:^(UIAction *a) {
            self.edit.layout.hideLabels = sw.isOn;
            [self.edit changed];
        }] forControlEvents:UIControlEventValueChanged];
        c.editingAccessoryView = sw;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        c.accessibilityLabel = cfg.text;
    } else {
        cfg.text = @"Reset Tab Bar";
        cfg.textProperties.color = UIColor.systemRedColor;
        cfg.textProperties.alignment = UIListContentTextAlignmentCenter;
    }
    c.contentConfiguration = cfg;
    return c;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tv editingStyleForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == kSecTabs) return Required(self.order[ip.row]) ? UITableViewCellEditingStyleNone : UITableViewCellEditingStyleDelete;
    if (ip.section == kSecAdd && self.add.count && !self.full) return UITableViewCellEditingStyleInsert;
    return UITableViewCellEditingStyleNone;
}
- (BOOL)tableView:(UITableView *)tv shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip {
    return ip.section == kSecTabs || (ip.section == kSecAdd && self.add.count);
}
- (NSString *)tableView:(UITableView *)tv titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)ip { return @"Remove"; }
- (BOOL)tableView:(UITableView *)tv canMoveRowAtIndexPath:(NSIndexPath *)ip { return ip.section == kSecTabs; }
- (NSIndexPath *)tableView:(UITableView *)tv targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    if (to.section == kSecTabs) return to;
    return [NSIndexPath indexPathForRow:(to.section < kSecTabs ? 0 : (NSInteger)self.order.count - 1) inSection:kSecTabs];
}
- (void)tableView:(UITableView *)tv moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *t = self.order[from.row];
    [self.edit.layout.order removeObjectAtIndex:from.row];
    [self.edit.layout.order insertObject:t atIndex:to.row];
    [self.edit changed];
}
- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style == UITableViewCellEditingStyleDelete && ip.section == kSecTabs) [self removeAt:ip.row];
    else if (style == UITableViewCellEditingStyleInsert && ip.section == kSecAdd) [self addAt:ip.row];
}
- (void)removeAt:(NSInteger)row {
    NSString *t = self.order[row];
    if (Required(t) || self.order.count <= 2) return;
    [self.edit.layout.order removeObjectAtIndex:row];
    [self.edit changed];
    [self reload];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
        [NSString stringWithFormat:@"%@ removed", [self.edit shownNameOf:t]]);
}
- (void)addAt:(NSInteger)row {
    if (row >= (NSInteger)self.add.count || self.full) return;
    NSString *t = self.add[row];
    NSUInteger more = [self.order indexOfObject:@"more"];
    if (more == NSNotFound) [self.edit.layout.order addObject:t]; else [self.edit.layout.order insertObject:t atIndex:more];
    [self.edit changed];
    [self reload];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
        [NSString stringWithFormat:@"%@ added", [self.edit shownNameOf:t]]);
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == kSecTabs) {
        UTabDetail *d = UTabDetail.new;
        d.edit = self.edit; d.tabID = self.order[ip.row];
        [self.navigationController pushViewController:d animated:YES];
    } else if (ip.section == kSecAdd) {
        if (self.add.count) [self addAt:ip.row];
    } else if (ip.section == kSecOptions && ip.row == 0) {
        UStartTab *s = UStartTab.new;
        s.edit = self.edit;
        [self.navigationController pushViewController:s animated:YES];
    } else if (ip.section == kSecReset) {
        [self confirmReset:[tv cellForRowAtIndexPath:ip]];
    }
}

- (void)confirmReset:(UIView *)source {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil
        message:@"All of Viber's tabs come back in Viber's order, with Viber's names and icons."
        preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Reset Tab Bar" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        ULayout *l = self.edit.layout;
        l.order = [self.edit.viberIDs mutableCopy];
        l.start = nil; l.hideLabels = NO;
        [l.titles removeAllObjects]; [l.icons removeAllObjects];
        [self.edit changed];
        [self reload];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = source ?: self.view;
    a.popoverPresentationController.sourceRect = (source ?: self.view).bounds;
    [self presentViewController:a animated:YES completion:nil];
}
@end

UIViewController *UTabEditorController(void) { return UTabEditor.new; }

// Development aid (launch argument -unslop.devtabs editor|icon): 20 s after launch, shows the
// tab bar editor, or the icon picker of the first tab, over the app for a -unslop.devscript
// snap. Nothing is changed; leaving the screens saves nothing new.
__attribute__((constructor)) static void devTabs(void) {
    NSString *mode = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.devtabs"];
    if (!mode) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIViewController *top = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class]) for (UIWindow *w in ((UIWindowScene *)s).windows) if (w.isKeyWindow) top = w.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) return;
        UTabEditor *e = UTabEditor.new;
        UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:e];
        [top presentViewController:n animated:NO completion:^{
            if (![mode isEqual:@"icon"]) return;
            UIconPicker *p = UIconPicker.new;
            p.edit = e.edit; p.tabID = e.edit.layout.order.firstObject;
            for (NSString *t in e.edit.layout.order) if (e.edit.layout.icons[t]) { p.tabID = t; break; }   // one with a chosen icon
            if (!e.edit.layout.icons[p.tabID]) p.devChosen = IconChoices().firstObject.firstObject;
            [n pushViewController:p animated:NO];
        }];
    });
}

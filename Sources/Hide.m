// SPDX-License-Identifier: GPL-3.0-or-later
// Clean up hides: Hide ChatGPT, Hide Viber Dating, Hide Viber Out, Hide Viber Plus,
// Hide Viber eSIM, Hide Business Account, Hide call buttons, Hide camera button and
// Skip profile prompt. Also removes the
// sponsored row on the More screen (Remove ads).
//
// Wherever Viber asks an Objective-C visible object whether a feature is available,
// that answer is turned off, so the screen is built without it. Rows that only exist
// as table cells (More screen, Chats, Calls) are collapsed to zero height, so no gap
// is left behind.
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - Runtime helpers

// "Module.Class" -> the Objective-C runtime name of a Swift class ("_TtC6Module5Class").
// Plain Objective-C class names pass through unchanged.
static Class Cls(NSString *name) {
    Class c = nil;
    NSArray<NSString *> *p = [name componentsSeparatedByString:@"."];
    if (p.count == 2)
        c = NSClassFromString([NSString stringWithFormat:@"_TtC%lu%@%lu%@",
                               (unsigned long)p[0].length, p[0], (unsigned long)p[1].length, p[1]]);
    else
        c = NSClassFromString(name);
    if (!c) ULOG(@"missing class %@", name);
    return c;
}

// Original implementation of an instance method, or NULL (UReplace logs the miss).
static IMP Orig(Class c, SEL s) {
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    return m ? method_getImplementation(m) : NULL;
}

// Boolean getters forced to a fixed answer. Returns how many were hooked.
static int Force(Class c, NSArray<NSString *> *sels, BOOL value) {
    int n = 0;
    for (NSString *s in sels)
        if (UReplace(c, NSSelectorFromString(s), NO, ^BOOL(id me) { return value; })) n++;
    return n;
}

// -observeX:(void (^)(BOOL))handler: the handler always receives NO.
static int ObserveNo(Class c, NSString *name) {
    SEL s = NSSelectorFromString(name);
    id (*orig)(id, SEL, id) = (void *)Orig(c, s);
    if (!UReplace(c, s, NO, ^id(id me, void (^h)(BOOL)) {
        return orig(me, s, h ? ^(BOOL v) { h(NO); } : nil);
    })) return 0;
    return 1;
}

// -observeX...WithNotifyOnObserve:(BOOL)notify handler:(void (^)(BOOL))handler.
static int ObserveNoNotify(Class c, NSString *name) {
    SEL s = NSSelectorFromString(name);
    id (*orig)(id, SEL, BOOL, id) = (void *)Orig(c, s);
    if (!UReplace(c, s, NO, ^id(id me, BOOL notify, void (^h)(BOOL)) {
        return orig(me, s, notify, h ? ^(BOOL v) { h(NO); } : nil);
    })) return 0;
    return 1;
}

// Start-screen managers (ViberCore.StartScreenPresentationManager): the launch
// sequence asks -shouldShowScreen: and skips the screen when told NO.
static int NeverShow(Class c) {
    return UReplace(c, NSSelectorFromString(@"shouldShowScreen:"), NO, ^(id me, void (^done)(BOOL)) {
        if (done) done(NO);
    }) ? 1 : 0;
}

#pragma mark - Hidden view classes

static const void *kDismissKey = &kDismissKey;

// Banner cards with a close button: press it once, so Viber removes the card the
// same way it does when the user closes it (and remembers that it was closed).
static void dismissCard(UIView *v) {
    if (objc_getAssociatedObject(v, kDismissKey)) return;
    Ivar iv = class_getInstanceVariable(object_getClass(v), "$__lazy_storage_$_closeButton");
    if (!iv) return;
    id b = object_getIvar(v, iv);
    if (![b isKindOfClass:UIControl.class]) return;
    objc_setAssociatedObject(v, kDismissKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        [(UIControl *)b sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
}

// Keeps every instance of a view class hidden and sizeless. With dismiss, also
// closes the card through its own close button once it is on screen.
int UHideViews(NSString *name, BOOL dismiss);
int UHideViews(NSString *name, BOOL dismiss) {
    Class c = Cls(name);
    if (!c) return 0;
    SEL sh = @selector(setHidden:), dw = @selector(didMoveToWindow);
    void (*origHidden)(id, SEL, BOOL) = (void *)Orig(c, sh);
    void (*origWindow)(id, SEL) = (void *)Orig(c, dw);
    UReplace(c, sh, NO, ^(UIView *v, BOOL h) { origHidden(v, sh, YES); });
    UReplace(c, dw, NO, ^(UIView *v) {
        origWindow(v, dw);
        v.hidden = YES;
        if (!v.window) return;
        [v.superview setNeedsLayout];
        if (dismiss) dismissCard(v);
    });
    UReplace(c, @selector(intrinsicContentSize), NO, ^CGSize(UIView *v) { return CGSizeZero; });
    UReplace(c, @selector(sizeThatFits:), NO, ^CGSize(UIView *v, CGSize z) { return CGSizeZero; });
    return 1;
}

#pragma mark - Collapsed table rows

typedef NS_ENUM(NSInteger, UTable) { UTableMore, UTableChats, UTableCalls, UTableSettings };

static const void *kRowFlag = &kRowFlag;    // on cells: hidden by Unslop
static const void *kTableKey = &kTableKey;  // on table views: UHiddenRows

@interface UHiddenRows : NSObject
@property (nonatomic, strong) NSMutableSet<NSIndexPath *> *rows;
@property (nonatomic) BOOL pending;
@property (nonatomic) CFTimeInterval lastRefresh;
@property (nonatomic, strong) NSMutableIndexSet *headers;   // sections whose header is collapsed
@property (nonatomic) BOOL force;                           // refresh heights on the next check
@end
@implementation UHiddenRows
- (instancetype)init {
    if ((self = [super init])) { _rows = [NSMutableSet set]; _headers = [NSMutableIndexSet indexSet]; }
    return self;
}
@end

static UHiddenRows *rowsOf(UITableView *tv, BOOL create) {
    UHiddenRows *r = objc_getAssociatedObject(tv, kTableKey);
    if (!r && create) {
        r = UHiddenRows.new;
        objc_setAssociatedObject(tv, kTableKey, r, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return r;
}

static BOOL flagged(UITableViewCell *c) { return [objc_getAssociatedObject(c, kRowFlag) boolValue]; }

static BOOL rowHidden(UITableView *tv, NSIndexPath *ip) {
    UHiddenRows *r = rowsOf(tv, NO);
    return r && ip && [r.rows containsObject:ip];
}

// Row counts the table has cached match the data source, so a height-only update
// cannot trip UITableView's consistency check.
static BOOL consistent(UITableView *tv) {
    id<UITableViewDataSource> ds = tv.dataSource;
    if (!ds || tv.hasUncommittedUpdates) return NO;
    NSInteger sections = [ds respondsToSelector:@selector(numberOfSectionsInTableView:)]
        ? [ds numberOfSectionsInTableView:tv] : 1;
    if (sections != tv.numberOfSections) return NO;
    for (NSInteger s = 0; s < sections; s++)
        if ([ds tableView:tv numberOfRowsInSection:s] != [tv numberOfRowsInSection:s]) return NO;
    return YES;
}

// Brings the hidden-row set in line with the cells on screen, then re-asks row heights.
static void recheck(UITableView *tv) {
    UHiddenRows *r = rowsOf(tv, NO);
    if (!r || !tv.window) return;
    BOOL changed = NO, resize = NO;
    NSMutableSet<NSIndexPath *> *ips = [NSMutableSet setWithArray:tv.indexPathsForVisibleRows ?: @[]];
    [ips unionSet:r.rows];
    for (NSIndexPath *ip in ips) {
        if (ip.section >= tv.numberOfSections || ip.row >= [tv numberOfRowsInSection:ip.section]) {
            if ([r.rows containsObject:ip]) { [r.rows removeObject:ip]; changed = YES; }
            continue;
        }
        UITableViewCell *c = [tv cellForRowAtIndexPath:ip];
        if (!c) continue;
        BOOL want = flagged(c), have = [r.rows containsObject:ip];
        if (want && !have) { [r.rows addObject:ip]; changed = YES; }
        if (!want && have) { [r.rows removeObject:ip]; changed = YES; }
        if (want && c.bounds.size.height > 0.5) resize = YES;
    }
    // A cell that stays tall right after a refresh is not retried in a loop.
    CFTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (resize && now - r.lastRefresh > 0.5) changed = YES;
    if (r.force) { r.force = NO; changed = YES; }
    if (!changed || !consistent(tv)) return;
    r.lastRefresh = now;
    @try {
        [UIView performWithoutAnimation:^{ [tv beginUpdates]; [tv endUpdates]; }];
    } @catch (NSException *e) {
        ULOG(@"row refresh skipped: %@", e.name);
    }
}

static void scheduleRecheck(UITableView *tv) {
    UHiddenRows *r = rowsOf(tv, NO);
    if (!r || r.pending) return;
    r.pending = YES;
    __weak UITableView *weakTable = tv;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableView *t = weakTable;
        UHiddenRows *x = rowsOf(t, NO);
        x.pending = NO;
        if (t) recheck(t);
    });
}

static NSString *titleOf(UITableViewCell *c) {
    for (NSString *n in @[@"title", @"titleLabel"]) {
        Ivar iv = class_getInstanceVariable(object_getClass(c), n.UTF8String);
        if (!iv) continue;
        id l = object_getIvar(c, iv);
        if ([l isKindOfClass:UILabel.class]) return ((UILabel *)l).text ?: @"";
    }
    return @"";
}

// Asset names (or descriptions, which carry the asset name) of every image in a view tree.
static void collectImages(UIView *v, NSMutableString *out, int depth) {
    if (depth > 8) return;
    if ([v isKindOfClass:UIImageView.class]) {
        UIImage *img = ((UIImageView *)v).image;
        if (img) {
            @try {
                id n = [img.imageAsset valueForKey:@"assetName"];
                if ([n isKindOfClass:NSString.class]) [out appendFormat:@"%@ ", n];
            } @catch (NSException *e) {}
            // Native look swaps icons for SF Symbols and tiles; those carry the old name.
            NSString *src = UImageSourceName(img);
            if (src) [out appendFormat:@"%@ ", src];
            [out appendFormat:@"%@ ", img.description];
        }
    }
    for (UIView *s in v.subviews) collectImages(s, out, depth + 1);
}

static BOOL hasAdView(UIView *v, int depth) {
    if (depth > 8) return NO;
    NSString *n = NSStringFromClass(v.class);
    for (NSString *k in @[@"ListAdView", @"ListAdBigView", @"ListAdCell", @"GADNativeAdView", @"AdsGoogle", @"NativeAdView"])
        if ([n containsString:k]) return YES;
    for (UIView *s in v.subviews) if (hasAdView(s, depth + 1)) return YES;
    return NO;
}

static BOOL has(NSString *s, NSString *k) { return [s rangeOfString:k options:NSCaseInsensitiveSearch].location != NSNotFound; }

// Any label in a view tree mentions the text (used for brand names only).
static BOOL labelMentions(UIView *v, NSString *text, int depth) {
    if (!v || depth > 8) return NO;
    if ([v isKindOfClass:UILabel.class] && has(((UILabel *)v).text ?: @"", text)) return YES;
    if ([v isKindOfClass:UIButton.class] && has(((UIButton *)v).currentTitle ?: @"", text)) return YES;
    for (UIView *s in v.subviews) if (labelMentions(s, text, depth + 1)) return YES;
    return NO;
}

static BOOL hideMoreCell(UITableViewCell *c) {
    NSString *cn = NSStringFromClass(c.class);
    if ([cn containsString:@"MoreScreenDatingTableViewCell"]) return UPref(@"hide.dating");
    if ([cn containsString:@"MoreScreenVOTableViewCell"]) return UPref(@"hide.out");
    if ([cn containsString:@"MoreScreenVPTableViewCell"]) return UPref(@"hide.plus");
    if ([cn containsString:@"MoreScreenManageSMBTableViewCell"]) return UPref(@"hide.business");
    if (UPref(@"ads") && hasAdView(c, 0)) return YES;
    NSMutableString *img = [NSMutableString string];
    collectImages(c.contentView, img, 0);
    NSString *title = titleOf(c);
    if (UPref(@"hide.out") && (has(img, @"moreScreenVOIcon") || [title hasPrefix:@"Viber Out"])) return YES;
    if (UPref(@"hide.esim") && (has(img, @"esim") || [title containsString:@"eSIM"])) return YES;
    if (UPref(@"hide.plus") && (has(img, @"premiumIcon") || [title containsString:@"Viber Plus"])) return YES;
    // Caller ID is a Viber Plus feature entry.
    if (UPref(@"hide.plus") && (has(img, @"CallerId") || has(img, @"caller_id") || [title isEqualToString:@"Caller ID"])) return YES;
    // "Your News": the same AI news promo as the card on Chats.
    if (UPref(@"promos") && (has(img, @"moreScreenAINews") || [title isEqualToString:@"Your News"])) return YES;
    // Sticker Market entry with its "new packs" badge.
    if (UPref(@"promos") && (has(img, @"StickerMarket") || [title isEqualToString:@"Sticker Market"])) return YES;
    if (UPref(@"hide.business") && has(img, @"CommercialAccount")) return YES;
    if (UPref(@"hide.dating") && has(img, @"dating")) return YES;
    if (UPref(@"hide.chatgpt") && (has(img, @"chatgpt") || has(title, @"ChatGPT") ||
                                   labelMentions(c.contentView, @"ChatGPT", 0))) return YES;
    return NO;
}

// For Native settings tab (More.m): the same rows stay out of its list.
BOOL UHideMoreCell(UITableViewCell *c) { return hideMoreCell(c); }

// Viber's own Settings screen: the Viber Plus, Viber Dating and ChatGPT entries.
static void collectLabels(UIView *v, NSMutableArray<NSString *> *out, int depth) {
    if (depth > 8) return;
    if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [out addObject:((UILabel *)v).text];
    for (UIView *s in v.subviews) collectLabels(s, out, depth + 1);
}

static NSString *settingsTitleOf(UITableViewCell *c) {
    NSString *t = titleOf(c);
    if (t.length) return t;
    id cfg = c.contentConfiguration;
    if ([cfg isKindOfClass:UIListContentConfiguration.class] && ((UIListContentConfiguration *)cfg).text.length)
        return ((UIListContentConfiguration *)cfg).text;
    if (c.textLabel.text.length) return c.textLabel.text;
    NSMutableArray *labels = [NSMutableArray array];
    collectLabels(c.contentView, labels, 0);
    return labels.firstObject ?: @"";
}

static BOOL hideSettingsCell(UITableViewCell *c) {
    NSString *title = settingsTitleOf(c);
    NSMutableString *img = [NSMutableString string];
    collectImages(c.contentView, img, 0);
    if (UPref(@"hide.plus") && ([title isEqualToString:@"Viber Plus"] || has(img, @"premium"))) return YES;
    if (UPref(@"hide.dating") && ([title isEqualToString:@"Viber Dating"] || has(img, @"dating"))) return YES;
    if (UPref(@"hide.chatgpt") && ([title isEqualToString:@"ChatGPT"] || has(img, @"chatgpt"))) return YES;
    return NO;
}

static BOOL vmFlag(id vm, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    if (![vm respondsToSelector:s]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(vm, s);
}

// The ChatGPT bot chat (pinned, suggested or regular). Matched by its fixed
// name, which Viber does not translate. Nothing is logged about chats.
static BOOL isChatGPTChat(UITableViewCell *c) {
    if (![c respondsToSelector:NSSelectorFromString(@"cellData")]) return NO;
    id vm = [c valueForKey:@"cellData"];
    if (![vm respondsToSelector:NSSelectorFromString(@"conversationName")]) return NO;
    NSString *name = [vm valueForKey:@"conversationName"];
    if (![name isKindOfClass:NSString.class]) return NO;
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([name caseInsensitiveCompare:@"ChatGPT"] == NSOrderedSame) return YES;
    BOOL bot = vmFlag(vm, @"isAIBotOrAssistant") || vmFlag(vm, @"isAIAssistant") ||
               vmFlag(vm, @"isBot") || vmFlag(vm, @"isSuggestionBot") || vmFlag(vm, @"isApp");
    return bot && has(name, @"ChatGPT");
}

static BOOL hideChatsCell(UITableViewCell *c) {
    NSString *cn = NSStringFromClass(c.class);
    if ([cn containsString:@"ViberOutFreeCampaignCell"]) return UPref(@"hide.out");
    return UPref(@"hide.chatgpt") && isChatGPTChat(c);
}

static BOOL hideCallsCell(UITableViewCell *c) {
    return UPref(@"hide.out") && [NSStringFromClass(c.class) containsString:@"ViberOut"];
}

static BOOL shouldHide(UTable kind, UITableViewCell *c) {
    switch (kind) {
        case UTableMore: return hideMoreCell(c);
        case UTableChats: return hideChatsCell(c);
        case UTableCalls: return hideCallsCell(c);
        case UTableSettings: return hideSettingsCell(c);
    }
    return NO;
}

static void noteCell(UTable kind, UITableView *tv, NSIndexPath *ip, UITableViewCell *c) {
    if (![tv isKindOfClass:UITableView.class] || ![c isKindOfClass:UITableViewCell.class] || !ip) return;
    BOOL hide = shouldHide(kind, c), was = flagged(c);
    UHiddenRows *r = rowsOf(tv, hide);
    if (hide) {
        objc_setAssociatedObject(c, kRowFlag, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        c.hidden = YES;
        [r.rows addObject:ip];
        scheduleRecheck(tv);
    } else {
        if (was) {
            objc_setAssociatedObject(c, kRowFlag, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            c.hidden = NO;
        }
        if ([r.rows containsObject:ip]) { [r.rows removeObject:ip]; scheduleRecheck(tv); }
    }
}

static int hookCells(UTable kind, Class ds) {
    SEL s = @selector(tableView:cellForRowAtIndexPath:);
    id (*orig)(id, SEL, id, id) = (void *)Orig(ds, s);
    return UReplace(ds, s, NO, ^id(id me, UITableView *tv, NSIndexPath *ip) {
        UITableViewCell *c = orig(me, s, tv, ip);
        noteCell(kind, tv, ip, c);
        return c;
    }) ? 1 : 0;
}

static int hookHeights(Class del) {
    if (!del) return 0;
    SEL s = @selector(tableView:heightForRowAtIndexPath:);
    CGFloat (*orig)(id, SEL, id, id) = (void *)Orig(del, s);
    id blk = ^CGFloat(id me, UITableView *tv, NSIndexPath *ip) {
        if (rowHidden(tv, ip)) return 0;
        return orig ? orig(me, s, tv, ip) : tv.rowHeight;
    };
    if (orig) return UReplace(del, s, NO, blk) ? 1 : 0;
    // Not implemented by Viber: add it. UITableView checks for it when the delegate
    // is set, which happens after this runs.
    return class_addMethod(del, s, imp_implementationWithBlock(blk), "d32@0:8@16@24") ? 1 : 0;
}

static BOOL sectionHidden(UITableView *tv, NSInteger s) {
    UHiddenRows *r = rowsOf(tv, NO);
    if (!r.rows.count || !tv.dataSource) return NO;
    NSInteger n = [tv.dataSource tableView:tv numberOfRowsInSection:s];
    if (n <= 0) return NO;
    for (NSInteger i = 0; i < n; i++)
        if (![r.rows containsObject:[NSIndexPath indexPathForRow:i inSection:s]]) return NO;
    return YES;
}

#pragma mark - Promo slots (Braze banners, Calls sticky banner)

static const void *kSlotKey = &kSlotKey;    // on slot views: suppressed by Unslop
static const void *kZeroKey = &kZeroKey;    // on slot views: our zero-height constraint
static Class gMoreController;

static UIView *findView(UIView *v, NSString *part, int depth) {
    if (!v || depth > 6) return nil;
    if ([NSStringFromClass(v.class) containsString:part]) return v;
    for (UIView *s in v.subviews) { UIView *f = findView(s, part, depth + 1); if (f) return f; }
    return nil;
}

static BOOL onMoreScreen(UIView *v) {
    for (UIView *x = v; x && gMoreController; x = x.superview)
        if ([x.nextResponder isKindOfClass:gMoreController]) return YES;
    return NO;
}

// Braze marketing banners: all of them with Remove promos; with Hide ChatGPT, the
// one on the More screen ("Make the most of ChatGPT in Viber" / Connect).
static BOOL suppressBraze(UIView *b, UIView *newSuperview, UTable kind) {
    if (UPref(@"promos")) return YES;
    if (!UPref(@"hide.chatgpt")) return NO;
    return kind == UTableMore || onMoreScreen(newSuperview ?: b);
}

// Calls / Contacts sticky slot: holds the Viber Out banner or an ad. Collapsed
// unless it shows something the user still wants.
static BOOL stickySuppressed(UIView *sticky) {
    BOOL out = UPref(@"hide.out"), ads = UPref(@"ads");
    if (!out && !ads) return NO;
    Ivar iv = class_getInstanceVariable(object_getClass(sticky), "currentView");
    id cur = iv ? object_getIvar(sticky, iv) : nil;
    UIView *content = [cur isKindOfClass:UIView.class] ? cur : nil;
    if (content && !ads && hasAdView(content, 0)) return NO;
    if (content && !out && findView(content, @"ViberOut", 0)) return NO;
    return YES;
}

// Collapses a slot view outside a table section header: hidden, zero height, and
// the table header view it sits in (if any) shrinks by the same amount.
static void collapseSlot(UIView *v) {
    CGFloat old = v.bounds.size.height;
    v.hidden = YES;
    NSMutableArray<NSLayoutConstraint *> *cs = [NSMutableArray arrayWithArray:v.constraints];
    if (v.superview) [cs addObjectsFromArray:v.superview.constraints];
    for (NSLayoutConstraint *c in cs)
        if (c.firstItem == v && c.firstAttribute == NSLayoutAttributeHeight && !c.secondItem && c.constant != 0)
            c.constant = 0;
    if (!objc_getAssociatedObject(v, kZeroKey)) {
        NSLayoutConstraint *z = [v.heightAnchor constraintEqualToConstant:0];
        z.priority = UILayoutPriorityRequired - 1;
        z.active = YES;
        objc_setAssociatedObject(v, kZeroKey, z, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (UIView *x = v.superview; x; x = x.superview) {
            UITableView *tv = (UITableView *)x.superview;
            if (![tv isKindOfClass:UITableView.class] || tv.tableHeaderView != x) continue;
            CGRect f = x.frame;
            if (old > 1 && old < f.size.height) {
                f.size.height -= old;
                x.frame = f;
                tv.tableHeaderView = x;
            }
            break;
        }
    }
    [v.superview setNeedsLayout];
}

static void restoreSlot(UIView *v) {
    NSLayoutConstraint *z = objc_getAssociatedObject(v, kZeroKey);
    z.active = NO;
    objc_setAssociatedObject(v, kZeroKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(v, kSlotKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    v.hidden = NO;
}

static int hookBrazeBanners(void) {
    Class c = Cls(@"ViberBrazeAnalytics.BrazeBannerContainerView");
    if (!c) return 0;
    int n = 0;
    // Not attaching means the banner is never requested or rendered, so the host
    // never gets a height for it.
    SEL wm = @selector(willMoveToSuperview:);
    void (*origWill)(id, SEL, id) = (void *)Orig(c, wm);
    void (*plainWill)(id, SEL, id) = (void *)class_getMethodImplementation(UIView.class, wm);
    n += UReplace(c, wm, NO, ^(UIView *v, UIView *sv) {
        if (objc_getAssociatedObject(v, kSlotKey) || (sv && suppressBraze(v, sv, UTableChats))) {
            objc_setAssociatedObject(v, kSlotKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            plainWill(v, wm, sv);
            v.hidden = YES;
            return;
        }
        origWill(v, wm, sv);
    }) ? 1 : 0;
    SEL dw = @selector(didMoveToWindow);
    void (*origWindow)(id, SEL) = (void *)Orig(c, dw);
    n += UReplace(c, dw, NO, ^(UIView *v) {
        origWindow(v, dw);
        if (!v.window) return;
        if (objc_getAssociatedObject(v, kSlotKey) || suppressBraze(v, nil, UTableChats)) {
            objc_setAssociatedObject(v, kSlotKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            collapseSlot(v);
        }
    }) ? 1 : 0;
    SEL sh = @selector(setHidden:);
    void (*origHidden)(id, SEL, BOOL) = (void *)Orig(c, sh);
    n += UReplace(c, sh, NO, ^(UIView *v, BOOL h) {
        origHidden(v, sh, h || objc_getAssociatedObject(v, kSlotKey) != nil);
    }) ? 1 : 0;
    return n;
}

// The Calls / Contacts list is full screen with the sticky slot floating over its
// top; Viber reserves the slot's space as a fixed top content inset on the table
// (set once in viewDidLoad). While the slot is collapsed, that inset is removed,
// also from any later setContentInset: / setScrollIndicatorInsets: calls.
static const void *kInsetKey = &kInsetKey;   // on table views: NSNumber, top inset removed

static void dropStickyInset(UIView *sticky, BOOL drop) {
    for (UIView *s in sticky.superview.subviews) {
        if (![s isKindOfClass:UITableView.class]) continue;
        UITableView *tv = (UITableView *)s;
        NSNumber *removed = objc_getAssociatedObject(tv, kInsetKey);
        if (drop && !removed) {
            CGFloat top = tv.contentInset.top;
            if (top < 1) continue;
            CGFloat oldAdjusted = tv.adjustedContentInset.top;
            objc_setAssociatedObject(tv, kInsetKey, @(top), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            tv.contentInset = tv.contentInset;                       // re-applied through the hook below
            [tv setScrollIndicatorInsets:tv.verticalScrollIndicatorInsets];
            if (tv.contentOffset.y <= -oldAdjusted + 0.5)            // was at the top: stay at the top
                tv.contentOffset = CGPointMake(tv.contentOffset.x, -tv.adjustedContentInset.top);
            ULOG(@"calls slot inset removed (%.0f)", top);
        } else if (!drop && removed) {
            objc_setAssociatedObject(tv, kInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UIEdgeInsets i = tv.contentInset;
            i.top += removed.doubleValue;
            tv.contentInset = i;
        }
    }
}

static void hookTableInsets(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class t = UITableView.class;
        for (NSString *name in @[@"setContentInset:", @"setScrollIndicatorInsets:"]) {
            SEL s = NSSelectorFromString(name);
            void (*orig)(id, SEL, UIEdgeInsets) = (void *)Orig(t, s);
            UReplace(t, s, NO, ^(UITableView *tv, UIEdgeInsets i) {
                NSNumber *removed = objc_getAssociatedObject(tv, kInsetKey);
                if (removed) i.top = MAX(0, i.top - removed.doubleValue);
                orig(tv, s, i);
            });
        }
    });
}

// Braze in-app messages (full-screen marketing pop-ups such as the "Viber Dating is
// here!" campaign). Braze hands each message to its presenter through the
// BrazeInAppMessagePresenter protocol; the presenter drops it, and Viber's own
// start-screen slot for Braze never asks to show one.
static BOOL inAppAboutDating(id msg) {
    NSMutableString *text = [NSMutableString string];
    for (NSString *k in @[@"header", @"message", @"extras", @"messageExtras"]) {
        if (![msg respondsToSelector:NSSelectorFromString(k)]) continue;
        @try { id v = [msg valueForKey:k]; if (v) [text appendFormat:@"%@ ", v]; } @catch (NSException *e) {}
    }
    if (!text.length) [text appendString:[msg description] ?: @""];
    return has(text, @"Dating");
}

static int hookBrazeInApp(void) {
    int n = 0;
    Class ui = Cls(@"BrazeInAppMessageUI");
    SEL pm = NSSelectorFromString(@"presentMessage:");
    void (*orig)(id, SEL, id) = (void *)Orig(ui, pm);
    n += UReplace(ui, pm, NO, ^(id me, id msg) {
        if (UPref(@"promos") || (UPref(@"hide.dating") && inAppAboutDating(msg))) {
            ULOG(@"braze in-app message dropped");   // content is never logged
            return;
        }
        orig(me, pm, msg);
    }) ? 1 : 0;
    if (UPref(@"promos")) {
        Class p = Cls(@"ViberBrazeAnalytics.BrazePresenterImpl");
        n += NeverShow(p);
        n += Force(p, @[@"canDisplayMessageImmediately"], NO);
    }
    return n;
}

// Dating promo screens (splash, intro, campaign pop-ups) are never presented while
// Viber Dating is hidden.
static BOOL isDatingPromo(UIViewController *vc) {
    if ([vc isKindOfClass:UINavigationController.class])
        vc = ((UINavigationController *)vc).viewControllers.firstObject ?: vc;
    NSString *n = NSStringFromClass(vc.class);
    if (![n containsString:@"Dating"]) return NO;
    for (NSString *k in @[@"Splash", @"Intro", @"Popup", @"PopUp", @"Promo", @"Campaign"])
        if ([n containsString:k]) return YES;
    return NO;
}

static int hookDatingPromos(void) {
    Class c = UIViewController.class;
    SEL s = @selector(presentViewController:animated:completion:);
    void (*orig)(id, SEL, id, BOOL, id) = (void *)Orig(c, s);
    return UReplace(c, s, NO, ^(UIViewController *me, UIViewController *vc, BOOL animated, void (^done)(void)) {
        if ([vc isKindOfClass:UIViewController.class] && isDatingPromo(vc)) {
            ULOG(@"dating screen blocked: %@", NSStringFromClass(vc.class));
            if (done) dispatch_async(dispatch_get_main_queue(), done);
            return;
        }
        orig(me, s, vc, animated, done);
    }) ? 1 : 0;
}

static int hookCallsSticky(void) {
    Class c = Cls(@"ViberCalltacts.ContactsViberOutAndAdsTopStickyViewImpl");
    if (!c) return 0;
    hookTableInsets();
    SEL ls = @selector(layoutSubviews);
    void (*origLayout)(id, SEL) = (void *)Orig(c, ls);
    return UReplace(c, ls, NO, ^(UIView *v) {
        origLayout(v, ls);
        BOOL drop = stickySuppressed(v), was = objc_getAssociatedObject(v, kSlotKey) != nil;
        if (drop) {
            // Once per view: collapsing again on every layout pass would loop.
            if (!was) {
                objc_setAssociatedObject(v, kSlotKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                collapseSlot(v);
            }
            v.hidden = YES;
            dropStickyInset(v, YES);
        } else if (was) {
            restoreSlot(v);
            dropStickyInset(v, NO);
        }
    }) ? 1 : 0;
}

static BOOL headerSuppressed(UITableView *tv, NSInteger s) {
    UHiddenRows *r = rowsOf(tv, NO);
    return r && [r.headers containsIndex:(NSUInteger)s];
}

// Header views that are only a promo slot: the whole header collapses.
static BOOL suppressHeader(UTable kind, UIView *v) {
    if (!v) return NO;
    switch (kind) {
        case UTableMore: {
            UIView *b = findView(v, @"BrazeBannerContainerView", 0);
            if (b && suppressBraze(b, nil, kind)) return YES;
            return UPref(@"hide.chatgpt") && labelMentions(v, @"ChatGPT", 0);
        }
        case UTableCalls: {
            UIView *s = findView(v, @"TopStickyView", 0);
            return s && stickySuppressed(s);
        }
        default: return NO;
    }
}

// Headers and footers of a section whose rows are all hidden collapse too, and so
// do headers that only hold a promo slot. Only methods Viber implements are wrapped.
static int hookSectionChrome(UTable kind, Class del) {
    int n = 0;
    SEL hh = @selector(tableView:heightForHeaderInSection:), hf = @selector(tableView:heightForFooterInSection:);
    SEL vh = @selector(tableView:viewForHeaderInSection:), vf = @selector(tableView:viewForFooterInSection:);
    for (NSValue *box in @[[NSValue valueWithPointer:hh], [NSValue valueWithPointer:hf]]) {
        SEL s = box.pointerValue;
        BOOL header = (s == hh);
        CGFloat (*orig)(id, SEL, id, NSInteger) = (void *)Orig(del, s);
        if (!orig) continue;
        if (UReplace(del, s, NO, ^CGFloat(id me, UITableView *tv, NSInteger sec) {
            if (sectionHidden(tv, sec) || (header && headerSuppressed(tv, sec))) return CGFLOAT_MIN;
            return orig(me, s, tv, sec);
        })) n++;
    }
    for (NSValue *box in @[[NSValue valueWithPointer:vh], [NSValue valueWithPointer:vf]]) {
        SEL s = box.pointerValue;
        BOOL header = (s == vh);
        id (*orig)(id, SEL, id, NSInteger) = (void *)Orig(del, s);
        if (!orig) continue;
        if (UReplace(del, s, NO, ^id(id me, UITableView *tv, NSInteger sec) {
            if (sectionHidden(tv, sec)) return nil;
            UIView *v = orig(me, s, tv, sec);
            if (!header || sec < 0) return v;
            BOOL drop = suppressHeader(kind, v);
            UHiddenRows *r = rowsOf(tv, drop);
            BOOL had = [r.headers containsIndex:(NSUInteger)sec];
            if (drop && !had) { [r.headers addIndex:(NSUInteger)sec]; r.force = YES; scheduleRecheck(tv); }
            if (!drop && had) { [r.headers removeIndex:(NSUInteger)sec]; r.force = YES; scheduleRecheck(tv); }
            if (drop) { v.hidden = YES; return nil; }
            return v;
        })) n++;
    }
    return n;
}

// Row moves, inserts and deletes shift index paths: re-check the hidden rows afterwards.
static void hookTableUpdates(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class t = UITableView.class;
        for (NSString *name in @[@"insertRowsAtIndexPaths:withRowAnimation:", @"deleteRowsAtIndexPaths:withRowAnimation:",
                                 @"insertSections:withRowAnimation:", @"deleteSections:withRowAnimation:",
                                 @"reloadSections:withRowAnimation:"]) {
            SEL s = NSSelectorFromString(name);
            void (*orig)(id, SEL, id, NSInteger) = (void *)Orig(t, s);
            UReplace(t, s, NO, ^(UITableView *tv, id what, NSInteger anim) {
                orig(tv, s, what, anim);
                scheduleRecheck(tv);
            });
        }
        SEL mr = @selector(moveRowAtIndexPath:toIndexPath:);
        void (*origMove)(id, SEL, id, id) = (void *)Orig(t, mr);
        UReplace(t, mr, NO, ^(UITableView *tv, id a, id b) { origMove(tv, mr, a, b); scheduleRecheck(tv); });
        SEL ms = @selector(moveSection:toSection:);
        void (*origMoveSec)(id, SEL, NSInteger, NSInteger) = (void *)Orig(t, ms);
        UReplace(t, ms, NO, ^(UITableView *tv, NSInteger a, NSInteger b) { origMoveSec(tv, ms, a, b); scheduleRecheck(tv); });
        // UITableView may un-hide a cell while laying it out; keep collapsed rows hidden.
        Class cc = UITableViewCell.class;
        SEL sh = @selector(setHidden:);
        void (*origHidden)(id, SEL, BOOL) = (void *)Orig(cc, sh);
        UReplace(cc, sh, NO, ^(UITableViewCell *c, BOOL h) { origHidden(c, sh, h || flagged(c)); });
    });
}

static int hideRows(UTable kind, NSString *dataSource, NSString *delegate, BOOL sections) {
    hookTableUpdates();
    Class ds = Cls(dataSource), del = [delegate isEqual:dataSource] ? ds : Cls(delegate);
    int n = hookCells(kind, ds) + hookHeights(del);
    if (sections && del) n += hookSectionChrome(kind, del);
    return n;
}

#pragma mark - Features

static void hideChatGPT(void) {
    int n = 0;
    // Search: entry point and the "Ask ChatGPT" results banner and button.
    n += Force(Cls(@"ViberSearch.SearchChatGPTEntrypointFeatureSwitcherImpl"), @[@"isEnabled"], NO);
    n += UHideViews(@"ViberSearch.AskChatGPTCTAButton", NO);
    n += UHideViews(@"ViberSearch.AskChatGPTResultsBannerButton", NO);
    // "ChatGPT is now in Viber / Try ChatGPT for free" at launch, and its tab variant.
    n += NeverShow(Cls(@"ViberAIOnboarding.AIOnboardingStartScreenPresentationManagerImpl"));
    n += Force(Cls(@"ViberAIOnboarding.ChatGPTTabMultiConsentControllerImpl"),
               @[@"isEligibleForExperiment", @"shouldShowChatGPTTabMultiConsent"], NO);
    // AI Remix ("Powered by ChatGPT" image styles): the "Create your own Remix Image"
    // sheet and the "Perfect it" style bar in the media editor, the Remix buttons in
    // chats and the birthday Remix banner. Viber asks this checker before showing any
    // of them.
    Class remix = Cls(@"ViberAIRemix.AIRemixAvailabilityCheckerImpl");
    n += Force(remix, @[@"shouldDisplayAIRemixSetting", @"shouldShowImageRemixCTA", @"imageRemixButtonAvailable",
                        @"getImageRemixResultButtonAvailable", @"isFlagEnabled", @"isBirthdayRemixFeatureEnabled",
                        @"isBirthdayBottomBannerEnabled"], NO);
    for (NSString *sel in @[@"shouldDisplayAIRemixOnMediaEdit:", @"isBirthdayRemixAvailableWithConversation:",
                            @"isConversationEligibleForImageRemixWithConversation:",
                            @"isMessageAvailableForImageRemixWithMessage:"])
        n += UReplace(remix, NSSelectorFromString(sel), NO, ^BOOL(id me, id arg) { return NO; }) ? 1 : 0;
    n += UReplace(Cls(@"ViberAIRemix.AIRemixFTUECoordinatorImpl"), NSSelectorFromString(@"startWithEntryPoint:conversation:"),
                  NO, ^(id me, long long entry, id conversation) {}) ? 1 : 0;
    // Campaign that opens the ChatGPT chat and sends a first message.
    n += UReplace(Cls(@"VIBUIManager"), NSSelectorFromString(@"openAndSendCampaignMessage:completion:"), NO,
                  ^(id me, NSString *msg, void (^done)(BOOL)) { if (done) done(NO); }) ? 1 : 0;
    // "Connect ChatGPT" footer under bot replies.
    n += UHideViews(@"ViberChatUI.ChatGPTLoginFooterView", NO);
    ULOG(@"hide chatgpt hooked (%d)", n);
}

static void hideDating(void) {
    Class c = Cls(@"ViberDatingShared.DatingServiceAvailabilityCheckerImpl");
    int n = Force(c, @[@"isDatingFlowAvailable", @"isMainEntryPointAvailable", @"isMainChatsListEntryPointAvailable",
                       @"isChatListEmptyStateItemAvailable", @"isChatListBadgeAvailable",
                       @"isLikesMainEntryPointAvailable", @"isSubscriptionMainEntryPointAvailable",
                       @"isSubscriptionCouponsMainEntryPointAvailable"], NO);
    n += UReplace(c, NSSelectorFromString(@"unreadBadgeValue"), NO, ^long long(id me) { return 0; }) ? 1 : 0;
    n += ObserveNo(c, @"observeDatingAvailable:");
    n += ObserveNo(c, @"observeIsMainChatsListEntryPointAvailable:");
    n += ObserveNoNotify(c, @"observeDatingFlowAvailabilityWithNotifyOnObserve:handler:");
    SEL badge = NSSelectorFromString(@"observeChatListBadgeWithHandler:");
    id (*origBadge)(id, SEL, id) = (void *)Orig(c, badge);
    n += UReplace(c, badge, NO, ^id(id me, void (^h)(long long)) {
        return origBadge(me, badge, h ? ^(long long v) { h(0); } : nil);
    }) ? 1 : 0;
    // Heart button in the Chats top bar.
    n += UHideViews(@"ViberDatingChatList.DatingChatListBarItemViewImpl", NO);
    ULOG(@"hide dating hooked (%d)", n);
}

// Swift stored properties are visible to the runtime as ivars; read them in place.
static void *ivarPtr(id o, const char *name) {
    Ivar iv = o ? class_getInstanceVariable(object_getClass(o), name) : NULL;
    return iv ? (char *)(__bridge void *)o + ivar_getOffset(iv) : NULL;
}

// Calls screen contact rows: a contact who is not on Viber gets a green call button and
// a "Viber Out call" subtitle, both for paid Viber Out calls. Hide the button and the
// subtitle on those rows only; Viber users keep their free call and video buttons.
static int hideViberOutCallButtons(void) {
    Class box = Cls(@"ViberCalltacts.CallsTabCallButtonsContainer");
    if (!box) return 0;
    SEL ls = @selector(layoutSubviews);
    void (*orig)(id, SEL) = (void *)Orig(box, ls);
    return UReplace(box, ls, NO, ^(UIView *me) {
        if (orig) orig(me, ls);
        BOOL *viber = ivarPtr(me, "isViberUser");
        if (!viber) return;
        BOOL vo = !*viber;
        if (me.hidden != vo) me.hidden = vo;
        // The subtitle sits in the same contact view.
        for (UIView *v = me.superview; v; v = v.superview) {
            if (![NSStringFromClass(v.class) containsString:@"CallsTabContactView"]) continue;
            void **p = ivarPtr(v, "$__lazy_storage_$_subtitleLabel");
            UILabel *sub = p ? (__bridge UILabel *)*p : nil;
            if ([sub isKindOfClass:UILabel.class] && sub.hidden != vo) sub.hidden = vo;
            break;
        }
    }) ? 1 : 0;
}

// Chat header menu (tap the chat name): "Viber Out Call" is one row of the options
// table. The row is taken out of the table's data, so the menu closes up around it:
// every row index Viber sees is mapped past the hidden row.
static const void *kOptionsHiddenKey = &kOptionsHiddenKey;   // on the table: NSIndexSet per section 0

static BOOL isViberOutOption(UITableViewCell *c) {
    if (![c isKindOfClass:UITableViewCell.class]) return NO;
    NSMutableString *img = [NSMutableString string];
    collectImages(c.contentView, img, 0);
    if (has(img, @"moreScreenVOIcon")) return YES;
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    collectLabels(c.contentView, labels, 0);
    for (NSString *t in labels) if ([t hasPrefix:@"Viber Out"]) return YES;
    return NO;
}

static NSIndexSet *optionsHidden(UITableView *tv) {
    NSIndexSet *s = objc_getAssociatedObject(tv, kOptionsHiddenKey);
    return [s isKindOfClass:NSIndexSet.class] ? s : nil;
}

// Visible row -> Viber's row (section 0 only; the menu has one section).
static NSIndexPath *optionsSource(UITableView *tv, NSIndexPath *ip) {
    NSIndexSet *hidden = optionsHidden(tv);
    if (!hidden.count || ip.section != 0) return ip;
    NSInteger row = -1, seen = -1;
    while (seen < ip.row) { row++; if (![hidden containsIndex:row]) seen++; }
    return [NSIndexPath indexPathForRow:row inSection:0];
}

static int hideOptionsMenuViberOut(void) {
    Class c = Cls(@"ViberAlertBanners.VIBConversationOptionsBanner");
    if (!c) return 0;
    int n = 0;
    SEL cs = @selector(tableView:cellForRowAtIndexPath:);
    id (*origCell)(id, SEL, id, id) = (void *)Orig(c, cs);
    SEL ns = @selector(tableView:numberOfRowsInSection:);
    NSInteger (*origCount)(id, SEL, id, NSInteger) = (void *)Orig(c, ns);
    if (!origCell || !origCount) { ULOG(@"hide viber out: options menu data source missing"); return 0; }
    n += UReplace(c, ns, NO, ^NSInteger(id me, UITableView *tv, NSInteger section) {
        NSInteger total = origCount(me, ns, tv, section);
        if (section != 0) return total;
        // Viber builds each cell from its option, so the cells say which row is Viber Out.
        NSMutableIndexSet *hidden = [NSMutableIndexSet indexSet];
        for (NSInteger i = 0; i < total && i < 32; i++)
            if (isViberOutOption(origCell(me, cs, tv, [NSIndexPath indexPathForRow:i inSection:0]))) [hidden addIndex:i];
        if (hidden.count >= (NSUInteger)total) [hidden removeAllIndexes];
        objc_setAssociatedObject(tv, kOptionsHiddenKey, hidden, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (hidden.count && [me isKindOfClass:UIView.class]) [(UIView *)me setNeedsLayout];
        return total - (NSInteger)hidden.count;
    }) ? 1 : 0;
    n += UReplace(c, cs, NO, ^id(id me, UITableView *tv, NSIndexPath *ip) {
        return origCell(me, cs, tv, optionsSource(tv, ip));
    }) ? 1 : 0;
    // Row selection and sizing, where Viber implements them.
    SEL ds = @selector(tableView:didSelectRowAtIndexPath:);
    void (*origSel)(id, SEL, id, id) = (void *)Orig(c, ds);
    if (origSel) n += UReplace(c, ds, NO, ^(id me, UITableView *tv, NSIndexPath *ip) {
        origSel(me, ds, tv, optionsSource(tv, ip));
    }) ? 1 : 0;
    SEL hs = @selector(tableView:heightForRowAtIndexPath:);
    CGFloat (*origH)(id, SEL, id, id) = (void *)Orig(c, hs);
    if (origH) n += UReplace(c, hs, NO, ^CGFloat(id me, UITableView *tv, NSIndexPath *ip) {
        return origH(me, hs, tv, optionsSource(tv, ip));
    }) ? 1 : 0;
    SEL ws = @selector(tableView:willDisplayCell:forRowAtIndexPath:);
    void (*origW)(id, SEL, id, id, id) = (void *)Orig(c, ws);
    if (origW) n += UReplace(c, ws, NO, ^(id me, UITableView *tv, id cell, NSIndexPath *ip) {
        origW(me, ws, tv, cell, optionsSource(tv, ip));
    }) ? 1 : 0;
    // Viber sizes the menu for every option, so it is shortened by the hidden rows.
    SEL ls = @selector(layoutSubviews);
    void (*origLayout)(id, SEL) = (void *)Orig(c, ls);
    if (origLayout) n += UReplace(c, ls, NO, ^(UIView *me) {
        void **p = ivarPtr(me, "$__lazy_storage_$_tableView");
        UITableView *tv = p ? (__bridge UITableView *)*p : nil;
        NSUInteger hidden = [tv isKindOfClass:UITableView.class] ? optionsHidden(tv).count : 0;
        origLayout(me, ls);
        if (!hidden) return;
        CGFloat rowH = tv.rowHeight > 0 ? tv.rowHeight : 56;
        CGFloat cut = hidden * rowH;
        // The banner is the menu panel; the table and its backgrounds follow its height,
        // which comes from a constraint. Lower that one (setting the banner's frame here
        // would start a layout loop). A constant still at the value we set was already
        // lowered.
        static const void *kCutConstant = &kCutConstant;
        NSMutableArray<NSLayoutConstraint *> *ks = [NSMutableArray arrayWithArray:me.constraints];
        if (me.superview) [ks addObjectsFromArray:me.superview.constraints];
        for (NSLayoutConstraint *k in ks) {
            if (!k.active || k.secondItem || k.firstItem != me || k.firstAttribute != NSLayoutAttributeHeight) continue;
            NSNumber *set = objc_getAssociatedObject(k, kCutConstant);
            if (set && fabs(set.doubleValue - k.constant) < 0.5) break;
            if (k.constant > cut + rowH) {
                k.constant -= cut;
                objc_setAssociatedObject(k, kCutConstant, @(k.constant), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            break;
        }
    }) ? 1 : 0;
    return n;
}

static void hideViberOut(void) {
    Class s = Cls(@"Viber.ChatsListModuleSettingsImpl");
    int n = Force(s, @[@"viberOutFreeCampaignShouldShowChatItem"], NO);
    n += ObserveNo(s, @"observeViberOutFreeCampaignShouldShowChatItem:");
    n += UHideViews(@"ViberKeypad.KeypadViberOutPromoView", NO);
    n += UHideViews(@"ViberCalltacts.ContactsViberOutBannerCell", NO);
    // Contacts screen (VIBContactsTVC): the "Viber Out Credit / Buy Credit" header is
    // the Invite Friends header with a Viber Out block added. The screen always gets
    // the plain Invite Friends header and its height instead.
    Class tvc = Cls(@"VIBContactsTVC");
    n += Force(tvc, @[@"displaysVOheader", @"isContactsSearchViberOutHeaderViewSupported"], NO);
    SEL setVO = NSSelectorFromString(@"setDisplaysVOheader:");
    void (*origSetVO)(id, SEL, BOOL) = (void *)Orig(tvc, setVO);
    n += UReplace(tvc, setVO, NO, ^(id me, BOOL on) { origSetVO(me, setVO, NO); }) ? 1 : 0;
    SEL plain = NSSelectorFromString(@"createInviteFriendView");
    n += UReplace(tvc, NSSelectorFromString(@"createInviteFriendViewWithViberOut"), NO, ^id(id me) {
        return ((id (*)(id, SEL))objc_msgSend)(me, plain);
    }) ? 1 : 0;
    Class invite = Cls(@"VIBInviteFriendCell");
    n += UReplace(Cls(@"VIBContactsVOHeader"), @selector(height), YES, ^double(Class me) {
        return ((double (*)(id, SEL))objc_msgSend)(invite, @selector(height));
    }) ? 1 : 0;
    n += hideViberOutCallButtons();
    n += hideOptionsMenuViberOut();
    ULOG(@"hide viber out hooked (%d)", n);
}

static void hideViberPlus(void) {
    int n = NeverShow(Cls(@"ViberPlusOffer.PremiumOfferStartScreenPresentationManagerImpl"));
    n += UHideViews(@"ViberPlusOffer.PremiumStickerMarketPromoBannerView", NO);
    ULOG(@"hide viber plus hooked (%d)", n);
}

static void hideEsim(void) {
    int n = Force(Cls(@"ViberEsim.EsimAvailabilityCheckerImpl"),
                  @[@"isEsimFeatureAvailable", @"needToShowFTUEMoreScreen"], NO);
    ULOG(@"hide esim hooked (%d)", n);
}

#pragma mark - Call and camera buttons

// Instance method with the expected type encoding, or NULL (logged).
static Method Typed(Class c, NSString *sel, const char *types) {
    Method m = c ? class_getInstanceMethod(c, NSSelectorFromString(sel)) : NULL;
    if (!m) { if (c) ULOG(@"missing %@ -%@", NSStringFromClass(c), sel); return NULL; }
    const char *have = method_getTypeEncoding(m);
    if (!have || strcmp(have, types) != 0) {
        ULOG(@"missing %@ -%@ (signature changed)", NSStringFromClass(c), sel);
        return NULL;
    }
    return m;
}

static const void *kBarHideKey = &kBarHideKey;            // on bar button items: kept hidden
static const void *kCameraOptionKey = &kCameraOptionKey;  // on input bar options: the camera
static Class gChatScreen, gCameraBarView;
static BOOL gHideCalls, gHideCamera;

// The chat screen's call actions: voice, video, group call, Viber Out.
static BOOL isCallAction(NSString *a) {
    return [a isEqual:@"callButtonDidTouch:"] || [a isEqual:@"videoCallButtonDidTouch:"] ||
           [a isEqual:@"confCallButtonDidTouch:"] || [a isEqual:@"viberOutCallButtonDidTouch:"];
}

// A button that sends one of those actions to a chat screen.
static BOOL controlCalls(id v) {
    if (!gChatScreen || ![v isKindOfClass:UIControl.class]) return NO;
    UIControl *c = v;
    for (id t in c.allTargets) {
        if (![t isKindOfClass:gChatScreen]) continue;
        for (NSString *a in [c actionsForTarget:t forControlEvent:UIControlEventTouchUpInside])
            if (isCallAction(a)) return YES;
    }
    return NO;
}

// Chat header call items are VIBBarButtonItemWithButton: a custom button with the action.
static BOOL isCallItem(id it) {
    if (!gChatScreen || ![it isKindOfClass:UIBarButtonItem.class]) return NO;
    UIBarButtonItem *b = it;
    if (b.action && isCallAction(NSStringFromSelector(b.action)) && [b.target isKindOfClass:gChatScreen]) return YES;
    if (controlCalls(b.customView)) return YES;
    Ivar iv = class_getInstanceVariable(object_getClass(b), "_vibCustomButton");
    return iv && controlCalls(object_getIvar(b, iv));
}

static BOOL hasCameraView(UIView *v, int depth) {
    if (!v || !gCameraBarView || depth > 2) return NO;
    if ([v isKindOfClass:gCameraBarView]) return YES;
    for (UIView *s in v.subviews) if (hasCameraView(s, depth + 1)) return YES;
    return NO;
}

static BOOL hideBarItem(id it) {
    if (![it isKindOfClass:UIBarButtonItem.class]) return NO;
    return (gHideCalls && isCallItem(it)) || (gHideCamera && hasCameraView(((UIBarButtonItem *)it).customView, 0));
}

// Hidden bar button items (iOS 16) take no space, so the bar closes up around them. The
// items stay in Viber's arrays, so nothing that indexes them can go out of range.
static void markBarItems(id items) {
    NSArray *list = [items isKindOfClass:NSArray.class] ? items : (items ? @[items] : @[]);
    for (id it in list) {
        if (objc_getAssociatedObject(it, kBarHideKey) || !hideBarItem(it)) continue;
        objc_setAssociatedObject(it, kBarHideKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((UIBarButtonItem *)it).hidden = YES;
    }
}

// Every way a bar button item reaches a navigation bar, shared by both features.
static int hookBarItems(void) {
    static int n;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class c = UINavigationItem.class;
        for (NSString *name in @[@"setLeftBarButtonItems:", @"setRightBarButtonItems:",
                                 @"setLeftBarButtonItem:", @"setRightBarButtonItem:"]) {
            SEL s = NSSelectorFromString(name);
            void (*orig)(id, SEL, id) = (void *)Orig(c, s);
            if (orig && UReplace(c, s, NO, ^(id me, id items) { markBarItems(items); orig(me, s, items); })) n++;
        }
        for (NSString *name in @[@"setLeftBarButtonItems:animated:", @"setRightBarButtonItems:animated:",
                                 @"setLeftBarButtonItem:animated:", @"setRightBarButtonItem:animated:"]) {
            SEL s = NSSelectorFromString(name);
            void (*orig)(id, SEL, id, BOOL) = (void *)Orig(c, s);
            if (orig && UReplace(c, s, NO, ^(id me, id items, BOOL a) { markBarItems(items); orig(me, s, items, a); })) n++;
        }
        // Keep marked items hidden if anything tries to show them again.
        SEL sh = @selector(setHidden:);
        void (*origHidden)(id, SEL, BOOL) = (void *)Orig(UIBarButtonItem.class, sh);
        if (origHidden && UReplace(UIBarButtonItem.class, sh, NO, ^(id it, BOOL h) {
            origHidden(it, sh, h || objc_getAssociatedObject(it, kBarHideKey) != nil);
        })) n++;
    });
    return n;
}

// Voice, video and group call buttons in the chat header. Every header update goes
// through -setConversationRightBarButtonItems:animated:, which also sizes the title from
// the items it gets, so the call items are taken out there. Call items that reach a
// navigation item any other way are hidden by the bar item hooks.
static void hideCallButtons(void) {
    gChatScreen = Cls(@"VIBConversationDetailVC");
    if (!gChatScreen) return;
    gHideCalls = YES;
    int n = 0;
    Method m = Typed(gChatScreen, @"setConversationRightBarButtonItems:animated:", "v28@0:8@16B24");
    if (m) {
        SEL s = method_getName(m);
        void (*orig)(id, SEL, id, BOOL) = (void *)method_getImplementation(m);
        n += UReplace(gChatScreen, s, NO, ^(id me, id items, BOOL animated) {
            id keep = items;
            if ([items isKindOfClass:NSArray.class]) {
                NSIndexSet *drop = [items indexesOfObjectsPassingTest:^BOOL(id it, NSUInteger i, BOOL *stop) {
                    return isCallItem(it);
                }];
                if (drop.count) {
                    NSMutableArray *k = [items mutableCopy];
                    [k removeObjectsAtIndexes:drop];
                    keep = [k copy];
                }
            }
            orig(me, s, keep, animated);
        }) ? 1 : 0;
    }
    // The group call tip points at the group call button, which is no longer there.
    Method tip = Typed(gChatScreen, @"showGroupCallsDiscoverabilityTooltipIfNecessary", "v16@0:8");
    if (tip) n += UReplace(gChatScreen, method_getName(tip), NO, ^(id me) {}) ? 1 : 0;
    int bar = hookBarItems();
    ULOG(@"hide call buttons hooked (%d of 2, %d bar)", n, bar);
}

// Chats screen camera (a bar item holding ViberCamera.CameraBarItemViewImpl) and the
// camera button in the chat input bar (the "take photo" option among the input field's
// main options; both input field designs build their buttons from -mainOptions).
static void hideCameraButton(void) {
    gHideCamera = YES;
    int n = 0;
    gCameraBarView = Cls(@"ViberCamera.CameraBarItemViewImpl");
    // Should its bar item ever be missed, the view itself still stays hidden and sizeless.
    if (gCameraBarView) n += UHideViews(@"ViberCamera.CameraBarItemViewImpl", NO);
    n += Force(Cls(@"ViberChatsList.CameraTooltipModelImpl"), @[@"canPresentTooltip"], NO);

    Class ds = Cls(@"VIBMessageInputFieldDataSource");
    Method open = Typed(ds, @"openCameraOption", "@16@0:8");
    Method main = Typed(ds, @"mainOptions", "@16@0:8");
    if (open && main) {
        SEL os = method_getName(open), ms = method_getName(main);
        id (*origOpen)(id, SEL) = (void *)method_getImplementation(open);
        id (*origMain)(id, SEL) = (void *)method_getImplementation(main);
        n += UReplace(ds, os, NO, ^id(id me) {
            id option = origOpen(me, os);
            if (option) objc_setAssociatedObject(option, kCameraOptionKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return option;
        }) ? 1 : 0;
        n += UReplace(ds, ms, NO, ^id(id me) {
            id options = origMain(me, ms);
            if (![options isKindOfClass:NSArray.class]) return options;
            NSIndexSet *drop = [options indexesOfObjectsPassingTest:^BOOL(id o, NSUInteger i, BOOL *stop) {
                return objc_getAssociatedObject(o, kCameraOptionKey) != nil;
            }];
            if (!drop.count) return options;
            NSMutableArray *k = [options mutableCopy];
            [k removeObjectsAtIndexes:drop];
            return [k copy];
        }) ? 1 : 0;
    }
    Class square = Cls(@"SquareDesignInputFieldView");
    Method tip = Typed(square, @"showCameraTooltipFromView:addToView:", "v32@0:8@16@24");
    if (tip) n += UReplace(square, method_getName(tip), NO, ^(id me, id from, id to) {}) ? 1 : 0;
    int bar = hookBarItems();
    ULOG(@"hide camera button hooked (%d of 5, %d bar)", n, bar);
}

// First-use tips: Viber asks each of these before showing a tip banner or tooltip (the
// My Notes reminder and hide-completed banners, swipe to reply, polls, Viber Pay and
// disappearing messages in the chat bar, the AI hint, group call discovery, the silence
// unknown callers banner). Every answer is no, and "NEW" badges are hidden. Spam and
// safety warnings are not tips and are left alone.
static void hideTips(void) {
    int n = 0;
    NSArray<NSString *> *notes = @[@"shouldShowNotesRemindersBannerFor:", @"shouldShowHideCompletedNotesBanner:"];
    n += Force(Cls(@"VIBConversationDetailLegacyDataController"), notes, NO);
    n += Force(Cls(@"Viber.MyNotesManagerImpl"), notes, NO);
    n += Force(Cls(@"VIBConversationDetailVC"), @[@"shouldShowSwipeToReplyBanner", @"canShowPinPollTooltipFor:"], NO);
    n += Force(Cls(@"Viber.InputFieldSettingsImpl"), @[@"shouldShowPollTooltip"], NO);
    n += Force(Cls(@"Viber.PinPollTooltipModelSettingsImpl"), @[@"shouldShowPinPollTooltip"], NO);
    n += Force(Cls(@"Viber.ConversationDetailsVCSettingsImpl"), @[@"shouldShowPinPollTooltip"], NO);
    n += Force(Cls(@"ViberInputField.MessageInputFieldDataSourceOptions"),
               @[@"shouldShowDisappearingMessagesTooltip", @"shouldShowViberPayTooltip"], NO);
    n += Force(Cls(@"ViberInputField.MessageInputFieldSibling"), @[@"shouldShowAIHint"], NO);
    n += Force(Cls(@"SquareDesignInputFieldView"), @[@"shouldShowSendLargeFileTooltip"], NO);
    n += Force(Cls(@"Viber.GroupCallsDiscoverabilityHelperDefault"),
               @[@"canShowDiscoverabilityTooltipFor:membersCount:", @"canShowDiscoverabilityTooltipForOutgoingCallScreen"], NO);
    n += Force(Cls(@"ViberCalls.SilenceOOABCallsFTUEManagerImpl"), @[@"shouldShowFTUEBanner"], NO);
    // "NEW" after a row title (More, chat info): a last word in its own color, in the
    // title's attributed text. Only that word goes; any other text is left as it is.
    Method sat = class_getInstanceMethod(UILabel.class, @selector(setAttributedText:));
    void (*oSAT)(id, SEL, NSAttributedString *) = (void *)method_getImplementation(sat);
    method_setImplementation(sat, imp_implementationWithBlock(^(UILabel *l, NSAttributedString *t) {
        NSString *str = t.string;
        if (str.length > 4 && [str hasSuffix:@" NEW"]) {
            NSUInteger at = str.length - 3;
            id badgeColor = [t attribute:NSForegroundColorAttributeName atIndex:at effectiveRange:NULL];
            id titleColor = [t attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
            if (badgeColor && ![badgeColor isEqual:titleColor]) t = [t attributedSubstringFromRange:NSMakeRange(0, at - 1)];
        }
        oSAT(l, @selector(setAttributedText:), t);
    }));
    n++;
    ULOG(@"hide tips hooked (%d of 17)", n);
}

// "Profile info / Enter your details": Viber's launch sequence asks this manager
// whether to show it. It is never shown; profile data is not touched.
static void skipProfilePrompt(void) {
    int n = NeverShow(Cls(@"Viber.UserDetailsPresentationManager"));
    n += Force(Cls(@"Viber.UserDetailsPresentationManagerSettingsImpl"), @[@"isAddDetailsScreenShown"], YES);
    ULOG(@"skip profile prompt hooked (%d)", n);
}

void UInstallHide(void) {
    if (UPref(@"hide.chatgpt")) hideChatGPT();
    if (UPref(@"hide.dating")) hideDating();
    if (UPref(@"hide.out")) hideViberOut();
    if (UPref(@"hide.plus")) hideViberPlus();
    if (UPref(@"hide.esim")) hideEsim();
    if (UPref(@"skipprofile")) skipProfilePrompt();
    if (UPref(@"tips")) hideTips();
    if (UPref(@"hide.callbuttons")) hideCallButtons();
    if (UPref(@"hide.camerabutton")) hideCameraButton();

    BOOL more = UPref(@"ads") || UPref(@"promos") || UPref(@"hide.chatgpt") || UPref(@"hide.dating") ||
                UPref(@"hide.out") || UPref(@"hide.plus") || UPref(@"hide.esim") || UPref(@"hide.business");
    if (more) {
        gMoreController = Cls(@"Viber.MoreScreenViewController");
        ULOG(@"more rows hooked (%d)", hideRows(UTableMore, @"Viber.MoreScreenTableViewDataSource",
                                                @"Viber.MoreScreenViewController", YES));
    }
    if (UPref(@"hide.plus") || UPref(@"hide.dating") || UPref(@"hide.chatgpt"))
        ULOG(@"settings rows hooked (%d)", hideRows(UTableSettings, @"Viber.SettingsRootVC", @"Viber.SettingsRootVC", YES));
    if (UPref(@"promos") || UPref(@"hide.chatgpt"))
        ULOG(@"braze banners hooked (%d)", hookBrazeBanners());
    if (UPref(@"promos") || UPref(@"hide.dating"))
        ULOG(@"braze in-app hooked (%d)", hookBrazeInApp());
    if (UPref(@"hide.dating"))
        ULOG(@"dating promos hooked (%d)", hookDatingPromos());
    if (UPref(@"hide.chatgpt") || UPref(@"hide.out"))
        ULOG(@"chats rows hooked (%d)", hideRows(UTableChats, @"ViberChatsList.ChatsListViewController",
                                                 @"ViberChatsList.ChatsListViewController", NO));
    if (UPref(@"hide.out") || UPref(@"ads")) {
        int n = hideRows(UTableCalls, @"ViberCalltacts.CallsTabContactsViewController",
                         @"ViberCalltacts.CallsTabContactsViewController", YES);
        n += hideRows(UTableCalls, @"ViberCalltacts.ContactsViewController",
                      @"ViberCalltacts.ContactsViewController", YES);
        n += hookCallsSticky();
        ULOG(@"calls rows hooked (%d)", n);
    }
}

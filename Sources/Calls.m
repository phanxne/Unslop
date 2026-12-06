// SPDX-License-Identifier: GPL-3.0-or-later
// Native calls: the Calls tab as the Phone app's recents, drawn by CallsUI.swift.
//
// Viber's Calls controller stays with both of its lists. Unslop shows Viber's Recent list
// first, covers it with a stock list of the same calls and forwards every action: a row (or
// its info button) runs Viber's own row tap, which opens the call's details; Delete runs
// Viber's own swipe action; the keypad and contacts buttons run Viber's own. Nothing here
// starts a call.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static id ivarOf(id obj, const char *name) {
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    return iv ? object_getIvar(obj, iv) : nil;
}

UIViewController *UCallsRecentsController(UIViewController *calls) {
    id r = ivarOf(calls, "recentsVC");
    if ([r isKindOfClass:UIViewController.class]) return r;
    for (UIViewController *c in calls.childViewControllers)
        if ([NSStringFromClass(c.class) containsString:@"RecentsViewController"]) return c;
    return nil;
}

static UISegmentedControl *segmentOf(UIViewController *calls) {
    id s = ivarOf(calls, "$__lazy_storage_$_segmentedControl");
    if ([s isKindOfClass:UISegmentedControl.class]) return s;
    // Else the one above the lists (the contacts list has its own, inside its table).
    if (!calls.isViewLoaded) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:calls.view];
    for (NSUInteger i = 0; i < q.count && i < 400; i++) {
        if ([q[i] isKindOfClass:UISegmentedControl.class]) return (UISegmentedControl *)q[i];
        if (![q[i] isKindOfClass:UITableView.class]) [q addObjectsFromArray:q[i].subviews];
    }
    return nil;
}

static UITableView *tableIn(UIViewController *vc) {
    if (!vc.isViewLoaded) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:vc.view];
    for (NSUInteger i = 0; i < q.count && i < 200; i++) {
        if ([q[i] isKindOfClass:UITableView.class]) return (UITableView *)q[i];
        [q addObjectsFromArray:q[i].subviews];
    }
    return nil;
}

static NSInteger recentsIndex(UISegmentedControl *seg) { return seg.numberOfSegments > 1 ? 1 : 0; }

// Viber keeps both lists loaded; its segmented control says which one shows.
BOOL UCallsShowingRecents(UIViewController *calls) {
    UISegmentedControl *seg = segmentOf(calls);
    return seg && seg.selectedSegmentIndex == recentsIndex(seg);
}

static void selectSegment(UIViewController *calls, NSInteger i) {
    UISegmentedControl *seg = segmentOf(calls);
    SEL changed = NSSelectorFromString(@"segmentedControlValueChanged:");
    if (!seg || i >= seg.numberOfSegments || ![calls respondsToSelector:changed]) return;
    seg.selectedSegmentIndex = i;
    ((void (*)(id, SEL, id))objc_msgSend)(calls, changed, seg);
}

static BOOL gWantsContacts;

void UCallsShowContacts(UIViewController *calls) {
    gWantsContacts = YES;
    UISegmentedControl *seg = segmentOf(calls);
    if (seg) selectSegment(calls, recentsIndex(seg) == 1 ? 0 : 1);
}

void UCallsKeypad(UIViewController *calls) {
    SEL s = NSSelectorFromString(@"onKeypad");
    if ([calls respondsToSelector:s]) ((void (*)(id, SEL))objc_msgSend)(calls, s);
}

void UCallsOpen(UIViewController *calls, NSInteger section, NSInteger row) {
    UIViewController *r = UCallsRecentsController(calls);
    UITableView *tv = tableIn(r);
    if (!tv || ![tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) return;
    [tv.delegate tableView:tv didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
}

// The picture Viber shows for a row, drawn from its own avatar view (Viber draws avatars
// in layers, not always in an image view). Only rows Viber has on screen have one.
UIImage *UCallsAvatar(UIViewController *calls, NSInteger section, NSInteger row) {
    UITableView *tv = tableIn(UCallsRecentsController(calls));
    UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
    if (!cell) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:cell.contentView];
    UIView *avatar = nil;
    for (NSUInteger i = 0; i < q.count && i < 300; i++) {
        if ([NSStringFromClass(q[i].class) containsString:@"AvatarView"]) { avatar = q[i]; break; }
        [q addObjectsFromArray:q[i].subviews];
    }
    if (!avatar || avatar.bounds.size.width < 8) return nil;
    return [[[UIGraphicsImageRenderer alloc] initWithBounds:avatar.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [avatar.layer renderInContext:c.CGContext];
    }];
}

static UIContextualAction *deleteAction(UIViewController *calls, NSInteger section, NSInteger row, UITableView **table) {
    UIViewController *r = UCallsRecentsController(calls);
    UITableView *tv = tableIn(r);
    SEL s = @selector(tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:);
    if (!tv || ![tv.delegate respondsToSelector:s]) return nil;
    UISwipeActionsConfiguration *cfg = [tv.delegate tableView:tv trailingSwipeActionsConfigurationForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
    if (table) *table = tv;
    for (UIContextualAction *a in cfg.actions) if (a.style == UIContextualActionStyleDestructive) return a;
    return cfg.actions.count == 1 ? cfg.actions.firstObject : nil;
}

BOOL UCallsCanDelete(UIViewController *calls, NSInteger section, NSInteger row) {
    return deleteAction(calls, section, row, NULL) != nil;
}

void UCallsDelete(UIViewController *calls, NSInteger section, NSInteger row) {
    UITableView *tv = nil;
    UIContextualAction *a = deleteAction(calls, section, row, &tv);
    if (a.handler) a.handler(a, tv, ^(BOOL done) {});
}

#pragma mark - hosting

static __weak UIViewController *gCalls;

UIViewController *UCallsCard(UIViewController *calls);   // CallsUI.swift

static const void *kCardKey = &kCardKey;

static void syncCard(UIViewController *calls) {
    UIViewController *card = objc_getAssociatedObject(calls, kCardKey);
    if (!card) return;
    UWatchTable(tableIn(UCallsRecentsController(calls)), calls);
    if (calls.view.subviews.lastObject != card.view) [calls.view bringSubviewToFront:card.view];
    ((void (*)(id, SEL))objc_msgSend)(card, NSSelectorFromString(@"unslopSync"));
}

static void addCard(UIViewController *calls) {
    gCalls = calls;
    if (objc_getAssociatedObject(calls, kCardKey)) return;
    UIViewController *card = UCallsCard(calls);
    if (!card) return;
    objc_setAssociatedObject(calls, kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [calls addChildViewController:card];
    card.view.frame = calls.view.bounds;
    card.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [calls.view addSubview:card.view];
    [card didMoveToParentViewController:calls];
}

// Runs `then` after Viber's own method. `object` says the one argument is an object, not a BOOL.
static void after(Class c, NSString *name, BOOL object, void (^then)(UIViewController *)) {
    SEL s = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(c, s);
    if (!m) return;
    const char *types = method_getTypeEncoding(m);
    IMP o = method_getImplementation(m);
    IMP imp;
    if (![name hasSuffix:@":"]) imp = imp_implementationWithBlock(^(UIViewController *vc) { ((void (*)(id, SEL))o)(vc, s); then(vc); });
    else if (object) imp = imp_implementationWithBlock(^(UIViewController *vc, id a) { ((void (*)(id, SEL, id))o)(vc, s, a); then(vc); });
    else imp = imp_implementationWithBlock(^(UIViewController *vc, BOOL a) { ((void (*)(id, SEL, BOOL))o)(vc, s, a); then(vc); });
    if (!class_addMethod(c, s, imp, types)) method_setImplementation(m, imp);
}

void UInstallCalls(void) {
    if (!UPref(@"theme.calls")) return;
    Class c = NSClassFromString(@"ViberCalltacts.CallsTabViewController");
    if (!c) { ULOG(@"calls: controller missing"); return; }
    after(c, @"viewWillAppear:", NO, ^(UIViewController *vc) {
        addCard(vc);
        syncCard(vc);
    });
    // The Phone app opens on its recents; Viber opens on contacts.
    after(c, @"viewDidAppear:", NO, ^(UIViewController *vc) {
        UISegmentedControl *seg = segmentOf(vc);
        if (seg && !gWantsContacts && !UCallsShowingRecents(vc)) selectSegment(vc, recentsIndex(seg));
        UDevLog([NSString stringWithFormat:@"calls: appear seg=%@ n=%ld recents=%d", seg ? @"yes" : @"no", (long)seg.numberOfSegments, UCallsShowingRecents(vc)]);
        syncCard(vc);
    });
    after(c, @"viewDidLayoutSubviews", NO, ^(UIViewController *vc) { syncCard(vc); });
    after(c, @"segmentedControlValueChanged:", YES, ^(UIViewController *vc) {
        if (UCallsShowingRecents(vc)) gWantsContacts = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ syncCard(vc); });
    });
    ULOG(@"calls: Phone recents on");
}

void UCallsDev(NSString *cmd) {
    UIViewController *calls = gCalls;
    UIViewController *card = calls ? objc_getAssociatedObject(calls, kCardKey) : nil;
    if (!card) { UDevLog(@"calls dev: no card"); return; }
    if ([cmd isEqual:@"contacts"]) UCallsShowContacts(calls);
    else if ([cmd isEqual:@"recents"]) { UISegmentedControl *seg = segmentOf(calls); if (seg) selectSegment(calls, recentsIndex(seg)); }
    else if ([cmd hasPrefix:@"filter="]) ((void (*)(id, SEL, id))objc_msgSend)(card, NSSelectorFromString(@"unslopFilter:"), [cmd substringFromIndex:7]);
    UDevLog([NSString stringWithFormat:@"calls dev: %@ recents=%d", cmd, UCallsShowingRecents(calls)]);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat Info: Viber's chat info screen as a Contacts card, drawn by SwiftUI
// (ChatInfoUI.swift).
//
// Viber's controller stays: it keeps its table, view model and router, and Unslop reads the
// rows it would show through its own table data source and forwards every tap to it. So
// every action (mute, block, media, delete) runs Viber's own code.
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import "Unslop.h"

#pragma mark - reading Viber's rows

static void collect(UIView *v, NSMutableArray<UIView *> *out, int depth) {
    if (depth > 12 || (depth > 0 && (v.hidden || v.alpha < 0.01))) return;   // the root may be one Unslop hid
    [out addObject:v];
    for (UIView *s in v.subviews) collect(s, out, depth + 1);
}

static NSString *hexOf(UIColor *c) {
    CGFloat r, g, b, a;
    UIColor *l = [c resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    if (![l getRed:&r green:&g blue:&b alpha:&a]) return @"?";
    return [NSString stringWithFormat:@"%02X%02X%02X", (int)(r * 255), (int)(g * 255), (int)(b * 255)];
}

// One row as plain values: its labels top to bottom, icons, switch and accessory.
NSDictionary *UChatInfoRowOf(UITableViewCell *cell) {
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(cell.contentView, all, 0);
    NSMutableArray *texts = [NSMutableArray array], *icons = [NSMutableArray array], *pictures = [NSMutableArray array];
    NSMutableDictionary *row = [NSMutableDictionary dictionary];
    row[@"class"] = NSStringFromClass(cell.class);
    for (UIView *v in all) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) {
            UILabel *l = (UILabel *)v;
            [texts addObject:@{@"text": l.text, @"color": hexOf(l.textColor), @"y": @([l convertPoint:CGPointZero toView:cell].y),
                               @"x": @([l convertPoint:CGPointZero toView:cell].x), @"size": @(l.font.pointSize)}];
        } else if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image) {
            UIImage *img = ((UIImageView *)v).image;
            NSString *n = UImageSourceName(img);
            [icons addObject:n ?: [NSString stringWithFormat:@"img%.0fx%.0f", v.bounds.size.width, v.bounds.size.height]];
            // Pictures (avatars, media thumbnails) as opposed to Viber's icons.
            if (!n && !img.isSymbolImage && v.bounds.size.width >= 24 && v.bounds.size.height >= 24) [pictures addObject:img];
        } else if ([v isKindOfClass:UISwitch.class]) {
            row[@"switch"] = @(((UISwitch *)v).isOn);
        } else if ([v isKindOfClass:UIButton.class]) {
            UIButton *b = (UIButton *)v;
            NSString *t = b.currentTitle ?: b.configuration.title;
            if (t.length) [texts addObject:@{@"text": t, @"color": hexOf(b.tintColor), @"y": @([b convertPoint:CGPointZero toView:cell].y),
                                             @"x": @([b convertPoint:CGPointZero toView:cell].x), @"size": @0, @"button": @YES}];
        }
    }
    [texts sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r = [a[@"y"] compare:b[@"y"]];
        return r != NSOrderedSame ? r : [a[@"x"] compare:b[@"x"]];
    }];
    row[@"texts"] = texts;
    row[@"icons"] = icons;
    row[@"pictures"] = pictures;
    row[@"accessory"] = @(cell.accessoryType);
    row[@"height"] = @(cell.bounds.size.height);
    return row;
}

static UITableView *tableOf(UIViewController *vc) {
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:vc.view];
    for (NSUInteger i = 0; i < q.count && i < 200; i++) {
        if ([q[i] isKindOfClass:UITableView.class]) return (UITableView *)q[i];
        [q addObjectsFromArray:q[i].subviews];
    }
    return nil;
}

// Every row of the screen, by asking the controller as the table would.
NSArray<NSArray<NSDictionary *> *> *UChatInfoSections(UIViewController *vc) {
    UITableView *tv = tableOf(vc);
    id<UITableViewDataSource> ds = tv.dataSource ?: (id)vc;
    id<UITableViewDelegate> dl = tv.delegate ?: (id)vc;
    if (!tv || ![ds respondsToSelector:@selector(tableView:cellForRowAtIndexPath:)]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    NSInteger ns = [ds respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [ds numberOfSectionsInTableView:tv] : 1;
    for (NSInteger s = 0; s < ns; s++) {
        NSMutableArray *rows = [NSMutableArray array];
        NSInteger nr = [ds tableView:tv numberOfRowsInSection:s];
        for (NSInteger r = 0; r < nr; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            // The table's own cell when it has one (its pictures are loaded), else a fresh one.
            UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
            BOOL own = cell != nil;
            if (!cell) {
                @try { cell = [ds tableView:tv cellForRowAtIndexPath:ip]; } @catch (NSException *e) { cell = nil; }
            }
            if (!cell) continue;
            CGFloat h = [dl respondsToSelector:@selector(tableView:heightForRowAtIndexPath:)]
                ? [dl tableView:tv heightForRowAtIndexPath:ip] : (own ? cell.bounds.size.height : 44);
            if (!own) {
                cell.frame = CGRectMake(0, 0, tv.bounds.size.width, MAX(h, 1));
                [cell layoutIfNeeded];
            }
            NSMutableDictionary *row = [UChatInfoRowOf(cell) mutableCopy];
            row[@"section"] = @(s);
            row[@"row"] = @(r);
            row[@"height"] = @(h);
            [rows addObject:row];
        }
        UIView *header = [dl respondsToSelector:@selector(tableView:viewForHeaderInSection:)]
            ? [dl tableView:tv viewForHeaderInSection:s] : nil;
        NSString *title = [ds respondsToSelector:@selector(tableView:titleForHeaderInSection:)]
            ? [ds tableView:tv titleForHeaderInSection:s] : nil;
        if (header && !title) {
            NSMutableArray<UIView *> *all = [NSMutableArray array];
            collect(header, all, 0);
            for (UIView *v in all) if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) { title = ((UILabel *)v).text; break; }
        }
        [out addObject:@{@"title": title ?: @"", @"rows": rows}];
    }
    return out;
}

#pragma mark - for ChatInfoUI.swift

static NSIndexPath *pathOf(NSInteger s, NSInteger r) { return [NSIndexPath indexPathForRow:r inSection:s]; }

// A row tapped in the card: the controller is told as if its table row was tapped.
void UChatInfoSelect(UIViewController *vc, NSInteger s, NSInteger r) {
    UITableView *tv = tableOf(vc);
    if (!tv) return;
    NSIndexPath *ip = pathOf(s, r);
    if ([vc respondsToSelector:@selector(tableView:willSelectRowAtIndexPath:)]) {
        ip = [(id<UITableViewDelegate>)vc tableView:tv willSelectRowAtIndexPath:ip];
        if (!ip) return;
    }
    if ([vc respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)])
        [(id<UITableViewDelegate>)vc tableView:tv didSelectRowAtIndexPath:ip];
}

// A switch flipped in the card: Viber's own switch for that row is flipped the same way.
void UChatInfoToggle(UIViewController *vc, NSInteger s, NSInteger r, BOOL on) {
    UITableView *tv = tableOf(vc);
    if (!tv) return;
    UITableViewCell *cell = [tv cellForRowAtIndexPath:pathOf(s, r)];
    if (!cell) {
        @try { cell = [(id<UITableViewDataSource>)vc tableView:tv cellForRowAtIndexPath:pathOf(s, r)]; } @catch (NSException *e) { return; }
    }
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(cell, all, 0);
    for (UIView *v in all) {
        if (![v isKindOfClass:UISwitch.class]) continue;
        UISwitch *sw = (UISwitch *)v;
        if (sw.isOn == on) return;
        [sw setOn:on animated:NO];
        [sw sendActionsForControlEvents:UIControlEventValueChanged];
        return;
    }
}

static UIView *headerOf(UIViewController *vc) {
    Ivar hv = class_getInstanceVariable(vc.class, "headerView");
    id h = hv ? object_getIvar(vc, hv) : nil;
    return [h isKindOfClass:UIView.class] ? h : nil;
}

static UIControl *headerControl(UIViewController *vc, NSString *action) {
    UIView *h = headerOf(vc);
    if (!h) return nil;
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(h, all, 0);
    for (UIView *v in all)
        if ([v isKindOfClass:UIControl.class] && [[(UIControl *)v actionsForTarget:h forControlEvent:UIControlEventTouchUpInside] containsObject:action])
            return (UIControl *)v;
    return nil;
}

static NSDictionary<NSString *, NSString *> *headerActions(void) {
    return @{@"call": @"didTapAudioCall", @"video": @"didTapVideoCall", @"share": @"didTapShareContact",
             @"add": @"didTapAddContact", @"group": @"didTapAddToGroup", @"shareBusiness": @"didTapShareBusinessAccount"};
}

// One of the header's buttons, by name ("call", "video", "share", ...), through Viber's own button.
void UChatInfoHeaderAction(UIViewController *vc, NSString *name) {
    NSString *sel = headerActions()[name];
    UIControl *c = sel ? headerControl(vc, sel) : nil;
    if (c) [c sendActionsForControlEvents:UIControlEventTouchUpInside];
    else if ([name isEqual:@"avatar"] && [headerOf(vc) respondsToSelector:NSSelectorFromString(@"didTapOnAvatar")])
        ((void (*)(id, SEL))objc_msgSend)(headerOf(vc), NSSelectorFromString(@"didTapOnAvatar"));
}

static UIImage *largestPicture(UIView *root, NSString *within) {
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:root];
    UIView *scope = nil;
    for (NSUInteger i = 0; i < q.count && i < 600; i++) {
        if ([q[i] isKindOfClass:UITableViewCell.class]) continue;
        if ([NSStringFromClass(q[i].class) containsString:within]) { scope = q[i]; break; }
        [q addObjectsFromArray:q[i].subviews];
    }
    if (!scope) return nil;
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(scope, all, 0);
    UIImage *best = nil; CGFloat area = 0;
    for (UIView *v in all) {
        if (![v isKindOfClass:UIImageView.class] || !((UIImageView *)v).image) continue;
        CGFloat a = v.bounds.size.width * v.bounds.size.height;
        if (a > area) { area = a; best = ((UIImageView *)v).image; }
    }
    return best;
}

// The card's top: picture, name, status line and which buttons Viber offers.
NSDictionary *UChatInfoHeader(UIViewController *vc) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    UIView *title = vc.navigationItem.titleView;
    Ivar tv = class_getInstanceVariable(vc.class, "titleView");
    if (!title && tv) title = object_getIvar(vc, tv);
    if ([title isKindOfClass:UIView.class]) {
        NSMutableArray<UILabel *> *labels = [NSMutableArray array];
        NSMutableArray<UIView *> *all = [NSMutableArray array];
        collect(title, all, 0);
        for (UIView *v in all) if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [labels addObject:(UILabel *)v];
        [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
            return [@([a convertPoint:CGPointZero toView:title].y) compare:@([b convertPoint:CGPointZero toView:title].y)];
        }];
        if (labels.count) d[@"name"] = labels[0].text;
        if (labels.count > 1) d[@"status"] = labels[1].text;
    }
    if (!d[@"name"] && vc.title.length) d[@"name"] = vc.title;
    // Some chats (channels, bots) leave Viber's title empty here; the chat it was opened
    // from has the name at the top of its own bar.
    NSArray *stack = vc.navigationController.viewControllers;
    NSUInteger at = [stack indexOfObjectIdenticalTo:vc];
    if (!d[@"name"] && at != NSNotFound && at > 0) {
        UIViewController *chat = stack[at - 1];
        UIView *t = chat.navigationItem.titleView;
        NSMutableArray<UIView *> *all = [NSMutableArray array];
        if (t) collect(t, all, 0);
        UILabel *top = nil;
        for (UIView *v in all) if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length &&
                                   (!top || [v convertPoint:CGPointZero toView:t].y < [top convertPoint:CGPointZero toView:t].y)) top = (UILabel *)v;
        if (top) d[@"name"] = top.text;
        else if (chat.navigationItem.title.length) d[@"name"] = chat.navigationItem.title;
    }
    UIImage *avatar = largestPicture(vc.view, @"AvatarView");
    if (avatar) d[@"avatar"] = avatar;
    NSMutableArray *actions = [NSMutableArray array];
    for (NSString *name in @[@"call", @"video", @"share", @"add", @"group", @"shareBusiness"]) {
        UIControl *c = headerControl(vc, headerActions()[name]);
        if (c && !c.hidden && c.alpha > 0.01 && c.enabled) [actions addObject:name];
    }
    d[@"actions"] = actions;
    return d;
}

// Viber's own title, edit button and table stay in place under the card, unseen, so its
// controller keeps working; the card covers the screen.
void UChatInfoHideViber(UIViewController *vc, UIView *card) {
    for (UIView *v in vc.view.subviews) {
        if (v == card) continue;
        if (v.alpha > 0) v.alpha = 0;
        if (v.userInteractionEnabled) v.userInteractionEnabled = NO;
    }
    UIView *title = vc.navigationItem.titleView;
    if (title && !title.hidden) title.hidden = YES;
}

NSString *const UChatInfoChangedNotification = @"UnslopChatInfoChanged";
static const void *kOwnerKey = &kOwnerKey;

static void watchReloads(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
    for (NSString *name in @[@"reloadData", @"reloadSections:withRowAnimation:", @"reloadRowsAtIndexPaths:withRowAnimation:",
                             @"insertRowsAtIndexPaths:withRowAnimation:", @"deleteRowsAtIndexPaths:withRowAnimation:",
                             @"insertSections:withRowAnimation:", @"deleteSections:withRowAnimation:", @"endUpdates"]) {
        SEL s = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(UITableView.class, s);
        if (!m) continue;
        NSUInteger args = [[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)] numberOfArguments];
        IMP o = method_getImplementation(m);
        void (^ping)(UITableView *) = ^(UITableView *tv) {
            UIViewController *owner = objc_getAssociatedObject(tv, kOwnerKey);
            if (owner) [NSNotificationCenter.defaultCenter postNotificationName:UChatInfoChangedNotification object:owner];
        };
        if (args == 2) {
            method_setImplementation(m, imp_implementationWithBlock(^(UITableView *tv) {
                ((void (*)(id, SEL))o)(tv, s); ping(tv);
            }));
        } else {
            method_setImplementation(m, imp_implementationWithBlock(^(UITableView *tv, id a, NSInteger b) {
                ((void (*)(id, SEL, id, NSInteger))o)(tv, s, a, b); ping(tv);
            }));
        }
    }
    });
}

// Changes to a table post UChatInfoChangedNotification with its owner as the object.
void UWatchTable(UITableView *tv, UIViewController *owner) {
    watchReloads();
    if (tv && objc_getAssociatedObject(tv, kOwnerKey) != owner) objc_setAssociatedObject(tv, kOwnerKey, owner, OBJC_ASSOCIATION_ASSIGN);
}

#pragma mark - development dump

static void dumpScreen(UIViewController *vc) {
    NSMutableArray *lines = [NSMutableArray arrayWithObject:@"## chat info rows"];
    for (NSDictionary *sec in UChatInfoSections(vc)) {
        [lines addObject:[NSString stringWithFormat:@"# section %@", sec[@"title"]]];
        for (NSDictionary *r in sec[@"rows"]) {
            NSMutableArray *t = [NSMutableArray array];
            for (NSDictionary *x in r[@"texts"]) [t addObject:[NSString stringWithFormat:@"'%@'#%@/%@%@", x[@"text"], x[@"color"], x[@"size"], x[@"button"] ? @"(btn)" : @""]];
            [lines addObject:[NSString stringWithFormat:@"  [%@.%@] %@ h=%.0f acc=%@ sw=%@ icons=%@ texts=%@", r[@"section"], r[@"row"], r[@"class"],
                              [r[@"height"] doubleValue], r[@"accessory"], r[@"switch"] ?: @"-", [r[@"icons"] componentsJoinedByString:@","],
                              [t componentsJoinedByString:@" "]]];
        }
    }
    // The header above the table: name, subtitle and its buttons.
    Ivar hv = class_getInstanceVariable(vc.class, "headerView");
    UIView *header = hv ? object_getIvar(vc, hv) : nil;
    if ([header isKindOfClass:UIView.class]) {
        NSMutableArray<UIView *> *all = [NSMutableArray array];
        collect(header, all, 0);
        for (UIView *v in all) {
            if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length)
                [lines addObject:[NSString stringWithFormat:@"  header label '%@' #%@", ((UILabel *)v).text, hexOf(((UILabel *)v).textColor)]];
            else if ([v isKindOfClass:UIControl.class])
                [lines addObject:[NSString stringWithFormat:@"  header control %@ %@ actions=%@", NSStringFromClass(v.class), NSStringFromCGRect(v.frame),
                                  [[(UIControl *)v actionsForTarget:header forControlEvent:UIControlEventTouchUpInside] componentsJoinedByString:@","]]];
        }
    } else {
        [lines addObject:[NSString stringWithFormat:@"  header ivar: %@", header ? NSStringFromClass([header class]) : @"none"]];
    }
    UDevLog([lines componentsJoinedByString:@"\n"]);
}

UIViewController *UChatInfoCard(UIViewController *viber);   // ChatInfoUI.swift

static const void *kCardKey = &kCardKey;

static void addCard(UIViewController *vc) {
    if (objc_getAssociatedObject(vc, kCardKey)) return;
    UITableView *tv = tableOf(vc);
    if (!tv) return;
    UWatchTable(tv, vc);
    UIViewController *card = UChatInfoCard(vc);
    if (!card) return;
    objc_setAssociatedObject(vc, kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [vc addChildViewController:card];
    card.view.frame = vc.view.bounds;
    card.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view addSubview:card.view];
    [card didMoveToParentViewController:vc];
    UChatInfoHideViber(vc, card.view);
}

static void after(Class c, SEL s, void (^then)(UIViewController *)) {
    Method m = class_getInstanceMethod(c, s);
    if (!m) return;
    const char *types = method_getTypeEncoding(m);
    BOOL arg = [[NSMethodSignature signatureWithObjCTypes:types] numberOfArguments] > 2;
    IMP o = method_getImplementation(m);
    IMP imp = arg ? imp_implementationWithBlock(^(UIViewController *vc, BOOL a) { ((void (*)(id, SEL, BOOL))o)(vc, s, a); then(vc); })
                  : imp_implementationWithBlock(^(UIViewController *vc) { ((void (*)(id, SEL))o)(vc, s); then(vc); });
    if (!class_addMethod(c, s, imp, types)) method_setImplementation(m, imp);
}

// -unslop.tabledump <controller class>: the rows of any screen whose controller is its
// table's data source, with the titles of each row's swipe actions (not run).
static void installTableDump(void) {
    NSString *name = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.tabledump"];
    Class c = name ? NSClassFromString(name) : nil;
    if (!c) return;
    SEL s = @selector(viewDidAppear:);
    Method m = class_getInstanceMethod(c, s);
    void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(UIViewController *vc, BOOL a) {
        orig(vc, s, a);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSMutableArray *lines = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"## table %@", name]];
            UITableView *tv = tableOf(vc);
            int n = 0;
            for (NSDictionary *sec in UChatInfoSections(vc)) {
                [lines addObject:[NSString stringWithFormat:@"# section %@", sec[@"title"]]];
                for (NSDictionary *r in sec[@"rows"]) {
                    if (n++ > 60) break;
                    NSMutableArray *t = [NSMutableArray array];
                    for (NSDictionary *x in r[@"texts"]) [t addObject:[NSString stringWithFormat:@"'%@'#%@", x[@"text"], x[@"color"]]];
                    NSMutableArray *swipes = [NSMutableArray array];
                    SEL sw = @selector(tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:);
                    id dl = tv.delegate ?: (id)vc;
                    if ([dl respondsToSelector:sw]) {
                        UISwipeActionsConfiguration *cfg = ((id (*)(id, SEL, id, id))objc_msgSend)(dl, sw, tv, [NSIndexPath indexPathForRow:[r[@"row"] integerValue] inSection:[r[@"section"] integerValue]]);
                        for (UIContextualAction *a in cfg.actions) [swipes addObject:a.title ?: @"(untitled)"];
                    }
                    [lines addObject:[NSString stringWithFormat:@"  [%@.%@] %@ acc=%@ icons=%@ pics=%lu texts=%@ swipe=%@", r[@"section"], r[@"row"], r[@"class"], r[@"accessory"],
                                      [r[@"icons"] componentsJoinedByString:@","], (unsigned long)[r[@"pictures"] count], [t componentsJoinedByString:@" "], [swipes componentsJoinedByString:@","]]];
                }
            }
            for (NSString *sn in @[@"tableView:didSelectRowAtIndexPath:", @"tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:"]) {
                IMP ip = class_getMethodImplementation(object_getClass(vc), NSSelectorFromString(sn));
                Dl_info di;
                if (ip && dladdr((void *)ip, &di))
                    [lines addObject:[NSString stringWithFormat:@"imp %@ %s +0x%lx", sn, di.dli_fname ? strrchr(di.dli_fname, '/') : "", (unsigned long)((uintptr_t)ip - (uintptr_t)di.dli_fbase)]];
            }
            UDevLog([lines componentsJoinedByString:@"\n"]);
        });
    });
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

void UInstallChatInfo(void) {
    installTableDump();
    Class c = NSClassFromString(@"ViberChatInfo.ChatInfoViewController");
    if (!c) { ULOG(@"chat info: controller missing"); return; }
    if (UPref(@"theme.chatinfo")) {
        after(c, @selector(viewWillAppear:), ^(UIViewController *vc) { addCard(vc); });
        after(c, @selector(viewDidLayoutSubviews), ^(UIViewController *vc) {
            UIViewController *card = objc_getAssociatedObject(vc, kCardKey);
            if (card) UChatInfoHideViber(vc, card.view);
        });
        // The chat header opens chat info directly, as in Messages, instead of Viber's panel.
        Class chat = NSClassFromString(@"VIBConversationDetailVC");
        SEL tap = NSSelectorFromString(@"handleNavigationTitleViewTap");
        SEL open = NSSelectorFromString(@"openConversationInfoNavigationTitleDidTouch");
        Method tm = chat ? class_getInstanceMethod(chat, tap) : NULL;
        if (tm && class_getInstanceMethod(chat, open)) {
            method_setImplementation(tm, imp_implementationWithBlock(^(id vc) {
                ((void (*)(id, SEL))objc_msgSend)(vc, open);
            }));
        }
        ULOG(@"chat info: Contacts card on");
    }
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"unslop.infodump"]) {
        SEL s = @selector(viewDidAppear:);
        Method m = class_getInstanceMethod(c, s);
        void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
        IMP imp = imp_implementationWithBlock(^(UIViewController *vc, BOOL a) {
            orig(vc, s, a);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ dumpScreen(vc); });
        });
        if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    }
}

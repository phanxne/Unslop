// SPDX-License-Identifier: GPL-3.0-or-later
// Native Settings Tab: the More tab as the Settings app, drawn by MoreUI.swift.
//
// Viber's More controller stays. Unslop reads its rows through the table's own data
// source (leaving out the rows Unslop hides) and its profile header, covers the screen with
// a stock inset grouped list and forwards every tap to Viber's own row, header or button.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static id ivarOf(id obj, const char *name) {
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    return iv ? object_getIvar(obj, iv) : nil;
}

static UITableView *tableOf(UIViewController *more) {
    id t = ivarOf(more, "tableView");
    return [t isKindOfClass:UITableView.class] ? t : nil;
}

static void collect(UIView *v, NSMutableArray<UIView *> *out, int depth) {
    if (depth > 10 || (depth > 0 && (v.hidden || v.alpha < 0.01))) return;
    [out addObject:v];
    for (UIView *s in v.subviews) collect(s, out, depth + 1);
}

static UIImage *render(UIView *v) {
    if (!v || v.bounds.size.width < 4) return nil;
    return [[[UIGraphicsImageRenderer alloc] initWithBounds:v.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [v.layer renderInContext:c.CGContext];
    }];
}

NSArray *UMoreSections(UIViewController *more) {
    UITableView *tv = tableOf(more);
    id<UITableViewDataSource> ds = tv.dataSource;
    if (!tv || !ds) return @[];
    NSInteger ns = [ds respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [ds numberOfSectionsInTableView:tv] : 1;
    NSMutableArray *out = [NSMutableArray array];
    for (NSInteger s = 0; s < ns; s++) {
        NSMutableArray *rows = [NSMutableArray array];
        NSInteger nr = [ds tableView:tv numberOfRowsInSection:s];
        for (NSInteger r = 0; r < nr; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
            if (!cell) {
                @try { cell = [ds tableView:tv cellForRowAtIndexPath:ip]; } @catch (NSException *e) { cell = nil; }
                if (cell) { cell.frame = CGRectMake(0, 0, tv.bounds.size.width, 60); [cell layoutIfNeeded]; }
            }
            if (!cell || UHideMoreCell(cell)) continue;
            NSMutableArray<UIView *> *all = [NSMutableArray array];
            collect(cell.contentView, all, 0);
            NSMutableArray<UILabel *> *labels = [NSMutableArray array];
            UIImage *icon = nil;
            for (UIView *v in all) {
                if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [labels addObject:(UILabel *)v];
                else if (!icon && [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && v.bounds.size.width <= 48) icon = ((UIImageView *)v).image;
            }
            [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
                return [@([a convertPoint:CGPointZero toView:cell].y) compare:@([b convertPoint:CGPointZero toView:cell].y)];
            }];
            NSMutableDictionary *row = [@{@"section": @(s), @"row": @(r)} mutableCopy];
            CGFloat w = cell.bounds.size.width;
            for (UILabel *l in labels) {
                BOOL right = [l convertPoint:CGPointZero toView:cell].x > w * 0.6;
                if (right && !row[@"value"]) row[@"value"] = l.text;
                else if (!row[@"title"]) row[@"title"] = l.text;
                else if (!row[@"subtitle"]) row[@"subtitle"] = l.text;
            }
            if (!row[@"title"]) continue;
            if (icon) row[@"icon"] = icon;
            [rows addObject:row];
        }
        if (rows.count) [out addObject:rows];
    }
    return out;
}

static UIView *headerOf(UIViewController *more) {
    id h = ivarOf(more, "$__lazy_storage_$_header");
    return [h isKindOfClass:UIView.class] ? h : nil;
}

NSDictionary *UMoreProfile(UIViewController *more) {
    UIView *h = headerOf(more);
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (!h) return d;
    UILabel *name = ivarOf(h, "name"), *phone = ivarOf(h, "phoneNumber");
    if ([name isKindOfClass:UILabel.class] && name.text.length) d[@"name"] = name.text;
    if ([phone isKindOfClass:UILabel.class] && phone.text.length && !phone.hidden) d[@"detail"] = phone.text;
    // With the card on top Viber may not lay its header out: give it the screen's width.
    if (h.bounds.size.width < 1) {
        h.frame = CGRectMake(0, 0, more.view.bounds.size.width, 220);
        [h setNeedsLayout];
        [h layoutIfNeeded];
    }
    // The largest picture in the header, else Viber's avatar view drawn as it shows.
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(h, all, 0);
    UIImage *best = nil; CGFloat area = 0;
    for (UIView *v in all) {
        if (![v isKindOfClass:UIImageView.class] || !((UIImageView *)v).image || ((UIImageView *)v).image.isSymbolImage) continue;
        CGFloat a = v.bounds.size.width * v.bounds.size.height;
        if (a > area && v.bounds.size.width >= 40) { area = a; best = ((UIImageView *)v).image; }
    }
    UIView *avatar = ivarOf(h, "avatarImageView");
    if (!best && [avatar isKindOfClass:UIView.class]) best = render(avatar);
    if (best) d[@"avatar"] = best;
    UDevLog([NSString stringWithFormat:@"more: header %@ pics=%@ avatarView=%@", NSStringFromCGRect(h.frame), best ? NSStringFromCGSize(best.size) : @"none",
             [avatar isKindOfClass:UIView.class] ? NSStringFromCGRect(avatar.bounds) : @"none"]);
    return d;
}

void UMoreSelect(UIViewController *more, NSInteger section, NSInteger row) {
    UITableView *tv = tableOf(more);
    if (tv && [tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)])
        [tv.delegate tableView:tv didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
}

void UMoreOpenProfile(UIViewController *more) {
    UIView *h = headerOf(more);
    SEL s = NSSelectorFromString(@"headerDidTap");
    if ([h respondsToSelector:s]) ((void (*)(id, SEL))objc_msgSend)(h, s);
}

void UMoreQR(UIViewController *more) {
    SEL s = NSSelectorFromString(@"onQRIconTap");
    if ([more respondsToSelector:s]) ((void (*)(id, SEL))objc_msgSend)(more, s);
}

#pragma mark - hosting

UIViewController *UMoreCard(UIViewController *more);   // MoreUI.swift

static const void *kCardKey = &kCardKey;
static __weak UIViewController *gMore;

static void syncCard(UIViewController *more) {
    UIViewController *card = objc_getAssociatedObject(more, kCardKey);
    if (!card) return;
    UWatchTable(tableOf(more), more);
    if (more.view.subviews.lastObject != card.view) [more.view bringSubviewToFront:card.view];
    // Viber's screen stays underneath for its row taps; VoiceOver hears only the card.
    for (UIView *v in more.view.subviews) {
        BOOL hide = v != card.view;
        if (v.accessibilityElementsHidden != hide) v.accessibilityElementsHidden = hide;
    }
    UIView *buttons = ivarOf(more, "topBarButtonGroupView");
    if ([buttons isKindOfClass:UIView.class] && !buttons.hidden) buttons.hidden = YES;
    ((void (*)(id, SEL))objc_msgSend)(card, NSSelectorFromString(@"unslopSync"));
}

static void addCard(UIViewController *more) {
    gMore = more;
    if (objc_getAssociatedObject(more, kCardKey)) return;
    UIViewController *card = UMoreCard(more);
    if (!card) return;
    objc_setAssociatedObject(more, kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [more addChildViewController:card];
    card.view.frame = more.view.bounds;
    card.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [more.view addSubview:card.view];
    [card didMoveToParentViewController:more];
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

void UInstallMore(void) {
    if (!UPref(@"theme.more")) return;
    Class c = NSClassFromString(@"Viber.MoreScreenViewController");
    if (!c) { ULOG(@"more: controller missing"); return; }
    after(c, @"viewWillAppear:", ^(UIViewController *vc) {
        addCard(vc);
        // Viber hides the bar for its own header; the Settings app has a large title.
        if (vc.navigationController.navigationBarHidden) [vc.navigationController setNavigationBarHidden:NO animated:NO];
        syncCard(vc);
    });
    after(c, @"viewDidAppear:", ^(UIViewController *vc) {
        if (vc.navigationController.navigationBarHidden) [vc.navigationController setNavigationBarHidden:NO animated:NO];
        syncCard(vc);
    });
    after(c, @"viewDidLayoutSubviews", ^(UIViewController *vc) { syncCard(vc); });
    ULOG(@"more: Settings tab on");
}

// For -unslop.devscript: "open=<row title>", "profile", "back".
void UMoreDev(NSString *cmd) {
    UIViewController *more = gMore;
    if (!more) { UDevLog(@"more dev: no screen"); return; }
    if ([cmd isEqual:@"back"]) {   // closes without saving anything
        if (more.presentedViewController) [more dismissViewControllerAnimated:NO completion:nil];
        else if (more.tabBarController.presentedViewController) [more.tabBarController dismissViewControllerAnimated:NO completion:nil];
        [more.navigationController popToRootViewControllerAnimated:NO];
    }
    else if ([cmd isEqual:@"profile"]) UMoreOpenProfile(more);
    else if ([cmd hasPrefix:@"open="]) {
        NSString *t = [cmd substringFromIndex:5];
        for (NSArray *g in UMoreSections(more)) for (NSDictionary *r in g)
            if ([r[@"title"] isEqual:t]) { UMoreSelect(more, [r[@"section"] integerValue], [r[@"row"] integerValue]); goto done; }
        UDevLog(@"more dev: no such row");
    }
done:
    UDevLog([NSString stringWithFormat:@"more dev: %@ top=%@", cmd, NSStringFromClass(more.navigationController.topViewController.class)]);
}

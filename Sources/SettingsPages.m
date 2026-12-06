// SPDX-License-Identifier: GPL-3.0-or-later
// Native settings pages: Viber's Settings screen and the pages under it (Account, Privacy,
// Notifications, Calls and Messages, Media, General) drawn by SettingsPagesUI.swift.
//
// Viber's controllers stay. Unslop reads each page through its table's own data source and
// delegate (rows, switches, values, section headers and footers), covers the page with a
// stock inset grouped list and forwards taps and switches to Viber's own rows.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static UITableView *tableIn(UIView *v, int depth) {
    if ([v isKindOfClass:UITableView.class]) return (UITableView *)v;
    if (depth > 3) return nil;
    for (UIView *s in v.subviews) { UITableView *t = tableIn(s, depth + 1); if (t) return t; }
    return nil;
}

static const void *kTableKey = &kTableKey;

static UITableView *tableOf(UIViewController *vc) {
    UITableView *t = objc_getAssociatedObject(vc, kTableKey);
    if (t) return t;
    Ivar iv = class_getInstanceVariable(object_getClass(vc), "tableView");
    id x = iv ? object_getIvar(vc, iv) : nil;
    t = [x isKindOfClass:UITableView.class] ? x : nil;
    if (!t && vc.isViewLoaded) {
        // The card sits on top of Viber's view: look only at Viber's own subviews.
        for (UIView *s in vc.view.subviews) { if ((t = tableIn(s, 0))) break; }
        if ([vc.view isKindOfClass:UITableView.class]) t = (UITableView *)vc.view;
    }
    if (t) objc_setAssociatedObject(vc, kTableKey, t, OBJC_ASSOCIATION_ASSIGN);
    return t;
}

static void collect(UIView *v, NSMutableArray<UIView *> *out, int depth) {
    if (depth > 10 || (depth > 0 && (v.hidden || v.alpha < 0.01))) return;
    [out addObject:v];
    for (UIView *s in v.subviews) collect(s, out, depth + 1);
}

// Text from a header or footer view: its labels and text views, top to bottom.
static NSString *textOf(UIView *v) {
    if (!v) return nil;
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(v, all, 0);
    NSMutableArray *parts = [NSMutableArray array];
    for (UIView *x in all) {
        NSString *t = nil;
        if ([x isKindOfClass:UILabel.class]) t = ((UILabel *)x).text;
        else if ([x isKindOfClass:UITextView.class]) t = ((UITextView *)x).text;
        t = [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (t.length) [parts addObject:t];
    }
    return parts.count ? [parts componentsJoinedByString:@"\n"] : nil;
}

static NSString *clean(NSString *s) {
    s = [s stringByReplacingOccurrencesOfString:@"￼" withString:@""];
    s = [s stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static UITableViewCell *cellAt(UITableView *tv, NSIndexPath *ip) {
    UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
    if (cell) return cell;
    @try { cell = [tv.dataSource tableView:tv cellForRowAtIndexPath:ip]; } @catch (NSException *e) { return nil; }
    if (cell) { cell.frame = CGRectMake(0, 0, tv.bounds.size.width ?: 390, 60); [cell layoutIfNeeded]; }
    return cell;
}

static NSString *sectionText(UITableView *tv, NSInteger s, BOOL header) {
    id<UITableViewDelegate> dl = tv.delegate;
    id<UITableViewDataSource> ds = tv.dataSource;
    NSString *t = nil;
    @try {
        SEL viewSel = header ? @selector(tableView:viewForHeaderInSection:) : @selector(tableView:viewForFooterInSection:);
        SEL titleSel = header ? @selector(tableView:titleForHeaderInSection:) : @selector(tableView:titleForFooterInSection:);
        if ([dl respondsToSelector:viewSel]) {
            UIView *v = ((UIView *(*)(id, SEL, id, NSInteger))objc_msgSend)(dl, viewSel, tv, s);
            if (v) { v.frame = CGRectMake(0, 0, tv.bounds.size.width ?: 390, 60); [v layoutIfNeeded]; }
            t = textOf(v);
        }
        if (!t.length && [ds respondsToSelector:titleSel]) t = ((NSString *(*)(id, SEL, id, NSInteger))objc_msgSend)(ds, titleSel, tv, s);
    } @catch (NSException *e) { t = nil; }
    t = clean(t ?: @"");
    return t.length ? t : nil;
}

// [{header, footer, rows: [{title, subtitle, value, icon, switch, enabled, section, row}]}]
NSArray *USettingsPageSections(UIViewController *vc) {
    UITableView *tv = tableOf(vc);
    id<UITableViewDataSource> ds = tv.dataSource;
    if (!tv || !ds) return @[];
    NSInteger ns = [ds respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [ds numberOfSectionsInTableView:tv] : 1;
    NSMutableArray *out = [NSMutableArray array];
    for (NSInteger s = 0; s < ns; s++) {
        NSMutableArray *rows = [NSMutableArray array];
        NSInteger nr = [ds tableView:tv numberOfRowsInSection:s];
        for (NSInteger r = 0; r < nr; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            UITableViewCell *cell = cellAt(tv, ip);
            if (!cell || cell.hidden || UHideMoreCell(cell)) continue;
            NSMutableDictionary *row = [@{@"section": @(s), @"row": @(r)} mutableCopy];
            NSMutableArray<UIView *> *all = [NSMutableArray array];
            collect(cell, all, 0);
            NSMutableArray<UILabel *> *labels = [NSMutableArray array];
            for (UIView *v in all) {
                if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [labels addObject:(UILabel *)v];
                else if ([v isKindOfClass:UISwitch.class] && !row[@"switch"]) {
                    row[@"switch"] = @(((UISwitch *)v).isOn);
                    row[@"enabled"] = @(((UISwitch *)v).isEnabled);
                } else if (!row[@"icon"] && [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image &&
                           v.bounds.size.width >= 16 && v.bounds.size.width <= 48 &&
                           [v convertPoint:CGPointZero toView:cell].x < cell.bounds.size.width * 0.3)
                    row[@"icon"] = ((UIImageView *)v).image;
            }
            // Stock cells (Unslop's own row): their content configuration holds the text.
            if ([cell.contentConfiguration isKindOfClass:UIListContentConfiguration.class]) {
                UIListContentConfiguration *c = (UIListContentConfiguration *)cell.contentConfiguration;
                if (c.text.length) row[@"title"] = c.text;
                // A value cell shows its second text on the right: the row's value.
                if (c.secondaryText.length) row[c.prefersSideBySideTextAndSecondaryText ? @"value" : @"subtitle"] = c.secondaryText;
                if (c.image && !row[@"icon"]) row[@"icon"] = c.image;
            }
            [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
                return [@([a convertPoint:CGPointZero toView:cell].y) compare:@([b convertPoint:CGPointZero toView:cell].y)];
            }];
            CGFloat w = cell.bounds.size.width;
            for (UILabel *l in labels) {
                NSString *t = clean(l.text);
                if (!t.length || [t isEqual:row[@"title"]] || [t isEqual:row[@"subtitle"]] || [t isEqual:row[@"value"]]) continue;
                BOOL right = [l convertPoint:CGPointZero toView:cell].x > w * 0.5;
                if (right && !row[@"value"]) row[@"value"] = t;
                else if (!row[@"title"]) row[@"title"] = t;
                else if (!row[@"subtitle"]) row[@"subtitle"] = t;
            }
            if (!row[@"title"]) continue;
            [rows addObject:row];
        }
        if (!rows.count) continue;
        NSMutableDictionary *sec = [@{@"rows": rows} mutableCopy];
        NSString *h = sectionText(tv, s, YES), *f = sectionText(tv, s, NO);
        if (h) sec[@"header"] = h;
        if (f) sec[@"footer"] = f;
        [out addObject:sec];
    }
    return out;
}

void USettingsPageSelect(UIViewController *vc, NSInteger section, NSInteger row) {
    UITableView *tv = tableOf(vc);
    NSIndexPath *ip = [NSIndexPath indexPathForRow:row inSection:section];
    if (!tv || section >= tv.numberOfSections || row >= [tv numberOfRowsInSection:section]) return;
    if ([tv.delegate respondsToSelector:@selector(tableView:willSelectRowAtIndexPath:)] &&
        ![tv.delegate tableView:tv willSelectRowAtIndexPath:ip]) return;
    if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)])
        [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
}

// A switch flipped in the card: Viber's own switch for that row is flipped the same way.
void USettingsPageToggle(UIViewController *vc, NSInteger section, NSInteger row, BOOL on) {
    UITableView *tv = tableOf(vc);
    if (!tv) return;
    UITableViewCell *cell = cellAt(tv, [NSIndexPath indexPathForRow:row inSection:section]);
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(cell, all, 0);
    for (UIView *v in all) {
        if (![v isKindOfClass:UISwitch.class]) continue;
        UISwitch *sw = (UISwitch *)v;
        if (sw.isOn == on || !sw.isEnabled) return;
        [sw setOn:on animated:NO];
        [sw sendActionsForControlEvents:UIControlEventValueChanged];
        return;
    }
}

#pragma mark - hosting

UIViewController *USettingsPageCard(UIViewController *vc);   // SettingsPagesUI.swift

static const void *kCardKey = &kCardKey;

static void syncCard(UIViewController *vc) {
    UIViewController *card = objc_getAssociatedObject(vc, kCardKey);
    if (!card) return;
    UWatchTable(tableOf(vc), vc);
    if (vc.view.subviews.lastObject != card.view) [vc.view bringSubviewToFront:card.view];
    ((void (*)(id, SEL))objc_msgSend)(card, NSSelectorFromString(@"unslopSync"));
}

static void addCard(UIViewController *vc) {
    if (objc_getAssociatedObject(vc, kCardKey) || !tableOf(vc)) return;
    UIViewController *card = USettingsPageCard(vc);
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
    // On the class itself, so the method it inherits stays the same for Viber's other screens.
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

void UInstallSettingsPages(void) {
    if (!UPref(@"theme.settingspages")) return;
    int n = 0;
    for (NSString *name in @[@"Viber.SettingsRootVC", @"Viber.SettingsDetailVC"]) {
        Class c = NSClassFromString(name);
        if (!c) continue;
        n++;
        after(c, @"viewWillAppear:", ^(UIViewController *vc) { addCard(vc); syncCard(vc); });
        after(c, @"viewDidLayoutSubviews", ^(UIViewController *vc) { syncCard(vc); });
    }
    ULOG(@"settings pages: %d screens", n);
}

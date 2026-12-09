// SPDX-License-Identifier: GPL-3.0-or-later
// Native Settings Pages: Viber's Settings screen and the pages under it (Account, Privacy,
// Notifications, Calls and Messages, Media, General, Appearance, Storage) drawn by
// SettingsPagesUI.swift. Language is the system's own page for the app.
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
    if (!v || depth > 10 || (depth > 0 && (v.hidden || v.alpha < 0.01))) return;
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

// A footer's text view and its first link, when the footer has one (Viber's "Learn More").
static UITextView *footerTextView(UITableView *tv, NSInteger s) {
    if (![tv.delegate respondsToSelector:@selector(tableView:viewForFooterInSection:)]) return nil;
    UIView *v = nil;
    @try { v = [tv.delegate tableView:tv viewForFooterInSection:s]; } @catch (NSException *e) { return nil; }
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(v, all, 0);
    for (UIView *x in all) if ([x isKindOfClass:UITextView.class]) return (UITextView *)x;
    return nil;
}

static NSRange linkRange(UITextView *t, NSURL **url) {
    __block NSRange found = NSMakeRange(NSNotFound, 0);
    __block NSURL *u = nil;
    NSAttributedString *a = t.attributedText;
    [a enumerateAttribute:NSLinkAttributeName inRange:NSMakeRange(0, a.length) options:0 usingBlock:^(id value, NSRange r, BOOL *stop) {
        if (!value) return;
        u = [value isKindOfClass:NSURL.class] ? value : [NSURL URLWithString:[value description]];
        found = r;
        *stop = YES;
    }];
    // Viber's URLLabel marks its links by underlining them and handles the tap itself.
    if (found.location == NSNotFound)
        [a enumerateAttribute:NSUnderlineStyleAttributeName inRange:NSMakeRange(0, a.length) options:0 usingBlock:^(id value, NSRange r, BOOL *stop) {
            if (![value integerValue]) return;
            found = r;
            *stop = YES;
        }];
    if (url) *url = u;
    return found;
}

static NSString *footerLink(UITableView *tv, NSInteger s) {
    UITextView *t = footerTextView(tv, s);
    NSRange r = t ? linkRange(t, NULL) : NSMakeRange(NSNotFound, 0);
    if (r.location == NSNotFound) {
        return nil;
    }
    NSString *l = clean([t.attributedText.string substringWithRange:r]);
    return l.length ? l : nil;
}

// Viber's own handling of the footer link, as if the link was tapped.
void USettingsPageFooterLink(UIViewController *vc, NSInteger section) {
    UITableView *tv = tableOf(vc);
    UITextView *t = tv ? footerTextView(tv, section) : nil;
    NSURL *url = nil;
    NSRange r = t ? linkRange(t, &url) : NSMakeRange(NSNotFound, 0);
    if (r.location == NSNotFound) return;
    // Viber's link label opens its link when activated (as VoiceOver does).
    id label = t.delegate;
    if (!url && [label respondsToSelector:@selector(accessibilityActivate)]) { [label accessibilityActivate]; return; }
    if (!url) return;
    SEL s = @selector(textView:shouldInteractWithURL:inRange:interaction:);
    BOOL open = YES;
    if ([t.delegate respondsToSelector:s])
        open = ((BOOL (*)(id, SEL, id, id, NSRange, NSInteger))objc_msgSend)(t.delegate, s, t, url, r, UITextItemInteractionInvokeDefaultAction);
    if (open) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

static NSArray<UIButton *> *titledButtons(UIView *cell) {
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(cell, all, 0);
    NSMutableArray *out = [NSMutableArray array];
    for (UIView *v in all)
        if ([v isKindOfClass:UIButton.class] && (((UIButton *)v).currentTitle.length || ((UIButton *)v).configuration.title.length)) [out addObject:v];
    return out;
}

static UIView *findView(UIView *v, NSString *suffix);

// [{header, footer, footerLink, section, rows: [{title, subtitle, value, icon, round, switch, check, button, enabled, section, row}]}]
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
            if (!cell || cell.hidden) continue;   // hidden by Viber, or by Unslop at the data source
            NSMutableDictionary *row = [@{@"section": @(s), @"row": @(r)} mutableCopy];
            NSMutableArray<UIView *> *all = [NSMutableArray array];
            collect(cell, all, 0);
            NSMutableArray<UILabel *> *labels = [NSMutableArray array];
            for (UIView *v in all) {
                // A person's or chat's picture: drawn as it shows, in a circle.
                if (!row[@"icon"] && [NSStringFromClass(v.class) hasSuffix:@"AvatarView"] && v.bounds.size.width >= 24 && v.bounds.size.width <= 64) {
                    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithBounds:v.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
                        [v.layer renderInContext:c.CGContext];
                    }];
                    if (img) { row[@"icon"] = img; row[@"round"] = @YES; }
                    continue;
                }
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
            // A row of buttons that pick one of a few options (Appearance's Light and Dark):
            // a group of its own with a checkmark row per option, under the cell's label.
            NSArray<UIButton *> *buttons = row[@"switch"] ? @[] : titledButtons(cell);
            if (buttons.count >= 2) {
                NSMutableArray *choices = [NSMutableArray array];
                [buttons enumerateObjectsUsingBlock:^(UIButton *b, NSUInteger i, BOOL *stop) {
                    [choices addObject:@{@"title": b.currentTitle ?: b.configuration.title, @"check": @(b.isSelected), @"enabled": @(b.isEnabled),
                                         @"button": @(i), @"section": @(s), @"row": @(r)}];
                }];
                if (rows.count) { [out addObject:@{@"rows": [rows copy], @"section": @(s)}]; [rows removeAllObjects]; }
                NSMutableDictionary *cs = [@{@"rows": choices, @"section": @(s)} mutableCopy];
                if (row[@"title"]) cs[@"header"] = row[@"title"];
                [out addObject:cs];
                continue;
            }
            if (!row[@"title"]) continue;
            [rows addObject:row];
        }
        if (!rows.count) continue;
        NSMutableDictionary *sec = [@{@"rows": rows, @"section": @(s)} mutableCopy];
        NSString *h = sectionText(tv, s, YES), *f = sectionText(tv, s, NO), *link = footerLink(tv, s);
        if (!h && !out.count) {   // Storage: the "Chats" label above its list
            UIView *l = findView(tv, @"ChatsLabelView");
            h = l ? textOf(l) : nil;
        }
        if (h) sec[@"header"] = h;
        if (f) sec[@"footer"] = f;
        if (f && link && [f containsString:link]) sec[@"footerLink"] = link;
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
    // Some screens look the row up as the table's selected, on-screen row.
    [tv scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionNone animated:NO];
    [tv selectRowAtIndexPath:ip animated:NO scrollPosition:UITableViewScrollPositionNone];
    if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)])
        [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [tv deselectRowAtIndexPath:ip animated:NO];
    });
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

// One option of a row of buttons picked in the card: Viber's own button is tapped.
void USettingsPageChoose(UIViewController *vc, NSInteger section, NSInteger row, NSInteger index) {
    UITableView *tv = tableOf(vc);
    UITableViewCell *cell = tv ? cellAt(tv, [NSIndexPath indexPathForRow:row inSection:section]) : nil;
    NSArray<UIButton *> *buttons = titledButtons(cell);
    if (index < (NSInteger)buttons.count && buttons[index].isEnabled) [buttons[index] sendActionsForControlEvents:UIControlEventTouchUpInside];
}

#pragma mark - storage

static UIView *findView(UIView *v, NSString *suffix) {
    if ([NSStringFromClass(v.class) hasSuffix:suffix]) return v;
    for (UIView *s in v.subviews) { UIView *f = findView(s, suffix); if (f) return f; }
    return nil;
}

static void findViews(UIView *v, NSString *suffix, NSMutableArray *out) {
    if (v.hidden) return;
    if ([NSStringFromClass(v.class) hasSuffix:suffix]) { [out addObject:v]; return; }
    for (UIView *s in v.subviews) findViews(s, suffix, out);
}

static NSArray<NSString *> *labelsLeftToRight(UIView *v) {
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collect(v, all, 0);
    NSMutableArray<UILabel *> *ls = [NSMutableArray array];
    for (UIView *x in all) if ([x isKindOfClass:UILabel.class] && clean(((UILabel *)x).text).length) [ls addObject:(UILabel *)x];
    [ls sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGPoint pa = [a convertPoint:CGPointZero toView:v], pb = [b convertPoint:CGPointZero toView:v];
        if (fabs(pa.y - pb.y) > 8) return [@(pa.y) compare:@(pb.y)];
        return [@(pa.x) compare:@(pb.x)];
    }];
    NSMutableArray *out = [NSMutableArray array];
    for (UILabel *l in ls) [out addObject:clean(l.text)];
    return out;
}

// "Free 13.59 GB" as a title and a value: the value starts at the first digit.
static NSDictionary *splitValue(NSString *s) {
    NSRange d = [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet];
    if (d.location == NSNotFound || d.location == 0) return @{@"title": s};
    NSString *t = clean([s substringToIndex:d.location]), *v = clean([s substringFromIndex:d.location]);
    t = [t stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"(:"]];
    v = [v stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@")"]];
    return t.length ? @{@"title": clean(t), @"value": v} : @{@"title": s};
}

// Sections drawn above the page's own rows. Storage: the phone's space and Viber's media
// from Viber's status view, then the clear cache button with its note.
NSArray *USettingsPageExtra(UIViewController *vc) {
    if (![NSStringFromClass(vc.class) hasSuffix:@"StorageManagementViewController"]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    UIView *root = tableOf(vc) ?: vc.view;
    NSMutableArray *rows = [NSMutableArray array];
    NSString *header = nil;
    UIView *device = findView(root, @"DeviceGeneralMemoryStateViewImpl");
    NSArray *dl = device ? labelsLeftToRight(device) : @[];
    if (dl.count) header = dl[0];
    NSMutableArray *media = [NSMutableArray array];
    findViews(root, @"SingleMediaDetailViewImpl", media);
    for (UIView *m in media) {
        NSArray *l = labelsLeftToRight(m);
        if (l.count >= 2) [rows addObject:@{@"title": l[0], @"value": l[1]}];
        else if (l.count == 1) [rows addObject:splitValue(l[0])];
    }
    if (dl.count > 1) [rows addObject:splitValue(dl[1])];
    UIView *loading = findView(root, @"StorageManagementLoadingViewImpl");
    if (rows.count) {
        NSMutableDictionary *sec = [@{@"rows": rows} mutableCopy];
        if (header) sec[@"header"] = header;
        if (loading && !loading.hidden) sec[@"loading"] = @YES;
        [out addObject:sec];
    }
    UIView *cache = findView(root, @"ClearCacheViewImpl");
    UIButton *button = nil;
    for (UIButton *b in titledButtons(cache)) { button = b; break; }
    if (button) {
        NSMutableDictionary *row = [splitValue(clean(button.currentTitle ?: button.configuration.title)) mutableCopy];
        row[@"action"] = @"cache";
        row[@"enabled"] = @(button.isEnabled);
        NSMutableDictionary *sec = [@{@"rows": @[row]} mutableCopy];
        NSArray *notes = labelsLeftToRight(cache);
        if (notes.count) sec[@"footer"] = notes.lastObject;
        [out addObject:sec];
    }
    return out;
}

void USettingsPageAction(UIViewController *vc, NSString *action) {
    if (![action isEqual:@"cache"]) return;
    UIView *cache = findView(tableOf(vc) ?: vc.view, @"ClearCacheViewImpl");
    for (UIButton *b in titledButtons(cache)) { if (b.isEnabled) [b sendActionsForControlEvents:UIControlEventTouchUpInside]; return; }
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
    for (NSString *name in @[@"Viber.SettingsRootVC", @"Viber.SettingsDetailVC",
                             @"ViberChatAppearance.AppearanceSettingsViewController",
                             @"ViberStorageManagement.StorageManagementViewController"]) {
        Class c = NSClassFromString(name);
        if (!c) continue;
        n++;
        after(c, @"viewWillAppear:", ^(UIViewController *vc) { addCard(vc); syncCard(vc); });
        after(c, @"viewDidLayoutSubviews", ^(UIViewController *vc) { syncCard(vc); });
    }
    ULOG(@"settings pages: %d screens", n);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Native Search: Viber's chat search results drawn as Messages search results by
// SearchUI.swift.
//
// Viber's search controller stays in the search tab (Chats.m) and keeps searching. Its
// results screen has a page per scope (Chats, Messages) under Viber's own tab strip, each page
// a table. Unslop reads the shown page's table through its data source and covers the screen
// with a stock list; the scopes become a segmented control and every tap goes to Viber's row.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static __weak UIViewController *gResults;
static const void *kCardKey = &kCardKey;   // the native screen, on Viber's results screen

static id prop(id o, NSString *k) {
    @try { return [o respondsToSelector:NSSelectorFromString(k)] ? [o valueForKey:k] : nil; } @catch (NSException *e) { return nil; }
}

static UIView *find(UIView *root, BOOL (^match)(UIView *), NSUInteger limit) {
    if (!root) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < q.count && i < limit; i++) {
        if (match(q[i])) return q[i];
        [q addObjectsFromArray:q[i].subviews];
    }
    return nil;
}

// Viber's tab strip over the pages: a collection view of one cell per scope.
static UICollectionView *strip(UIViewController *results) {
    UIView *tabs = find(results.view, ^BOOL(UIView *v) { return [NSStringFromClass(v.class) hasSuffix:@"HeaderTabsViewImpl"]; }, 400);
    return (UICollectionView *)find(tabs, ^BOOL(UIView *v) { return [v isKindOfClass:UICollectionView.class]; }, 40);
}

static UIPageViewController *pagesOf(UIViewController *vc) {
    if ([vc isKindOfClass:UIPageViewController.class]) return (UIPageViewController *)vc;
    for (UIViewController *c in vc.childViewControllers) {
        UIPageViewController *p = pagesOf(c);
        if (p) return p;
    }
    return nil;
}

// The page Viber shows now (Chats or Messages results).
static UIViewController *shownPage(UIViewController *results) {
    return pagesOf(results).viewControllers.firstObject;
}

static UITableView *tableOf(UIViewController *page) {
    UITableView *t = prop(page, @"tableView");
    if ([t isKindOfClass:UITableView.class]) return t;
    return (UITableView *)find(page.view, ^BOOL(UIView *v) { return [v isKindOfClass:UITableView.class]; }, 200);
}

static NSString *labelText(UIView *root) {
    UILabel *l = (UILabel *)find(root, ^BOOL(UIView *v) { return [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length; }, 40);
    return l.text;
}

NSArray<NSString *> *USearchScopes(UIViewController *results) {
    UICollectionView *cv = strip(results);
    NSInteger n = cv ? [cv.dataSource collectionView:cv numberOfItemsInSection:0] : 0;
    NSMutableArray *out = [NSMutableArray array];
    for (NSInteger i = 0; i < n; i++) {
        NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:0];
        UICollectionViewCell *cell = [cv cellForItemAtIndexPath:ip];
        if (!cell) { @try { cell = [cv.dataSource collectionView:cv cellForItemAtIndexPath:ip]; } @catch (NSException *e) {} }
        UIButton *b = (UIButton *)find(cell, ^BOOL(UIView *v) { return [v isKindOfClass:UIButton.class]; }, 20);
        NSString *t = [b titleForState:UIControlStateNormal] ?: b.titleLabel.text ?: labelText(cell);
        [out addObject:t ?: @""];
    }
    return out;
}

NSInteger USearchScope(UIViewController *results) {
    UIViewController *page = shownPage(results);
    UIPageViewController *p = pagesOf(results);
    UIViewController *owner = p.parentViewController;
    NSArray *all = prop(owner, @"viewControllers") ?: prop(owner, @"pages");
    if ([all isKindOfClass:NSArray.class]) {
        NSUInteger i = [all indexOfObjectIdenticalTo:page];
        if (i != NSNotFound) return (NSInteger)i;
    }
    UICollectionView *cv = strip(results);
    NSIndexPath *sel = cv.indexPathsForSelectedItems.firstObject;
    return sel ? sel.item : 0;
}

void USearchSetScope(UIViewController *results, NSInteger index) {
    UICollectionView *cv = strip(results);
    if (!cv || index < 0 || index >= [cv.dataSource collectionView:cv numberOfItemsInSection:0]) return;
    NSIndexPath *ip = [NSIndexPath indexPathForItem:index inSection:0];
    [cv selectItemAtIndexPath:ip animated:NO scrollPosition:UICollectionViewScrollPositionNone];
    if ([cv.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
}

#pragma mark - rows

static BOOL shown(UIView *v, UIView *cell) {
    for (UIView *p = v; p && p != cell; p = p.superview) if (p.hidden || p.alpha < 0.01) return NO;
    return v != nil;
}

static BOOL inside(UIView *v, UIView *cell, NSString *kind) {
    for (UIView *p = v.superview; p && p != cell; p = p.superview) {
        if ([kind isEqual:@"button"] ? [p isKindOfClass:UIButton.class] : [NSStringFromClass(p.class) containsString:kind]) return YES;
    }
    return NO;
}

static NSString *flat(NSString *t) {
    t = [t stringByReplacingOccurrencesOfString:@"￼" withString:@""];
    t = [[t componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    return [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

// Viber colors the match in its accent and the rest gray: a match is a run in a saturated color.
static BOOL vivid(UIColor *c, UITraitCollection *tc) {
    CGFloat h = 0, sat = 0, b = 0, a = 0;
    if (![[c resolvedColorWithTraitCollection:tc] getHue:&h saturation:&sat brightness:&b alpha:&a]) return NO;
    return sat > 0.3 && b > 0.2 && a > 0.3;
}

// The parts of a label Viber colors as the match, as ranges of its flattened text.
static NSArray<NSValue *> *marks(UILabel *l, NSString *text) {
    NSAttributedString *a = l.attributedText;
    if (!a.length) return @[];
    NSMutableArray *out = [NSMutableArray array];
    NSString *whole = a.string;
    NSInteger lead = (NSInteger)whole.length - (NSInteger)[whole stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length;
    [a enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, a.length) options:0 usingBlock:^(UIColor *c, NSRange r, BOOL *stop) {
        if (!c || !vivid(c, l.traitCollection)) return;
        // Same place in the flattened text when Viber's text has no line breaks or object marks.
        NSRange at = NSMakeRange(NSNotFound, 0);
        if (whole.length == text.length + (NSUInteger)MAX(lead, 0) && NSMaxRange(r) <= whole.length) {
            NSInteger loc = (NSInteger)r.location - MAX(lead, 0);
            if (loc >= 0 && (NSUInteger)loc + r.length <= text.length) at = NSMakeRange((NSUInteger)loc, r.length);
        }
        if (at.location == NSNotFound) {
            NSString *part = flat([whole substringWithRange:r]);
            at = part.length ? [text rangeOfString:part options:NSCaseInsensitiveSearch] : at;
        }
        if (at.location != NSNotFound) [out addObject:[NSValue valueWithRange:at]];
    }];
    return out;
}

static BOOL isBlank(UIImage *img) {
    enum { n = 16 };
    uint8_t px[n * n * 4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, n, n, 8, n * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, n, n), img.CGImage);
    CGContextRelease(ctx);
    for (int y = 4; y < 12; y++) for (int x = 4; x < 12; x++) for (int c = 0; c < 4; c++)
        if (abs(px[(y * n + x) * 4 + c] - px[(4 * n + 4) * 4 + c]) > 4) return NO;
    return YES;
}

static UIView *contentViewOf(UIView *cell) {
    UIView *c = [cell respondsToSelector:@selector(contentView)] ? [(id)cell contentView] : nil;
    return [c isKindOfClass:UIView.class] ? c : cell;
}

static UIImage *avatarOf(UIView *cell) {
    UIView *a = find(contentViewOf(cell), ^BOOL(UIView *v) {
        NSString *n = NSStringFromClass(v.class);
        return [n containsString:@"AvatarView"] && ![n containsString:@"Badge"];
    }, 60);
    if (!shown(a, cell) || a.bounds.size.width < 8) return nil;
    UIImageView *img = (UIImageView *)find(a, ^BOOL(UIView *v) { return [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && !v.hidden; }, 40);
    if (!img) return nil;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithBounds:a.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [a.layer renderInContext:c.CGContext];
    }];
    return isBlank(out) ? nil : out;
}

static NSMutableDictionary<NSString *, UIView *> *gPending;   // cells still loading a picture

// A result cell as {name, detail, detailMarks, verified, avatar, kind}, nil when it shows nothing.
static NSMutableDictionary *readCell(UIView *cell) {
    if (!cell || cell.hidden) return nil;
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:contentViewOf(cell)];
    BOOL verified = NO;
    for (NSUInteger i = 0; i < q.count && i < 120; i++) {
        UIView *v = q[i];
        if ([v isKindOfClass:UILabel.class] && flat(((UILabel *)v).text).length && shown(v, cell) && !inside(v, cell, @"button") && !inside(v, cell, @"Avatar"))
            [labels addObject:(UILabel *)v];
        if ([v isKindOfClass:UIImageView.class] && shown(v, cell) && [UImageSourceName(((UIImageView *)v).image) containsString:@"verified"]) verified = YES;
        // Lists inside a cell (the recent chats row) are read on their own.
        if (![v isKindOfClass:UICollectionView.class] || i == 0) [q addObjectsFromArray:v.subviews];
    }
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGPoint pa = [a convertPoint:CGPointZero toView:cell], pb = [b convertPoint:CGPointZero toView:cell];
        if (fabs(pa.y - pb.y) > 4) return pa.y < pb.y ? NSOrderedAscending : NSOrderedDescending;
        return pa.x < pb.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    if (!labels.count) return nil;
    NSString *name = flat(labels[0].attributedText.string ?: labels[0].text);
    NSMutableDictionary *d = [@{@"name": name, @"verified": @(verified), @"kind": NSStringFromClass(cell.class)} mutableCopy];
    // A row that shows more of its section: a button, without a picture.
    if ([NSStringFromClass(cell.class) hasSuffix:@"ViewMoreSearchCell"]) { d[@"button"] = @YES; return d; }
    if (labels.count > 1) {
        NSString *detail = flat(labels[1].attributedText.string ?: labels[1].text);
        d[@"detail"] = detail;
        d[@"detailMarks"] = marks(labels[1], detail);
    }
    UIImage *img = avatarOf(cell);
    if (img) d[@"avatar"] = img;
    else {
        if (!gPending) gPending = [NSMutableDictionary dictionary];
        if (gPending.count > 60) [gPending removeAllObjects];
        gPending[[NSString stringWithFormat:@"%@|%@", name, d[@"detail"] ?: @""]] = cell;
    }
    return d;
}

static UITableViewCell *cellAt(UITableView *tv, NSIndexPath *ip, CGFloat height) {
    UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
    if (!cell) {
        @try { cell = [tv.dataSource tableView:tv cellForRowAtIndexPath:ip]; } @catch (NSException *e) { return nil; }
        if (cell) { cell.frame = CGRectMake(0, 0, tv.bounds.size.width ?: 390, height); [cell layoutIfNeeded]; }
    }
    return cell;
}

static NSDictionary *rowOf(UITableView *tv, NSIndexPath *ip) {
    NSMutableDictionary *d = readCell(cellAt(tv, ip, 58));
    d[@"section"] = @(ip.section);
    d[@"row"] = @(ip.row);
    return d;
}

// Pictures that finished loading in cells read earlier, by "name|detail".
NSDictionary *USearchLoadedAvatars(void) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in gPending.allKeys) {
        UIImage *img = avatarOf(gPending[key]);
        if (img) { out[key] = img; [gPending removeObjectForKey:key]; }
    }
    return out;
}

static UIView *headerOf(UITableView *tv, NSInteger s) {
    UIView *h = [tv headerViewForSection:s];
    if (!h && [tv.delegate respondsToSelector:@selector(tableView:viewForHeaderInSection:)]) {
        @try { h = [tv.delegate tableView:tv viewForHeaderInSection:s]; } @catch (NSException *e) {}
    }
    return h;
}

static UIButton *moreButton(UIView *header) {
    UIButton *b = (UIButton *)find(header, ^BOOL(UIView *v) { return [v isKindOfClass:UIButton.class]; }, 40);
    for (UIView *p = b; p && p != header; p = p.superview) if (p.hidden || p.alpha < 0.01) return nil;
    return b.currentTitle.length || b.titleLabel.text.length ? b : nil;
}

// [{title, more, section, rows: [{name, detail, detailMarks, verified, avatar, kind, section, row}]}]
NSArray *USearchSections(UIViewController *results) {
    UITableView *tv = tableOf(shownPage(results));
    if (!tv.dataSource) return @[];
    UWatchTable(tv, results);
    NSMutableArray *out = [NSMutableArray array];
    NSInteger ns = [tv.dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [tv.dataSource numberOfSectionsInTableView:tv] : 1, total = 0;
    for (NSInteger s = 0; s < ns && total < 200; s++) {
        NSInteger nr = [tv.dataSource tableView:tv numberOfRowsInSection:s];
        if (!nr) continue;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSInteger i = 0; i < nr && total < 200; i++, total++) {
            NSDictionary *r = rowOf(tv, [NSIndexPath indexPathForRow:i inSection:s]);
            if (r) [rows addObject:r];
        }
        if (!rows.count) continue;
        UIView *h = headerOf(tv, s);
        UIButton *more = moreButton(h);
        NSMutableDictionary *sec = [@{@"section": @(s), @"rows": rows} mutableCopy];
        NSString *title = flat(labelText(h));
        if (more && [title isEqual:flat(more.currentTitle ?: more.titleLabel.text)]) title = nil;
        if (title.length) sec[@"title"] = title;
        if (more) sec[@"more"] = flat(more.currentTitle ?: more.titleLabel.text);
        [out addObject:sec];
    }
    return out;
}

static UISearchController *searchOf(UIViewController *results) {
    for (UIViewController *p = results; p; p = p.parentViewController ?: p.presentingViewController)
        if ([p isKindOfClass:UISearchController.class]) return (UISearchController *)p;
    return nil;
}

// Row counts per section and the list's height: changes when Viber fills or empties a page.
NSString *USearchShape(UIViewController *results) {
    UITableView *tv = tableOf(shownPage(results));
    if (!tv.dataSource) return @"";
    NSMutableString *out = [NSMutableString string];
    NSInteger ns = [tv.dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [tv.dataSource numberOfSectionsInTableView:tv] : 1;
    for (NSInteger s = 0; s < ns; s++) [out appendFormat:@"%ld,", (long)[tv.dataSource tableView:tv numberOfRowsInSection:s]];
    [out appendFormat:@"|%.0f", tv.contentSize.height];
    return out;
}

// {query, loading, empty}
NSDictionary *USearchState(UIViewController *results) {
    UIViewController *page = shownPage(results);
    UIView *none = prop(page, @"noContentView");
    if (![none isKindOfClass:UIView.class])
        none = find(page.view, ^BOOL(UIView *v) { return [NSStringFromClass(v.class) hasSuffix:@"NoContentView"]; }, 200);
    BOOL showing = none && !none.hidden && none.alpha > 0.01;
    UIView *loading = find(none, ^BOOL(UIView *v) { return [NSStringFromClass(v.class) hasSuffix:@"LoadingView"]; }, 40);
    UIView *empty = find(none, ^BOOL(UIView *v) { return [NSStringFromClass(v.class) hasSuffix:@"EmpyView"] || [NSStringFromClass(v.class) hasSuffix:@"EmptyView"]; }, 40);
    BOOL isEmpty = showing && shown(empty, none);
    return @{@"query": searchOf(results).searchBar.text ?: @"",
             @"loading": @(showing && !isEmpty && shown(loading, none)),   // Viber can leave its spinner under the empty view
             @"empty": @(isEmpty)};
}

void USearchOpen(UIViewController *results, NSInteger section, NSInteger row) {
    UITableView *tv = tableOf(shownPage(results));
    if (!tv || section >= tv.numberOfSections || row >= [tv numberOfRowsInSection:section]) return;
    NSIndexPath *ip = [NSIndexPath indexPathForRow:row inSection:section];
    if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
}

void USearchShowMore(UIViewController *results, NSInteger section) {
    UITableView *tv = tableOf(shownPage(results));
    UIButton *b = tv && section < tv.numberOfSections ? moreButton(headerOf(tv, section)) : nil;
    [b sendActionsForControlEvents:UIControlEventTouchUpInside];
}

// Viber fetches more results as its own list nears the end: scroll it there.
void USearchLoadMore(UIViewController *results) {
    UITableView *tv = tableOf(shownPage(results));
    if (!tv) return;
    CGFloat bottom = MAX(tv.contentSize.height + tv.adjustedContentInset.bottom - tv.bounds.size.height, -tv.adjustedContentInset.top);
    if (tv.contentOffset.y >= bottom - 1) return;
    [tv setContentOffset:CGPointMake(0, bottom) animated:NO];
    [tv layoutIfNeeded];
    if ([tv.delegate respondsToSelector:@selector(scrollViewDidScroll:)]) [tv.delegate scrollViewDidScroll:tv];
}

#pragma mark - suggestions

// With the field empty Viber shows suggestions instead: a title row, a row holding a scrolling
// list of recent chats, then a title row with Clear and the recent searches, all in one table.
static __weak UIViewController *gSuggest;

static UICollectionView *innerList(UITableViewCell *cell) {
    return (UICollectionView *)find(cell.contentView, ^BOOL(UIView *v) { return [v isKindOfClass:UICollectionView.class]; }, 40);
}

// [{title, action, section, row, kind: chats|rows, rows: [{name, detail, avatar, section, row, item}]}]
NSArray *USuggestGroups(UIViewController *vc) {
    UITableView *tv = tableOf(vc);
    if (!tv.dataSource) return @[];
    UWatchTable(tv, vc);
    NSMutableArray *groups = [NSMutableArray array];
    __block NSMutableDictionary *cur = nil;
    NSMutableDictionary *(^group)(void) = ^NSMutableDictionary *{
        if (!cur) { cur = [@{@"kind": @"rows", @"rows": [NSMutableArray array]} mutableCopy]; [groups addObject:cur]; }
        return cur;
    };
    NSInteger ns = [tv.dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [tv.dataSource numberOfSectionsInTableView:tv] : 1;
    for (NSInteger s = 0; s < ns; s++) {
        NSInteger nr = [tv.dataSource tableView:tv numberOfRowsInSection:s];
        for (NSInteger r = 0; r < nr && r < 100; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            UITableViewCell *cell = cellAt(tv, ip, 58);
            if (!cell || cell.hidden) continue;
            if ([NSStringFromClass(cell.class) containsString:@"TitleCell"]) {
                cur = nil;
                NSMutableDictionary *g = group();
                NSString *title = readCell(cell)[@"name"];
                if (title) g[@"title"] = title;
                UIButton *b = moreButton(cell);
                if (b) { g[@"action"] = flat(b.currentTitle ?: b.titleLabel.text); g[@"section"] = @(s); g[@"row"] = @(r); }
                continue;
            }
            UICollectionView *inner = innerList(cell);
            if (inner.dataSource) {
                NSMutableDictionary *g = group();
                g[@"kind"] = @"chats";
                NSInteger n = [inner.dataSource collectionView:inner numberOfItemsInSection:0];
                for (NSInteger k = 0; k < n && k < 30; k++) {
                    NSIndexPath *kp = [NSIndexPath indexPathForItem:k inSection:0];
                    UICollectionViewCell *c = [inner cellForItemAtIndexPath:kp];
                    if (!c) { @try { c = [inner.dataSource collectionView:inner cellForItemAtIndexPath:kp]; } @catch (NSException *e) {} [c layoutIfNeeded]; }
                    NSMutableDictionary *d = readCell(c);
                    if (!d) continue;
                    [d addEntriesFromDictionary:@{@"section": @(s), @"row": @(r), @"item": @(k)}];
                    [g[@"rows"] addObject:d];
                }
                continue;
            }
            NSMutableDictionary *d = readCell(cell);
            if (!d) continue;
            [d addEntriesFromDictionary:@{@"section": @(s), @"row": @(r), @"item": @(-1)}];
            [group()[@"rows"] addObject:d];
        }
    }
    return [groups filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"rows.@count > 0"]];
}

NSString *USuggestShape(UIViewController *vc) {
    UITableView *tv = tableOf(vc);
    if (!tv.dataSource) return @"";
    NSMutableString *out = [NSMutableString string];
    NSInteger ns = [tv.dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)] ? [tv.dataSource numberOfSectionsInTableView:tv] : 1;
    for (NSInteger s = 0; s < ns; s++) [out appendFormat:@"%ld,", (long)[tv.dataSource tableView:tv numberOfRowsInSection:s]];
    for (UITableViewCell *c in tv.visibleCells) {
        UICollectionView *inner = innerList(c);
        if (inner.dataSource) [out appendFormat:@"i%ld,", (long)[inner.dataSource collectionView:inner numberOfItemsInSection:0]];
    }
    [out appendFormat:@"|%.0f", tv.contentSize.height];
    return out;
}

void USuggestOpen(UIViewController *vc, NSInteger section, NSInteger row, NSInteger item) {
    UITableView *tv = tableOf(vc);
    if (!tv || section >= tv.numberOfSections || row >= [tv numberOfRowsInSection:section]) return;
    NSIndexPath *ip = [NSIndexPath indexPathForRow:row inSection:section];
    if (item >= 0) {
        UITableViewCell *cell = [tv cellForRowAtIndexPath:ip];
        if (!cell) { [tv scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionNone animated:NO]; [tv layoutIfNeeded]; cell = [tv cellForRowAtIndexPath:ip]; }
        UICollectionView *inner = innerList(cell);
        NSIndexPath *kp = [NSIndexPath indexPathForItem:item inSection:0];
        if (inner && item < [inner numberOfItemsInSection:0] && [inner.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)])
            [inner.delegate collectionView:inner didSelectItemAtIndexPath:kp];
        return;
    }
    if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
}

// The title row's button (Clear), as a tap on it.
void USuggestAction(UIViewController *vc, NSInteger section, NSInteger row) {
    UITableView *tv = tableOf(vc);
    if (!tv || section >= tv.numberOfSections || row >= [tv numberOfRowsInSection:section]) return;
    UITableViewCell *cell = cellAt(tv, [NSIndexPath indexPathForRow:row inSection:section], 42);
    [moreButton(cell) sendActionsForControlEvents:UIControlEventTouchUpInside];
}

// Viber's own swipe actions for a recent search, run against Viber's table.
UISwipeActionsConfiguration *USuggestSwipe(UIViewController *vc, NSInteger section, NSInteger row) {
    UITableView *tv = tableOf(vc);
    SEL sw = @selector(tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:);
    if (!tv || section >= tv.numberOfSections || row >= [tv numberOfRowsInSection:section] || ![tv.delegate respondsToSelector:sw]) return nil;
    UISwipeActionsConfiguration *cfg = nil;
    @try { cfg = ((id (*)(id, SEL, id, id))objc_msgSend)(tv.delegate, sw, tv, [NSIndexPath indexPathForRow:row inSection:section]); } @catch (NSException *e) { return nil; }
    if (!cfg.actions.count) return nil;
    NSMutableArray *actions = [NSMutableArray array];
    for (UIContextualAction *a in cfg.actions) {
        UIContextualAction *b = [UIContextualAction contextualActionWithStyle:a.style title:a.title
            handler:^(UIContextualAction *me, UIView *view, void (^done)(BOOL)) { if (a.handler) a.handler(a, tv, done); else done(NO); }];
        b.image = a.image;
        b.backgroundColor = a.backgroundColor;
        [actions addObject:b];
    }
    UISwipeActionsConfiguration *out = [UISwipeActionsConfiguration configurationWithActions:actions];
    out.performsFirstActionWithFullSwipe = NO;
    return out;
}

#pragma mark - hosting

UIViewController *USearchCard(UIViewController *results);   // SearchUI.swift

// Viber's results area under its tab strip: the screen's main subview.
static UIView *contentOf(UIViewController *results) {
    UIView *best = nil;
    for (UIView *v in results.view.subviews) {
        if (v.hidden || objc_getAssociatedObject(v, kCardKey)) continue;
        if (!best || v.bounds.size.height * v.bounds.size.width > best.bounds.size.height * best.bounds.size.width) best = v;
    }
    return best;
}

static void syncCard(UIViewController *results) {
    UIViewController *card = objc_getAssociatedObject(results, kCardKey);
    if (!card) return;
    UIView *content = contentOf(results);
    if (content && content != card.view) {
        CGRect f = content.frame;
        if (!CGRectEqualToRect(card.view.frame, f)) card.view.frame = f;
        if (!content.accessibilityElementsHidden) content.accessibilityElementsHidden = YES;
    }
    if (results.view.subviews.lastObject != card.view) [results.view bringSubviewToFront:card.view];
}

UIViewController *USuggestCard(UIViewController *suggestions);   // SearchUI.swift

static void addCard(UIViewController *results, UIViewController *(*make)(UIViewController *)) {
    if (objc_getAssociatedObject(results, kCardKey)) return;
    UIViewController *card = make(results);
    if (!card) return;
    objc_setAssociatedObject(results, kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(card.view, kCardKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [results addChildViewController:card];
    [results.view addSubview:card.view];
    [card didMoveToParentViewController:results];
    syncCard(results);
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

#pragma mark - development

void USearchDev(NSString *cmd) {
    UIViewController *r = gResults;
    if (!r && ![cmd isEqual:@"suggest"] && ![cmd hasPrefix:@"sopen="]) { UDevLog(@"search dev: no results screen"); return; }
    if ([cmd hasPrefix:@"scope="]) {
        USearchSetScope(r, [cmd substringFromIndex:6].integerValue);
        UDevLog([NSString stringWithFormat:@"search dev: scope set %@", [cmd substringFromIndex:6]]);
    } else if ([cmd isEqual:@"rows"]) {   // what the card reads: counts only, no names or messages
        NSMutableArray *parts = [NSMutableArray array];
        for (NSDictionary *sec in USearchSections(r)) {
            NSInteger pics = 0, details = 0, marked = 0, verified = 0;
            NSMutableSet *kinds = [NSMutableSet set];
            for (NSDictionary *x in sec[@"rows"]) {
                [kinds addObject:[x[@"kind"] componentsSeparatedByString:@"."].lastObject ?: @"?"];
                if (x[@"avatar"]) pics++;
                if ([x[@"detail"] length]) details++;
                if ([x[@"detailMarks"] count]) marked++;
                if ([x[@"verified"] boolValue]) verified++;
            }
            [parts addObject:[NSString stringWithFormat:@"[%@ %@ title=%@ more=%@ rows=%lu pics=%ld details=%ld marked=%ld verified=%ld]", sec[@"section"], [kinds.allObjects componentsJoinedByString:@","],
                              sec[@"title"] ? @"yes" : @"no", sec[@"more"] ? @"yes" : @"no", (unsigned long)[sec[@"rows"] count], (long)pics, (long)details, (long)marked, (long)verified]];
        }
        NSDictionary *st = USearchState(r);
        UDevLog([NSString stringWithFormat:@"search dev: rows loading=%@ empty=%@ query=%lu chars %@", st[@"loading"], st[@"empty"],
                 (unsigned long)[st[@"query"] length], [parts componentsJoinedByString:@" "]]);
    } else if ([cmd hasPrefix:@"open="] || [cmd hasPrefix:@"sopen="]) {   // taps a row of a native list, "section.item" (view only)
        BOOL sug = [cmd hasPrefix:@"s"];
        NSArray *p = [[cmd substringFromIndex:sug ? 6 : 5] componentsSeparatedByString:@"."];
        UIViewController *card = objc_getAssociatedObject(sug ? gSuggest : r, kCardKey);
        UICollectionView *cv = (UICollectionView *)find(card.view, ^BOOL(UIView *v) { return [v isKindOfClass:UICollectionView.class]; }, 20);
        NSIndexPath *ip = [NSIndexPath indexPathForItem:[p.lastObject integerValue] inSection:[p.firstObject integerValue]];
        BOOL ok = cv && ip.section < cv.numberOfSections && ip.item < [cv numberOfItemsInSection:ip.section];
        if (ok) [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
        UDevLog([NSString stringWithFormat:@"search dev: open %@", ok ? @"tapped" : @"no such row"]);
    } else if ([cmd isEqual:@"suggest"]) {   // counts only, no names
        NSMutableArray *parts = [NSMutableArray array];
        for (NSDictionary *g in USuggestGroups(gSuggest)) {
            NSInteger pics = 0;
            for (NSDictionary *x in g[@"rows"]) if (x[@"avatar"]) pics++;
            NSString *swipe = @"-";
            NSDictionary *first = [g[@"rows"] firstObject];
            if ([g[@"kind"] isEqual:@"rows"] && first) {
                NSMutableArray *t = [NSMutableArray array];
                for (UIContextualAction *a in USuggestSwipe(gSuggest, [first[@"section"] integerValue], [first[@"row"] integerValue]).actions) [t addObject:a.title ?: @"?"];
                swipe = [t componentsJoinedByString:@","];
            }
            [parts addObject:[NSString stringWithFormat:@"[%@ title=%@ action=%@ rows=%lu pics=%ld swipe=%@]", g[@"kind"], g[@"title"] ? @"yes" : @"no",
                              g[@"action"] ? @"yes" : @"no", (unsigned long)[g[@"rows"] count], (long)pics, swipe]];
        }
        UDevLog([@"search dev: suggest " stringByAppendingString:[parts componentsJoinedByString:@" "]]);
    } else if ([cmd isEqual:@"submit"]) {   // the keyboard's Search key
        UISearchController *sc = nil;
        for (UIViewController *p = r; p && !sc; p = p.parentViewController ?: p.presentingViewController)
            if ([p isKindOfClass:UISearchController.class]) sc = (UISearchController *)p;
        id<UISearchBarDelegate> d = sc.searchBar.delegate;
        if ([d respondsToSelector:@selector(searchBarSearchButtonClicked:)]) [d searchBarSearchButtonClicked:sc.searchBar];
        UDevLog([NSString stringWithFormat:@"search dev: submit sc=%@ delegate=%@", sc ? @"yes" : @"no", NSStringFromClass([(NSObject *)d class])]);
    } else if ([cmd isEqual:@"dump"]) {   // structure only: no names or messages
        UIViewController *page = shownPage(r);
        UITableView *tv = tableOf(page);
        NSMutableArray *lines = [NSMutableArray array];
        [lines addObject:[NSString stringWithFormat:@"search dev: scopes=[%@] shown=%ld page=%@ owner=%@ ds=%@ dl=%@", [USearchScopes(r) componentsJoinedByString:@","],
                          (long)USearchScope(r), NSStringFromClass(page.class), NSStringFromClass(pagesOf(r).parentViewController.class),
                          NSStringFromClass([(NSObject *)tv.dataSource class]), NSStringFromClass([(NSObject *)tv.delegate class])]];
        NSInteger ns = tv ? [tv.dataSource numberOfSectionsInTableView:tv] : 0;
        for (NSInteger s = 0; s < ns; s++) {
            NSInteger nr = [tv.dataSource tableView:tv numberOfRowsInSection:s];
            NSString *head = nil;
            if ([tv.delegate respondsToSelector:@selector(tableView:viewForHeaderInSection:)]) head = labelText([tv.delegate tableView:tv viewForHeaderInSection:s]);
            NSMutableSet *kinds = [NSMutableSet set];
            for (NSInteger i = 0; i < MIN(nr, 4); i++) {
                UITableViewCell *c = nil;
                @try { c = [tv.dataSource tableView:tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:i inSection:s]]; } @catch (NSException *e) {}
                if (c) [kinds addObject:NSStringFromClass(c.class)];
            }
            [lines addObject:[NSString stringWithFormat:@"  section %ld rows=%ld header=%@ cells=%@", (long)s, (long)nr, head ? @"yes" : @"no",
                              [kinds.allObjects componentsJoinedByString:@","]]];
        }
        UDevLog([lines componentsJoinedByString:@"\n"]);
        UDevTree(page.view, NSStringFromClass(page.class));
    }
}

void UInstallSearch(void) {
    if (!UPref(@"theme.search")) return;
    Class c = NSClassFromString(@"ViberSearch.ChatsListSearchResultsViewControllerImpl");
    if (!c) { ULOG(@"search: results controller missing"); return; }
    after(c, @selector(viewWillAppear:), ^(UIViewController *vc) { gResults = vc; addCard(vc, USearchCard); });
    after(c, @selector(viewDidLayoutSubviews), ^(UIViewController *vc) { syncCard(vc); });
    Class sc = NSClassFromString(@"ViberSearch.ChatsListSearchSuggestionsViewControllerImpl");
    after(sc, @selector(viewWillAppear:), ^(UIViewController *vc) { gSuggest = vc; addCard(vc, USuggestCard); });
    after(sc, @selector(viewDidLayoutSubviews), ^(UIViewController *vc) { syncCard(vc); });
    ULOG(@"search: Messages results on");
}

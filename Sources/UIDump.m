// SPDX-License-Identifier: GPL-3.0-or-later
// Development aid (launch argument -unslop.uidump YES): every screen that appears is
// written to Library/Caches/unslop-ui.txt as its view controller class and the view
// classes it is built from, so Viber's own controls can be told apart from UIKit ones.
// Class names and sizes only, never text or anything about the user.
#import <objc/runtime.h>
#import "Unslop.h"

static dispatch_queue_t gQueue;
static NSString *gPath;

// The file is opened (and emptied) the first time anything is written or the dump is
// installed, whichever comes first, so log lines from early hooks are kept too.
static BOOL ready(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (![NSUserDefaults.standardUserDefaults boolForKey:@"unslop.uidump"]) return;
        gQueue = dispatch_queue_create("unslop.uidump", DISPATCH_QUEUE_SERIAL);
        gPath = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/unslop-ui.txt"];
        [NSFileManager.defaultManager createFileAtPath:gPath contents:nil attributes:nil];
    });
    return gQueue != nil;
}

static void writeLine(NSString *line) {
    dispatch_async(gQueue, ^{
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:gPath];
        [h seekToEndOfFile];
        [h writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    });
}

static BOOL isSystemClass(NSString *n) {
    for (NSString *p in @[@"UI", @"_UI", @"CA", @"_", @"WK", @"PU", @"PX", @"AV", @"MK", @"SK"])
        if ([n hasPrefix:p]) return YES;
    return NO;
}

static void walk(UIView *v, NSCountedSet *own, NSMutableDictionary *sizes, NSCountedSet *kit, int depth) {
    if (depth > 40 || v.hidden || v.alpha < 0.01) return;
    NSString *n = NSStringFromClass(v.class);
    if (isSystemClass(n)) {
        // The UIKit building blocks that matter for a native look.
        for (Class c in @[UITableView.class, UICollectionView.class, UINavigationBar.class, UITabBar.class,
                          UIToolbar.class, UISearchBar.class, UITextField.class, UITextView.class,
                          UIButton.class, UISwitch.class, UISegmentedControl.class, UIVisualEffectView.class])
            if ([v isKindOfClass:c]) { [kit addObject:NSStringFromClass(c)]; break; }
    } else {
        [own addObject:n];
        if (!sizes[n]) sizes[n] = [NSString stringWithFormat:@"%.0fx%.0f", v.bounds.size.width, v.bounds.size.height];
    }
    for (UIView *s in v.subviews) walk(s, own, sizes, kit, depth + 1);
}

static NSString *counted(NSCountedSet *set, NSDictionary *sizes) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *n in [set.allObjects sortedArrayUsingSelector:@selector(compare:)]) {
        NSUInteger k = [set countForObject:n];
        NSString *sz = sizes[n] ? [@" " stringByAppendingString:sizes[n]] : @"";
        [parts addObject:k > 1 ? [NSString stringWithFormat:@"%@ x%lu%@", n, (unsigned long)k, sz]
                               : [NSString stringWithFormat:@"%@%@", n, sz]];
    }
    return [parts componentsJoinedByString:@", "];
}

// What a view paints itself: its background's alpha and its corner radius.
static NSString *looks(UIView *v) {
    NSString *s = @"";
    CGFloat a = 0;
    if (v.backgroundColor && [v.backgroundColor getRed:NULL green:NULL blue:NULL alpha:&a] && a > 0)
        s = [s stringByAppendingFormat:@" bg=%.2f", a];
    if (v.layer.cornerRadius > 0) s = [s stringByAppendingFormat:@" r=%.0f", v.layer.cornerRadius];
    if (v.layer.borderWidth > 0) s = [s stringByAppendingFormat:@" border=%.1f", v.layer.borderWidth];
    if (v.layer.mask) s = [s stringByAppendingString:@" masked"];
    if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image) {
        UIImage *img = ((UIImageView *)v).image;   // asset names only, never user pictures
        s = [s stringByAppendingFormat:@" img=%.0fx%.0f%@%@", img.size.width, img.size.height, img.isSymbolImage ? @" sym" : @"",
             UImageSourceName(img) ? [@" " stringByAppendingString:UImageSourceName(img)] : @""];
    }
    if (v.layer.sublayers.count && ![v isKindOfClass:UIImageView.class]) {
        NSUInteger own = 0;
        NSMutableArray *kinds = [NSMutableArray array];
        for (CALayer *l in v.layer.sublayers) if (!l.delegate) { own++; [kinds addObject:NSStringFromClass(l.class)]; }
        if (own) s = [s stringByAppendingFormat:@" layers=%@", [kinds componentsJoinedByString:@","]];
    }
    return s;
}

// -unslop.uitree <view controller class>: that screen's view tree with frames, cells as one line.
static void tree(UIView *v, int depth, NSMutableArray *out) {
    if (out.count > 400 || depth > 24) return;
    CGRect f = v.frame;
    NSString *extra = @"";
    if ([v isKindOfClass:UIScrollView.class]) {
        UIScrollView *sv = (UIScrollView *)v;
        extra = [NSString stringWithFormat:@" inset=%.0f/%.0f adj=%.0f off=%.0f", sv.contentInset.top, sv.contentInset.bottom,
                 sv.adjustedContentInset.top, sv.contentOffset.y];
        if ([v isKindOfClass:UITableView.class] && ((UITableView *)v).tableHeaderView)
            extra = [extra stringByAppendingFormat:@" header=%@", NSStringFromClass(((UITableView *)v).tableHeaderView.class)];
    }
    [out addObject:[NSString stringWithFormat:@"%@%@ %.0f,%.0f %.0fx%.0f%@%@%@", [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0],
                    NSStringFromClass(v.class), f.origin.x, f.origin.y, f.size.width, f.size.height,
                    v.hidden ? @" HIDDEN" : @"", v.alpha < 0.01 ? @" A0" : @"", [extra stringByAppendingString:looks(v)]]];
    // One cell of each kind is shown whole.
    if ([v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class]) {
        NSString *mark = [@"cell:" stringByAppendingString:NSStringFromClass(v.class)];
        if ([out containsObject:mark]) return;
        [out addObject:mark];
    }
    for (UIView *s in v.subviews) tree(s, depth + 1, out);
}

static void dumpScreen(UIViewController *vc) {
    NSString *want = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.uitree"];
    if (want && [NSStringFromClass(vc.class) isEqualToString:want]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSMutableArray *out = [NSMutableArray array];
            tree(vc.view, 0, out);
            if (vc.navigationController) tree(vc.navigationController.navigationBar, 0, out);   // title view, bar buttons
            [out filterUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF BEGINSWITH 'cell:'"]];
            NSMutableArray *kids = [NSMutableArray array];
            for (UIViewController *c in vc.childViewControllers) [kids addObject:NSStringFromClass(c.class)];
            writeLine([NSString stringWithFormat:@"## tree %@ children=%@ left=%lu right=%lu\n%@", want, [kids componentsJoinedByString:@","],
                       (unsigned long)vc.navigationItem.leftBarButtonItems.count, (unsigned long)vc.navigationItem.rightBarButtonItems.count,
                       [out componentsJoinedByString:@"\n"]]);
        });
    }
    // Let the screen finish its layout first.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *root = vc.view;
        if (!root.window) return;
        NSCountedSet *own = [NSCountedSet set], *kit = [NSCountedSet set];
        NSMutableDictionary *sizes = [NSMutableDictionary dictionary];
        walk(root, own, sizes, kit, 0);
        NSString *presented = vc.presentingViewController ? @" (presented)" : @"";
        NSMutableArray *chain = [NSMutableArray array];
        for (Class c = class_getSuperclass(vc.class); c && chain.count < 4; c = class_getSuperclass(c)) [chain addObject:NSStringFromClass(c)];
        NSMutableArray *tables = [NSMutableArray array];
        NSMutableArray *queue = [NSMutableArray arrayWithObject:root];
        while (queue.count) {
            UIView *v = queue.firstObject; [queue removeObjectAtIndex:0];
            if ([v isKindOfClass:UITableView.class])
                [tables addObject:[NSString stringWithFormat:@"%@ style=%ld", NSStringFromClass(v.class), (long)((UITableView *)v).style]];
            [queue addObjectsFromArray:v.subviews];
        }
        presented = [presented stringByAppendingFormat:@" super=%@ tables=[%@]", [chain componentsJoinedByString:@">"], [tables componentsJoinedByString:@"; "]];
        writeLine([NSString stringWithFormat:@"== %@%@ nav=%@\n   viber: %@\n   uikit: %@",
                   NSStringFromClass(vc.class), presented,
                   vc.navigationController ? NSStringFromClass(vc.navigationController.class) : @"-",
                   counted(own, sizes), counted(kit, @{})]);
    });
}

void UInstallUIDump(void) {
    if (!ready()) return;
    Method m = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
    void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIViewController *vc, BOOL animated) {
        orig(vc, @selector(viewDidAppear:), animated);
        NSString *n = NSStringFromClass(vc.class);
        // Containers say little on their own; their children report themselves.
        if (![n hasPrefix:@"UI"] || [n isEqualToString:@"UIAlertController"]) dumpScreen(vc);
    }));
    // -unslop.classinfo <class>: its ivars, properties and methods (names and types only).
    NSString *ci = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.classinfo"];
    Class info = ci ? NSClassFromString(ci) : Nil;
    if (info) {
        NSMutableArray *lines = [NSMutableArray array];
        unsigned int n = 0;
        Ivar *iv = class_copyIvarList(info, &n);
        for (unsigned int i = 0; i < n; i++) [lines addObject:[NSString stringWithFormat:@"ivar %s %s", ivar_getName(iv[i]), ivar_getTypeEncoding(iv[i])]];
        free(iv);
        objc_property_t *pr = class_copyPropertyList(info, &n);
        for (unsigned int i = 0; i < n; i++) [lines addObject:[NSString stringWithFormat:@"prop %s %s", property_getName(pr[i]), property_getAttributes(pr[i])]];
        free(pr);
        Method *ms = class_copyMethodList(info, &n);
        for (unsigned int i = 0; i < n; i++) [lines addObject:[NSString stringWithFormat:@"method %@ %s", NSStringFromSelector(method_getName(ms[i])), method_getTypeEncoding(ms[i])]];
        free(ms);
        ms = class_copyMethodList(object_getClass(info), &n);
        for (unsigned int i = 0; i < n; i++) [lines addObject:[NSString stringWithFormat:@"classmethod %@ %s", NSStringFromSelector(method_getName(ms[i])), method_getTypeEncoding(ms[i])]];
        free(ms);
        writeLine([NSString stringWithFormat:@"## class %@ < %@\n%@", ci, NSStringFromClass(class_getSuperclass(info)), [lines componentsJoinedByString:@"\n"]]);
    }
    ULOG(@"ui dump on");
}

// One line in Library/Caches/unslop-ui.txt, only while -unslop.uidump is on: for
// development notes that the device console cannot show.
void UDevLog(NSString *line) {
    if (ready()) writeLine([@"-- " stringByAppendingString:line]);
}

// A view's tree in the same file, only while the UI dump is on.
void UDevTree(UIView *v, NSString *title) {
    if (!ready() || !v) return;
    NSMutableArray *out = [NSMutableArray array];
    tree(v, 0, out);
    [out filterUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF BEGINSWITH 'cell:'"]];
    writeLine([NSString stringWithFormat:@"## tree %@\n%@", title, [out componentsJoinedByString:@"\n"]]);
}

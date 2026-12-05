// SPDX-License-Identifier: GPL-3.0-or-later
// Development aid (launch argument -unslop.uidump YES): every screen that appears is
// written to Library/Caches/unslop-ui.txt as its view controller class and the view
// classes it is built from, so Viber's own controls can be told apart from UIKit ones.
// Class names and sizes only, never text or anything about the user.
#import <objc/runtime.h>
#import "Unslop.h"

static dispatch_queue_t gQueue;
static NSString *gPath;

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

static void dumpScreen(UIViewController *vc) {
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
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"unslop.uidump"]) return;
    gQueue = dispatch_queue_create("unslop.uidump", DISPATCH_QUEUE_SERIAL);
    gPath = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/unslop-ui.txt"];
    [NSFileManager.defaultManager createFileAtPath:gPath contents:nil attributes:nil];
    Method m = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
    void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIViewController *vc, BOOL animated) {
        orig(vc, @selector(viewDidAppear:), animated);
        NSString *n = NSStringFromClass(vc.class);
        // Containers say little on their own; their children report themselves.
        if (![n hasPrefix:@"UI"] || [n isEqualToString:@"UIAlertController"]) dumpScreen(vc);
    }));
    ULOG(@"ui dump on");
}

// One line in Library/Caches/unslop-ui.txt, only while -unslop.uidump is on: for
// development notes that the device console cannot show.
void UDevLog(NSString *line) {
    if (gQueue) writeLine([@"-- " stringByAppendingString:line]);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Development aid (launch argument -unslop.devscript "step;step;..."): drives the app from
// inside, for checks on a device when no UI automation is available. Steps:
//   wait:S        pause S seconds
//   tab:N         select tab N
//   snap:NAME     save the screen to Library/Caches/unslop-snap-NAME.png
//   calls:CMD     Native calls: filter=All|Missed|Viber|Viber Out, contacts, recents
//   more:CMD      Native settings tab: open=<row title>, profile (view only), back
//   row:TITLE     open the row with this title in the top screen's table (navigation rows only)
//   pop           go back one screen
//   toggle:T=on|off  Native settings pages: flip the switch of row T (local settings only)
//   state:T       log the switch state of row T as Viber's own page has it
// Nothing here taps rows, calls, sends or edits anything.
#import <objc/message.h>
#import "Unslop.h"

static UIWindow *keyWindow(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) if (w.isKeyWindow) return w;
    }
    return nil;
}

static UITabBarController *tabs(UIViewController *vc) {
    if ([vc isKindOfClass:UITabBarController.class]) return (UITabBarController *)vc;
    for (UIViewController *c in vc.childViewControllers) { UITabBarController *t = tabs(c); if (t) return t; }
    return nil;
}

static void snap(NSString *name) {
    UIWindow *w = keyWindow();
    if (!w) return;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithBounds:w.bounds] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:YES];
    }];
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    [UIImagePNGRepresentation(img) writeToURL:[dir URLByAppendingPathComponent:[NSString stringWithFormat:@"unslop-snap-%@.png", name]] atomically:YES];
    UDevLog([NSString stringWithFormat:@"devscript: snap %@", name]);
}

static UIViewController *topVC(void) {
    UIViewController *t = tabs(keyWindow().rootViewController).selectedViewController;
    if ([t isKindOfClass:UINavigationController.class]) t = ((UINavigationController *)t).topViewController;
    return t;
}

static UITableView *tableIn(UIView *v) {
    if ([v isKindOfClass:UITableView.class]) return (UITableView *)v;
    for (UIView *s in v.subviews) { UITableView *t = tableIn(s); if (t) return t; }
    return nil;
}

static BOOL hasText(UIView *v, NSString *t) {
    if ([v isKindOfClass:UILabel.class] && [((UILabel *)v).text isEqual:t]) return YES;
    for (UIView *s in v.subviews) if (hasText(s, t)) return YES;
    return NO;
}

static void openRow(NSString *title) {
    UITableView *tv = tableIn(topVC().view);
    if (!tv) { UDevLog(@"devscript: no table"); return; }
    for (NSInteger s = 0; s < tv.numberOfSections; s++)
        for (NSInteger r = 0; r < [tv numberOfRowsInSection:s]; r++) {
            NSIndexPath *ip = [NSIndexPath indexPathForRow:r inSection:s];
            UITableViewCell *c = [tv.dataSource tableView:tv cellForRowAtIndexPath:ip];
            if (!hasText(c, title)) continue;
            if ([tv.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) [tv.delegate tableView:tv didSelectRowAtIndexPath:ip];
            return;
        }
    UDevLog(@"devscript: no such row");
}

static void toggleRow(NSString *arg, BOOL change) {
    NSArray *kv = [arg componentsSeparatedByString:@"="];
    UIViewController *vc = topVC();
    for (NSDictionary *sec in USettingsPageSections(vc)) for (NSDictionary *r in sec[@"rows"]) {
        if (![r[@"title"] isEqual:kv[0]] || !r[@"switch"]) continue;
        if (change && kv.count > 1) USettingsPageToggle(vc, [r[@"section"] integerValue], [r[@"row"] integerValue], [kv[1] isEqual:@"on"]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            for (NSDictionary *s2 in USettingsPageSections(vc)) for (NSDictionary *r2 in s2[@"rows"])
                if ([r2[@"title"] isEqual:kv[0]]) UDevLog([NSString stringWithFormat:@"devscript: switch %@ = %@", kv[0], r2[@"switch"]]);
        });
        return;
    }
    UDevLog(@"devscript: no such switch");
}

static void run(NSArray<NSString *> *steps, NSUInteger i) {
    if (i >= steps.count) { UDevLog(@"devscript: done"); return; }
    NSString *step = [steps[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSRange colon = [step rangeOfString:@":"];
    NSString *op = colon.location == NSNotFound ? step : [step substringToIndex:colon.location];
    NSString *arg = colon.location == NSNotFound ? @"" : [step substringFromIndex:colon.location + 1];
    double delay = 0.6;
    if ([op isEqual:@"wait"]) delay = arg.doubleValue;
    else if ([op isEqual:@"tab"]) {
        UITabBarController *t = tabs(keyWindow().rootViewController);
        NSUInteger n = (NSUInteger)arg.integerValue;
        if (t && n < t.viewControllers.count) {
            UIViewController *target = t.viewControllers[n];
            if (![t.delegate respondsToSelector:@selector(tabBarController:shouldSelectViewController:)] || [t.delegate tabBarController:t shouldSelectViewController:target]) {
                t.selectedViewController = target;
                if ([t.delegate respondsToSelector:@selector(tabBarController:didSelectViewController:)]) [t.delegate tabBarController:t didSelectViewController:target];
            }
        }
    } else if ([op isEqual:@"snap"]) snap(arg);
    else if ([op isEqual:@"calls"]) UCallsDev(arg);
    else if ([op isEqual:@"more"]) UMoreDev(arg);
    else if ([op isEqual:@"row"]) openRow(arg);
    else if ([op isEqual:@"toggle"]) toggleRow(arg, YES);
    else if ([op isEqual:@"state"]) toggleRow(arg, NO);
    else if ([op isEqual:@"pop"]) [topVC().navigationController popViewControllerAnimated:NO];
    UDevLog([NSString stringWithFormat:@"devscript: %@ top=%@", step, NSStringFromClass(topVC().class)]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ run(steps, i + 1); });
}

void UInstallDevScript(void) {
    NSString *script = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.devscript"];
    if (!script.length) return;
    NSArray *steps = [script componentsSeparatedByString:@";"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ run(steps, 0); });
}

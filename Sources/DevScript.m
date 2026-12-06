// SPDX-License-Identifier: GPL-3.0-or-later
// Development aid (launch argument -unslop.devscript "step;step;..."): drives the app from
// inside, for checks on a device when no UI automation is available. Steps:
//   wait:S        pause S seconds
//   tab:N         select tab N
//   snap:NAME     save the screen to Library/Caches/unslop-snap-NAME.png
//   calls:CMD     Native calls: filter=All|Missed|Viber|Viber Out, contacts, recents
//   more:CMD      Native settings tab: open=<row title>, profile (view only), back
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
    UDevLog([NSString stringWithFormat:@"devscript: %@", step]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ run(steps, i + 1); });
}

void UInstallDevScript(void) {
    NSString *script = [NSUserDefaults.standardUserDefaults stringForKey:@"unslop.devscript"];
    if (!script.length) return;
    NSArray *steps = [script componentsSeparatedByString:@";"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ run(steps, 0); });
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Master switch ("Unslop Enabled") and crash-loop protection (safe mode).
//
// Every launch is counted at the very start of installAll. The count is cleared once the
// launch has clearly survived: 15 seconds after Viber becomes active, when the user leaves
// Viber, or 3 seconds after a background launch (push, refresh) that never became active,
// so system wake-ups that are suspended and later ended by iOS do not count as crashes.
// When three launches in a row end before that (Viber closing right after launch), the next
// launch starts in safe mode: Unslop is switched off, no hooks are installed, and once the
// UI is up an alert offers to turn it back on.
//
// While Unslop is off (by the switch or by safe mode) only the settings button and the
// touch lock are installed, so the settings stay reachable. The Siri stub, the app group
// fallback and a pending chat restore still run: a re-signed Viber cannot start without
// the first two, and the restore was started by the user.
//
// Testing without crashing Viber: launch with -unslop.safemode YES (launch argument only,
// never stored) to start as if Viber had closed early three times.
#import "Unslop.h"
#import <objc/runtime.h>

static NSString *const kLaunches = @"unslop.safe.launches";  // launches not cleared yet
static NSString *const kNotice = @"unslop.safe.notice";      // safe mode alert not answered yet
static const NSInteger kLimit = 3;

static NSInteger gPrevious;           // launches not cleared before this one
static BOOL gCleared, gSeenActive, gArmed;

static NSUserDefaults *D(void) { return NSUserDefaults.standardUserDefaults; }

static void clearCount(NSString *why) {
    if (gCleared) return;
    gCleared = YES;
    [D() setInteger:0 forKey:kLaunches];
    ULOG(@"safe mode: launch counter cleared (%@)", why);
}

void USafeModeRecordLaunch(void) {
    NSInteger n = MAX(0, [D() integerForKey:kLaunches]);
    NSDictionary *args = [D() volatileDomainForName:NSArgumentDomain];
    if ([args[@"unslop.safemode"] boolValue]) {
        n = kLimit;
        ULOG(@"safe mode: forced by launch argument");
    }
    gPrevious = n;
    [D() setInteger:n + 1 forKey:kLaunches];
    [D() synchronize];   // on disk before anything that could crash
    ULOG(@"safe mode: launch recorded (%ld early exits before it)", (long)n);

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    NSOperationQueue *main = NSOperationQueue.mainQueue;
    [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:main
                usingBlock:^(NSNotification *note) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (!gSeenActive && UIApplication.sharedApplication.applicationState == UIApplicationStateBackground)
                clearCount(@"background launch");
        });
    }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:main
                usingBlock:^(NSNotification *note) {
        gSeenActive = YES;
        if (gArmed) return;
        gArmed = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            clearCount(@"active for 15 s");
        });
    }];
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:main
                usingBlock:^(NSNotification *note) {
        if (gSeenActive) clearCount(@"left Viber");
    }];
}

#pragma mark - safe mode alert

static UIWindow *gAlertWindow;

static UIWindowScene *activeScene(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive)
            return (UIWindowScene *)s;
    return nil;
}

static void answer(BOOL turnOn) {
    [D() removeObjectForKey:kNotice];
    if (turnOn) UPrefSet(@"enabled", YES);
    ULOG(@"safe mode: %@", turnOn ? @"turned back on, applies at next launch" : @"kept off");
    // Removed once the alert has finished animating away.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gAlertWindow.hidden = YES;
        gAlertWindow = nil;
    });
}

// Shown in its own window above Viber, so it never gets in the way of Viber's own screens.
static void presentAlert(int attempt) {
    if (gAlertWindow || ![D() boolForKey:kNotice]) return;
    UIWindowScene *scene = activeScene();
    if (!scene) {
        if (attempt < 30)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                presentAlert(attempt + 1);
            });
        return;
    }
    UIWindow *w = [[UIWindow alloc] initWithWindowScene:scene];
    w.windowLevel = UIWindowLevelAlert + 1;
    w.backgroundColor = UIColor.clearColor;
    w.rootViewController = UIViewController.new;
    w.rootViewController.view.backgroundColor = UIColor.clearColor;
    w.hidden = NO;
    gAlertWindow = w;

    NSString *msg = [NSString stringWithFormat:@"Unslop started in safe mode after Viber closed unexpectedly %ld times. "
                     "Turning it back on takes effect the next time Viber opens.", (long)kLimit];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Safe mode" message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Keep off" style:UIAlertActionStyleCancel
                                        handler:^(UIAlertAction *x) { answer(NO); }]];
    UIAlertAction *on = [UIAlertAction actionWithTitle:@"Turn Unslop back on" style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *x) { answer(YES); }];
    [a addAction:on];
    a.preferredAction = on;
    [w.rootViewController presentViewController:a animated:YES completion:nil];
    ULOG(@"safe mode: alert shown");
}

static void showAlertWhenReady(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                presentAlert(0);
            });
        }];
    });
}

BOOL USafeModeSkipHooks(void) {
    BOOL enabled = UPref(@"enabled");
    if (enabled && gPrevious >= kLimit) {
        UPrefSet(@"enabled", NO);
        [D() setBool:YES forKey:kNotice];
        [D() setInteger:1 forKey:kLaunches];   // this launch still counts until it is cleared
        [D() synchronize];
        ULOG(@"safe mode: on after %ld early exits in a row, Unslop switched off, hooks not installed", (long)gPrevious);
        showAlertWhenReady();
        return YES;
    }
    if (enabled) return NO;
    // Off. Ask again if a safe mode alert was never answered (Viber closed before it showed).
    if ([D() boolForKey:kNotice]) {
        ULOG(@"safe mode: alert not answered yet, asking again");
        showAlertWhenReady();
    }
    ULOG(@"Unslop off: hooks not installed");
    return YES;
}

#pragma mark - settings button only

static BOOL isMainTabBar(UITabBarController *t) {
    return [NSStringFromClass(t.class) containsString:@"RotatableTabBarController"];
}

static UITabBarController *findMainTabBar(UIViewController *vc, int depth) {
    if (!vc || depth > 6) return nil;
    if ([vc isKindOfClass:UITabBarController.class] && isMainTabBar((UITabBarController *)vc))
        return (UITabBarController *)vc;
    for (UIViewController *c in vc.childViewControllers) {
        UITabBarController *t = findMainTabBar(c, depth + 1);
        if (t) return t;
    }
    return findMainTabBar(vc.presentedViewController, depth + 1);
}

// The same floating settings button as usual, without Tabs.m's tab bar changes.
void UInstallSettingsEntry(void) {
    Class tb = UITabBarController.class;
    SEL s = @selector(setViewControllers:animated:);
    Method m = class_getInstanceMethod(tb, s);
    if (m) {
        void (*orig)(id, SEL, NSArray *, BOOL) = (void *)method_getImplementation(m);
        class_replaceMethod(tb, s, imp_implementationWithBlock(^(UITabBarController *t, NSArray *vcs, BOOL a) {
            orig(t, s, vcs, a);
            if (isMainTabBar(t)) UInstallSettingsGesture(t);
        }), method_getTypeEncoding(m));
    }
    // Also look for the tab bar whenever Viber becomes active, in case it was set up some other way.
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                UITabBarController *t = findMainTabBar(w.rootViewController, 0);
                if (t) UInstallSettingsGesture(t);
            }
        }
    }];
    ULOG(@"settings button only (hooks off)");
}

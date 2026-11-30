// SPDX-License-Identifier: GPL-3.0-or-later
// Unslop - runtime tweak for Viber iOS 29.6.0. No Substrate needed:
// plain ObjC runtime method replacement, so it works as a sideloaded dylib.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <malloc/malloc.h>

#import "Unslop.h"
#define replaceMethod UReplace

// ---- config -------------------------------------------------------------
// Growthbook feature switchers (class-name substrings) forced to isEnabled=NO.
static NSArray<NSString *> *KilledSwitchers(void) {
    return @[@"BannerAdsPlatform", @"ChatListAdClickers", @"ChatListAdPosition",
             @"AdsBigNativeChatListPlacement", @"AdsChatListBigLayoutCapping",
             @"AdsChatListExtraRequestInSession", @"AdsMediaViewSmallPlacements",
             @"AdsDatingFeedPosition", @"AdsExploreRefresh", @"AdsSearchScreen",
             @"LensesAdsFeature", @"SearchChatGPTEntrypoint", @"SearchChatGPTResultsBanner"];
}
// ------------------------------------------------------------------------

BOOL UReplace(Class c, SEL s, BOOL meta, id blk) {
    if (!c) return NO;
    Method m = meta ? class_getClassMethod(c, s) : class_getInstanceMethod(c, s);
    if (!m) { ULOG(@"missing %@ -%@", NSStringFromClass(c), NSStringFromSelector(s)); return NO; }
    Class target = meta ? object_getClass(c) : c;
    class_replaceMethod(target, s, imp_implementationWithBlock(blk), method_getTypeEncoding(m));
    return YES;
}

static BOOL nameHits(NSString *name, NSArray<NSString *> *needles) {
    for (NSString *n in needles) if ([name containsString:n]) return YES;
    return NO;
}

#pragma mark - Ads

static void hookAds(void) {
    for (NSString *cn in @[@"_TtC12ViberAdsCore26BaseChatListAdsManagerImpl",
                           @"_TtC12ViberAdsCore26MainChatListAdsManagerImpl",
                           @"_TtC12ViberAdsCore27BusinessInboxAdsManagerImpl"]) {
        Class c = NSClassFromString(cn);
        replaceMethod(c, @selector(isFeatureEnabled), NO, ^BOOL(id s) { return NO; });
        replaceMethod(c, NSSelectorFromString(@"isAdLoaded"), NO, ^BOOL(id s) { return NO; });
        replaceMethod(c, NSSelectorFromString(@"currentAdUpdates"), NO, ^id(id s) { return @{}; });
        replaceMethod(c, NSSelectorFromString(@"placeholderUpdates"), NO, ^id(id s) { return @{}; });
        replaceMethod(c, NSSelectorFromString(@"sendAdRequestIfNeededWithViewController:"), NO,
                      ^(id s, id vc) {});
    }
    // Any remaining ad views: collapse.
    for (NSString *cn in @[@"_TtC12ViberAdsCore10ListAdView", @"_TtC12ViberAdsCore13ListAdBigView"]) {
        Class c = NSClassFromString(cn);
        replaceMethod(c, @selector(didMoveToWindow), NO, ^(UIView *v) {
            v.hidden = YES; v.alpha = 0;
        });
        replaceMethod(c, @selector(sizeThatFits:), NO, ^CGSize(UIView *v, CGSize z) { return CGSizeZero; });
        replaceMethod(c, @selector(intrinsicContentSize), NO, ^CGSize(UIView *v) { return CGSizeZero; });
    }
    // Feature switchers for ad placements and ChatGPT upsells.
    unsigned int n = 0; Class *all = objc_copyClassList(&n);
    int hit = 0;
    for (unsigned int i = 0; i < n; i++) {
        NSString *name = NSStringFromClass(all[i]);
        if (![name hasSuffix:@"FeatureSwitcherImpl"] || !nameHits(name, KilledSwitchers())) continue;
        if (!class_getInstanceMethod(all[i], NSSelectorFromString(@"isEnabled"))) continue;  // Swift-only switcher, not reachable
        if (replaceMethod(all[i], NSSelectorFromString(@"isEnabled"), NO, ^BOOL(id s) { return NO; })) hit++;
    }
    free(all);
    ULOG(@"ads hooked, %d switchers off", hit);
}

#pragma mark - Promo banners / nags

static void hookPromos(void) {
    Class p = NSClassFromString(@"VIBRemoteBannerPresenter");
    replaceMethod(p, @selector(showBanner:animated:), YES, ^(id c, id b, BOOL a) {});
    replaceMethod(p, @selector(presentBannerView:withPresenter:animated:), YES, ^(id c, id v, id pr, BOOL a) {});
    Class f = NSClassFromString(@"_TtC11ViberChatUI22ChatGPTLoginFooterView");
    replaceMethod(f, @selector(didMoveToWindow), NO, ^(UIView *v) { v.hidden = YES; });
    ULOG(@"promos hooked");
}

#pragma mark - Incoming typing indicators (display only)

static void hookTyping(void) {
    Class c = NSClassFromString(@"_TtC11ViberChatUI17TypingManagerImpl");
    replaceMethod(c, NSSelectorFromString(@"handleMemberIsTypingWithMemberID:isSecret:isDating:isActive:deviceName:activityType:"), NO,
                  ^(id s, id m, BOOL a, BOOL b, BOOL d, id n, long long t) {});
    replaceMethod(c, NSSelectorFromString(@"handleMemberIsTypingWithMemberID:isSecret:isDating:isActive:deviceName:displayTime:activityType:"), NO,
                  ^(id s, id m, BOOL a, BOOL b, BOOL d, id n, double dt, long long t) {});
    replaceMethod(c, NSSelectorFromString(@"handleGroupMemberIsTypingWithMemberID:groupID:isActive:deviceName:activityType:"), NO,
                  ^(id s, id m, unsigned long long g, BOOL a, id n, long long t) {});
    ULOG(@"typing indicators hooked");
}

#pragma mark - entry

static void installAll(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UApplyPendingRestore();           // before anything opens Viber's data
        UPrefsRegister();
        UInstallSiriStub();               // before Viber checks Siri authorization
        UInstallAppGroupFallback();       // before Viber touches its shared container
        UInstallCompanionMode();
        UInstallTouchLock();
        UInstallTabs();                   // always: also installs the settings gesture
        if (UPref(@"ads")) hookAds();
        if (UPref(@"promos")) hookPromos();
        if (UPref(@"typing")) hookTyping();
        UInstallHide();
        UInstallConfirm();
        UInstallPrivacy();
        UInstallTheme();
    });
}

__attribute__((constructor)) static void init(void) {
    installAll();
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
        object:nil queue:nil usingBlock:^(NSNotification *n) { installAll(); }];
}

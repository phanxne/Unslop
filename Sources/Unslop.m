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
             @"LensesAdsFeature"];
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
    // The search screen's ad slot: an empty white card above Chats and Messages with its ad
    // hidden. Viber shows the slot again after each update, so it stays hidden for good; its
    // stack view then closes the gap.
    Class slot = NSClassFromString(@"_TtC11ViberSearch25ChatsListSearchAdSlotView");
    IMP setHidden = class_getMethodImplementation(UIView.class, @selector(setHidden:));
    if (slot && setHidden) {
        replaceMethod(slot, @selector(setHidden:), NO, ^(UIView *v, BOOL h) { ((void (*)(id, SEL, BOOL))setHidden)(v, @selector(setHidden:), YES); });
        replaceMethod(slot, @selector(didMoveToWindow), NO, ^(UIView *v) { v.hidden = YES; });
    } else ULOG(@"missing class ChatsListSearchAdSlotView");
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
    // More screen: the sponsored row comes from the More tab ad manager. With no ad
    // loaded and no requests made, the More screen is built without an ad row.
    int more = 0;
    Class mt = NSClassFromString(@"_TtC12ViberAdsCore21MoreTabAdsManagerImpl");
    if (!mt) ULOG(@"missing class MoreTabAdsManagerImpl");
    more += replaceMethod(mt, NSSelectorFromString(@"currentAdItemViewModel"), NO, ^id(id s) { return nil; });
    more += replaceMethod(mt, NSSelectorFromString(@"setCurrentAdItemViewModel:"), NO, ^(id s, id vm) {});
    more += replaceMethod(mt, NSSelectorFromString(@"isAdLoaded"), NO, ^BOOL(id s) { return NO; });
    for (NSString *sel in @[@"handleMoreTabDisplayed", @"handleViewDidAppear", @"trackViewableImpression"])
        more += replaceMethod(mt, NSSelectorFromString(sel), NO, ^(id s) {});
    more += replaceMethod(mt, NSSelectorFromString(@"handleWillDisplayAdWithIsViewAppeared:"), NO, ^(id s, BOOL a) {});
    more += replaceMethod(mt, NSSelectorFromString(@"handleWillEnterForegroundWithCheckIfViewAppearedClosure:viewAppearedInForegroundCompletion:"),
                          NO, ^(id s, id check, id done) {});
    Class mv = NSClassFromString(@"_TtC5Viber23MoreScreenViewModelImpl");
    if (!mv) ULOG(@"missing class MoreScreenViewModelImpl");
    more += replaceMethod(mv, NSSelectorFromString(@"isAdsPlacementVisible"), NO, ^BOOL(id s) { return NO; });
    more += replaceMethod(mv, NSSelectorFromString(@"didUpdateAdsViewModel"), NO, ^(id s) {});
    ULOG(@"ads hooked, %d switchers off, %d more tab hooks", hit, more);
}

#pragma mark - Promo banners / nags

int UHideViews(NSString *name, BOOL dismiss);   // Hide.m

static void hookPromos(void) {
    Class p = NSClassFromString(@"VIBRemoteBannerPresenter");
    replaceMethod(p, @selector(showBanner:animated:), YES, ^(id c, id b, BOOL a) {});
    replaceMethod(p, @selector(presentBannerView:withPresenter:animated:), YES, ^(id c, id v, id pr, BOOL a) {});
    Class f = NSClassFromString(@"_TtC11ViberChatUI22ChatGPTLoginFooterView");
    replaceMethod(f, @selector(didMoveToWindow), NO, ^(UIView *v) { v.hidden = YES; });
    // AI bot cards at the top of Chats ("Your News" and similar): hidden, then closed
    // through their own close button so Viber removes the slot and remembers it.
    int cards = UHideViews(@"ViberAIAssistants.AIBotChatListBannerCardView", YES);
    ULOG(@"promos hooked, %d card classes", cards);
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
        USafeModeRecordLaunch();          // first: crash-loop protection counts this launch
        UApplyPendingRestore();           // before anything opens Viber's data
        UPrefsRegister();
        UInstallSiriStub();               // before Viber checks Siri authorization
        UInstallAppGroupFallback();       // before Viber touches its shared container
        UInstallTouchLock();
        UInstallUIDump();
        UInstallDevScript();              // development only: -unslop.devscript
        UInstallSettingsRow();            // always: the way into Unslop, also when it is off
        if (USafeModeSkipHooks()) {       // Unslop off or safe mode: settings button only
            UInstallSettingsEntry();
            return;
        }
        UInstallCompanionMode();
        UInstallTabs();                   // always: also installs the settings gesture
        if (UPref(@"ads")) hookAds();
        if (UPref(@"promos")) hookPromos();
        if (UPref(@"typing")) hookTyping();
        UInstallHide();
        UInstallPrivacy();                // before Confirm: confirmations wrap its send hooks
        UInstallConfirm();
        UInstallHistory();
        UInstallTheme();
    });
}

__attribute__((constructor)) static void init(void) {
    installAll();
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
        object:nil queue:nil usingBlock:^(NSNotification *n) { installAll(); }];
}

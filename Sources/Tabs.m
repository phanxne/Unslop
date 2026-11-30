// SPDX-License-Identifier: GPL-3.0-or-later
// Tab bar: removes blocked tabs and installs the Unslop settings button.
#import "Unslop.h"
#import <objc/runtime.h>
#import <malloc/malloc.h>

static BOOL nameHits(NSString *name, NSArray<NSString *> *needles) {
    for (NSString *n in needles) if ([name containsString:n]) return YES;
    return NO;
}

// Tabs enabled for removal in Settings; matched against provider/root class names.
static NSArray<NSString *> *BlockedTabNames(void) {
    NSMutableArray *a = [NSMutableArray array];
    NSDictionary *map = @{@"tab.explore": @"Explore", @"tab.stories": @"Shortica",
                          @"tab.marketplace": @"Marketplace", @"tab.chatgpt": @"ChatGPT",
                          @"tab.dating": @"Dating", @"tab.pay": @"ViberPay"};
    for (NSString *k in map) if (UPref(k)) [a addObject:map[k]];
    return a;
}


static NSString *providerClassName(UIViewController *vc) {
    Class lazy = NSClassFromString(@"_TtC20ViberUIComponentsApp28LazyTabBarRootViewController");
    if (!lazy || ![vc isKindOfClass:lazy]) return nil;
    Ivar iv = class_getInstanceVariable(lazy, "tabBarItemProvider");
    if (!iv) return nil;
    void *ptr = *(void **)((char *)(__bridge void *)vc + ivar_getOffset(iv));
    if (!ptr || ((uintptr_t)ptr & 7) || malloc_size(ptr) == 0) return nil;
    Class k = object_getClass((__bridge id)ptr);
    return k ? NSStringFromClass(k) : nil;
}

static BOOL tabBlocked(UIViewController *vc) {
    UIViewController *root = vc;
    if ([vc isKindOfClass:UINavigationController.class])
        root = ((UINavigationController *)vc).viewControllers.firstObject ?: vc;
    NSString *a = NSStringFromClass(root.class);
    NSString *b = providerClassName(vc) ?: providerClassName(root) ?: @"";
    return nameHits(a, BlockedTabNames()) || nameHits(b, BlockedTabNames());
}

void UInstallTabs(void) {
    Class tb = UITabBarController.class;
    Method m = class_getInstanceMethod(tb, @selector(setViewControllers:animated:));
    if (!m) return;
    void (*orig)(id, SEL, NSArray *, BOOL) = (void *)method_getImplementation(m);
    class_replaceMethod(tb, @selector(setViewControllers:animated:), imp_implementationWithBlock(
        ^(UITabBarController *s, NSArray<UIViewController *> *vcs, BOOL a) {
            NSArray *out = vcs;
            if ([NSStringFromClass(s.class) containsString:@"RotatableTabBarController"]) {
                NSMutableArray *keep = [NSMutableArray array];
                for (UIViewController *vc in vcs) {
                    if (tabBlocked(vc)) ULOG(@"drop tab %@", NSStringFromClass(vc.class));
                    else [keep addObject:vc];
                }
                if (keep.count >= 2) out = keep;   // never strip to nothing
            }
            orig(s, @selector(setViewControllers:animated:), out, a);
            if ([NSStringFromClass(s.class) containsString:@"RotatableTabBarController"]) UInstallSettingsGesture(s);
        }), method_getTypeEncoding(m));
    ULOG(@"tabs hooked");
}


// Tab editor screen ("Edit tab bar…"). Placeholder until the editor is built.
UIViewController *UTabEditorController(void) {
    UIViewController *v = UIViewController.new;
    v.title = @"Edit tab bar";
    v.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    return v;
}

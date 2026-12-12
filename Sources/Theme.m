// SPDX-License-Identifier: GPL-3.0-or-later
// Native Look: system bars, accent color, system colors/fonts on the chat list.
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>


static void restyleChatCell(UITableViewCell *cell) {
    UIColor *bg = UIColor.systemBackgroundColor;
    cell.backgroundColor = bg;
    cell.contentView.backgroundColor = bg;
    UMessagesRowLayout(cell);   // fonts, colors and places as in Messages (ChatRows.m)
}

static void hookChatList(void) {
    Class c = NSClassFromString(@"VIBChatsListCell");
    SEL s = NSSelectorFromString(@"updateMessageTextDataAndAppearance");
    Method m = class_getInstanceMethod(c, s);
    if (!m) { ULOG(@"missing VIBChatsListCell updateMessageTextDataAndAppearance"); return; }
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    class_replaceMethod(c, s, imp_implementationWithBlock(^(UITableViewCell *self_) {
        orig(self_, s);
        restyleChatCell(self_);
    }), method_getTypeEncoding(m));
}

static void applyBars(void) {
    UINavigationBarAppearance *n = UINavigationBarAppearance.new;
    [n configureWithDefaultBackground];
    UINavigationBar.appearance.standardAppearance = n;
    UINavigationBar.appearance.scrollEdgeAppearance = n;
    UINavigationBar.appearance.compactAppearance = n;

    UITabBarAppearance *t = UITabBarAppearance.new;
    [t configureWithDefaultBackground];
    UITabBar.appearance.standardAppearance = t;
    UITabBar.appearance.scrollEdgeAppearance = t;
}

// Explore is a React Native page under a large title. The bar can't see its list, so it
// always draws its hairline below the title; Chats and Settings have none.
static void exploreBar(void) {
    Class c = NSClassFromString(@"_TtC12ViberExplore27ExploreScreenViewController");
    Method m = class_getInstanceMethod(c, @selector(viewWillAppear:));
    if (!m) { ULOG(@"missing ExploreScreenViewController"); return; }
    void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    class_replaceMethod(c, @selector(viewWillAppear:), imp_implementationWithBlock(^(UIViewController *vc, BOOL a) {
        orig(vc, @selector(viewWillAppear:), a);
        UINavigationItem *item = vc.navigationItem;
        if (item.scrollEdgeAppearance.shadowColor == UIColor.clearColor) return;
        UINavigationBarAppearance *n = (item.scrollEdgeAppearance ?: vc.navigationController.navigationBar.scrollEdgeAppearance ?: UINavigationBar.appearance.scrollEdgeAppearance).copy ?: UINavigationBarAppearance.new;
        n.shadowColor = UIColor.clearColor;
        n.shadowImage = nil;
        item.scrollEdgeAppearance = n;
    }), method_getTypeEncoding(m));
}

// The tab bar shrinks to a small glass capsule while a list scrolls down, as in Apple's
// own apps on iOS 26 and later.
static void minimizeTabBar(void) {
    if (@available(iOS 26, *)) {
        Method m = class_getInstanceMethod(UITabBarController.class, @selector(setViewControllers:animated:));
        void (*orig)(id, SEL, NSArray *, BOOL) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(UITabBarController *t, NSArray *vcs, BOOL a) {
            orig(t, @selector(setViewControllers:animated:), vcs, a);
            if (t.tabBarMinimizeBehavior != UITabBarMinimizeBehaviorOnScrollDown)
                t.tabBarMinimizeBehavior = UITabBarMinimizeBehaviorOnScrollDown;
        }));
    }
}

// The system finds a screen's list for the tab bar and the scroll edge effect by itself only
// when the list is the screen's own scroll view. Viber nests its lists (Calls, More, chat
// info) in container views and child controllers, so each screen's main list is named
// for it: the largest vertical scroll view that fills most of the screen.
static BOOL onScreen(UIView *v) {
    if (!v.window) return NO;
    for (UIView *p = v; p; p = p.superview) if (p.hidden || p.alpha < 0.01) return NO;
    return YES;
}

// The visible list: the scroll view under the middle of the screen that fills most of it.
static UIScrollView *mainList(UIView *root) {
    CGRect b = root.bounds;
    CGFloat need = b.size.width * b.size.height * 0.5;
    for (NSNumber *y in @[@0.6, @0.45, @0.75]) {
        UIView *hit = [root hitTest:CGPointMake(CGRectGetMidX(b), b.size.height * y.doubleValue) withEvent:nil];
        for (UIView *v = hit; v && v != root.superview; v = v.superview) {
            if (![v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UITextView.class]) continue;
            UIScrollView *sv = (UIScrollView *)v;
            if (sv.scrollEnabled && sv.bounds.size.width >= b.size.width * 0.9 &&
                sv.bounds.size.width * sv.bounds.size.height >= need) return sv;
        }
    }
    return nil;
}

static void nameMainList(UIViewController *vc) {
    if (@available(iOS 15, *)) {
        if (!vc.isViewLoaded || !vc.view.window) return;
        if ([vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class]) return;
        if (![vc.parentViewController isKindOfClass:UINavigationController.class]) return;
        UIScrollView *list = nil;
        if ([vc.view isKindOfClass:UIScrollView.class]) list = (UIScrollView *)vc.view;
        else {
            UIScrollView *cur = [vc contentScrollViewForEdge:NSDirectionalRectEdgeTop];
            list = cur && onScreen(cur) ? cur : mainList(vc.view);
            if (list && list != cur) [vc setContentScrollView:list forEdge:NSDirectionalRectEdgeAll];
        }
    }
}

static void hookContentScrollViews(void) {
    SEL s = @selector(viewDidAppear:);
    Method m = class_getInstanceMethod(UIViewController.class, s);
    void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIViewController *vc, BOOL a) {
        orig(vc, s, a);
        nameMainList(vc);
    }));
    // Screens that swap lists in place (Calls: Contacts and Recent) are checked again on layout.
    SEL l = @selector(viewDidLayoutSubviews);
    Method ml = class_getInstanceMethod(UIViewController.class, l);
    void (*origL)(id, SEL) = (void *)method_getImplementation(ml);
    method_setImplementation(ml, imp_implementationWithBlock(^(UIViewController *vc) {
        origL(vc, l);
        if (vc.view.window) nameMainList(vc);
    }));
}

#pragma mark - Accent Color

// Inside a color initializer that already recolored, inner initializers (colorWithRed calls
// initWithRed) must not recolor again: an accent that is itself in the purple range would
// move twice. The same guard makes colors that must stay as they are (the accent itself,
// the accent screen's swatches).
static __thread int gInColorInit;
static UIColor *raw(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    gInColorInit++;
    UIColor *c = [UIColor colorWithRed:r green:g blue:b alpha:a];
    gInColorInit--;
    return c;
}

// Viber first, then the iOS system colors: light and dark values, then the light and dark
// values the system uses with Increase Contrast (0 for Viber: computed, as for custom colors).
static NSArray<NSArray *> *presetTable(void) {
    static NSArray *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        t = @[@[@"viber", @"Viber", @0x7360F2, @0x7360F2, @0, @0],
              @[@"blue", @"Blue", @0x007AFF, @0x0A84FF, @0x0040DD, @0x409CFF],
              @[@"indigo", @"Indigo", @0x5856D6, @0x5E5CE6, @0x3634A3, @0x7D7AFF],
              @[@"purple", @"Purple", @0xAF52DE, @0xBF5AF2, @0x8944AB, @0xDA8FFF],
              @[@"pink", @"Pink", @0xFF2D55, @0xFF375F, @0xD30F45, @0xFF6482],
              @[@"red", @"Red", @0xFF3B30, @0xFF453A, @0xD70015, @0xFF6961],
              @[@"orange", @"Orange", @0xFF9500, @0xFF9F0A, @0xC93400, @0xFFB340],
              @[@"yellow", @"Yellow", @0xFFCC00, @0xFFD60A, @0xB25000, @0xFFD426],
              @[@"green", @"Green", @0x34C759, @0x30D158, @0x248A3D, @0x30DB5B],
              @[@"mint", @"Mint", @0x00C7BE, @0x63E6E2, @0x0C817B, @0x66D4CF],
              @[@"teal", @"Teal", @0x30B0C7, @0x40C8E0, @0x008299, @0x5DE6FF],
              @[@"cyan", @"Cyan", @0x32ADE6, @0x64D2FF, @0x0071A4, @0x70D7FF],
              @[@"graphite", @"Graphite", @0x8E8E93, @0x98989D, @0x6C6C70, @0xAEAEB2]];
    });
    return t;
}

static BOOL parseHex(NSString *s, uint32_t *out) {
    if (s.length != 7 || ![s hasPrefix:@"#"]) return NO;
    unsigned v = 0;
    NSScanner *sc = [NSScanner scannerWithString:[s substringFromIndex:1]];
    if (![sc scanHexInt:&v] || !sc.isAtEnd) return NO;
    *out = v; return YES;
}

NSString *UAccentID(void) {
    NSString *s = UPrefString(@"theme.accent");
    uint32_t hex;
    if (s && parseHex(s, &hex)) return s;
    for (NSArray *p in presetTable()) if ([p[0] isEqual:s]) return s;
    return UPref(@"theme.tint") ? @"blue" : @"viber";   // before Accent Color: the System accent switch
}

// Light and dark RGB of an accent ID.
static BOOL accentRGB(NSString *accentID, uint32_t *light, uint32_t *dark) {
    if (parseHex(accentID, light)) { *dark = *light; return YES; }
    for (NSArray *p in presetTable())
        if ([p[0] isEqual:accentID]) { *light = [p[2] unsignedIntValue]; *dark = [p[3] unsignedIntValue]; return YES; }
    return NO;
}

// Contrast, as WCAG and Apple's accessibility guidelines define it.
static CGFloat lumOf(uint32_t c) {
    CGFloat k[3] = {((c >> 16) & 0xff) / 255.0, ((c >> 8) & 0xff) / 255.0, (c & 0xff) / 255.0};
    for (int i = 0; i < 3; i++) k[i] = k[i] <= 0.03928 ? k[i] / 12.92 : pow((k[i] + 0.055) / 1.055, 2.4);
    return 0.2126 * k[0] + 0.7152 * k[1] + 0.0722 * k[2];
}
static CGFloat contrastOf(uint32_t a, uint32_t b) {
    CGFloat x = lumOf(a), y = lumOf(b);
    return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05);
}

// The color mixed toward black (darken) or white until it reaches the contrast against bg.
static uint32_t withContrast(uint32_t c, uint32_t bg, BOOL darken, CGFloat target) {
    uint32_t out = c;
    for (int i = 1; i <= 50 && contrastOf(out, bg) < target; i++) {
        CGFloat t = i / 50.0, k[3] = {(c >> 16) & 0xff, (c >> 8) & 0xff, c & 0xff};
        for (int j = 0; j < 3; j++) k[j] = darken ? k[j] * (1 - t) : k[j] + (255 - k[j]) * t;
        out = ((uint32_t)lround(k[0]) << 16) | ((uint32_t)lround(k[1]) << 8) | (uint32_t)lround(k[2]);
    }
    return out;
}

// The accent's RGB for an appearance: with Increase Contrast, the system's own high-contrast
// value for a preset, else the color darkened (light) or lightened (dark) to 4.5:1 against
// the system background.
static uint32_t accentFor(NSString *accentID, UITraitCollection *t) {
    uint32_t l, d;
    if (!accentRGB(accentID, &l, &d)) { accentID = @"viber"; accentRGB(accentID, &l, &d); }
    BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
    uint32_t c = dark ? d : l;
    if (t.accessibilityContrast != UIAccessibilityContrastHigh) return c;
    for (NSArray *p in presetTable())
        if ([p[0] isEqual:accentID] && [p[dark ? 5 : 4] unsignedIntValue]) return [p[dark ? 5 : 4] unsignedIntValue];
    return withContrast(c, dark ? 0x000000 : 0xFFFFFF, !dark, 4.5);
}

static UIColor *rawHex(uint32_t c) {
    return raw(((c >> 16) & 0xff) / 255.0, ((c >> 8) & 0xff) / 255.0, (c & 0xff) / 255.0, 1);
}

UIColor *UAccentColorFor(NSString *accentID) {
    NSString *a = [accentID copy];
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) { return rawHex(accentFor(a, t)); }];
}

// The accent for text and small indicators: at least 4.5:1 against grouped backgrounds
// (darkened in light mode against #F2F2F7, lightened in dark mode against #1C1C1E).
UIColor *UAccentTextColor(void) {
    NSString *a = UAccentID();
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
        return rawHex(withContrast(accentFor(a, t), dark ? 0x1C1C1E : 0xF2F2F7, !dark, 4.5));
    }];
}

// Content drawn on the accent: white as in Messages and Apple's prominent buttons (white stays
// on systemGreen at about 2.2:1) unless the accent is so light that white falls under 2:1, as
// with yellow; then black or white, whichever contrasts more. TranscriptUI.swift uses the same rule.
UIColor *UOnAccentColor(void) {
    NSString *a = UAccentID();
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        uint32_t c = accentFor(a, t);
        CGFloat white = contrastOf(c, 0xFFFFFF), black = contrastOf(c, 0x000000);
        return white >= 2 || white >= black ? UIColor.whiteColor : UIColor.blackColor;
    }];
}

// Whether content on the accent is black in light or dark mode.
BOOL UAccentPrefersDarkContent(void) {
    UIColor *on = UOnAccentColor();
    for (NSNumber *s in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark)]) {
        UITraitCollection *t = [UITraitCollection traitCollectionWithUserInterfaceStyle:s.integerValue];
        CGFloat w = 1;
        [[on resolvedColorWithTraitCollection:t] getWhite:&w alpha:NULL];
        if (w < 0.5) return YES;
    }
    return NO;
}

NSString *UAccentNameFor(NSString *accentID) {
    for (NSArray *p in presetTable()) if ([p[0] isEqual:accentID]) return p[1];
    return @"Custom";
}

NSArray<NSArray *> *UAccentPresets(void) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSArray *p in presetTable()) [out addObject:@[p[0], p[1], UAccentColorFor(p[0])]];
    return out;
}

// Target of the recolor, from the accent's light value.
static CGFloat gTH = 211.0 / 360.0, gTS = 1, gTV = 1;
static UIColor *gAccent;

static void rgb2hsv(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *v) {
    CGFloat mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b)), d = mx - mn;
    *v = mx; *s = mx > 0 ? d / mx : 0;
    CGFloat hh = 0;
    if (d > 0) {
        if (mx == r) hh = fmod((g - b) / d, 6);
        else if (mx == g) hh = (b - r) / d + 2;
        else hh = (r - g) / d + 4;
    }
    if (hh < 0) hh += 6;
    *h = hh / 6;
}

static void hsv2rgb(CGFloat h, CGFloat s, CGFloat v, CGFloat *r, CGFloat *g, CGFloat *b) {
    CGFloat hh = fmod(h * 6, 6); if (hh < 0) hh += 6;
    int i = (int)floor(hh); CGFloat f = hh - i;
    CGFloat p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
    switch (i) {
        case 0: *r = v; *g = t; *b = p; break;
        case 1: *r = q; *g = v; *b = p; break;
        case 2: *r = p; *g = v; *b = t; break;
        case 3: *r = p; *g = q; *b = v; break;
        case 4: *r = t; *g = p; *b = v; break;
        default: *r = v; *g = p; *b = q; break;
    }
}

static void setAccentTarget(NSString *accentID) {
    uint32_t l, d;
    if (!accentRGB(accentID, &l, &d)) return;
    rgb2hsv(((l >> 16) & 0xff) / 255.0, ((l >> 8) & 0xff) / 255.0, (l & 0xff) / 255.0, &gTH, &gTS, &gTV);
    gAccent = UAccentColorFor(accentID);
}

static void applyTint(UIWindow *w) { if (gAccent) w.tintColor = gAccent; }

// Viber builds its accent purples in code (#7360F2 and lighter or darker shades from its
// theme files), so a window tint does not reach them. Colors made from RGB values in
// that purple range move to the accent: Viber's main purple turns into the accent color,
// and the other shades keep their distance from it in saturation and brightness.
static BOOL purpleRangeMin(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *v, CGFloat minSat);
static BOOL purpleRange(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *v) {
    return purpleRangeMin(r, g, b, h, s, v, 0.3);
}
static BOOL purpleRangeMin(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *v, CGFloat minSat) {
    CGFloat mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b)), d = mx - mn;
    *v = mx; *s = mx > 0 ? d / mx : 0;
    if (d <= 0.0001 || *s < minSat || mx != b) return NO;   // purple-blue range has blue on top
    CGFloat hue = 4.0 + (r - g) / d;                      // blue sector, in sixths
    *h = hue / 6.0;
    return *h > 0.66 && *h < 0.75;                        // about 240 to 270 degrees
}

// Moves a color in Viber's purple range to blue, in place. Returns NO if it is not purple.
static BOOL blueRGBMin(CGFloat *r, CGFloat *g, CGFloat *b, CGFloat minSat);
static BOOL blueRGB(CGFloat *r, CGFloat *g, CGFloat *b) { return blueRGBMin(r, g, b, 0.3); }
static BOOL blueRGBMin(CGFloat *r, CGFloat *g, CGFloat *b, CGFloat minSat) {
    CGFloat h, s, v;
    if (!purpleRangeMin(*r, *g, *b, &h, &s, &v, minSat)) return NO;
    // One smooth mapping for every shade: hue to the accent's hue, and saturation and
    // brightness scaled so Viber's main purple (#7360F2: s 0.60, v 0.95) lands exactly on
    // the accent. Lighter and darker shades keep their distance from it, so gradients and
    // anti-aliased edges stay smooth.
    s = MIN(1, s * gTS / 0.604); v = MIN(1, v * gTV / 0.949);
    hsv2rgb(gTH, s, v, r, g, b);
    return YES;
}

static void hookAccentColors(void) {
    Class meta = object_getClass(UIColor.class);
    SEL cs = @selector(colorWithRed:green:blue:alpha:);
    Method cm = class_getInstanceMethod(meta, cs);
    UIColor *(*origC)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat) = (void *)method_getImplementation(cm);
    class_replaceMethod(meta, cs, imp_implementationWithBlock(^UIColor *(id cls, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
        if (gInColorInit) return origC(cls, cs, r, g, b, a);
        blueRGB(&r, &g, &b);
        gInColorInit++;
        UIColor *out = origC(cls, cs, r, g, b, a);
        gInColorInit--;
        return out;
    }), method_getTypeEncoding(cm));
    SEL cgs = @selector(initWithCGColor:);
    Method cgm = class_getInstanceMethod(UIColor.class, cgs);
    UIColor *(*origCG)(id, SEL, CGColorRef) = (void *)method_getImplementation(cgm);
    class_replaceMethod(UIColor.class, cgs, imp_implementationWithBlock(^UIColor *(id me, CGColorRef col) {
        CGColorSpaceRef sp = col ? CGColorGetColorSpace(col) : NULL;
        if (!gInColorInit && sp && CGColorSpaceGetModel(sp) == kCGColorSpaceModelRGB && CGColorGetNumberOfComponents(col) == 4) {
            const CGFloat *k = CGColorGetComponents(col);
            CGFloat r = k[0], g = k[1], b = k[2];
            if (blueRGB(&r, &g, &b)) {
                CGFloat comps[4] = {r, g, b, k[3]};
                CGColorRef blue = CGColorCreate(sp, comps);
                gInColorInit++;
                UIColor *out = origCG(me, cgs, blue);
                gInColorInit--;
                CGColorRelease(blue);
                return out;
            }
        }
        return origCG(me, cgs, col);
    }), method_getTypeEncoding(cgm));
    SEL is = @selector(initWithRed:green:blue:alpha:);
    Method im = class_getInstanceMethod(UIColor.class, is);
    UIColor *(*origI)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat) = (void *)method_getImplementation(im);
    class_replaceMethod(UIColor.class, is, imp_implementationWithBlock(^UIColor *(id me, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
        if (gInColorInit) return origI(me, is, r, g, b, a);
        blueRGB(&r, &g, &b);
        gInColorInit++;
        UIColor *out = origI(me, is, r, g, b, a);
        gInColorInit--;
        return out;
    }), method_getTypeEncoding(im));
}

// Icons with Viber's purple baked into the image (tab bar, bar buttons, chips). Small
// images whose visible pixels are mostly purple get those pixels moved to blue; other
// pixels, symbol and template images, and anything larger than an icon are left alone.
static UIColor *bluedColor(UIColor *c) {
    CGFloat r, g, b, a;
    if (![c getRed:&r green:&g blue:&b alpha:&a] || !blueRGB(&r, &g, &b)) return c;
    return raw(r, g, b, a);
}

static const void *kKeepColorsKey = &kKeepColorsKey;

// Images shown as themselves (app icon previews) are never recolored.
UIImage *UKeepImageColors(UIImage *img) {
    if (img) objc_setAssociatedObject(img, kKeepColorsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return img;
}

static UIImage *bluedImage(UIImage *img) {
    if (!img || objc_getAssociatedObject(img, kKeepColorsKey) || img.isSymbolImage || img.renderingMode == UIImageRenderingModeAlwaysTemplate || !img.CGImage) return img;
    static NSMapTable<UIImage *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMapTable weakToStrongObjectsMapTable]; });
    UIImage *hit;
    @synchronized (cache) { hit = [cache objectForKey:img]; }
    if (hit) return hit;
    UIImage *out = img;
    CGImageRef cg = img.CGImage;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (w && h && w <= 300 && h <= 300) {
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (ctx) {
            CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
            uint8_t *px = CGBitmapContextGetData(ctx);
            size_t opaque = 0, purple = 0;
            for (size_t i = 0; i < w * h; i++) {
                uint8_t *p = px + i * 4;
                if (p[3] < 40) continue;
                opaque++;
                CGFloat a = p[3] / 255.0, r = p[0] / 255.0 / a, g = p[1] / 255.0 / a, b = p[2] / 255.0 / a, hh, ss, vv;
                if (purpleRange(r, g, b, &hh, &ss, &vv)) purple++;
            }
            if (opaque > 8 && purple * 4 >= opaque) {
                for (size_t i = 0; i < w * h; i++) {
                    uint8_t *p = px + i * 4;
                    if (p[3] == 0) continue;
                    CGFloat a = p[3] / 255.0, r = MIN(1, p[0] / 255.0 / a), g = MIN(1, p[1] / 255.0 / a), b = MIN(1, p[2] / 255.0 / a);
                    if (!blueRGBMin(&r, &g, &b, 0.04)) continue;
                    p[0] = (uint8_t)lround(r * a * 255); p[1] = (uint8_t)lround(g * a * 255); p[2] = (uint8_t)lround(b * a * 255);
                }
                CGImageRef made = CGBitmapContextCreateImage(ctx);
                if (made) {
                    out = [[UIImage imageWithCGImage:made scale:img.scale orientation:img.imageOrientation]
                           imageWithRenderingMode:img.renderingMode];
                    if (!UIEdgeInsetsEqualToEdgeInsets(img.alignmentRectInsets, UIEdgeInsetsZero))
                        out = [out imageWithAlignmentRectInsets:img.alignmentRectInsets];
                    CGImageRelease(made);
                }
            }
            CGContextRelease(ctx);
        }
        CGColorSpaceRelease(rgb);
    }
    @synchronized (cache) { [cache setObject:out forKey:img]; }
    return out;
}

static void hookAccentImages(void) {
    SEL iv = @selector(setImage:);
    Method m1 = class_getInstanceMethod(UIImageView.class, iv);
    void (*o1)(id, SEL, UIImage *) = (void *)method_getImplementation(m1);
    class_replaceMethod(UIImageView.class, iv, imp_implementationWithBlock(^(id me, UIImage *img) {
        o1(me, iv, bluedImage(img));
    }), method_getTypeEncoding(m1));
    SEL ii = @selector(initWithImage:);
    Method mi = class_getInstanceMethod(UIImageView.class, ii);
    id (*oi)(id, SEL, UIImage *) = (void *)method_getImplementation(mi);
    class_replaceMethod(UIImageView.class, ii, imp_implementationWithBlock(^id(id me, UIImage *img) {
        return oi(me, ii, bluedImage(img));
    }), method_getTypeEncoding(mi));
    SEL bs = @selector(setImage:forState:);
    Method m2 = class_getInstanceMethod(UIButton.class, bs);
    void (*o2)(id, SEL, UIImage *, UIControlState) = (void *)method_getImplementation(m2);
    class_replaceMethod(UIButton.class, bs, imp_implementationWithBlock(^(id me, UIImage *img, UIControlState st) {
        o2(me, bs, bluedImage(img), st);
    }), method_getTypeEncoding(m2));
    for (NSString *n in @[@"imageWithTintColor:", @"imageWithTintColor:renderingMode:"]) {
        SEL ts = NSSelectorFromString(n);
        Method tm = class_getInstanceMethod(UIImage.class, ts);
        if (!tm) continue;
        if ([n hasSuffix:@"renderingMode:"]) {
            UIImage *(*ot)(id, SEL, UIColor *, NSInteger) = (void *)method_getImplementation(tm);
            method_setImplementation(tm, imp_implementationWithBlock(^UIImage *(id me, UIColor *c, NSInteger mode) {
                return ot(me, ts, bluedColor(c), mode);
            }));
        } else {
            UIImage *(*ot)(id, SEL, UIColor *) = (void *)method_getImplementation(tm);
            method_setImplementation(tm, imp_implementationWithBlock(^UIImage *(id me, UIColor *c) {
                return ot(me, ts, bluedColor(c));
            }));
        }
    }
    // Bar button items made with an image in their initializer.
    SEL bi = @selector(initWithImage:style:target:action:);
    Method mb = class_getInstanceMethod(UIBarButtonItem.class, bi);
    id (*ob)(id, SEL, UIImage *, NSInteger, id, SEL) = (void *)method_getImplementation(mb);
    class_replaceMethod(UIBarButtonItem.class, bi, imp_implementationWithBlock(^id(id me, UIImage *img, NSInteger st, id t, SEL act) {
        return ob(me, bi, bluedImage(img), st, t, act);
    }), method_getTypeEncoding(mb));
    SEL bm = NSSelectorFromString(@"initWithImage:menu:");
    Method mm = class_getInstanceMethod(UIBarButtonItem.class, bm);
    if (mm) {
        id (*om)(id, SEL, UIImage *, id) = (void *)method_getImplementation(mm);
        class_replaceMethod(UIBarButtonItem.class, bm, imp_implementationWithBlock(^id(id me, UIImage *img, id menu) {
            return om(me, bm, bluedImage(img), menu);
        }), method_getTypeEncoding(mm));
    }
    Class bc = NSClassFromString(@"UIButtonConfiguration");
    SEL cs = @selector(setImage:);
    Method m4 = bc ? class_getInstanceMethod(bc, cs) : NULL;
    if (m4) {
        void (*o4)(id, SEL, UIImage *) = (void *)method_getImplementation(m4);
        class_replaceMethod(bc, cs, imp_implementationWithBlock(^(id me, UIImage *img) {
            o4(me, cs, bluedImage(img));
        }), method_getTypeEncoding(m4));
    }
    for (Class owner in @[UITabBarItem.class, UIBarButtonItem.class]) {
        for (NSString *n in @[@"setImage:", @"setSelectedImage:", @"setLandscapeImagePhone:"]) {
            SEL ts = NSSelectorFromString(n);
            Method m3 = class_getInstanceMethod(owner, ts);
            if (!m3) continue;
            void (*o3)(id, SEL, UIImage *) = (void *)method_getImplementation(m3);
            // Add on the subclass so UIBarItem's shared method is not wrapped twice.
            IMP blk = imp_implementationWithBlock(^(id me, UIImage *img) { o3(me, ts, bluedImage(img)); });
            if (!class_addMethod(owner, ts, blk, method_getTypeEncoding(m3))) method_setImplementation(m3, blk);
        }
    }
}

// The Chats camera button is a Lottie animation with its purple in the animation file,
// drawn with Core Graphics colors. A hue rotation on that one button's layer moves its
// purple (248 degrees) to the accent's hue; it has no other colors.
static void hueRotate(UIView *v) {
    Class f = NSClassFromString(@"CAFilter");
    SEL make = NSSelectorFromString(@"filterWithType:");
    if (!f || ![f respondsToSelector:make] || v.layer.filters.count) return;
    id filter = ((id (*)(id, SEL, NSString *))objc_msgSend)(f, make, @"colorHueRotate");
    if (!filter) return;
    [filter setValue:@((gTH * 360.0 - 248.0) * M_PI / 180.0) forKey:@"inputAngle"];
    v.layer.filters = @[filter];
}

static void hookCameraButton(void) {
    Class c = NSClassFromString(@"ViberCamera.CameraBarItemViewImpl");
    SEL s = @selector(didMoveToWindow);
    if (!c) return;
    Method m = class_getInstanceMethod(c, s);
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    // Under Native Look the animation is replaced by a system symbol (Buttons.m), which takes the accent itself.
    IMP blk = imp_implementationWithBlock(^(UIView *me) { orig(me, s); if (me.window && !UPref(@"theme.native")) hueRotate(me); });
    if (!class_addMethod(c, s, blk, method_getTypeEncoding(m))) method_setImplementation(m, blk);
}

static void hookWindowTint(void) {
    hookAccentColors();
    hookAccentImages();
    hookCameraButton();
    Class c = UIWindow.class;
    SEL s = @selector(becomeKeyWindow);
    Method m = class_getInstanceMethod(c, s);
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    class_replaceMethod(c, s, imp_implementationWithBlock(^(UIWindow *w) {
        orig(w, s);
        applyTint(w);
    }), method_getTypeEncoding(m));
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
        if ([sc isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)sc).windows) applyTint(w);
}


#pragma mark - Chat bubbles and input field

// Viber's palette -> native. Decided by the incoming color so Viber's own
// light/dark choice is respected: saturated -> the accent (Viber's own color when the
// accent is Viber), light neutral -> light gray, dark neutral -> dark gray.
UIColor *UMapBubbleColor(UIColor *c) {
    if (![c isKindOfClass:UIColor.class]) return c;
    CGFloat h, sat, b, a;
    if (![c getHue:&h saturation:&sat brightness:&b alpha:&a]) {
        CGFloat w; if (![c getWhite:&w alpha:&a]) return c;
        sat = 0; b = w;
    }
    if (a < 0.1) return c;
    if (sat > 0.35) return gAccent ? [gAccent colorWithAlphaComponent:a] : c;
    if (b > 0.5)    return [UIColor colorWithWhite:0.91 alpha:a];
    return [UIColor colorWithWhite:0.17 alpha:a];
}

static void hookChat(void) {
    Class bs = NSClassFromString(@"_TtC21ViberChatUIInterfaces21BubbleBackgroundStyle");
    Method solid = class_getClassMethod(bs, NSSelectorFromString(@"solidWith:"));
    if (solid) {
        id (*origSolid)(id, SEL, id) = (void *)method_getImplementation(solid);
        SEL solidSel = NSSelectorFromString(@"solidWith:");
        UReplace(bs, solidSel, YES, ^id(Class cls, id color) {
            return origSolid(cls, solidSel, UMapBubbleColor(color));
        });
        SEL gradSel = NSSelectorFromString(@"gradientWithColors:startPoint:endPoint:locations:");
        Method grad = class_getClassMethod(bs, gradSel);
        if (grad) {
            id (*origGrad)(id, SEL, NSArray *, CGPoint, CGPoint, id) = (void *)method_getImplementation(grad);
            UReplace(bs, gradSel, YES, ^id(Class cls, NSArray *colors, CGPoint a, CGPoint b, id loc) {
                if ([colors.firstObject isKindOfClass:UIColor.class])
                    return origSolid(cls, solidSel, UMapBubbleColor(colors.firstObject));  // flat, not gradient
                return origGrad(cls, gradSel, colors, a, b, loc);
            });
        }
    } else ULOG(@"missing BubbleBackgroundStyle +solidWith:");

    // Plain system background behind the chat instead of Viber's wallpapers.
    Class bg = NSClassFromString(@"VIBConversationBackgroundView");
    SEL setImg = @selector(setImage:), setCol = NSSelectorFromString(@"setBackgroundAsColor:");
    Method mi = bg ? class_getInstanceMethod(bg, setImg) : NULL;
    Method mc = bg ? class_getInstanceMethod(bg, setCol) : NULL;
    if (mi && mc) {
        void (*oImg)(id, SEL, UIImage *) = (void *)method_getImplementation(mi);
        void (*oCol)(id, SEL, UIColor *) = (void *)method_getImplementation(mc);
        method_setImplementation(mi, imp_implementationWithBlock(^(UIView *me, UIImage *img) {
            oImg(me, setImg, nil);
            oCol(me, setCol, UIColor.systemBackgroundColor);
        }));
        method_setImplementation(mc, imp_implementationWithBlock(^(UIView *me, UIColor *c) {
            oCol(me, setCol, UIColor.systemBackgroundColor);
        }));
    } else ULOG(@"missing VIBConversationBackgroundView setImage:/setBackgroundAsColor:");

    // Borderless bubbles.
    UReplace(NSClassFromString(@"VIBBubbleShapeHelper"),
             NSSelectorFromString(@"shouldDrawBorderOnBubbleForConversationUIStyle:"), YES,
             ^BOOL(Class c, unsigned long long style) { return NO; });
    // Rounded, capsule-style input field (Viber's own alternate design).
    UReplace(NSClassFromString(@"VIBMessageInputField"), NSSelectorFromString(@"isRoundedDesign"), NO,
             ^BOOL(id s) { return YES; });
    UInstallMessagesBubbles();
    UInstallAttachMenu();
    UInstallGlassInput();
    UInstallChatChrome();
    ULOG(@"chat styling hooked");
}

void UInstallTheme(void) {
    if (UPref(@"theme.native")) { applyBars(); exploreBar(); minimizeTabBar(); hookContentScrollViews(); hookChatList(); UInstallNativeAssets(); UInstallNativeLists(); UInstallFolderMenu(); UInstallMessagesRows(); }
    if (UPref(@"theme.chat")) hookChat();
    NSString *accent = UAccentID();
    if (![accent isEqual:@"viber"]) { setAccentTarget(accent); hookWindowTint(); }
    // A very light accent (Yellow) can't be read on the selected tab: its text shade there
    // (the tab's label is in Mono.m, hookTabLabels).
    if (UPref(@"theme.native") && UAccentPrefersDarkContent()) UITabBar.appearance.tintColor = UAccentTextColor();
    if (UPref(@"theme.native")) { UInstallNativeButtons(); UInstallMonochrome(); UInstallChatInfo(); UInstallCalls(); UInstallMore(); UInstallSettingsPages(); UInstallChats(); UInstallSearch(); UInstallTranscript(); }   // after the accent hooks, so its bar images come first
    ULOG(@"theme installed (native=%d accent=%@)", UPref(@"theme.native"), [accent hasPrefix:@"#"] ? @"custom" : accent);
    // UI dump only: the accent's colors in each appearance, as hex.
    NSMutableArray *o = [NSMutableArray array];
    for (NSNumber *hc in @[@NO, @YES]) for (NSNumber *dk in @[@NO, @YES]) {
        UITraitCollection *t = [UITraitCollection traitCollectionWithTraitsFromCollections:@[
            [UITraitCollection traitCollectionWithUserInterfaceStyle:dk.boolValue ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight],
            [UITraitCollection traitCollectionWithAccessibilityContrast:hc.boolValue ? UIAccessibilityContrastHigh : UIAccessibilityContrastNormal]]];
        NSMutableArray *v = [NSMutableArray array];
        for (UIColor *c in @[UAccentColorFor(accent), UAccentTextColor(), UOnAccentColor()]) {
            CGFloat r = 0, g = 0, b = 0;
            [[c resolvedColorWithTraitCollection:t] getRed:&r green:&g blue:&b alpha:NULL];
            [v addObject:[NSString stringWithFormat:@"%02X%02X%02X", (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)]];
        }
        [o addObject:[NSString stringWithFormat:@"%@%@=%@", dk.boolValue ? @"dark" : @"light", hc.boolValue ? @"+hc" : @"", [v componentsJoinedByString:@"/"]]];
    }
    UDevLog([NSString stringWithFormat:@"accent colors (fill/text/on) %@", [o componentsJoinedByString:@" "]]);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Native Look: strict monochrome, as in Apple's own apps.
//
// - Switches take one color everywhere (Appearance > Switch Color, system green by default),
//   Viber's and Unslop's alike.
// - Bar button glyphs keep the label color the system gives glass bar buttons; Viber's own
//   tints on single items are ignored (prominent items keep theirs).
// - Text Viber colors with its accent but that is not a control (subtitles such as call
//   types, status lines) becomes secondary label text. Buttons, links and selection keep it.
// - The tab badge is either a number or nothing: Viber's "new" dot is dropped.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

NSString *USwitchID(void) {
    NSString *s = UPrefString(@"theme.switch");
    return s.length ? s : @"green";
}

UIColor *USwitchColor(void) {
    NSString *s = USwitchID();
    return UAccentColorFor([s isEqual:@"accent"] ? UAccentID() : s);
}

#pragma mark - switches

static void hookSwitches(void) {
    UISwitch.appearance.onTintColor = USwitchColor();
    SEL s = @selector(setOnTintColor:);
    Method m = class_getInstanceMethod(UISwitch.class, s);
    void (*orig)(id, SEL, UIColor *) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UISwitch *me, UIColor *c) {
        orig(me, s, USwitchColor());
    }));
    SEL w = @selector(didMoveToWindow);
    Method mw = class_getInstanceMethod(UISwitch.class, w);
    IMP imp = imp_implementationWithBlock(^(UISwitch *me) {
        struct objc_super sup = {me, UIControl.class};
        ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, w);
        if (me.window && ![me.onTintColor isEqual:USwitchColor()]) orig(me, s, USwitchColor());
    });
    if (!class_addMethod(UISwitch.class, w, imp, method_getTypeEncoding(mw))) {
        void (*ow)(id, SEL) = (void *)method_getImplementation(mw);
        method_setImplementation(mw, imp_implementationWithBlock(^(UISwitch *me) {
            ow(me, w);
            if (me.window && ![me.onTintColor isEqual:USwitchColor()]) orig(me, s, USwitchColor());
        }));
    }
}

#pragma mark - bar buttons

static void hookBarTints(void) {
    SEL s = @selector(setTintColor:);
    Method m = class_getInstanceMethod(UIBarButtonItem.class, s);
    void (*orig)(id, SEL, UIColor *) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIBarButtonItem *me, UIColor *c) {
        if (@available(iOS 26, *)) {
            if (me.style == UIBarButtonItemStyleProminent) { orig(me, s, c); return; }
        }
        orig(me, s, nil);
    }));
}

#pragma mark - navigation bars

// Back buttons and bar buttons on glass use the label color in Apple's apps; Viber and the
// window tint would make them accent.
static void hookNavTint(void) {
    UINavigationBar.appearance.tintColor = UIColor.labelColor;
    UIToolbar.appearance.tintColor = UIColor.labelColor;
    // Viber's own back indicator picture: the system chevron instead.
    for (NSString *name in @[@"setBackIndicatorImage:", @"setBackIndicatorTransitionMaskImage:"]) {
        SEL s = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(UINavigationBar.class, s);
        if (!m) continue;
        void (*orig)(id, SEL, UIImage *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(id me, UIImage *img) { orig(me, s, nil); }));
    }
    SEL bi = @selector(setBackIndicatorImage:transitionMaskImage:);
    Method mb = class_getInstanceMethod(UINavigationBarAppearance.class, bi);
    if (mb) {
        void (*orig)(id, SEL, UIImage *, UIImage *) = (void *)method_getImplementation(mb);
        method_setImplementation(mb, imp_implementationWithBlock(^(id me, UIImage *a, UIImage *b) { orig(me, bi, nil, nil); }));
    }
    for (Class c in @[UINavigationBar.class, UIToolbar.class]) {
        SEL s = @selector(setTintColor:);
        Method m = class_getInstanceMethod(c, s);
        void (*orig)(id, SEL, UIColor *) = (void *)method_getImplementation(m);
        IMP imp = imp_implementationWithBlock(^(UIView *me, UIColor *col) { orig(me, s, UIColor.labelColor); });
        if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    }
}

#pragma mark - accent text

static BOOL gViberAccent;
static CGFloat gHue = -1;

static BOOL isAccent(UIColor *c) {
    if (!c || gHue < 0) return NO;
    UIColor *l = [c resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]];
    CGFloat h, s, v, a;
    if (![l getHue:&h saturation:&s brightness:&v alpha:&a] || s < 0.3 || a < 0.5) return NO;
    if (gViberAccent) return h > 0.66 && h < 0.76;   // Viber's purples spread over 240 to 270 degrees
    CGFloat d = fabs(h - gHue);
    return MIN(d, 1 - d) < 0.025;
}

// Accent or Viber's own purple (icons drawn before they were recolored).
BOOL UIsAccentColor(UIColor *c) {
    if (!c) return NO;
    if (isAccent(c)) return YES;
    UIColor *l = [c resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]];
    CGFloat h, s, v, a;
    return [l getHue:&h saturation:&s brightness:&v alpha:&a] && s >= 0.3 && a >= 0.5 && h > 0.66 && h < 0.76;
}

// Inside a control, or tappable on its own: the accent says "this does something", keep it.
static BOOL interactive(UIView *v) {
    static Class listContent;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ listContent = NSClassFromString(@"UIListContentView"); });
    for (UIView *p = v; p; p = p.superview) {
        if ([p isKindOfClass:UIControl.class]) return YES;
        if (listContent && [p isKindOfClass:listContent]) return YES;   // system list rows (Unslop's own screens) choose their colors
        if (p.userInteractionEnabled && p.gestureRecognizers.count && (p == v || p == v.superview)) return YES;
        if ([p isKindOfClass:UITableViewCell.class] || [p isKindOfClass:UICollectionViewCell.class]) break;
    }
    return NO;
}

// A very light accent (Yellow) can't be read as the selected tab's label, which gets the
// accent's text shade instead. The label's color comes inside its attributed text.
static void hookTabLabels(void) {
    if (!UPref(@"theme.native") || !UAccentPrefersDarkContent()) return;
    UIColor *shade = UAccentTextColor();
    SEL s = @selector(setAttributedText:);
    Method m = class_getInstanceMethod(UILabel.class, s);
    void (*orig)(id, SEL, NSAttributedString *) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UILabel *me, NSAttributedString *t) {
        if (t.length && [NSStringFromClass(me.class) containsString:@"_UITabButton"] &&
            isAccent([t attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL])) {
            NSMutableAttributedString *r = [t mutableCopy];
            [r addAttribute:NSForegroundColorAttributeName value:shade range:NSMakeRange(0, r.length)];
            t = r;
        }
        orig(me, s, t);
    }));
}

static void hookAccentLabels(void) {
    UIColor *accent = UAccentColorFor(UAccentID());
    gViberAccent = [UAccentID() isEqual:@"viber"];
    CGFloat h, s, v, a;
    UIColor *l = [accent resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]];
    if (![l getHue:&h saturation:&s brightness:&v alpha:&a] || s < 0.3) return;   // gray accents: nothing to tell apart
    gHue = h;
    SEL sel = @selector(setTextColor:);
    Method m = class_getInstanceMethod(UILabel.class, sel);
    void (*orig)(id, SEL, UIColor *) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UILabel *me, UIColor *c) {
        if (isAccent(c) && me.superview && !interactive(me)) c = UIColor.secondaryLabelColor;
        orig(me, sel, c);
    }));
    // A label colored before it was added to its cell is checked again once it is on screen.
    SEL w = @selector(didMoveToWindow);
    Method mw = class_getInstanceMethod(UILabel.class, w);
    IMP imp = imp_implementationWithBlock(^(UILabel *me) {
        struct objc_super sup = {me, UIView.class};
        ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, w);
        if (me.window && isAccent(me.textColor) && !interactive(me)) orig(me, sel, UIColor.secondaryLabelColor);
    });
    if (!class_addMethod(UILabel.class, w, imp, method_getTypeEncoding(mw))) {
        void (*ow)(id, SEL) = (void *)method_getImplementation(mw);
        method_setImplementation(mw, imp_implementationWithBlock(^(UILabel *me) {
            ow(me, w);
            if (me.window && isAccent(me.textColor) && !interactive(me)) orig(me, sel, UIColor.secondaryLabelColor);
        }));
    }
}

#pragma mark - tab badge

static void hookBadges(void) {
    SEL s = @selector(setBadgeValue:);
    Method m = class_getInstanceMethod(UITabBarItem.class, s);
    void (*orig)(id, SEL, NSString *) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UITabBarItem *me, NSString *v) {
        NSString *t = [v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSCharacterSet *notDigit = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
        BOOL count = t.length && ([t rangeOfCharacterFromSet:notDigit].location == NSNotFound || [t isEqual:@"!"]);
        orig(me, s, count ? v : nil);
    }));
}

void UInstallMonochrome(void) {
    hookSwitches();
    hookBarTints();
    hookNavTint();
    hookAccentLabels();
    hookTabLabels();
    hookBadges();
    ULOG(@"monochrome: switches %@, bar tints, accent text, badges", USwitchID());
}

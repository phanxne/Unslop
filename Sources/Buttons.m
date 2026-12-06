// SPDX-License-Identifier: GPL-3.0-or-later
// Native look: Viber's own buttons drawn as system ones (iOS 26 and later).
//
// - The Chats camera button is the system camera symbol in its glass bar button, instead of
//   Viber's camera animation.
// - Viber's pill and round buttons (banner and in-chat actions, confirm buttons, the forward
//   shortcut beside media) sit on Liquid Glass. Viber's fill, border or blur behind the title
//   goes; a button filled with a strong color keeps that color as the glass tint, as a
//   prominent glass button does, and the rest are clear glass.
// Viber still lays out and runs every button; only what is drawn behind the title changes.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Unslop.h"

static const void *kGlassKey = &kGlassKey, *kTintKey = &kTintKey, *kSymbolKey = &kSymbolKey;

static void after(Class c, SEL s, void (^then)(UIView *)) {
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) return;
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(UIView *v) {
        orig(v, s);
        then(v);
    });
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

static void afterBool(Class c, SEL s, void (^then)(UIView *)) {
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) return;
    void (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(UIView *v, BOOL on) {
        orig(v, s, on);
        then(v);
    });
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

#pragma mark - glass buttons

// The color a view is filled with: its background, or the first color of a gradient layer
// on it. Nil when it is clear.
static UIColor *fillOf(UIView *v) {
    UIColor *c = v.backgroundColor;
    if (!c) {
        NSArray<CALayer *> *layers = [@[v.layer] arrayByAddingObjectsFromArray:v.layer.sublayers ?: @[]];
        for (CALayer *l in layers) {
            if (![l isKindOfClass:CAGradientLayer.class]) continue;
            id first = ((CAGradientLayer *)l).colors.firstObject;
            if (first) { c = [UIColor colorWithCGColor:(__bridge CGColorRef)first]; break; }
        }
    }
    c = [c resolvedColorWithTraitCollection:v.traitCollection];
    CGFloat a = 0;
    if (!c || ![c getRed:NULL green:NULL blue:NULL alpha:&a] || a < 0.05) return nil;
    return c;
}

static BOOL holdsContent(UIView *v) {
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:v.subviews];
    for (NSUInteger i = 0; i < q.count && i < 40; i++) {
        if ([q[i] isKindOfClass:UILabel.class] || [q[i] isKindOfClass:UIImageView.class]) return YES;
        [q addObjectsFromArray:q[i].subviews];
    }
    return NO;
}

// What draws the button's shape: the button itself when it is filled or bordered, or a
// subview covering it with a fill, gradient, blur or border and no title or icon inside.
static UIView *chromeOf(UIView *b, UIView *glass, UIColor **tint) {
    *tint = nil;
    UIColor *own = fillOf(b);
    if (own || b.layer.borderWidth > 0) { *tint = own; return b; }
    CGSize z = b.bounds.size;
    for (UIView *s in b.subviews) {
        if (s == glass || s.hidden || s.alpha < 0.01) continue;
        if ([s isKindOfClass:UILabel.class] || [s isKindOfClass:UIImageView.class]) continue;
        if (fabs(s.frame.size.width - z.width) > 2 || fabs(s.frame.size.height - z.height) > 2) continue;
        if (holdsContent(s)) continue;
        UIColor *f = fillOf(s);
        for (UIView *t in s.subviews) { if (f) break; f = fillOf(t); }   // a gradient view inside
        if (f || [s isKindOfClass:UIVisualEffectView.class] || s.layer.borderWidth > 0) { *tint = f; return s; }
    }
    return nil;
}

static BOOL strong(UIColor *c) {
    CGFloat h, s, br, a;
    return c && [c getHue:&h saturation:&s brightness:&br alpha:&a] && s > 0.35 && a > 0.5;
}

API_AVAILABLE(ios(26.0))
static UIGlassEffect *glassEffect(UIColor *tint) {
    UIGlassEffect *g = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    g.interactive = YES;
    if (tint) g.tintColor = tint;
    return g;
}

static void glassify(UIView *b) {
    if (@available(iOS 26, *)) {
        CGSize z = b.bounds.size;
        if (z.width < 16 || z.height < 16) return;
        UIVisualEffectView *g = objc_getAssociatedObject(b, kGlassKey);
        UIColor *fill = nil;
        UIView *chrome = chromeOf(b, g, &fill);
        if (!chrome && !g) return;   // a plain title or icon button stays plain

        CGFloat radius = -1;
        if (chrome) {
            radius = chrome.layer.cornerRadius;
            if (chrome == b) {
                if (b.backgroundColor) b.backgroundColor = nil;
                if (b.layer.borderWidth > 0) b.layer.borderWidth = 0;
                for (CALayer *l in b.layer.sublayers)
                    if ([l isKindOfClass:CAGradientLayer.class] && !l.hidden) l.hidden = YES;
            } else {
                chrome.alpha = 0;
            }
        }
        if (!g) {
            g = [[UIVisualEffectView alloc] initWithEffect:glassEffect(nil)];
            g.userInteractionEnabled = NO;
            objc_setAssociatedObject(b, kGlassKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UDevLog([NSString stringWithFormat:@"buttons: glass on %@ %.0fx%.0f %@", NSStringFromClass(b.class),
                     z.width, z.height, chrome == b ? @"own fill" : NSStringFromClass(chrome.class)]);
        }
        if (chrome) {
            UIColor *tint = strong(fill) ? fill : nil;
            id now = tint ?: NSNull.null;
            if (![objc_getAssociatedObject(b, kTintKey) isEqual:now]) {
                objc_setAssociatedObject(b, kTintKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                g.effect = glassEffect(tint);
            }
            CGFloat side = MIN(z.width, z.height);
            g.cornerConfiguration = radius > 0 && radius < side * 0.4
                ? [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:radius]]
                : [UICornerConfiguration capsuleConfiguration];
        }
        if (g.superview != b) [b insertSubview:g atIndex:0];
        else if (b.subviews.firstObject != g) [b sendSubviewToBack:g];
        if (!CGRectEqualToRect(g.frame, b.bounds)) g.frame = b.bounds;
    }
}

#pragma mark - bar buttons

// A bar button with a Native look icon gets the plain system symbol, which UIKit sizes as
// in its own bars; the replaced icon keeps the small box of Viber's original.
static UIImage *barImage(UIImage *img) {
    UIImage *sym = UPlainSymbolFor(img);
    if (img) UDevLog([NSString stringWithFormat:@"buttons: bar image %@ %.0fx%.0f mode=%ld -> %@", UImageSourceName(img) ?: @"-",
                      img.size.width, img.size.height, (long)img.renderingMode, sym ? @"symbol" : @"kept"]);
    return sym ?: img;
}

static void hookBarImages(void) {
    Class c = UIBarButtonItem.class;
    SEL set = @selector(setImage:);
    Method m = class_getInstanceMethod(c, set);
    void (*oSet)(id, SEL, UIImage *) = (void *)method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(id me, UIImage *img) { oSet(me, set, barImage(img)); });
    if (!class_addMethod(c, set, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);

    SEL init = @selector(initWithImage:style:target:action:);
    Method mi = class_getInstanceMethod(c, init);
    id (*oInit)(id, SEL, UIImage *, UIBarButtonItemStyle, id, SEL) = (void *)method_getImplementation(mi);
    method_setImplementation(mi, imp_implementationWithBlock(^id(id me, UIImage *img, UIBarButtonItemStyle st, id t, SEL a) {
        return oInit(me, init, barImage(img), st, t, a);
    }));
}

#pragma mark - the Chats camera

// Viber's camera animation (with its tinted copy) gives way to the system camera symbol,
// in the size and color the system uses for bar button symbols.
static void nativeCamera(UIView *v) {
    UIImageView *sym = objc_getAssociatedObject(v, kSymbolKey);
    if (!sym) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleBody
                                                                                           scale:UIImageSymbolScaleLarge];
        sym = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"camera" withConfiguration:cfg]];
        sym.contentMode = UIViewContentModeCenter;
        sym.tintColor = UIColor.labelColor;   // as the system draws bar button symbols on glass
        sym.userInteractionEnabled = NO;
        objc_setAssociatedObject(v, kSymbolKey, sym, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *s in v.subviews)
        if (s != sym && ![s isKindOfClass:UIButton.class] && s.alpha > 0) s.alpha = 0;
    if (sym.superview != v) [v addSubview:sym];
    if (!CGRectEqualToRect(sym.frame, v.bounds)) sym.frame = v.bounds;
    if (v.layer.filters.count) v.layer.filters = nil;   // the accent hue shift made for the animation
}

#pragma mark - the chat's back button

// Viber's chat back button is its own glass button with a chevron picture as its
// background; it becomes the system chevron at the size bar buttons use, in the tint
// color as the system back buttons on other screens. Its title (the unread count) is kept.
static void nativeBack(UIViewController *chat) {
    SEL get = NSSelectorFromString(@"backButton");
    if (![chat respondsToSelector:get]) return;
    UIButton *b = ((id (*)(id, SEL))objc_msgSend)(chat, get);
    if (![b isKindOfClass:UIButton.class]) return;
    static UIImage *chevron;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
        chevron = [UIImage systemImageNamed:@"chevron.backward" withConfiguration:cfg];
    });
    // Viber gives the button a white tint of its own; the system back buttons use the accent.
    // Viber resets the button's foreground color, so the color is part of the image.
    UIColor *accent = UAccentColorFor(UAccentID());
    static UIImage *tinted;
    static UIColor *tintedWith;
    if (!tinted || ![tintedWith isEqual:accent]) {
        tinted = [chevron imageWithTintColor:accent renderingMode:UIImageRenderingModeAlwaysOriginal];
        tintedWith = accent;
    }
    UIButtonConfiguration *c = b.configuration;
    if (c) {
        if (!c.background.image && c.image == tinted) return;
        UIButtonConfiguration *n = [c copy];
        n.background.image = nil;
        n.image = tinted;
        b.configuration = n;
    } else if ([b imageForState:UIControlStateNormal] != tinted) {
        [b setBackgroundImage:nil forState:UIControlStateNormal];
        [b setImage:tinted forState:UIControlStateNormal];
    }
}

void UInstallNativeButtons(void) {
    hookBarImages();
    if (@available(iOS 26, *)) {} else return;
    int n = 0;
    Class cam = NSClassFromString(@"ViberCamera.CameraBarItemViewImpl");
    after(cam, @selector(layoutSubviews), ^(UIView *v) { nativeCamera(v); });
    after(cam, @selector(didMoveToWindow), ^(UIView *v) { if (v.window) nativeCamera(v); });

    // The forward shortcut beside media: a white arrow on a gray disc, which on clear glass
    // takes the label color as system glass buttons do.
    Class fwd = NSClassFromString(@"ViberChatUI.MessageViewForwardIcon");
    after(fwd, @selector(layoutSubviews), ^(UIView *v) {
        glassify(v);
        for (UIView *s in v.subviews) {
            if (![s isKindOfClass:UIImageView.class]) continue;
            UIImageView *iv = (UIImageView *)s;
            if (iv.image && iv.image.renderingMode != UIImageRenderingModeAlwaysTemplate)
                iv.image = [iv.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            if (![iv.tintColor isEqual:UIColor.labelColor]) iv.tintColor = UIColor.labelColor;
        }
    });
    if (fwd) n++;
    for (NSString *name in @[@"ViberChatUI.MessageViewSideActionButton",
                             @"ViberChatUI.ConfirmButton",
                             @"_TtC11ViberChatUIP33_BA0410E801CB3FC69CDCCB7789B7308310PillButton",
                             @"ViberMessageReminders.ConfirmButton",
                             @"ViberUIComponentsApp.BorderedButton",
                             @"ViberUIComponentsApp.AlertBannerButton",
                             @"ViberUIComponentsApp.InChatActionButton",
                             @"ViberUIComponentsApp.AIBubblePillButton",
                             @"VIBAlertBannerButton",
                             @"VIBRoundedButton"]) {
        Class c = NSClassFromString(name);
        if (!c) continue;
        after(c, @selector(layoutSubviews), ^(UIView *v) { glassify(v); });
        afterBool(c, @selector(setHighlighted:), ^(UIView *v) { glassify(v); });
        n++;
    }
    // The round glass buttons at the top of the More screen: glyphs in the label color,
    // as on the system's glass bar buttons.
    after(NSClassFromString(@"Viber.MoreScreenButtonGroupView"), @selector(layoutSubviews), ^(UIView *v) {
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:v.subviews];
        for (NSUInteger i = 0; i < q.count && i < 20; i++) {
            [q addObjectsFromArray:q[i].subviews];
            if (![q[i] isKindOfClass:UIButton.class]) continue;
            UIButton *b = (UIButton *)q[i];
            if (b.configuration) {
                if (![b.configuration.baseForegroundColor isEqual:UIColor.labelColor]) {
                    UIButtonConfiguration *c = [b.configuration copy];
                    c.baseForegroundColor = UIColor.labelColor;
                    b.configuration = c;
                }
                continue;
            }
            for (NSNumber *st in @[@(UIControlStateNormal), @(UIControlStateHighlighted)]) {
                UIImage *img = [b imageForState:st.unsignedIntegerValue];
                if (img && img.renderingMode != UIImageRenderingModeAlwaysTemplate)
                    [b setImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:st.unsignedIntegerValue];
            }
            if (![b.tintColor isEqual:UIColor.labelColor]) b.tintColor = UIColor.labelColor;
        }
    });

    Class chat = NSClassFromString(@"VIBConversationDetailVC");
    for (NSString *name in @[@"makeBackButtonIfNeeded", @"setupEmptyBackButtonBadge", @"viewWillAppear:"]) {
        SEL sel = NSSelectorFromString(name);
        if ([name hasSuffix:@":"]) afterBool(chat, sel, ^(UIView *vc) { nativeBack((UIViewController *)vc); });
        else after(chat, sel, ^(UIView *vc) { nativeBack((UIViewController *)vc); });
    }
    for (NSString *name in @[@"updateLiquidGlassBackButtonTitle:", @"setupBackButtonBadge:"]) {
        SEL sel = NSSelectorFromString(name);
        Method m = chat ? class_getInstanceMethod(chat, sel) : NULL;
        if (!m) continue;
        // The argument is passed on untouched (a title or a count), so it is not retained.
        const char *types = method_getTypeEncoding(m);
        if (!types || strstr(types, "d") || strstr(types, "f")) continue;
        void (*orig)(id, SEL, void *) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(UIViewController *vc, void *arg) {
            orig(vc, sel, arg);
            nativeBack(vc);
        }));
    }
    ULOG(@"buttons: camera symbol, chat back button and glass on %d button classes", n);
}

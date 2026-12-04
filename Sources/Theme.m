// SPDX-License-Identifier: GPL-3.0-or-later
// Native look: system bars, system accent, system colors/fonts on the chat list.
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>

static void styleLabel(UILabel *l, UIFontWeight w, UIColor *c) {
    if (![l isKindOfClass:UILabel.class]) return;
    // Keep Viber's point size so its manual layout does not clip; swap family + color.
    l.font = [UIFont systemFontOfSize:l.font.pointSize weight:w];
    if (c) l.textColor = c;
    l.adjustsFontForContentSizeCategory = NO;
}

static id kv(id o, NSString *k) { return [o respondsToSelector:NSSelectorFromString(k)] ? [o valueForKey:k] : nil; }

static void restyleChatCell(UITableViewCell *cell) {
    UIColor *bg = UIColor.systemBackgroundColor;
    cell.backgroundColor = bg;
    cell.contentView.backgroundColor = bg;
    styleLabel(kv(cell, @"nameLabel"), UIFontWeightSemibold, UIColor.labelColor);
    styleLabel(kv(cell, @"messageTextLabel"), UIFontWeightRegular, UIColor.secondaryLabelColor);
    styleLabel(kv(cell, @"dateLabel"), UIFontWeightRegular, UIColor.secondaryLabelColor);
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

static void applyTint(UIWindow *w) { w.tintColor = UIColor.systemBlueColor; }

// Viber builds its accent purples in code (#7360F2 and lighter or darker shades from its
// theme files), so a window tint does not reach them. Colors made from RGB values in
// that purple range become blue: Viber's main purple turns into system blue, and the
// other shades keep their saturation and brightness with the hue moved to blue.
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
    // One smooth mapping for every shade: hue to system blue's 211 degrees, and
    // saturation and brightness scaled so Viber's main purple (#7360F2: s 0.60, v 0.95)
    // lands exactly on system blue (s 1, v 1). Lighter and darker shades keep their
    // distance from it, so gradients and anti-aliased edges stay smooth.
    s = MIN(1, s / 0.604); v = MIN(1, v / 0.949);
    CGFloat f = 211.0 / 60.0 - 3.0;                       // sector 3: cyan to blue
    *r = v * (1 - s); *g = v * (1 - s * f); *b = v;
    return YES;
}

static void hookAccentColors(void) {
    Class meta = object_getClass(UIColor.class);
    SEL cs = @selector(colorWithRed:green:blue:alpha:);
    Method cm = class_getInstanceMethod(meta, cs);
    UIColor *(*origC)(id, SEL, CGFloat, CGFloat, CGFloat, CGFloat) = (void *)method_getImplementation(cm);
    class_replaceMethod(meta, cs, imp_implementationWithBlock(^UIColor *(id cls, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
        blueRGB(&r, &g, &b);
        return origC(cls, cs, r, g, b, a);
    }), method_getTypeEncoding(cm));
    SEL cgs = @selector(initWithCGColor:);
    Method cgm = class_getInstanceMethod(UIColor.class, cgs);
    UIColor *(*origCG)(id, SEL, CGColorRef) = (void *)method_getImplementation(cgm);
    class_replaceMethod(UIColor.class, cgs, imp_implementationWithBlock(^UIColor *(id me, CGColorRef col) {
        CGColorSpaceRef sp = col ? CGColorGetColorSpace(col) : NULL;
        if (sp && CGColorSpaceGetModel(sp) == kCGColorSpaceModelRGB && CGColorGetNumberOfComponents(col) == 4) {
            const CGFloat *k = CGColorGetComponents(col);
            CGFloat r = k[0], g = k[1], b = k[2];
            if (blueRGB(&r, &g, &b)) {
                CGFloat comps[4] = {r, g, b, k[3]};
                CGColorRef blue = CGColorCreate(sp, comps);
                UIColor *out = origCG(me, cgs, blue);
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
        blueRGB(&r, &g, &b);
        return origI(me, is, r, g, b, a);
    }), method_getTypeEncoding(im));
}

// Icons with Viber's purple baked into the image (tab bar, bar buttons, chips). Small
// images whose visible pixels are mostly purple get those pixels moved to blue; other
// pixels, symbol and template images, and anything larger than an icon are left alone.
static UIColor *bluedColor(UIColor *c) {
    CGFloat r, g, b, a;
    if (![c getRed:&r green:&g blue:&b alpha:&a] || !blueRGB(&r, &g, &b)) return c;
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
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
// purple (248 degrees) to system blue (211); it has no other colors.
static void hueRotate(UIView *v) {
    Class f = NSClassFromString(@"CAFilter");
    SEL make = NSSelectorFromString(@"filterWithType:");
    if (!f || ![f respondsToSelector:make] || v.layer.filters.count) return;
    id filter = ((id (*)(id, SEL, NSString *))objc_msgSend)(f, make, @"colorHueRotate");
    if (!filter) return;
    [filter setValue:@(-37.0 * M_PI / 180.0) forKey:@"inputAngle"];
    v.layer.filters = @[filter];
}

static void hookCameraButton(void) {
    Class c = NSClassFromString(@"ViberCamera.CameraBarItemViewImpl");
    SEL s = @selector(didMoveToWindow);
    if (!c) return;
    Method m = class_getInstanceMethod(c, s);
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    IMP blk = imp_implementationWithBlock(^(UIView *me) { orig(me, s); if (me.window) hueRotate(me); });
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
// light/dark choice is respected: saturated (accent) -> system blue, light
// neutral -> light gray, dark neutral -> dark gray.
UIColor *UMapBubbleColor(UIColor *c) {
    if (![c isKindOfClass:UIColor.class]) return c;
    CGFloat h, sat, b, a;
    if (![c getHue:&h saturation:&sat brightness:&b alpha:&a]) {
        CGFloat w; if (![c getWhite:&w alpha:&a]) return c;
        sat = 0; b = w;
    }
    if (a < 0.1) return c;
    if (sat > 0.35) return [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:a];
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

    // Borderless bubbles.
    UReplace(NSClassFromString(@"VIBBubbleShapeHelper"),
             NSSelectorFromString(@"shouldDrawBorderOnBubbleForConversationUIStyle:"), YES,
             ^BOOL(Class c, unsigned long long style) { return NO; });
    // Rounded, capsule-style input field (Viber's own alternate design).
    UReplace(NSClassFromString(@"VIBMessageInputField"), NSSelectorFromString(@"isRoundedDesign"), NO,
             ^BOOL(id s) { return YES; });
    ULOG(@"chat styling hooked");
}

void UInstallTheme(void) {
    if (UPref(@"theme.native")) { applyBars(); hookChatList(); }
    if (UPref(@"theme.chat")) hookChat();
    if (UPref(@"theme.tint")) hookWindowTint();
    ULOG(@"theme installed (native=%d tint=%d)", UPref(@"theme.native"), UPref(@"theme.tint"));
}

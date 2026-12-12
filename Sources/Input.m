// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat: the message field as in Messages. Viber's blurred bar behind the field goes,
// the text area becomes a Liquid Glass capsule, and the attachment button a glass circle
// with a plus. Viber still builds, sizes and runs the field; this only changes what is
// drawn behind its views.
#import <objc/runtime.h>
#import "Unslop.h"

static const void *kGlassKey = &kGlassKey, *kEdgeKey = &kEdgeKey;
static Class gTextField, gOption;
static const CGFloat kCircle = 44;   // the round glass buttons beside the 48 pt capsule

static UIVisualEffectView *glassView(void) {
    UIVisualEffect *e = nil;
    if (@available(iOS 26, *)) {
        UIGlassEffect *g = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        g.interactive = YES;
        e = g;
    } else {
        e = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
    }
    UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:e];
    v.userInteractionEnabled = NO;
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (@available(iOS 26, *)) v.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
    else v.layer.cornerCurve = kCACornerCurveContinuous;
    return v;
}

static void plain(UIView *v) {
    if (v.backgroundColor) v.backgroundColor = nil;
    if (v.layer.borderWidth > 0) v.layer.borderWidth = 0;
    if (v.layer.shadowOpacity > 0) v.layer.shadowOpacity = 0;
}

static UIView *find(UIView *root, Class c) {
    if (!root || !c) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < q.count && i < 200; i++) {
        if ([q[i] isKindOfClass:c]) return q[i];
        [q addObjectsFromArray:q[i].subviews];
    }
    return nil;
}

static UIView *ancestor(UIView *v, Class c) {
    while (v && ![v isKindOfClass:c]) v = v.superview;
    return v;
}

// A glass circle of diameter d centred on view v, kept just under it in its superview.
static void circleUnder(UIView *v, CGFloat d, BOOL show) {
    UIVisualEffectView *g = objc_getAssociatedObject(v, kGlassKey);
    if (!g && !show) return;
    if (!g) {
        g = glassView();
        g.autoresizingMask = UIViewAutoresizingNone;
        objc_setAssociatedObject(v, kGlassKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (g.superview != v.superview) [v.superview insertSubview:g belowSubview:v];
    CGRect r = CGRectMake(CGRectGetMidX(v.frame) - d / 2, CGRectGetMidY(v.frame) - d / 2, d, d);
    if (!CGRectEqualToRect(g.frame, r)) g.frame = r;
    if (@available(iOS 26, *)) {} else g.layer.cornerRadius = d / 2;
    g.hidden = !show;
}

// The text area's own blur (a visual effect view filling the box around the text) turns
// into a glass capsule.
static void glassCapsule(UIView *field, UIView *text) {
    for (UIView *box = text.superview; box && box != field; box = box.superview) {
        for (UIView *s in box.subviews) {
            if (![s isKindOfClass:UIVisualEffectView.class] || !CGRectEqualToRect(s.frame, box.bounds)) continue;
            UIVisualEffectView *fx = (UIVisualEffectView *)s;
            if (@available(iOS 26, *)) {
                if (![fx.effect isKindOfClass:UIGlassEffect.class]) {
                    UIGlassEffect *g = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
                    g.interactive = YES;
                    fx.effect = g;
                    fx.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
                    fx.clipsToBounds = NO;
                }
            }
            plain(box);
            return;
        }
    }
}

// Room around the circles, as in Messages: 10 pt from the screen edges, 8 pt to the capsule.
static void spacePlus(UIView *field, UIView *plus) {
    UIStackView *row = nil;
    UIView *cell = plus;
    for (UIView *v = plus.superview; v && v != field; cell = v, v = v.superview)
        if ([v isKindOfClass:UIStackView.class] && [((UIStackView *)v).arrangedSubviews containsObject:cell] &&
            [field isEqual:v.superview]) { row = (UIStackView *)v; break; }
    if (!row) return;
    NSDirectionalEdgeInsets m = row.directionalLayoutMargins;
    if (!row.layoutMarginsRelativeArrangement || m.leading != 14 || m.top != 0 || m.bottom != 0 || m.trailing != 6) {
        row.layoutMarginsRelativeArrangement = YES;
        row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 14, 0, 6);
    }
    if ([row customSpacingAfterView:cell] != 18) [row setCustomSpacing:18 afterView:cell];
    // The send button sits outside the row, at the field's right edge: moved in to match.
    UIView *send = find(field, NSClassFromString(@"VIBSendMessageButtonContainer"));
    CGAffineTransform t = CGAffineTransformMakeTranslation(-4, 0);
    if (send && !CGAffineTransformEqualToTransform(send.transform, t)) send.transform = t;
}

// Viber's send button is one gradient circle for both jobs. Empty field: a glass circle
// with the microphone, as Messages has. Text typed: the accent circle with the arrow.
static void restyleSend(UIView *field, UITextView *text) {
    Class sendClass = NSClassFromString(@"VIBSendMessageButton");
    Class gradient = NSClassFromString(@"ViberCoreUI.LinearGradientView");
    BOOL typing = text.hasText;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:field];
    for (NSUInteger i = 0; i < q.count && i < 200; i++) {
        UIView *b = q[i];
        if (![b isKindOfClass:sendClass]) { [q addObjectsFromArray:b.subviews]; continue; }
        UIView *g = nil;
        for (UIView *s in b.subviews) if ([s isKindOfClass:gradient]) g = s;
        UIButton *button = (UIButton *)find(b, UIButton.class);
        if (!g) continue;
        BOOL visible = b.alpha > 0.01 && !b.hidden;
        CGFloat ga = typing ? 1 : 0;
        if (g.alpha != ga) g.alpha = ga;
        circleUnder(g, kCircle, visible && !typing);
        UIColor *tint = typing ? UOnAccentColor() : UIColor.labelColor;
        if (button) button.tintColor = tint;
        UIImageView *iv = button.imageView;
        if (iv.image && iv.image.renderingMode != UIImageRenderingModeAlwaysTemplate)
            [button setImage:[iv.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    }
}

static void restyle(UIView *field) {
    // Viber's bar behind the field: its blur goes, and the conversation fades under the
    // field with the system's own scroll edge effect instead.
    UIView *bar = ancestor(field.superview, NSClassFromString(@"VIBMessageInputField"));
    Class blur = NSClassFromString(@"ViberUIComponentsShared.AdjustableVisualEffectView");
    for (UIView *s in bar.subviews)
        if ([s isKindOfClass:blur] && s.alpha > 0) s.alpha = 0;
    if (bar) plain(bar);
    plain(field);
    if (@available(iOS 26, *)) {
        if (bar.window && !objc_getAssociatedObject(bar, kEdgeKey)) {
            UIViewController *chat = nil;
            for (UIResponder *r = field; r; r = r.nextResponder)
                if ([r isKindOfClass:UIViewController.class] && [NSStringFromClass(r.class) isEqualToString:@"VIBConversationDetailVC"]) {
                    chat = (UIViewController *)r;
                    break;
                }
            UIScrollView *list = chat.isViewLoaded ? (UIScrollView *)find(chat.view, NSClassFromString(@"ViberChatUI.ConversationCollectionViewImpl")) : nil;
            if (list) {
                UIScrollEdgeElementContainerInteraction *edge = UIScrollEdgeElementContainerInteraction.new;
                edge.scrollView = list;
                edge.edge = UIRectEdgeBottom;
                [bar addInteraction:edge];
                objc_setAssociatedObject(bar, kEdgeKey, edge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }

    UITextView *text = (UITextView *)find(field, gTextField);
    if (text) glassCapsule(field, text);
    // The placeholder shrinks to fit instead of being cut at the largest text sizes.
    for (UILabel *l in text.subviews) if ([l isKindOfClass:UILabel.class] && !l.adjustsFontSizeToFitWidth) {
        l.adjustsFontSizeToFitWidth = YES;
        l.minimumScaleFactor = 0.4;
    }
    // The attachment button: a glass circle behind its plus.
    UIView *plus = find(field, gOption);
    if (plus && [plus convertPoint:CGPointZero toView:field].x <= 40) {
        circleUnder(plus, kCircle, !plus.hidden && plus.alpha > 0.01);
        spacePlus(field, plus);
    }
    if ([text isKindOfClass:UITextView.class]) restyleSend(field, text);
}

// Viber gives the send button a new picture, drawn in its theme's color, when the field's
// state or the appearance changes: it takes the button's tint instead, so the microphone is
// never white on the light glass.
// VoiceOver: Viber labels the microphone with a sentence in title case ("Send Voice Message.
// Tap And Hold To Record, Slide To Cancel"). Messages says what the button is and gives the
// gesture as a hint; the send label Viber sets while typing passes through.
static void hookSendLabel(void) {
    Class c = NSClassFromString(@"VIBSendMessageButtonContainer");
    if (!c) return;
    SEL s = @selector(setAccessibilityLabel:);
    void (*orig)(id, SEL, NSString *) = (void *)class_getMethodImplementation(c, s);
    static NSString *const hint = @"Touch and hold to record, slide left to cancel.";
    IMP imp = imp_implementationWithBlock(^(UIView *v, NSString *label) {
        BOOL voice = [label rangeOfString:@"voice" options:NSCaseInsensitiveSearch].location != NSNotFound;
        orig(v, s, voice ? @"Voice Message" : label);
        if (voice) v.accessibilityHint = hint;
        else if ([v.accessibilityHint isEqualToString:hint]) v.accessibilityHint = nil;
    });
    const char *types = method_getTypeEncoding(class_getInstanceMethod(c, s));
    if (!class_addMethod(c, s, imp, types)) class_replaceMethod(c, s, imp, types);
}

static void hookSendImage(void) {
    Class send = NSClassFromString(@"VIBSendMessageButton");
    SEL s = @selector(setImage:forState:);
    Method m = class_getInstanceMethod(UIButton.class, s);
    if (!send || !m) return;
    void (*orig)(id, SEL, UIImage *, UIControlState) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIButton *b, UIImage *img, UIControlState st) {
        if (img && img.renderingMode != UIImageRenderingModeAlwaysTemplate && [b.superview isKindOfClass:send])
            img = [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        orig(b, s, img, st);
    }));
}

void UInstallGlassInput(void) {
    Class field = NSClassFromString(@"ViberInputField.RoundedDesignInputFieldView");
    gTextField = NSClassFromString(@"VIBMessageTextField");
    gOption = NSClassFromString(@"ViberInputField.MessageInputFieldOptionButton");
    hookSendLabel();
    Method m = field ? class_getInstanceMethod(field, @selector(layoutSubviews)) : NULL;
    if (!m || !gTextField || !gOption) { ULOG(@"input: Viber's field classes missing, field kept"); return; }
    // Viber lays the field out before it is on screen, so this runs after each layout and
    // again when the field joins a window.
    for (NSString *name in @[@"layoutSubviews", @"didMoveToWindow"]) {
        SEL sel = NSSelectorFromString(name);
        Method mm = class_getInstanceMethod(field, sel);
        void (*orig)(id, SEL) = (void *)method_getImplementation(mm);
        IMP imp = imp_implementationWithBlock(^(UIView *v) {
            orig(v, sel);
            restyle(v);
        });
        if (!class_addMethod(field, sel, imp, method_getTypeEncoding(mm))) method_setImplementation(mm, imp);
    }
    // Typing swaps the microphone for the send arrow without a new layout pass.
    [NSNotificationCenter.defaultCenter addObserverForName:UITextViewTextDidChangeNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        if (![n.object isKindOfClass:gTextField]) return;
        UIView *f = ancestor(n.object, field);
        if (f) restyle(f);
    }];
    hookSendImage();
    ULOG(@"input: glass field on");
}

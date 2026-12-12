// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat: the things around the messages, as in Messages. The header shows the
// avatar centered with the name and a chevron under it (Viber's "Tap here for more
// options" line goes), day headers are plain small gray text instead of blurred pills,
// and the button that jumps to the latest message is a Liquid Glass circle.
#import <objc/runtime.h>
#import "Unslop.h"

static void after(Class c, SEL s, void (^then)(UIView *)) {
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) { ULOG(@"chat chrome: %@ missing", NSStringFromClass(c)); return; }
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(UIView *v) {
        orig(v, s);
        then(v);
    });
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

static void dayHeader(UIView *stamp) {
    for (UIView *pill in stamp.subviews) {
        for (UIView *s in pill.subviews) {
            if ([s isKindOfClass:UILabel.class]) {
                UILabel *l = (UILabel *)s;
                UIFont *f = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
                if (![l.font isEqual:f]) l.font = f;
                if (![l.textColor isEqual:UIColor.secondaryLabelColor]) l.textColor = UIColor.secondaryLabelColor;
            } else if (s.alpha > 0) {
                s.alpha = 0;   // the pill's blur and tint
            }
        }
    }
}

static void jumpButton(UIView *button) {
    if (@available(iOS 26, *)) {
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:button.subviews];
        for (NSUInteger i = 0; i < q.count && i < 8; i++) {
            if (![q[i] isKindOfClass:UIVisualEffectView.class]) { [q addObjectsFromArray:q[i].subviews]; continue; }
            UIVisualEffectView *fx = (UIVisualEffectView *)q[i];
            if ([fx.effect isKindOfClass:UIGlassEffect.class]) return;
            UIGlassEffect *g = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
            g.interactive = YES;
            fx.effect = g;
            fx.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
            return;
        }
    }
}

static const void *kChevronKey = &kChevronKey, *kPillKey = &kPillKey;

// Viber's title view: an avatar box, a stack with the name and a status line, and a small
// arrow. Laid out again after Viber's own layout: avatar on top in the middle of the
// screen, the name under it with a chevron, as Messages has.
static void header(UIView *tv) {
    UIView *avatar = nil, *arrow = nil;
    UIStackView *stack = nil;
    UIImageView *chev = objc_getAssociatedObject(tv, kChevronKey);
    UIView *pill = objc_getAssociatedObject(tv, kPillKey);
    for (UIView *s in tv.subviews) {
        if (s == chev || s == pill) continue;
        if ([s isKindOfClass:UIStackView.class]) stack = (UIStackView *)s;
        else if ([s isKindOfClass:UIImageView.class] && s.bounds.size.width < 16) arrow = s;
        else if (!avatar && s.bounds.size.width >= 24 && fabs(s.bounds.size.width - s.bounds.size.height) < 1) avatar = s;
    }
    UILabel *name = (UILabel *)stack.arrangedSubviews.firstObject;
    if (!avatar || ![name isKindOfClass:UILabel.class] || !tv.window) return;
    for (UIView *line in stack.arrangedSubviews)
        if (line != name && line.alpha > 0) line.alpha = 0;   // status and hint line

    // VoiceOver: the name, with what a tap does as a hint, as Messages reads its header.
    if (name.text.length && ![tv.accessibilityLabel isEqualToString:name.text]) {
        tv.isAccessibilityElement = YES;
        tv.accessibilityLabel = name.text;
        tv.accessibilityHint = @"Shows chat details";
        tv.accessibilityTraits = UIAccessibilityTraitButton;
    }

    UIFont *f = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    if (![name.font isEqual:f]) name.font = f;
    if (![name.textColor isEqual:UIColor.labelColor]) name.textColor = UIColor.labelColor;
    if (!chev) {
        UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightSemibold];
        chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward" withConfiguration:c]];
        chev.tintColor = UIColor.secondaryLabelColor;
        chev.userInteractionEnabled = NO;
        objc_setAssociatedObject(tv, kChevronKey, chev, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (chev.superview != tv) [tv addSubview:chev];
    if (arrow.alpha > 0) arrow.alpha = 0;

    // The bar's middle, in the title view (which is off center when the bar has buttons
    // on one side only), kept inside the title view.
    CGFloat W = tv.bounds.size.width, midY = CGRectGetMidY(tv.bounds);
    CGFloat cx = [tv convertPoint:CGPointMake(CGRectGetMidX(tv.window.bounds), 0) fromView:nil].x;
    CGSize ns = [name sizeThatFits:CGSizeMake(W, CGFLOAT_MAX)];
    CGSize cs = chev.image.size;
    CGFloat nameW = MIN(ceil(ns.width), W - cs.width - 3), rowW = nameW + 3 + cs.width;
    cx = MAX(rowW / 2, MIN(W - rowW / 2, cx));
    CGFloat side = 32, top = midY - 27;
    CGRect a = CGRectMake(round(cx - side / 2), top, side, side);
    if (!CGRectEqualToRect(avatar.frame, a)) avatar.frame = a;
    CGFloat nameH = ceil(f.lineHeight);
    CGRect st = CGRectMake(round(cx - rowW / 2), CGRectGetMaxY(a) + 4, nameW, nameH);
    if (!CGRectEqualToRect(stack.frame, st)) stack.frame = st;
    if (!CGRectEqualToRect(name.frame, CGRectMake(0, 0, nameW, nameH))) name.frame = CGRectMake(0, 0, nameW, nameH);
    chev.frame = CGRectMake(CGRectGetMaxX(st) + 3, CGRectGetMidY(st) - cs.height / 2, cs.width, cs.height);

    // The name and chevron sit on a small glass capsule.
    if (@available(iOS 26, *)) {
        if (!pill) {
            UIVisualEffectView *g = [[UIVisualEffectView alloc] initWithEffect:[UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular]];
            g.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
            g.userInteractionEnabled = NO;
            pill = g;
            objc_setAssociatedObject(tv, kPillKey, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (pill.superview != tv) [tv insertSubview:pill belowSubview:stack];
        CGRect p = CGRectInset(CGRectUnion(st, chev.frame), -8, -3);
        if (!CGRectEqualToRect(pill.frame, p)) pill.frame = p;
    }
}

void UInstallChatChrome(void) {
    after(NSClassFromString(@"VIBNavigationCenteredTitleView"), @selector(layoutSubviews), ^(UIView *v) { header(v); });
    after(NSClassFromString(@"ViberChatUI.ConversationDateStampSV"), @selector(layoutSubviews), ^(UIView *v) { dayHeader(v); });
    after(NSClassFromString(@"ViberChatUI.ConversationJumpToLastMessageButton"), @selector(layoutSubviews), ^(UIView *v) { jumpButton(v); });
    ULOG(@"chat chrome: header, day headers and jump button on");
}

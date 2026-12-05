// SPDX-License-Identifier: GPL-3.0-or-later
// Native chat: the small things around the messages, as in Messages. Day headers are
// plain small gray text instead of blurred pills, and the button that jumps to the latest
// message is a Liquid Glass circle.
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

void UInstallChatChrome(void) {
    after(NSClassFromString(@"ViberChatUI.ConversationDateStampSV"), @selector(layoutSubviews), ^(UIView *v) { dayHeader(v); });
    after(NSClassFromString(@"ViberChatUI.ConversationJumpToLastMessageButton"), @selector(layoutSubviews), ^(UIView *v) { jumpButton(v); });
    ULOG(@"chat chrome: day headers and jump button on");
}

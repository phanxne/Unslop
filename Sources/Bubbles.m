// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat: message bubbles shaped like Messages. Every bubble has 18 pt continuous
// corners, and the last bubble of a run from the same side has a tail at its bottom outer
// corner, in the bubble's own color.
//
// Viber marks the *first* bubble of a run by squaring one top corner (its corner mask is
// then not all four corners). That mark is kept on the message's view data, Viber is told
// to round every corner, and the run ends are worked out from the rows on screen: a bubble
// is the last of its run when the next message starts a new run, comes from the other
// side, or is not there at all.
// (The conversation is a collection view of message cells.)
#import <objc/runtime.h>
#import "Unslop.h"

static const CGFloat kRadius = 18;
static const void *kFirstKey = &kFirstKey, *kTailKey = &kTailKey, *kLastKey = &kLastKey;
static Class gMessageView;

static id val(id o, NSString *k) { return [o respondsToSelector:NSSelectorFromString(k)] ? [o valueForKey:k] : nil; }

static UIView *bubbleOf(UIView *mv) {
    UIView *b = val(mv, @"bubbleContentView");
    return [b isKindOfClass:UIView.class] && b.superview ? b : nil;
}

static BOOL isOutgoing(UIView *mv) { return [val(val(mv, @"data"), @"isOutgoing") boolValue]; }
static BOOL isFirst(UIView *mv) { return [objc_getAssociatedObject(val(mv, @"data"), kFirstKey) boolValue]; }

// In groups Viber rounds every corner of a received bubble, so a new run from someone else
// is told by its sender (or by the name Viber shows over a run's first bubble).
static BOOL newSender(UIView *mv, UIView *next) {
    if (isOutgoing(next)) return NO;
    id d = val(mv, @"data"), n = val(next, @"data");
    if ([val(n, @"shouldShowPersonName") boolValue]) return YES;
    id a = val(d, @"memberID"), b = val(n, @"memberID");
    return a && b && ![a isEqual:b];
}

// A filled bubble (text, voice, links): one with a background color of its own. Photos and
// stickers are left without a tail, as their pictures fill the bubble.
static UIColor *fillOf(UIView *bubble) {
    UIColor *c = [bubble.backgroundColor resolvedColorWithTraitCollection:bubble.traitCollection];
    CGFloat a = 0;
    if (!c || ![c getRed:NULL green:NULL blue:NULL alpha:&a] || a < 0.5) return nil;
    return c;
}

// The tail at the bottom corner of a bubble with frame r and corner radius rad, on the
// right for outgoing messages and mirrored for incoming ones. Drawn in the bubble's
// superview, just under the bubble; the part inside the bubble is hidden by it.
static UIBezierPath *tailPath(CGRect r, CGFloat rad, BOOL right) {
    CGFloat x0 = right ? CGRectGetMaxX(r) : CGRectGetMinX(r), y0 = CGRectGetMaxY(r), s = right ? 1 : -1;
    CGFloat drop = MIN(8, rad * 0.5);   // where the edge starts to flare out
    UIBezierPath *p = UIBezierPath.bezierPath;
    [p moveToPoint:CGPointMake(x0 - s * rad, y0 - rad)];
    [p addLineToPoint:CGPointMake(x0, y0 - rad)];
    [p addLineToPoint:CGPointMake(x0, y0 - drop)];
    // Outer edge out to the tip, level with the bubble's bottom.
    [p addCurveToPoint:CGPointMake(x0 + s * 5.5, y0)
         controlPoint1:CGPointMake(x0, y0 - drop * 0.35)
         controlPoint2:CGPointMake(x0 + s * 2.5, y0 - 0.4)];
    // The notch under the tip, back into the bottom edge.
    [p addCurveToPoint:CGPointMake(x0 - s * 4.5, y0 - 1.8)
         controlPoint1:CGPointMake(x0 + s * 2.5, y0 + 0.15)
         controlPoint2:CGPointMake(x0 - s * 1.5, y0 - 0.7)];
    [p addCurveToPoint:CGPointMake(x0 - s * 11, y0)
         controlPoint1:CGPointMake(x0 - s * 6.5, y0 - 0.9)
         controlPoint2:CGPointMake(x0 - s * 8.5, y0)];
    [p addLineToPoint:CGPointMake(x0 - s * rad, y0)];
    [p closePath];
    return p;
}

static void roundAll(CALayer *l, CGFloat rad) {
    if (l.cornerRadius != rad) l.cornerRadius = rad;
    CACornerMask all = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    if (l.maskedCorners != all) l.maskedCorners = all;
    if (![l.cornerCurve isEqual:kCACornerCurveContinuous]) l.cornerCurve = kCACornerCurveContinuous;
}

// Photos and videos sit in a rounded frame of their own, the bubble's size, with a thin
// accent border; Messages shows them borderless with the bubble's corners.
static void unframeMedia(UIView *bubble, CGFloat rad) {
    CGSize size = bubble.bounds.size;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:bubble.subviews];
    for (NSUInteger i = 0; i < q.count && i < 12; i++) {
        UIView *v = q[i];
        if (fabs(v.bounds.size.width - size.width) > 1 || fabs(v.bounds.size.height - size.height) > 1) continue;
        if (v.layer.borderWidth > 0) v.layer.borderWidth = 0;
        if (v.layer.cornerRadius > 0) roundAll(v.layer, rad);
        [q addObjectsFromArray:v.subviews];
    }
}

static void shape(UIView *mv) {
    UIView *b = bubbleOf(mv);
    if (!b) return;
    CGFloat rad = MIN(kRadius, floor(b.bounds.size.height / 2));
    roundAll(b.layer, rad);
    unframeMedia(b, rad);

    CAShapeLayer *tail = objc_getAssociatedObject(mv, kTailKey);
    UIColor *fill = fillOf(b);
    // Viber's light theme has white received bubbles, which its border set off from the chat;
    // without the border they take Messages' light gray.
    CGFloat sat = 0, bright = 0;
    if (fill && !isOutgoing(mv) && [fill getHue:NULL saturation:&sat brightness:&bright alpha:NULL] && sat < 0.02 && bright > 0.96)
        b.backgroundColor = fill = [UIColor colorWithWhite:0.91 alpha:1];
    BOOL want = fill && [objc_getAssociatedObject(mv, kLastKey) boolValue] && !b.hidden && b.alpha > 0.01;
    if (!want) { tail.hidden = YES; return; }
    if (!tail) {
        tail = CAShapeLayer.layer;
        objc_setAssociatedObject(mv, kTailKey, tail, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (tail.superlayer != b.superview.layer) [b.superview.layer insertSublayer:tail below:b.layer];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    tail.hidden = NO;
    tail.fillColor = fill.CGColor;
    tail.path = tailPath(b.frame, rad, isOutgoing(mv)).CGPath;
    [CATransaction commit];
}

static UIView *messageViewIn(UIView *cell) {
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:cell];
    for (NSUInteger i = 0; i < q.count && i < 24; i++) {
        if ([q[i] isKindOfClass:gMessageView]) return q[i];
        [q addObjectsFromArray:q[i].subviews];
    }
    return nil;
}

// Run ends among the rows on screen. The last row of the conversation always ends a run;
// a bubble whose next message is not on screen yet keeps what it had.
static void markRunEnds(UICollectionView *cv) {
    NSArray<UICollectionViewCell *> *cells = [cv.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(a.frame.origin.y) compare:@(b.frame.origin.y)];
    }];
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
    for (UICollectionViewCell *c in cells) {
        if (c.hidden) continue;
        UIView *mv = messageViewIn(c);
        NSIndexPath *ip = [cv indexPathForCell:c];
        if (mv && ip) { [views addObject:mv]; [paths addObject:ip]; }
    }
    NSInteger lastSection = cv.numberOfSections - 1;
    NSInteger lastItem = lastSection >= 0 ? [cv numberOfItemsInSection:lastSection] - 1 : -1;
    for (NSUInteger i = 0; i < views.count; i++) {
        UIView *mv = views[i];
        NSNumber *last = nil;
        if (i + 1 < views.count) {
            UIView *next = views[i + 1];
            last = @(isFirst(next) || isOutgoing(next) != isOutgoing(mv) || newSender(mv, next));
        } else if (paths[i].section == lastSection && paths[i].item == lastItem) {
            last = @YES;
        }
        if (last && ![objc_getAssociatedObject(mv, kLastKey) isEqual:last])
            objc_setAssociatedObject(mv, kLastKey, last, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        shape(mv);
    }
}

void UInstallMessagesBubbles(void) {
    gMessageView = NSClassFromString(@"VIBMessageView");
    Class helper = NSClassFromString(@"VIBBubbleShapeHelper");
    SEL cs = NSSelectorFromString(@"backgroundRoundedCornersForViewModel:");
    Method cm = helper ? class_getClassMethod(helper, cs) : NULL;
    if (!gMessageView || !cm) { ULOG(@"bubbles: Viber classes missing, bubbles left as they are"); return; }

    // Viber's corner mask: remember the run's first bubble, round every corner.
    unsigned long long (*oCorners)(id, SEL, id) = (void *)method_getImplementation(cm);
    method_setImplementation(cm, imp_implementationWithBlock(^unsigned long long(Class c, id vm) {
        unsigned long long m = oCorners(c, cs, vm);
        if (vm) objc_setAssociatedObject(vm, kFirstKey, @((m & 15) != 15), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return m | 15;
    }));

    Method ml = class_getInstanceMethod(gMessageView, @selector(layoutSubviews));
    void (*oLay)(id, SEL) = (void *)method_getImplementation(ml);
    method_setImplementation(ml, imp_implementationWithBlock(^(UIView *mv) {
        oLay(mv, @selector(layoutSubviews));
        shape(mv);
    }));

    // The conversation's list, after each layout pass (scrolling, new messages).
    Class list = NSClassFromString(@"ViberChatUI.ConversationCollectionViewImpl");
    Method cl = list ? class_getInstanceMethod(list, @selector(layoutSubviews)) : NULL;
    if (cl) {
        void (*oList)(id, SEL) = (void *)method_getImplementation(cl);
        IMP imp = imp_implementationWithBlock(^(UICollectionView *cv) {
            oList(cv, @selector(layoutSubviews));
            markRunEnds(cv);
        });
        if (!class_addMethod(list, @selector(layoutSubviews), imp, method_getTypeEncoding(cl))) method_setImplementation(cl, imp);
    } else ULOG(@"bubbles: conversation list class missing, no tails");
    ULOG(@"bubbles: Messages shapes on");
}

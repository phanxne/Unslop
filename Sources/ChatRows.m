// SPDX-License-Identifier: GPL-3.0-or-later
// Native look: rows of Viber's chat list laid out like the conversation list in Messages.
// Avatar on the left with an accent dot beside it for unread chats (no counts), the name
// in semibold, the time and a chevron at the top right, two lines of preview in the
// secondary color. Viber still builds and fills its cell; this moves its views after
// Viber's own layout and hides the extras Messages does not have (unread counts, the
// last message's check marks, the call back button, AI Remix badges).
#import <objc/runtime.h>
#import "Unslop.h"

static const CGFloat kLead = 24;     // room for the unread dot
static const CGFloat kAvatar = 50;
static const CGFloat kGap = 12;      // avatar to text
static const CGFloat kTrail = 16;

static const void *kDotKey = &kDotKey, *kChevronKey = &kChevronKey;

static id prop(id o, NSString *k) {
    return [o respondsToSelector:NSSelectorFromString(k)] ? [o valueForKey:k] : nil;
}

static void setFont(UILabel *l, CGFloat size, UIFontWeight w, UIColor *c) {
    if (![l isKindOfClass:UILabel.class]) return;
    UIFont *f = [UIFont systemFontOfSize:size weight:w];
    if (![l.font isEqual:f]) l.font = f;
    if (c && ![l.textColor isEqual:c]) l.textColor = c;
}

static void gone(UIView *v) {
    if (![v isKindOfClass:UIView.class]) return;
    if (v.alpha > 0) v.alpha = 0;
    if (v.userInteractionEnabled) v.userInteractionEnabled = NO;
}

static BOOL shown(UIView *v) { return [v isKindOfClass:UIView.class] && !v.hidden && v.superview; }

static CGFloat textWidth(UILabel *l) {
    return ceil([l sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width);
}

void UMessagesRowLayout(UITableViewCell *cell) {
    UIView *content = cell.contentView;
    CGFloat W = content.bounds.size.width, H = content.bounds.size.height;
    if (W < 200 || H < 44) return;

    UIView *avatar = prop(cell, @"avatarView");
    UILabel *name = prop(cell, @"nameLabel"), *date = prop(cell, @"dateLabel"), *text = prop(cell, @"messageTextLabel");
    if (![name isKindOfClass:UILabel.class] || ![text isKindOfClass:UILabel.class] || ![date isKindOfClass:UILabel.class]) return;

    // Unread, as Viber decided it: its count badge or its "marked as unread" badge is up.
    UIView *badge = prop(cell, @"badgeView"), *marked = prop(cell, @"badgeMarkedAsUnreadView");
    BOOL unread = shown(badge) || shown(marked);
    for (NSString *k in @[@"badgeView", @"badgeCountLabel", @"badgeMarkedAsUnreadView", @"badgeNewLabel",
                          @"lastMessageStateImageView", @"missedCallRecallButton", @"remixResultImageView"])
        gone(prop(cell, k));

    UIView *dot = objc_getAssociatedObject(cell, kDotKey);
    if (!dot) {
        dot = UIView.new;
        dot.layer.cornerRadius = 5;
        dot.userInteractionEnabled = NO;
        [content addSubview:dot];
        objc_setAssociatedObject(cell, kDotKey, dot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    dot.backgroundColor = UIColor.tintColor;
    dot.hidden = !unread;
    dot.frame = CGRectMake((kLead - 10) / 2, (H - 10) / 2, 10, 10);
    [content bringSubviewToFront:dot];

    // The avatar, with its badge (online, business) kept at the same corner.
    if ([avatar isKindOfClass:UIView.class]) {
        UIView *ab = prop(cell, @"avatarBadgeIconView");
        CGRect old = avatar.frame;
        CGRect now = CGRectMake(kLead, round((H - kAvatar) / 2), kAvatar, kAvatar);
        if (!CGRectEqualToRect(old, now)) {
            if (shown(ab)) {
                CGRect b = ab.frame;
                CGFloat dx = CGRectGetMaxX(old) - CGRectGetMaxX(b), dy = CGRectGetMaxY(old) - CGRectGetMaxY(b);
                b.origin = CGPointMake(CGRectGetMaxX(now) - dx - b.size.width, CGRectGetMaxY(now) - dy - b.size.height);
                ab.frame = b;
            }
            avatar.frame = now;
        }
    }

    CGFloat x = kLead + kAvatar + kGap;
    setFont(name, 17, UIFontWeightSemibold, UIColor.labelColor);
    setFont(date, 15, UIFontWeightRegular, UIColor.secondaryLabelColor);
    setFont(text, 15, UIFontWeightRegular, UIColor.secondaryLabelColor);
    if (text.numberOfLines != 2) text.numberOfLines = 2;

    // Time and chevron, top right.
    UIImageView *chev = objc_getAssociatedObject(cell, kChevronKey);
    if (!chev) {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward" withConfiguration:cfg]];
        chev.tintColor = UIColor.tertiaryLabelColor;
        chev.userInteractionEnabled = NO;
        [content addSubview:chev];
        objc_setAssociatedObject(cell, kChevronKey, chev, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat top = 11, nameH = ceil(name.font.lineHeight);
    CGSize cs = chev.image.size;
    chev.frame = CGRectMake(W - kTrail - cs.width, top + (nameH - cs.height) / 2, cs.width, cs.height);
    CGFloat dw = MIN(textWidth(date), W / 3), dh = ceil(date.font.lineHeight);
    date.frame = CGRectMake(CGRectGetMinX(chev.frame) - 6 - dw, top + (nameH - dh) / 2, dw, dh);

    // Name, then the small marks Viber puts after it (verified, muted, snoozed, pinned).
    NSMutableArray<UIView *> *marks = [NSMutableArray array];
    CGFloat marksW = 0;
    for (NSString *k in @[@"verifiedMarkImageView", @"mutedSignImageView", @"snoozedIcon", @"favoriteImageView", @"birthdayGiftImageView"]) {
        UIView *m = prop(cell, k);
        if (shown(m) && m.alpha > 0 && m.frame.size.width > 0) { [marks addObject:m]; marksW += m.frame.size.width + 4; }
    }
    CGFloat room = CGRectGetMinX(date.frame) - 8 - x - marksW;
    CGFloat nw = MIN(textWidth(name), MAX(room, 40));
    name.frame = CGRectMake(x, top, nw, nameH);
    CGFloat mx = CGRectGetMaxX(name.frame) + 4;
    for (UIView *m in marks) {
        CGSize s = m.frame.size;
        m.frame = CGRectMake(mx, top + (nameH - s.height) / 2, s.width, s.height);
        mx += s.width + 4;
    }

    // Preview: two lines under the name, full width (a failed send's mark sits at its end).
    UIView *failed = prop(cell, @"failedBadgeImageView");
    CGFloat end = W - kTrail;
    if (shown(failed)) {
        CGSize s = failed.frame.size;
        failed.frame = CGRectMake(end - s.width, CGRectGetMaxY(name.frame) + 4, s.width, s.height);
        end -= s.width + 6;
    }
    CGFloat th = ceil(text.font.lineHeight * 2) + 1;
    text.frame = CGRectMake(x, CGRectGetMaxY(name.frame) + 2, end - x, MIN(th, H - CGRectGetMaxY(name.frame) - 4));

    // Separators start under the text, as in Messages (Viber's list has none).
    UIEdgeInsets sep = UIEdgeInsetsMake(0, x, 0, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(cell.separatorInset, sep)) cell.separatorInset = sep;
    UIView *tv = cell.superview;
    while (tv && ![tv isKindOfClass:UITableView.class]) tv = tv.superview;
    if (tv && ((UITableView *)tv).separatorStyle == UITableViewCellSeparatorStyleNone) {
        ((UITableView *)tv).separatorStyle = UITableViewCellSeparatorStyleSingleLine;
        ((UITableView *)tv).separatorColor = UIColor.separatorColor;
    }
}

static void after(Class c, NSString *name) {
    SEL s = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(c, s);
    if (!m) { ULOG(@"rows: %@ missing", name); return; }
    // The method's arguments are all objects or BOOLs; only the receiver matters here, so the
    // original is called through a forwarding block of the same shape.
    const char *types = method_getTypeEncoding(m);
    unsigned n = method_getNumberOfArguments(m);
    if (n == 2) {
        void (*o)(id, SEL) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(UITableViewCell *cell) {
            o(cell, s);
            UMessagesRowLayout(cell);
        }));
    } else if (n == 15) {
        // layoutTextDependentLabelsTextWasChanged:...boundsWidthChanged: (13 BOOLs)
        typedef void (*F)(id, SEL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL, BOOL);
        F o = (F)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(UITableViewCell *cell, BOOL a, BOOL b, BOOL c2, BOOL d, BOOL e,
                                                                  BOOL f, BOOL g, BOOL h, BOOL i, BOOL j, BOOL k, BOOL l, BOOL mm) {
            o(cell, s, a, b, c2, d, e, f, g, h, i, j, k, l, mm);
            UMessagesRowLayout(cell);
        }));
    } else {
        ULOG(@"rows: %@ has %u arguments (%s), not hooked", name, n, types);
    }
}

void UInstallMessagesRows(void) {
    Class c = NSClassFromString(@"VIBChatsListCell");
    if (!c) { ULOG(@"rows: VIBChatsListCell missing"); return; }
    after(c, @"layoutSubviews");
    after(c, @"layoutTextDependentLabelsTextWasChanged:muteWasChanged:snoozeWasChanged:nameWasChanged:dateWasChanged:"
             @"isFavoriteWasChanged:unreadCountWasChanged:lastMessageCallTypeChanged:failedStateChanged:"
             @"newBadgeLayoutWasChanged:lastMessageStateImageLayoutChanged:isSMBCustomerAvailableChanged:boundsWidthChanged:");
    ULOG(@"rows: Messages layout on");
}

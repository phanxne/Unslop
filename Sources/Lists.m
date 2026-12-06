// SPDX-License-Identifier: GPL-3.0-or-later
// Native look: Viber's settings-type screens (Settings and every page under it, More,
// chat info) as inset grouped lists with the system grouped colors, like the iOS
// Settings app. Viber builds these tables as plain grouped tables; the style is changed
// while the screen builds them, and the cells take the system cell color.
#import <objc/runtime.h>
#import "Unslop.h"

static NSArray<NSString *> *ListScreenClasses(void) {
    return @[@"ViberSettingsUI.SettingsVC", @"ViberSettingsUI.SettingsDetailBaseVC", @"Viber.SettingsRootVC",
             @"Viber.SettingsDetailVC", @"Viber.MoreScreenViewController", @"ViberChatInfo.ChatInfoViewController"];
}

static __thread int gBuilding;          // inside a list screen's loadView or viewDidLoad
static const void *kInsetKey = &kInsetKey;

static BOOL isInset(UITableView *tv) { return [objc_getAssociatedObject(tv, kInsetKey) boolValue]; }

// A table built before the screen got the chance to ask. UITableView keeps its style in
// the "style" bit field of _tableFlags; its position comes from the ivar's type encoding
// and is checked by reading the style back, so a different layout is left alone.
static long gStyleBit = -2;             // -2 not looked up yet, -1 not found

static unsigned bitsAt(uint8_t *base, long bit, int width) {
    unsigned v = 0;
    for (int i = 0; i < width; i++) v |= ((base[(bit + i) / 8] >> ((bit + i) % 8)) & 1u) << i;
    return v;
}

static void setBits(uint8_t *base, long bit, int width, unsigned v) {
    for (int i = 0; i < width; i++) {
        uint8_t m = (uint8_t)(1u << ((bit + i) % 8));
        if ((v >> i) & 1u) base[(bit + i) / 8] |= m; else base[(bit + i) / 8] &= (uint8_t)~m;
    }
}

// Bit offset of "style" in a {?="name"bN...} encoding, -1 if it is not there.
static long styleBit(const char *t) {
    const char *p = t ? strchr(t, '=') : NULL;
    if (!p) return -1;
    long bit = 0;
    for (p++; *p == '"';) {
        const char *name = p + 1, *q = strchr(name, '"');
        if (!q || q[1] != 'b') return -1;
        char *after; long w = strtol(q + 2, &after, 10);
        if ((size_t)(q - name) == 5 && !strncmp(name, "style", 5)) return bit;
        bit += w; p = after;
    }
    return -1;
}

static BOOL forceInset(UITableView *tv) {
    if (tv.style == UITableViewStyleInsetGrouped) return YES;
    Ivar iv = class_getInstanceVariable(UITableView.class, "_tableFlags");
    if (!iv) return NO;
    uint8_t *base = (uint8_t *)(__bridge void *)tv + ivar_getOffset(iv);
    if (gStyleBit == -2) {
        long bit = styleBit(ivar_getTypeEncoding(iv));
        gStyleBit = -1;
        // A bit field does not straddle a 32-bit unit; try the packed spot, then the next unit.
        long tries[] = {bit, (bit / 32 + 1) * 32};
        for (int i = 0; bit >= 0 && i < 2; i++) {
            if (bitsAt(base, tries[i], 2) != (unsigned)tv.style) continue;
            setBits(base, tries[i], 2, UITableViewStyleInsetGrouped);
            if (tv.style == UITableViewStyleInsetGrouped) { gStyleBit = tries[i]; return YES; }
            setBits(base, tries[i], 2, (unsigned)UITableViewStyleGrouped);
        }
        if (gStyleBit < 0) ULOG(@"lists: table style bit not found");
        return gStyleBit >= 0;
    }
    if (gStyleBit < 0 || bitsAt(base, gStyleBit, 2) != (unsigned)tv.style) return NO;
    setBits(base, gStyleBit, 2, UITableViewStyleInsetGrouped);
    return tv.style == UITableViewStyleInsetGrouped;
}

static void adopt(UITableView *tv) {
    if (tv.style == UITableViewStyleGrouped && !forceInset(tv)) return;
    if (tv.style != UITableViewStyleInsetGrouped) return;
    objc_setAssociatedObject(tv, kInsetKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    tv.backgroundColor = UIColor.systemGroupedBackgroundColor;
    tv.backgroundView = nil;
    tv.separatorColor = UIColor.separatorColor;
    tv.separatorInset = UIEdgeInsetsMake(0, 20, 0, 0);
    // Viber gives the first group no header, so it sits right under the bar; Settings
    // leaves a gap above the first group.
    [tv reloadData];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (tv.tableHeaderView || tv.numberOfSections == 0 || [tv rectForHeaderInSection:0].size.height >= 18) return;
        tv.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tv.bounds.size.width, 20)];
    });
}

static void adoptTables(UIView *v, int depth) {
    if (depth > 6) return;
    if ([v isKindOfClass:UITableView.class]) { adopt((UITableView *)v); return; }
    for (UIView *s in v.subviews) adoptTables(s, depth + 1);
}

// Wraps a screen method so tables created inside it come out inset grouped.
static void wrapBuild(Class c, SEL s) {
    // Only the class's own implementation: a subclass calling super is wrapped once per level.
    unsigned int n = 0; Method *list = class_copyMethodList(c, &n);
    Method own = NULL;
    for (unsigned int i = 0; i < n; i++) if (method_getName(list[i]) == s) own = list[i];
    free(list);
    if (!own) return;
    void (*orig)(id, SEL) = (void *)method_getImplementation(own);
    method_setImplementation(own, imp_implementationWithBlock(^(UIViewController *vc) {
        gBuilding++;
        orig(vc, s);
        gBuilding--;
        if (s == @selector(viewDidLoad)) {
            vc.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
            adoptTables(vc.view, 0);
        }
    }));
}

void UInstallNativeLists(void) {
    // Tables created while a list screen builds itself.
    Method init = class_getInstanceMethod(UITableView.class, @selector(initWithFrame:style:));
    UITableView *(*oInit)(id, SEL, CGRect, UITableViewStyle) = (void *)method_getImplementation(init);
    method_setImplementation(init, imp_implementationWithBlock(^UITableView *(id tv, CGRect f, UITableViewStyle st) {
        if (gBuilding && st == UITableViewStyleGrouped) st = UITableViewStyleInsetGrouped;
        return oInit(tv, @selector(initWithFrame:style:), f, st);
    }));

    int screens = 0;
    for (NSString *name in ListScreenClasses()) {
        Class c = NSClassFromString(name);
        if (!c) { ULOG(@"lists: missing %@", name); continue; }
        wrapBuild(c, @selector(loadView));
        wrapBuild(c, @selector(viewDidLoad));
        screens++;
    }

    // Cells of those tables: the system cell color, whatever Viber's theme set.
    Method lay = class_getInstanceMethod(UITableViewCell.class, @selector(layoutSubviews));
    void (*oLay)(id, SEL) = (void *)method_getImplementation(lay);
    method_setImplementation(lay, imp_implementationWithBlock(^(UITableViewCell *cell) {
        oLay(cell, @selector(layoutSubviews));
        UIView *sup = cell.superview;
        while (sup && ![sup isKindOfClass:UITableView.class]) sup = sup.superview;
        if (!sup || !isInset((UITableView *)sup)) return;
        // Viber's spacer rows between groups, with their own hairline: the gap of the inset
        // list already separates the groups.
        BOOL spacer = cell.bounds.size.height < 20;
        if (spacer != (cell.alpha < 0.01)) cell.alpha = spacer ? 0 : 1;
        UIColor *want = spacer ? UIColor.clearColor : UIColor.secondarySystemGroupedBackgroundColor;
        if (![cell.backgroundColor isEqual:want]) cell.backgroundColor = want;
        if (cell.backgroundView && ![cell.backgroundView.backgroundColor isEqual:want]) cell.backgroundView.backgroundColor = want;
        if (cell.contentView.backgroundColor && ![cell.contentView.backgroundColor isEqual:UIColor.clearColor])
            cell.contentView.backgroundColor = UIColor.clearColor;
    }));
    // Section headers and footers: system background, and Viber's divider strips (a filled
    // bar with a hairline between groups) gone, since the inset groups stand apart already.
    Method hf = class_getInstanceMethod(UITableViewHeaderFooterView.class, @selector(layoutSubviews));
    void (*oHF)(id, SEL) = (void *)method_getImplementation(hf);
    method_setImplementation(hf, imp_implementationWithBlock(^(UITableViewHeaderFooterView *v) {
        oHF(v, @selector(layoutSubviews));
        UIView *sup = v.superview;
        while (sup && ![sup isKindOfClass:UITableView.class]) sup = sup.superview;
        if (!sup || !isInset((UITableView *)sup)) return;
        BOOL divider = [NSStringFromClass(v.class) containsString:@"Divider"];
        if (divider != (v.alpha < 0.01)) v.alpha = divider ? 0 : 1;
        if (!objc_getAssociatedObject(v, kInsetKey)) {
            objc_setAssociatedObject(v, kInsetKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            v.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];
        }
    }));
    ULOG(@"native lists on %d screen classes", screens);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Native Look: the folder chips above Viber's chat list give way to a filter menu in the
// navigation bar, as in Messages and Mail. The chips stay where Viber put them, hidden, and
// still do the work: picking a folder in the menu selects its chip. The folder in use shows
// as the subtitle under "Chats".
#import <objc/runtime.h>
#import "Unslop.h"

static UIViewController *foldersOf(UIViewController *list) {
    for (UIViewController *c in list.childViewControllers)
        if ([NSStringFromClass(c.class) containsString:@"ChatFoldersViewController"]) return c;
    return nil;
}

static UICollectionView *chipsOf(UIViewController *list) {
    UIViewController *folders = foldersOf(list);
    if (!folders.isViewLoaded) return nil;
    NSMutableArray *q = [NSMutableArray arrayWithObject:folders.view];
    for (NSUInteger i = 0; i < q.count && i < 64; i++) {
        if ([q[i] isKindOfClass:UICollectionView.class]) return q[i];
        [q addObjectsFromArray:[q[i] subviews]];
    }
    return nil;
}

static BOOL isPlus(UICollectionViewCell *cell) {
    return [NSStringFromClass(cell.class) containsString:@"Plus"];
}

// Menus hold plain words: an emoji in front of a name (Viber's star on Favorites) goes.
static NSString *plainTitle(NSString *t) {
    NSRange r = [t rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet];
    return r.location == NSNotFound || r.location == 0 ? t : [t substringFromIndex:r.location];
}

// The chip's name; its unread count is a separate label (LabelWithInsets) and is skipped.
static NSString *chipTitle(UICollectionViewCell *cell) {
    NSMutableArray *q = [NSMutableArray arrayWithObject:cell.contentView];
    for (NSUInteger i = 0; i < q.count && i < 64; i++) {
        UIView *v = q[i];
        if ([v isKindOfClass:UILabel.class] && !v.hidden && ![NSStringFromClass(v.class) containsString:@"Insets"] &&
            ((UILabel *)v).text.length)
            return plainTitle(((UILabel *)v).text);
        [q addObjectsFromArray:v.subviews];
    }
    return nil;
}

typedef struct { NSInteger selected, plus; } UChipInfo;

// Every chip's name. Chips off the side of the (hidden) strip have no cell, so the strip is
// scrolled to each one in turn and put back afterwards.
static NSArray<NSString *> *chipTitles(UICollectionView *cv, UChipInfo *info) {
    info->selected = -1; info->plus = -1;
    NSMutableArray *titles = [NSMutableArray array];
    if (cv.numberOfSections < 1) return titles;
    CGPoint keep = cv.contentOffset;
    NSInteger n = [cv numberOfItemsInSection:0];
    NSIndexPath *sel = cv.indexPathsForSelectedItems.firstObject;
    for (NSInteger i = 0; i < n; i++) {
        NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:0];
        UICollectionViewCell *cell = [cv cellForItemAtIndexPath:ip];
        if (!cell) {
            [cv scrollToItemAtIndexPath:ip atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
            [cv layoutIfNeeded];
            cell = [cv cellForItemAtIndexPath:ip];
        }
        if (isPlus(cell)) { info->plus = i; [titles addObject:@""]; continue; }
        if (cell.isSelected || (sel && sel.item == i)) info->selected = i;
        [titles addObject:chipTitle(cell) ?: @""];
    }
    cv.contentOffset = keep;
    return titles;
}

static void pick(UICollectionView *cv, NSInteger i) {
    NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:0];
    id<UICollectionViewDelegate> d = cv.delegate;
    if ([d respondsToSelector:@selector(collectionView:shouldSelectItemAtIndexPath:)] &&
        ![d collectionView:cv shouldSelectItemAtIndexPath:ip]) return;
    [cv selectItemAtIndexPath:ip animated:NO scrollPosition:UICollectionViewScrollPositionNone];
    if ([d respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)])
        [d collectionView:cv didSelectItemAtIndexPath:ip];
}

static void showFilter(UIViewController *list, NSString *name, BOOL filtered) {
    UIBarButtonItem *b = list.navigationItem.leftBarButtonItem;
    b.image = [UIImage systemImageNamed:filtered ? @"line.3.horizontal.decrease.circle.fill" : @"line.3.horizontal.decrease"];
    if (@available(iOS 26, *)) list.navigationItem.subtitle = filtered ? name : nil;
}

static UIBarButtonItem *filterButton(UIViewController *list) {
    __weak UIViewController *weakList = list;
    UIDeferredMenuElement *items = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
        UIViewController *l = weakList;
        UICollectionView *cv = chipsOf(l);
        if (!cv) { done(@[]); return; }
        UChipInfo info;
        NSArray<NSString *> *titles = chipTitles(cv, &info);
        NSMutableArray *folders = [NSMutableArray array];
        for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
            if (i == info.plus) continue;
            NSString *t = titles[i];
            UIAction *a = [UIAction actionWithTitle:t image:nil identifier:nil handler:^(UIAction *x) {
                UICollectionView *c = chipsOf(weakList);
                if (!c) return;
                pick(c, i);
                showFilter(weakList, t, i != 0);
            }];
            a.state = i == info.selected ? UIMenuElementStateOn : UIMenuElementStateOff;
            [folders addObject:a];
        }
        NSMutableArray *out = [NSMutableArray arrayWithObject:
            [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:folders]];
        if (info.plus >= 0) {
            NSInteger plus = info.plus;
            UIAction *add = [UIAction actionWithTitle:@"New Folder" image:[UIImage systemImageNamed:@"folder.badge.plus"]
                                           identifier:nil handler:^(UIAction *x) {
                UICollectionView *c = chipsOf(weakList);
                if (c) pick(c, plus);
            }];
            [out addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[add]]];
        }
        done(out);
    }];
    UIBarButtonItem *b = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease"]
                                                           style:UIBarButtonItemStylePlain target:nil action:nil];
    b.menu = [UIMenu menuWithChildren:@[items]];
    b.accessibilityLabel = @"Filter";
    return b;
}

static void placeFilter(UIViewController *list) {
    UIBarButtonItem *cur = list.navigationItem.leftBarButtonItem;
    if (cur && [cur.accessibilityLabel isEqualToString:@"Filter"]) return;
    if (cur || !foldersOf(list)) return;   // Viber's own left item (edit mode) stays
    list.navigationItem.leftBarButtonItem = filterButton(list);
}

// A class's own copy of an inherited method, calling the inherited one first.
static void addOverride(Class c, SEL s, id (^make)(IMP inherited)) {
    Method m = class_getInstanceMethod(c, s);
    if (!m) return;
    IMP inherited = method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(make(inherited));
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

void UInstallFolderMenu(void) {
    Class list = NSClassFromString(@"ViberChatsList.ChatsListViewController");
    Class floating = NSClassFromString(@"ViberChatsList.FloatingHeaderContainerView");
    Class header = NSClassFromString(@"ViberChatsList.ChatsListTopHeaderView");
    if (!list || !floating || !header) { ULOG(@"folders: chat list classes missing, chips kept"); return; }

    // The chip strip floats over the list, on top of an empty table header that makes room
    // for it: the strip is hidden and the room closed.
    addOverride(floating, @selector(setHidden:), ^id(IMP inherited) {
        return ^(UIView *v, BOOL h) { ((void (*)(id, SEL, BOOL))inherited)(v, @selector(setHidden:), YES); };
    });
    addOverride(floating, @selector(didMoveToWindow), ^id(IMP inherited) {
        return ^(UIView *v) { ((void (*)(id, SEL))inherited)(v, @selector(didMoveToWindow)); v.hidden = YES; };
    });
    addOverride(header, @selector(setFrame:), ^id(IMP inherited) {
        return ^(UIView *v, CGRect f) { f.size.height = 0; ((void (*)(id, SEL, CGRect))inherited)(v, @selector(setFrame:), f); };
    });
    // The table takes the header's height when it is set, so the header is flattened first.
    Method th = class_getInstanceMethod(UITableView.class, @selector(setTableHeaderView:));
    void (*oTH)(id, SEL, UIView *) = (void *)method_getImplementation(th);
    method_setImplementation(th, imp_implementationWithBlock(^(UITableView *tv, UIView *v) {
        if ([v isKindOfClass:header]) v.frame = CGRectMake(v.frame.origin.x, v.frame.origin.y, v.frame.size.width, 0);
        oTH(tv, @selector(setTableHeaderView:), v);
    }));

    addOverride(list, @selector(viewWillAppear:), ^id(IMP inherited) {
        return ^(UIViewController *vc, BOOL a) {
            ((void (*)(id, SEL, BOOL))inherited)(vc, @selector(viewWillAppear:), a);
            placeFilter(vc);
        };
    });
    addOverride(list, @selector(viewDidAppear:), ^id(IMP inherited) {
        return ^(UIViewController *vc, BOOL a) {
            ((void (*)(id, SEL, BOOL))inherited)(vc, @selector(viewDidAppear:), a);
            placeFilter(vc);
        };
    });
    // The chips' screen joins the list after the list appears.
    Class chips = NSClassFromString(@"ViberChatFolders.ChatFoldersViewController");
    // UIKit sends willMove itself when a child is added (didMove is up to the app); the
    // child is in place once the adding code has run.
    if (chips) addOverride(chips, @selector(willMoveToParentViewController:), ^id(IMP inherited) {
        return ^(UIViewController *vc, UIViewController *parent) {
            ((void (*)(id, SEL, id))inherited)(vc, @selector(willMoveToParentViewController:), parent);
            if (![parent isKindOfClass:list]) return;
            __weak UIViewController *p = parent;
            dispatch_async(dispatch_get_main_queue(), ^{ if (p) placeFilter(p); });
        };
    });
    ULOG(@"folders: filter menu on");
}

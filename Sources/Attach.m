// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat: the attachment button left of the message field opens a system menu, as
// the + button in Messages does: Camera, Photos, Files, Location, Contact, and More for
// Viber's own attachment drawer. Camera and Photos are Apple's pickers
// (UIImagePickerController, PHPickerViewController); what they return goes to Viber as if
// it had been dragged into the chat, so Viber's own preview opens with its send button:
// nothing is sent without a tap there. Files is Viber's file picker, which is the system
// document picker.
#import <objc/runtime.h>
#import <objc/message.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Unslop.h"

@interface NSObject (UnslopInputFactory)
- (id)inputFieldFactory;
@end

#pragma mark - handing items to Viber

// A drop session made of item providers, for Viber's drop handler.
@interface UPickedDrop : NSObject <UIDropSession>
@property (nonatomic, strong) NSArray<UIDragItem *> *items;
@property (nonatomic) UIDropSessionProgressIndicatorStyle progressIndicatorStyle;
@end

@implementation UPickedDrop
- (id<UIDragSession>)localDragSession { return nil; }
- (NSProgress *)progress { return [NSProgress discreteProgressWithTotalUnitCount:1]; }
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)); }
- (BOOL)allowsMoveOperation { return NO; }
- (BOOL)isRestrictedToDraggingApplication { return NO; }
- (BOOL)hasItemsConformingToTypeIdentifiers:(NSArray<NSString *> *)ids {
    for (UIDragItem *i in _items)
        for (NSString *t in ids)
            if ([i.itemProvider hasItemConformingToTypeIdentifier:t]) return YES;
    return NO;
}
- (BOOL)canLoadObjectsOfClass:(Class<NSItemProviderReading>)c {
    for (UIDragItem *i in _items) if ([i.itemProvider canLoadObjectOfClass:c]) return YES;
    return NO;
}
- (NSProgress *)loadObjectsOfClass:(Class<NSItemProviderReading>)c
                        completion:(void (^)(NSArray<__kindof id<NSItemProviderReading>> *))completion {
    NSProgress *all = [NSProgress discreteProgressWithTotalUnitCount:(int64_t)_items.count];
    NSMutableArray *out = [NSMutableArray array];
    dispatch_group_t g = dispatch_group_create();
    for (UIDragItem *i in _items) {
        if (![i.itemProvider canLoadObjectOfClass:c]) continue;
        dispatch_group_enter(g);
        [i.itemProvider loadObjectOfClass:c completionHandler:^(id<NSItemProviderReading> o, NSError *e) {
            @synchronized (out) { if (o) [out addObject:o]; }
            dispatch_group_leave(g);
        }];
    }
    dispatch_group_notify(g, dispatch_get_main_queue(), ^{ all.completedUnitCount = all.totalUnitCount; completion(out); });
    return all;
}
@end

static void handToViber(UIViewController *vc, NSArray<NSItemProvider *> *providers) {
    if (!vc || !providers.count) return;
    NSMutableArray *items = [NSMutableArray array];
    for (NSItemProvider *p in providers) [items addObject:[[UIDragItem alloc] initWithItemProvider:p]];
    UPickedDrop *drop = UPickedDrop.new;
    drop.items = items;
    id<UIDropInteractionDelegate> d = (id)vc;
    if (![d respondsToSelector:@selector(dropInteraction:performDrop:)]) { ULOG(@"attach: chat takes no drops"); return; }
    UIDropInteraction *di = [[UIDropInteraction alloc] initWithDelegate:d];
    [vc.view addInteraction:di];
    if ([d respondsToSelector:@selector(dropInteraction:canHandleSession:)] && ![d dropInteraction:di canHandleSession:drop]) {
        [vc.view removeInteraction:di];
        ULOG(@"attach: Viber declined %lu picked item(s)", (unsigned long)items.count);
        return;
    }
    if ([d respondsToSelector:@selector(dropInteraction:sessionDidEnter:)]) [d dropInteraction:di sessionDidEnter:drop];
    if ([d respondsToSelector:@selector(dropInteraction:sessionDidUpdate:)]) [d dropInteraction:di sessionDidUpdate:drop];
    [d dropInteraction:di performDrop:drop];
    [vc.view removeInteraction:di];
    ULOG(@"attach: %lu picked item(s) handed to Viber", (unsigned long)items.count);
}

#pragma mark - pickers

@interface UAttachPickers : NSObject <PHPickerViewControllerDelegate, UIImagePickerControllerDelegate,
                                      UINavigationControllerDelegate>
@property (nonatomic, weak) UIViewController *chat;
@end

static const void *kPickersKey = &kPickersKey;

static UAttachPickers *pickersFor(UIViewController *chat) {
    UAttachPickers *p = objc_getAssociatedObject(chat, kPickersKey);
    if (!p) {
        p = UAttachPickers.new;
        p.chat = chat;
        objc_setAssociatedObject(chat, kPickersKey, p, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return p;
}

@implementation UAttachPickers

- (void)photos {
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.selectionLimit = 0;
    cfg.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
    cfg.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    p.delegate = self;
    [self.chat presentViewController:p animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSMutableArray *providers = [NSMutableArray array];
    for (PHPickerResult *r in results) [providers addObject:r.itemProvider];
    [picker dismissViewControllerAnimated:YES completion:^{ handToViber(self.chat, providers); }];
}

- (void)camera {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) return;
    UIImagePickerController *p = UIImagePickerController.new;
    p.sourceType = UIImagePickerControllerSourceTypeCamera;
    p.mediaTypes = @[UTTypeImage.identifier, UTTypeMovie.identifier];
    p.delegate = self;
    [self.chat presentViewController:p animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    NSItemProvider *p = nil;
    NSURL *movie = info[UIImagePickerControllerMediaURL];
    UIImage *image = info[UIImagePickerControllerOriginalImage];
    if (movie) {
        p = NSItemProvider.new;
        [p registerFileRepresentationForTypeIdentifier:UTTypeMovie.identifier fileOptions:0
                                            visibility:NSItemProviderRepresentationVisibilityAll
                                           loadHandler:^NSProgress *(void (^done)(NSURL *, BOOL, NSError *)) {
            done(movie, NO, nil);
            return nil;
        }];
    }
    else if (image) p = [[NSItemProvider alloc] initWithObject:image];
    [picker dismissViewControllerAnimated:YES completion:^{ if (p) handToViber(self.chat, @[p]); }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - Viber's drawer items

// Viber's + drawer (the plus menu input view) is a grid of items that differs by chat
// (polls in groups, money where Viber Pay works, apps, ...). Its cells are read for their
// titles and icons, and a menu item selects the cell as a tap would.
// Viber makes its drawer the first time it opens, through the chat's input field factory.
// The + menu needs the items before that, so it is made the same way ahead of time.
static UIView *makeDrawer(UIViewController *chat) {
    id injection = nil, source = nil;
    unsigned n = 0;
    Ivar *iv = class_copyIvarList(chat.class, &n);
    for (unsigned i = 0; i < n; i++) {
        const char *t = ivar_getTypeEncoding(iv[i]);
        if (!t || t[0] != '@') continue;
        id v = object_getIvar(chat, iv[i]);
        if (!injection && [v respondsToSelector:@selector(inputFieldFactory)]) injection = v;
        if (!source && [NSStringFromClass([v class]) isEqual:@"VIBMessageInputFieldDataSource"]) source = v;
    }
    free(iv);
    id factory = injection ? ((id (*)(id, SEL))objc_msgSend)(injection, @selector(inputFieldFactory)) : nil;
    SEL make = NSSelectorFromString(@"createPlusMenuInputViewWithDataSource:eventsHandler:");
    SEL set = NSSelectorFromString(@"setPlusMenuInputView:");
    if (!factory || !source || ![factory respondsToSelector:make] || ![chat respondsToSelector:set]) {
        ULOG(@"attach: drawer not made (factory %d, source %d)", factory != nil, source != nil);
        return nil;
    }
    UIView *plus = ((UIView *(*)(id, SEL, id, id))objc_msgSend)(factory, make, source, chat);
    if (plus) ((void (*)(id, SEL, id))objc_msgSend)(chat, set, plus);
    ULOG(@"attach: drawer made ahead");
    return plus;
}

static UICollectionView *drawerGrid(UIViewController *chat) {
    SEL s = NSSelectorFromString(@"plusMenuInputView");
    if (![chat respondsToSelector:s]) return nil;
    UIView *plus = ((UIView *(*)(id, SEL))objc_msgSend)(chat, s);
    if (!plus) plus = makeDrawer(chat);
    if (!plus) return nil;
    // Viber fills the grid as the drawer is about to show.
    SEL wa = NSSelectorFromString(@"willAppear");
    UICollectionView *(^grid)(void) = ^UICollectionView *{
        Ivar iv = class_getInstanceVariable(plus.class, "$__lazy_storage_$_collectionView");
        id cv = iv ? object_getIvar(plus, iv) : nil;
        return [cv isKindOfClass:UICollectionView.class] ? cv : nil;
    };
    UICollectionView *g = grid();
    if ((!g || ![g numberOfItemsInSection:0]) && [plus respondsToSelector:wa]) {
        ((void (*)(id, SEL))objc_msgSend)(plus, wa);
        ULOG(@"attach: drawer filled, %ld items", (long)(grid() ? [grid() numberOfItemsInSection:0] : -1));
    }
    Ivar iv = class_getInstanceVariable(plus.class, "$__lazy_storage_$_collectionView");
    id cv = iv ? object_getIvar(plus, iv) : nil;
    if ([cv isKindOfClass:UICollectionView.class]) return cv;
    for (UIView *v in plus.subviews) if ([v isKindOfClass:UICollectionView.class]) return (UICollectionView *)v;
    return nil;
}

static NSString *cellTitle(UIView *v) {
    if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) return ((UILabel *)v).text;
    for (UIView *s in v.subviews) { NSString *t = cellTitle(s); if (t) return t; }
    return nil;
}

NSArray<NSDictionary *> *UAttachDrawerItems(UIViewController *chat) {
    UICollectionView *cv = drawerGrid(chat);
    if (!cv) return @[];
    // Off screen the grid makes no cells until it has a size: lay it out at the chat's width.
    UIView *plus = cv.superview;
    if (!plus.window && plus.bounds.size.width < 1) {
        plus.frame = CGRectMake(0, 0, chat.view.bounds.size.width ?: 390, 400);
        [plus layoutIfNeeded];
    }
    [cv layoutIfNeeded];
    NSMutableArray *out = [NSMutableArray array];
    NSArray *ips = [cv.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)];
    for (NSIndexPath *ip in ips) {
        NSString *t = [[cellTitle([cv cellForItemAtIndexPath:ip]) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                          componentsJoinedByString:@" "];
        if (t.length) [out addObject:@{@"title": t, @"index": @(ip.item)}];
    }
    NSInteger total = [cv numberOfItemsInSection:0];
    if ((NSInteger)ips.count < total) ULOG(@"attach: %ld of %ld drawer items laid out", (long)ips.count, (long)total);
    return out;
}

void UAttachDrawerSelect(UIViewController *chat, NSInteger i) {
    UICollectionView *cv = drawerGrid(chat);
    NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:0];
    if ([cv.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)])
        [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
}

#pragma mark - the menu

static UIViewController *chatOf(UIView *v) {
    Class conv = NSClassFromString(@"VIBConversationDetailVC");
    for (UIResponder *r = v; r; r = r.nextResponder)
        if ([r isKindOfClass:conv]) return (UIViewController *)r;
    return nil;
}

static void callViber(UIViewController *chat, NSString *name) {
    SEL s = NSSelectorFromString(name);
    if ([chat respondsToSelector:s]) ((void (*)(id, SEL))[chat methodForSelector:s])(chat, s);
    else ULOG(@"attach: %@ missing", name);
}

// Viber's drawer items the menu already has as system pickers or its own rows.
static NSSet *covered(void) {
    return [NSSet setWithArray:@[@"gallery", @"camera", @"contact", @"location", @"file", @"files"]];
}

static NSString *symbolFor(NSString *title) {
    NSString *t = title.lowercaseString;
    NSArray *map = @[@[@"poll", @"chart.bar.xaxis"], @[@"disappear", @"timer"], @[@"app", @"square.grid.2x2"],
                     @[@"money", @"dollarsign.circle"], @[@"pay", @"dollarsign.circle"], @[@"link", @"link"],
                     @[@"catalog", @"bag"], @[@"repl", @"text.bubble"], @[@"gift", @"gift"], @[@"sticker", @"face.smiling"],
                     @[@"gif", @"square.stack"], @[@"remix", @"wand.and.stars"], @[@"ai", @"sparkles"]];
    for (NSArray *m in map) if ([t containsString:m[0]]) return m[1];
    return @"ellipsis.circle";
}

// Menu items in title-style capitalization, next to "Camera", "Photos" and "Files": Viber's
// drawer titles are in sentence case.
NSString *UTitleCase(NSString *s);   // SettingsPagesUI.swift

#pragma mark - stickers

// Stickers, emoji and GIFs: Viber's own panel (it sends what is tapped, as in the drawer),
// shown in a system sheet with a grabber and medium and large heights instead of in the
// keyboard's place.
@interface UStickerSheet : UIViewController
@property (nonatomic, strong) UIView *panel;
@end

@implementation UStickerSheet
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    UISheetPresentationController *sp = self.sheetPresentationController;
    sp.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sp.prefersGrabberVisible = YES;
    sp.prefersScrollingExpandsWhenScrolledToEdge = NO;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UIView *p = self.panel;
    if (p.superview != self.view) {
        [p removeFromSuperview];
        p.translatesAutoresizingMaskIntoConstraints = YES;
        p.frame = self.view.bounds;
        p.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        // The sheet is glass at its medium height and drops the screen's own background: a
        // backing in the panel's color, so the chat doesn't show in a strip around the grabber.
        UIView *back = [[UIView alloc] initWithFrame:self.view.bounds];
        back.autoresizingMask = p.autoresizingMask;
        back.backgroundColor = p.backgroundColor && CGColorGetAlpha(p.backgroundColor.CGColor) > 0.99 ? p.backgroundColor : UIColor.systemBackgroundColor;
        [self.view addSubview:back];
        [self.view addSubview:p];
    }
    SEL wa = NSSelectorFromString(@"willAppear");
    if ([p respondsToSelector:wa]) ((void (*)(id, SEL))objc_msgSend)(p, wa);
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Below the grabber.
    self.panel.frame = UIEdgeInsetsInsetRect(self.view.bounds, UIEdgeInsetsMake(16, 0, 0, 0));
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    SEL da = NSSelectorFromString(@"didAppear");
    if ([self.panel respondsToSelector:da]) ((void (*)(id, SEL))objc_msgSend)(self.panel, da);
}
@end

static BOOL gToSheet;

void UAttachStickers(UIViewController *chat) {
    gToSheet = YES;
    callViber(chat, @"optionsMenuSendStickerDidSelect");
    gToSheet = NO;
}

// Viber puts a panel in the keyboard's place through this; for Stickers it goes to a sheet.
static void hookCustomInput(void) {
    Class c = NSClassFromString(@"VIBConversationDetailVC");
    SEL s = NSSelectorFromString(@"openCustomInputWithInputView:");
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) { ULOG(@"attach: custom input hook missing"); return; }
    void (*orig)(id, SEL, id) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIViewController *chat, UIView *v) {
        if (!gToSheet || !v) { orig(chat, s, v); return; }
        ULOG(@"attach: %@ in a sheet", v.class);
        [chat.view endEditing:YES];
        UStickerSheet *sheet = UStickerSheet.new;
        sheet.panel = v;
        [chat presentViewController:sheet animated:YES completion:nil];
    }));
}

static UIMenu *attachMenu(UIButton *button) {
    __weak UIButton *weakButton = button;
    UIAction *(^item)(NSString *, NSString *, void (^)(UIViewController *)) = ^UIAction *(NSString *t, NSString *sym, void (^go)(UIViewController *)) {
        return [UIAction actionWithTitle:t image:[UIImage systemImageNamed:sym] identifier:nil handler:^(UIAction *a) {
            UIViewController *chat = chatOf(weakButton);
            if (chat) go(chat);
        }];
    };
    UIMenu *media = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        item(@"Camera", @"camera", ^(UIViewController *c) { [pickersFor(c) camera]; }),
        item(@"Photos", @"photo.on.rectangle", ^(UIViewController *c) { [pickersFor(c) photos]; }),
        item(@"Stickers", @"face.smiling", ^(UIViewController *c) { UAttachStickers(c); }),
    ]];
    UIMenu *share = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        // Viber's own Files picker is the system document picker and sends what it picks
        // as files; a picked file handed over as a drop would not be taken.
        item(@"Files", @"doc", ^(UIViewController *c) { callViber(c, @"optionsMenuSendFileDidSelect"); }),
        item(@"Location", @"location", ^(UIViewController *c) { callViber(c, @"optionsMenuSendLocationDidSelect"); }),
        item(@"Contact", @"person.crop.circle", ^(UIViewController *c) { callViber(c, @"optionsMenuSendContactDidSelect"); }),
    ]];
    // The rest of Viber's drawer for this chat (polls, disappearing messages, apps, money,
    // ...), read when the menu opens, each doing what a tap on it in the drawer does.
    UIDeferredMenuElement *viber = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^done)(NSArray<UIMenuElement *> *)) {
        UIViewController *chat = chatOf(weakButton);
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *d in chat ? UAttachDrawerItems(chat) : @[]) {
            NSString *title = d[@"title"];
            if ([covered() containsObject:title.lowercaseString]) continue;
            NSInteger i = [d[@"index"] integerValue];
            [rows addObject:item(UTitleCase(title), symbolFor(title), ^(UIViewController *c) { UAttachDrawerSelect(c, i); })];
        }
        done(@[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:rows]]);
    }];
    return [UIMenu menuWithChildren:@[media, share, viber]];
}

static const void *kMenuKey = &kMenuKey;

// The attachment button is the option button at the far left of the message field. The
// field is laid out before it is on screen, so this does not wait for a window.
static void armButton(UIButton *b) {
    if (objc_getAssociatedObject(b, kMenuKey)) return;
    Class field = NSClassFromString(@"ViberInputField.RoundedDesignInputFieldView");
    UIView *f = b.superview;
    while (f && ![f isKindOfClass:field]) f = f.superview;
    if (!f || [b convertPoint:CGPointZero toView:f].x > 40 || b.bounds.size.width < 1) return;
    objc_setAssociatedObject(b, kMenuKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    b.menu = attachMenu(b);
    b.showsMenuAsPrimaryAction = YES;
    b.accessibilityLabel = @"Attachments";
    ULOG(@"attach: + menu on");
}

// Messages' field has no emoji or photo buttons: emoji are on the keyboard, and stickers and
// photos are in the + menu. Viber shows these two again whenever the field's state changes
// (after a send, when the text is cleared), by setting hidden on the button itself.
static BOOL dropped(UIButton *b) {
    NSString *l = b.accessibilityLabel;
    return [l isEqual:@"Send Emoji Or Stickers"] || [l isEqual:@"Choose Media From Gallery"];
}

static void hook(Class c, SEL s, id block) {
    Method m = class_getInstanceMethod(c, s);
    if (!m) return;
    IMP imp = imp_implementationWithBlock(block);
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

void UInstallAttachMenu(void) {
    hookCustomInput();
    Class opt = NSClassFromString(@"ViberInputField.MessageInputFieldOptionButton");
    Method lay = opt ? class_getInstanceMethod(opt, @selector(layoutSubviews)) : NULL;
    if (!lay) { ULOG(@"attach: option button class missing, Viber's drawer kept"); return; }
    void (*layout)(id, SEL) = (void *)method_getImplementation(lay);
    void (*setHidden)(id, SEL, BOOL) = (void *)class_getMethodImplementation(opt, @selector(setHidden:));
    void (*setLabel)(id, SEL, id) = (void *)class_getMethodImplementation(opt, @selector(setAccessibilityLabel:));
    hook(opt, @selector(layoutSubviews), ^(UIButton *b) {
        layout(b, @selector(layoutSubviews));
        armButton(b);
        if (dropped(b) && !b.hidden) b.hidden = YES;
    });
    hook(opt, @selector(setHidden:), ^(UIButton *b, BOOL hidden) {
        BOOL drop = dropped(b);
        setHidden(b, @selector(setHidden:), hidden || drop);   // hidden views get no touches
    });
    hook(opt, @selector(setAccessibilityLabel:), ^(UIButton *b, NSString *label) {
        if (objc_getAssociatedObject(b, kMenuKey)) label = @"Attachments";
        setLabel(b, @selector(setAccessibilityLabel:), label);
        if (dropped(b) && !b.hidden) b.hidden = YES;
    });
}

#pragma mark - development

static UIButton *findAttachButton(UIView *v) {
    if ([v isKindOfClass:UIButton.class] && objc_getAssociatedObject(v, kMenuKey)) return (UIButton *)v;
    for (UIView *s in v.subviews) { UIButton *b = findAttachButton(s); if (b) return b; }
    return nil;
}

// For -unslop.devscript: "drawer" opens Viber's own drawer, "items" lists its items as the
// + menu reads them, "menu" shows the + menu, "stickers" opens the sticker sheet, "close"
// closes what the chat presents, "field" lists the message field's buttons. Only in My
// Notes: "select=TITLE" runs a drawer item, "tapsticker" taps the first sticker, "file=MB"
// picks a made-up PDF of about that size in Viber's file picker.
void UAttachDev(NSString *cmd) {
    UIWindow *key = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) if ([sc isKindOfClass:UIWindowScene.class])
        for (UIWindow *w in ((UIWindowScene *)sc).windows) if (w.isKeyWindow) key = w;
    if ([cmd isEqual:@"drawer"]) {
        UIButton *b = findAttachButton(key);
        if (!b) { UDevLog(@"attach dev: no + button"); return; }
        b.showsMenuAsPrimaryAction = NO;
        [b sendActionsForControlEvents:UIControlEventTouchUpInside];
        b.showsMenuAsPrimaryAction = YES;
        UDevLog(@"attach dev: drawer opened");
    } else if ([cmd isEqual:@"items"]) {   // the drawer's items as the + menu reads them
        UIButton *b = findAttachButton(key);
        UIViewController *chat = b ? chatOf(b) : nil;
        NSMutableArray *t = [NSMutableArray array];
        for (NSDictionary *d in UAttachDrawerItems(chat)) [t addObject:[NSString stringWithFormat:@"%@ => %@", d[@"title"], UTitleCase(d[@"title"])]];
        UDevLog([NSString stringWithFormat:@"attach dev: items %@ [%@] plus=%@", chat ? @"chat" : @"no chat", [t componentsJoinedByString:@", "], findAttachButton(key).accessibilityLabel]);
    } else if ([cmd isEqual:@"stickers"]) {
        UIButton *b = findAttachButton(key);
        UIViewController *chat = b ? chatOf(b) : nil;
        if (chat) UAttachStickers(chat);
        UDevLog([NSString stringWithFormat:@"attach dev: stickers presented=%@", [chat.presentedViewController class]]);
    } else if ([cmd isEqual:@"tapsticker"]) {   // My Notes only: taps the first sticker in the sheet
        UIViewController *chat = UDevMyNotesChat();
        UStickerSheet *sheet = (UStickerSheet *)chat.presentedViewController;
        if (!chat || ![sheet isKindOfClass:UStickerSheet.class]) { UDevLog(@"attach dev: tapsticker refused"); return; }
        UICollectionView *best = nil;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:sheet.panel];
        while (stack.count) {
            UIView *v = stack.lastObject; [stack removeLastObject]; [stack addObjectsFromArray:v.subviews];
            if ([v isKindOfClass:UICollectionView.class] && [NSStringFromClass([((UICollectionView *)v).delegate class]) containsString:@"StickersInputViewCell"]) best = (UICollectionView *)v;
        }
        NSIndexPath *ip = [best.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)].firstObject;
        UICollectionViewCell *cell = ip ? [best cellForItemAtIndexPath:ip] : nil;
        NSMutableArray *grs = [NSMutableArray array], *vs = cell ? [NSMutableArray arrayWithObject:cell] : [NSMutableArray array];
        while (vs.count) { UIView *x = vs.lastObject; [vs removeLastObject]; [vs addObjectsFromArray:x.subviews]; [grs addObjectsFromArray:x.gestureRecognizers ?: @[]]; }
        for (UIGestureRecognizer *gr in grs) if ([gr isKindOfClass:UITapGestureRecognizer.class]) {
            for (id t in [gr valueForKey:@"_targets"]) {
                Ivar ti = class_getInstanceVariable([t class], "_target"), ai = class_getInstanceVariable([t class], "_action");
                id target = ti ? object_getIvar(t, ti) : nil;
                SEL action = ai ? *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(ai)) : NULL;
                UDevLog([NSString stringWithFormat:@"attach dev: sticker tap target %@ %@", [target class], action ? NSStringFromSelector(action) : @"-"]);
                if (target && action) ((void (*)(id, SEL, id))objc_msgSend)(target, action, gr);
            }
        }
        UDevLog([NSString stringWithFormat:@"attach dev: tapsticker %ld.%ld in %@ selects=%d", (long)ip.section, (long)ip.item, [best.delegate class], [best.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]]);
    } else if ([cmd isEqual:@"menu"]) {   // shows the + menu as a tap would
        UIButton *b = findAttachButton(key);
        SEL s = NSSelectorFromString(@"_presentMenuAtLocation:");
        for (id<UIInteraction> i in b.interactions) if ([i isKindOfClass:UIContextMenuInteraction.class] && [(id)i respondsToSelector:s]) {
            CGPoint p = CGPointMake(CGRectGetMidX(b.bounds), CGRectGetMidY(b.bounds));
            ((void (*)(id, SEL, CGPoint))objc_msgSend)(i, s, p);
            UDevLog(@"attach dev: menu shown");
            return;
        }
        UDevLog(@"attach dev: no menu interaction");
    } else if ([cmd hasPrefix:@"select="]) {   // runs a drawer item by title (My Notes only)
        UIViewController *chat = UDevMyNotesChat();
        if (!chat) { UDevLog(@"attach dev: select refused"); return; }
        for (NSDictionary *d in UAttachDrawerItems(chat)) if ([d[@"title"] isEqual:[cmd substringFromIndex:7]]) { UAttachDrawerSelect(chat, [d[@"index"] integerValue]); UDevLog(@"attach dev: selected"); }
    } else if ([cmd hasPrefix:@"file="]) {   // My Notes only
        UIViewController *chat = UDevMyNotesChat();
        if (!chat) { UDevLog(@"attach dev: file refused"); return; }
        NSMutableData *pdf = [[[[UIGraphicsPDFRenderer alloc] initWithBounds:CGRectMake(0, 0, 595, 842)] PDFDataWithActions:^(UIGraphicsPDFRendererContext *c) {
            [c beginPage];
            [@"Unslop test file" drawAtPoint:CGPointMake(60, 60) withAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:40]}];
        }] mutableCopy];
        [pdf increaseLengthBy:(NSUInteger)(MIN(MAX([cmd substringFromIndex:5].doubleValue, 0), 20) * 1048576)];
        NSURL *url = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"Unslop test.pdf"];
        [pdf writeToURL:url atomically:YES];
        callViber(chat, @"optionsMenuSendFileDidSelect");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            UIViewController *shown = chat.presentedViewController, *p = shown;   // Viber wraps the picker
            NSMutableArray<UIViewController *> *q = [NSMutableArray array];
            while (p && ![p isKindOfClass:UIDocumentPickerViewController.class]) {
                [q addObjectsFromArray:p.childViewControllers];
                p = q.firstObject;
                if (p) [q removeObjectAtIndex:0];
            }
            SEL s = @selector(documentPicker:didPickDocumentsAtURLs:);
            if (!UDevMyNotesChat() || ![p isKindOfClass:UIDocumentPickerViewController.class] || ![p respondsToSelector:s]) {
                UDevLog([NSString stringWithFormat:@"attach dev: no file picker (%@)", shown.class]);
                return;
            }
            ((void (*)(id, SEL, id, id))objc_msgSend)(p, s, p, @[url]);
            UDevLog(@"attach dev: file picked");
        });
    } else if ([cmd isEqual:@"close"]) {
        [chatOf(findAttachButton(key)).presentedViewController ?: key.rootViewController.presentedViewController dismissViewControllerAnimated:YES completion:nil];
    } else if ([cmd isEqual:@"field"]) {
        NSMutableArray *out = [NSMutableArray array];
        Class field = NSClassFromString(@"ViberInputField.RoundedDesignInputFieldView");
        NSMutableArray *stack = [NSMutableArray arrayWithObject:key];
        while (stack.count) {
            UIView *v = stack.lastObject; [stack removeLastObject];
            [stack addObjectsFromArray:v.subviews];
            if (![v isKindOfClass:UIControl.class] || v.hidden) continue;
            UIView *f = v.superview; while (f && ![f isKindOfClass:field]) f = f.superview;
            if (!f) continue;
            CGRect r = [v convertRect:v.bounds toView:f];
            [out addObject:[NSString stringWithFormat:@"%@ %@ a11y=%@ %.0f,%.0f %.0fx%.0f", NSStringFromClass(v.class),
                            NSStringFromSelector(((UIControl *)v).allTargets.count ? NSSelectorFromString([[(UIControl *)v actionsForTarget:((UIControl *)v).allTargets.anyObject forControlEvent:UIControlEventTouchUpInside] firstObject] ?: @"") : nil) ?: @"-",
                            v.accessibilityLabel ?: v.accessibilityIdentifier, r.origin.x, r.origin.y, r.size.width, r.size.height]];
        }
        UDevLog([NSString stringWithFormat:@"attach dev: field %@", [out componentsJoinedByString:@" | "]]);
    }
}

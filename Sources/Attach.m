// SPDX-License-Identifier: GPL-3.0-or-later
// Native chat: the attachment button left of the message field opens a system menu, as
// the + button in Messages does: Camera, Photos, Files, Location, Contact, and More for
// Viber's own attachment drawer. Camera and Photos are Apple's pickers
// (UIImagePickerController, PHPickerViewController); what they return goes to Viber as if
// it had been dragged into the chat, so Viber's own preview opens with its send button:
// nothing is sent without a tap there. Files is Viber's file picker, which is the system
// document picker.
#import <objc/runtime.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Unslop.h"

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
        // Viber's own Files picker is the system document picker and sends what it picks
        // as files; a picked file handed over as a drop would not be taken.
        item(@"Files", @"doc", ^(UIViewController *c) { callViber(c, @"optionsMenuSendFileDidSelect"); }),
    ]];
    UIMenu *share = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
        item(@"Location", @"location", ^(UIViewController *c) { callViber(c, @"optionsMenuSendLocationDidSelect"); }),
        item(@"Contact", @"person.crop.circle", ^(UIViewController *c) { callViber(c, @"optionsMenuSendContactDidSelect"); }),
    ]];
    UIAction *more = [UIAction actionWithTitle:@"More" image:[UIImage systemImageNamed:@"ellipsis"] identifier:nil handler:^(UIAction *a) {
        UIButton *b = weakButton;
        // Viber's own drawer, through the button's own action.
        b.showsMenuAsPrimaryAction = NO;
        [b sendActionsForControlEvents:UIControlEventTouchUpInside];
        b.showsMenuAsPrimaryAction = YES;
    }];
    return [UIMenu menuWithChildren:@[media, share, more]];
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
    ULOG(@"attach: + menu on");
}

void UInstallAttachMenu(void) {
    Class opt = NSClassFromString(@"ViberInputField.MessageInputFieldOptionButton");
    Method m = opt ? class_getInstanceMethod(opt, @selector(layoutSubviews)) : NULL;
    if (!m) { ULOG(@"attach: option button class missing, Viber's drawer kept"); return; }
    void (*orig)(id, SEL) = (void *)method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(UIButton *b) {
        orig(b, @selector(layoutSubviews));
        armButton(b);
    });
    if (!class_addMethod(opt, @selector(layoutSubviews), imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

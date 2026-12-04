// SPDX-License-Identifier: GPL-3.0-or-later
// Native settings screen: inset-grouped list, system switches, Dynamic Type.
#import "Unslop.h"
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const kRepoURL = @"https://github.com/phanxne/Unslop";

@interface USection : NSObject
@property NSString *title, *footer;
@property NSArray<NSDictionary *> *rows;   // @{title, detail, key} or @{title, action}
@end
@implementation USection @end

static USection *sec(NSString *t, NSString *f, NSArray *rows) {
    USection *s = USection.new; s.title = t; s.footer = f; s.rows = rows; return s;
}
static NSDictionary *tog(NSString *t, NSString *d, NSString *k) { return @{@"title": t, @"detail": d ?: @"", @"key": k}; }

@interface USettingsController : UITableViewController <UIDocumentPickerDelegate>
@property NSArray<USection *> *sections;
@end

@implementation USettingsController

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = @"Unslop";
        self.sections = @[
            sec(nil, @"Off: Viber runs unchanged and only the settings button stays. Applies the next time Viber launches.", @[
                tog(@"Unslop enabled", nil, @"enabled")]),
            sec(@"Clean up", nil, @[
                tog(@"Remove ads", @"Chat list, inbox and in-view ads", @"ads"),
                tog(@"Remove promos", @"Banners and upsell nags", @"promos"),
                tog(@"Hide typing indicators", @"Incoming typing and recording", @"typing"),
                tog(@"Hide ChatGPT", @"Tab, chats, search and banners", @"hide.chatgpt"),
                tog(@"Hide Viber Dating", @"Tab, More row, heart button, banners", @"hide.dating"),
                tog(@"Hide Viber Out", @"More row and call upsells", @"hide.out"),
                tog(@"Hide Viber Plus", @"More row and premium upsells", @"hide.plus"),
                tog(@"Hide Viber eSIM", @"More row", @"hide.esim"),
                tog(@"Hide Business Account", @"More row", @"hide.business"),
                tog(@"Hide call buttons", @"Voice and video call buttons in chats", @"hide.callbuttons"),
                tog(@"Hide camera button", @"Camera button in the chat bar and Chats", @"hide.camerabutton"),
                tog(@"Skip profile prompt", @"Don't ask for profile details at launch", @"skipprofile")]),
            sec(@"Tabs", nil, @[
                @{@"title": @"Edit tab bar…", @"action": @"edittabs"}]),
            sec(@"Confirmations", @"Ask before the action happens.", @[
                tog(@"Confirm calls", nil, @"confirm.call"),
                tog(@"Confirm video calls", nil, @"confirm.video"),
                tog(@"Confirm sending messages", nil, @"confirm.send"),
                tog(@"Confirm reactions", nil, @"confirm.react")]),
            sec(@"Privacy", @"Changes what your contacts see. Your own app still shows everything.", @[
                tog(@"Allow screenshots", @"No screenshot notice in disappearing chats", @"priv.screenshots"),
                tog(@"Don't send typing", @"Others don't see you typing", @"priv.typing"),
                tog(@"Hide online status", @"Others don't see you online or your last seen", @"priv.online"),
                tog(@"Don't send seen", @"Read messages without seen receipts", @"priv.seen"),
                tog(@"Send seen when I reply", @"Mark a chat seen when you send or react in it", @"priv.seen.onreply"),
                @{@"title": @"Seen exceptions…", @"action": @"seenexceptions"}]),
            sec(@"Messages", @"Kept on this phone only. Nothing is sent.", @[
                tog(@"Keep deleted messages", @"Messages others delete stay, marked as deleted", @"keep.deleted"),
                tog(@"Keep edit history", @"See earlier versions of edited messages", @"keep.edits"),
                tog(@"Keep disappearing messages", @"Timed messages stay on this phone", @"keep.disappearing")]),
            sec(@"Appearance", @"Uses system colors, fonts and bars so Viber follows Light, Dark and Dynamic Type.", @[
                tog(@"Native look", @"System bars and chat list styling", @"theme.native"),
                tog(@"Native chat", @"Flat system-style bubbles, rounded input field", @"theme.chat"),
                tog(@"System accent", @"Replace Viber purple with system blue", @"theme.tint"),
                @{@"title": @"App icon…", @"action": @"appicon"}]),
            sec(@"Chats", @"A re-signed Viber cannot use Viber's iCloud backup. Save a backup file to Files, iCloud Drive or AirDrop, and restore it after a reinstall. Restore works on the same phone and Apple ID.", @[
                @{@"title": @"Back up chats…", @"action": @"backup"},
                @{@"title": @"Restore chats…", @"action": @"restore"}]),
            sec(@"Settings", nil, @[
                @{@"title": @"Export settings…", @"action": @"export"},
                @{@"title": @"Import settings…", @"action": @"import"}]),
            sec(nil, @"Changes apply the next time Viber launches.", @[
                @{@"title": @"Quit Viber", @"action": @"quit"}]),
            sec(@"About", nil, @[
                @{@"title": @"Version", @"detail": @"1.0"},
                @{@"title": @"Source code", @"action": @"source"}]),
        ];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self action:@selector(done)];
}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.sections[s].rows.count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.sections[s].title; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return self.sections[s].footer; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *row = self.sections[ip.section].rows[ip.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = cell.defaultContentConfiguration;
    cfg.text = row[@"title"];
    NSString *detail = row[@"detail"];
    if (detail.length) { cfg.secondaryText = detail; cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor; }
    NSString *key = row[@"key"], *action = row[@"action"];
    if (key) {
        UISwitch *sw = UISwitch.new;
        sw.on = UPref(key);
        [sw addAction:[UIAction actionWithHandler:^(UIAction *a) {
            UPrefSet(key, sw.isOn);
            [[UISelectionFeedbackGenerator new] selectionChanged];
        }] forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessibilityLabel = row[@"title"];
    } else if ([action isEqual:@"quit"]) {
        cfg.textProperties.color = UIColor.systemRedColor;
        cfg.textProperties.alignment = UIListContentTextAlignmentCenter;
    } else if ([action isEqual:@"backup"] || [action isEqual:@"restore"] ||
               [action isEqual:@"export"] || [action isEqual:@"import"]) {
        cfg.textProperties.color = self.view.tintColor;
    } else if ([action isEqual:@"edittabs"] || [action isEqual:@"appicon"] || [action isEqual:@"seenexceptions"]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([action isEqual:@"source"]) {
        cfg.textProperties.color = self.view.tintColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.contentConfiguration = cfg;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSString *action = self.sections[ip.section].rows[ip.row][@"action"];
    if ([action isEqual:@"backup"]) {
        [self runBackup];
    } else if ([action isEqual:@"restore"]) {
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        p.delegate = self;
        [self presentViewController:p animated:YES completion:nil];
    } else if ([action isEqual:@"edittabs"]) {
        [self.navigationController pushViewController:UTabEditorController() animated:YES];
    } else if ([action isEqual:@"appicon"]) {
        [self.navigationController pushViewController:UAppIconController() animated:YES];
    } else if ([action isEqual:@"seenexceptions"]) {
        [self.navigationController pushViewController:USeenExceptionsController() animated:YES];
    } else if ([action isEqual:@"export"]) {
        UExportSettings(self);
    } else if ([action isEqual:@"import"]) {
        UImportSettings(self);
    } else if ([action isEqual:@"source"]) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:kRepoURL] options:@{} completionHandler:nil];
    } else if ([action isEqual:@"quit"]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Quit Viber?"
            message:@"Viber closes now. Open it again to apply your changes."
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Quit" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *x) { exit(0); }]];
        [self presentViewController:a animated:YES completion:nil];
    }
}

- (void)alert:(NSString *)title message:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)runBackup {
    UIAlertController *wait = [UIAlertController alertControllerWithTitle:@"Backing up…" message:@"This can take a minute." preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:wait animated:YES completion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *err = nil;
            NSURL *url = UCreateBackup(&err);
            dispatch_async(dispatch_get_main_queue(), ^{
                [wait dismissViewControllerAnimated:YES completion:^{
                    if (!url) { [self alert:@"Backup failed" message:err.localizedDescription ?: @"Unknown error"]; return; }
                    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
                    share.popoverPresentationController.sourceView = self.view;
                    [self presentViewController:share animated:YES completion:nil];
                }];
            });
        });
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *file = urls.firstObject; if (!file) return;
    NSError *err = nil;
    if (!UStageRestore(file, &err)) { [self alert:@"Cannot restore" message:err.localizedDescription ?: @"Unknown error"]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Restore chats?"
        message:@"This replaces the chats and settings in this app with the backup. Viber closes now; open it again to finish."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
        [NSFileManager.defaultManager removeItemAtURL:[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/UnslopPending/restore.unslopbak"]] error:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Restore and quit" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { exit(0); }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

#pragma mark - presentation

static UIViewController *topController(void) {
    UIWindow *w = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive)
            for (UIWindow *x in ((UIWindowScene *)s).windows) if (x.isKeyWindow) w = x;
    UIViewController *v = w.rootViewController;
    while (v.presentedViewController) v = v.presentedViewController;
    return v;
}

void UPresentSettings(void) {
    UIViewController *top = topController();
    BOOL alreadyOpen = [top isKindOfClass:UINavigationController.class] &&
        [((UINavigationController *)top).viewControllers.firstObject isKindOfClass:USettingsController.class];
    if (!top || alreadyOpen) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:USettingsController.new];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    [top presentViewController:nav animated:YES completion:nil];
}

@interface UGestureTarget : NSObject
+ (instancetype)shared;
- (void)handle;
@end
@implementation UGestureTarget
+ (instancetype)shared { static UGestureTarget *t; static dispatch_once_t o; dispatch_once(&o, ^{ t = UGestureTarget.new; }); return t; }
- (void)handle { UPresentSettings(); }
@end

// Small floating button above the tab bar opens Unslop. A plain UIButton with
// touchUpInside, not a gesture on the tab bar itself: the system tab bar has
// its own long-press/context-menu handling that silently wins any gesture
// added alongside it, so neither a long-press nor a multi-tap ever arrived.
void UInstallSettingsGesture(UITabBarController *tbc) {
    const NSInteger kUnslopButtonTag = 0x05104057;
    for (UIView *v in tbc.view.subviews) if (v.tag == kUnslopButtonTag) return;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = kUnslopButtonTag;
    b.frame = CGRectMake(tbc.view.bounds.size.width - 52, tbc.tabBar.frame.origin.y - 52, 36, 36);
    b.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    b.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.12];
    b.layer.cornerRadius = 18;
    b.tintColor = UIColor.labelColor;
    [b setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
    [b addTarget:UGestureTarget.shared action:@selector(handle) forControlEvents:UIControlEventTouchUpInside];
    [tbc.view addSubview:b];
    ULOG(@"settings button installed");
}

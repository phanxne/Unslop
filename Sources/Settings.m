// SPDX-License-Identifier: GPL-3.0-or-later
// Unslop settings: a native inset-grouped list, split into categories like the iOS
// Settings app. Opened from an "Unslop" row in Viber's own Settings screen.
#import "Unslop.h"
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const kRepoURL = @"https://github.com/phanxne/Unslop";

@interface USection : NSObject
@property NSString *title, *footer;
@property NSArray<NSDictionary *> *rows;
@end
@implementation USection @end

// Row kinds:
//   switch:   @{title, detail, key}
//   action:   @{title, action}
//   category: @{title, symbol, tint, sections}  (pushes a list of its own)
//   info:     @{title, value}
static USection *sec(NSString *t, NSString *f, NSArray *rows) {
    USection *s = USection.new; s.title = t; s.footer = f; s.rows = rows; return s;
}
static NSDictionary *tog(NSString *t, NSString *d, NSString *k) { return @{@"title": t, @"detail": d ?: @"", @"key": k}; }
static NSDictionary *act(NSString *t, NSString *a) { return @{@"title": t, @"action": a}; }
static NSDictionary *cat(NSString *t, NSString *sym, UIColor *tint, NSArray *sections) {
    return @{@"title": t, @"symbol": sym, @"tint": tint, @"sections": sections};
}
static NSDictionary *catAction(NSString *t, NSString *sym, UIColor *tint, NSString *a) {
    return @{@"title": t, @"symbol": sym, @"tint": tint, @"action": a};
}

static NSString *const kApplyNote = @"Changes apply the next time Viber launches.";

static NSArray<USection *> *rootSections(void) {
    NSArray *cleanUp = @[
        sec(@"Ads and Promos", nil, @[
            tog(@"Remove ads", @"Chat list, inbox and in-view ads", @"ads"),
            tog(@"Remove promos", @"Banners and upsell nags", @"promos"),
            tog(@"Skip profile prompt", @"Don't ask for profile details at launch", @"skipprofile")]),
        sec(@"Viber Features", @"Hidden from tabs, menus, Settings and banners.", @[
            tog(@"Hide ChatGPT", @"Tab, chats, search and banners", @"hide.chatgpt"),
            tog(@"Hide Viber Dating", @"Tab, More row, heart button, banners", @"hide.dating"),
            tog(@"Hide Viber Out", @"More row and call upsells", @"hide.out"),
            tog(@"Hide Viber Plus", @"More row and premium upsells", @"hide.plus"),
            tog(@"Hide Viber eSIM", @"More row", @"hide.esim"),
            tog(@"Hide Business Account", @"More row", @"hide.business")]),
        sec(@"Chats", kApplyNote, @[
            tog(@"Hide call buttons", @"Voice and video call buttons in chats", @"hide.callbuttons"),
            tog(@"Hide camera button", @"Camera button in the chat bar and Chats", @"hide.camerabutton"),
            tog(@"Hide typing indicators", @"Incoming typing and recording", @"typing")])];
    NSArray *confirm = @[
        sec(nil, [@"Ask before the action happens. " stringByAppendingString:kApplyNote], @[
            tog(@"Confirm calls", nil, @"confirm.call"),
            tog(@"Confirm video calls", nil, @"confirm.video"),
            tog(@"Confirm sending messages", nil, @"confirm.send"),
            tog(@"Confirm reactions", nil, @"confirm.react")])];
    NSArray *privacy = @[
        sec(@"What Others See", @"Changes what your contacts see. Your own app still shows everything.", @[
            tog(@"Allow screenshots", @"No screenshot notice in disappearing chats", @"priv.screenshots"),
            tog(@"Don't send typing", @"Others don't see you typing", @"priv.typing"),
            tog(@"Hide online status", @"Others don't see you online or your last seen", @"priv.online")]),
        sec(@"Seen", kApplyNote, @[
            tog(@"Don't send seen", @"Read messages without seen receipts", @"priv.seen"),
            tog(@"Send seen when I reply", @"Mark a chat seen when you send or react in it", @"priv.seen.onreply"),
            act(@"Seen exceptions…", @"seenexceptions")])];
    NSArray *messages = @[
        sec(nil, [@"Kept on this phone only. Nothing is sent. " stringByAppendingString:kApplyNote], @[
            tog(@"Keep deleted messages", @"Messages others delete stay, marked as deleted", @"keep.deleted"),
            tog(@"Keep edit history", @"See earlier versions of edited messages", @"keep.edits"),
            tog(@"Keep disappearing messages", @"Timed messages stay on this phone", @"keep.disappearing")])];
    NSArray *appearance = @[
        sec(nil, @"System fonts, SF Symbols, system bars and colors, so Viber follows Light, Dark and the rest of iOS.", @[
            tog(@"Native look", @"System fonts, icons and bars", @"theme.native"),
            tog(@"Native chat", @"Flat system-style bubbles, rounded input field", @"theme.chat")]),
        sec(nil, kApplyNote, @[
            act(@"Accent color", @"accent"),
            act(@"App icon…", @"appicon")])];
    NSArray *backup = @[
        sec(@"Chats", @"A re-signed Viber cannot use Viber's iCloud backup. Save a backup file to Files, iCloud Drive or AirDrop, and restore it after a reinstall. Restore works on the same phone and Apple ID.", @[
            act(@"Back up chats…", @"backup"),
            act(@"Restore chats…", @"restore")]),
        sec(@"Unslop Settings", nil, @[
            act(@"Export settings…", @"export"),
            act(@"Import settings…", @"import")])];
    return @[
        sec(nil, @"Off: Viber runs unchanged and only the Unslop row in Settings stays. Applies the next time Viber launches.", @[
            tog(@"Unslop enabled", nil, @"enabled")]),
        sec(nil, nil, @[
            cat(@"Clean Up", @"sparkles", UIColor.systemOrangeColor, cleanUp),
            catAction(@"Tab Bar", @"dock.rectangle", UIColor.systemBlueColor, @"edittabs"),
            cat(@"Confirmations", @"checkmark.circle.fill", UIColor.systemGreenColor, confirm),
            cat(@"Privacy", @"hand.raised.fill", UIColor.systemIndigoColor, privacy),
            cat(@"Messages", @"bubble.left.and.bubble.right.fill", UIColor.systemTealColor, messages),
            cat(@"Appearance", @"paintbrush.fill", UIColor.systemPinkColor, appearance)]),
        sec(nil, nil, @[
            cat(@"Backup & Restore", @"externaldrive.fill", UIColor.systemGrayColor, backup)]),
        sec(nil, kApplyNote, @[
            act(@"Quit Viber", @"quit")]),
        sec(@"About", nil, @[
            @{@"title": @"Version", @"value": @"1.0"},
            act(@"Source code", @"source")]),
    ];
}

// iOS Settings style icon: a white SF Symbol on a rounded square of a system color.
static UIImage *tileIcon(NSString *symbol, UIColor *tint, UITraitCollection *traits) {
    CGFloat side = 29;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:cfg] imageWithTintColor:UIColor.whiteColor
                                                                                  renderingMode:UIImageRenderingModeAlwaysOriginal];
    UIColor *fill = [tint resolvedColorWithTraitCollection:traits];
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat formatForTraitCollection:traits];
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:fmt]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [fill setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:6.5] fill];
            CGSize g = glyph.size;
            CGFloat k = MIN(1, MIN(20 / g.width, 20 / g.height));
            CGSize d = CGSizeMake(g.width * k, g.height * k);
            [glyph drawInRect:CGRectMake((side - d.width) / 2, (side - d.height) / 2, d.width, d.height)];
        }];
    return UKeepImageColors(img);
}

#pragma mark - list screen

@interface USettingsController : UITableViewController <UIDocumentPickerDelegate>
@property NSArray<USection *> *sections;
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<USection *> *)sections;
@end

@interface UAccentController : UITableViewController <UIColorPickerViewControllerDelegate>
@end

@implementation USettingsController

- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<USection *> *)sections {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = title;
        self.sections = sections;
    }
    return self;
}

- (instancetype)init { return [self initWithTitle:@"Unslop" sections:rootSections()]; }

- (BOOL)isModalRoot {
    return self.navigationController.viewControllers.firstObject == self && self.navigationController.presentingViewController;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // Large titles only in Unslop's own sheet; pushed inside Viber, its navigation bar stays as it is.
    if (self.isModalRoot) {
        self.navigationController.navigationBar.prefersLargeTitles = YES;
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];   // the accent row shows the color chosen on its screen
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) [self.tableView reloadData];
}

- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.sections[s].rows.count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.sections[s].title; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return self.sections[s].footer; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *row = self.sections[ip.section].rows[ip.row];
    NSString *key = row[@"key"], *action = row[@"action"], *value = row[@"value"];
    BOOL accent = [action isEqual:@"accent"];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = (value || accent) ? UIListContentConfiguration.valueCellConfiguration
                                                        : cell.defaultContentConfiguration;
    cfg.text = row[@"title"];
    NSString *detail = row[@"detail"];
    if (detail.length) { cfg.secondaryText = detail; cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor; }
    if (row[@"symbol"]) {
        cfg.image = tileIcon(row[@"symbol"], row[@"tint"], tv.traitCollection);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    if (value) {
        cfg.secondaryText = value;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (accent) {
        cfg.secondaryText = UAccentNameFor(UAccentID());
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (key) {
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
    } else if ([action isEqual:@"appicon"] || [action isEqual:@"seenexceptions"]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([action isEqual:@"source"]) {
        cfg.textProperties.color = self.view.tintColor;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.contentConfiguration = cfg;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *row = self.sections[ip.section].rows[ip.row];
    NSString *action = row[@"action"];
    if (row[@"sections"]) {
        [self.navigationController pushViewController:[[USettingsController alloc] initWithTitle:row[@"title"]
                                                                                        sections:row[@"sections"]]
                                             animated:YES];
    } else if ([action isEqual:@"backup"]) {
        [self runBackup];
    } else if ([action isEqual:@"restore"]) {
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        p.delegate = self;
        [self presentViewController:p animated:YES completion:nil];
    } else if ([action isEqual:@"edittabs"]) {
        [self.navigationController pushViewController:UTabEditorController() animated:YES];
    } else if ([action isEqual:@"accent"]) {
        [self.navigationController pushViewController:[[UAccentController alloc] initWithStyle:UITableViewStyleInsetGrouped]
                                             animated:YES];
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

#pragma mark - Accent color

static NSString *hexOf(UIColor *c) {
    CGFloat r, g, b, a;
    if (![[c resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]]
          getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return [NSString stringWithFormat:@"#%02X%02X%02X", (int)lround(MIN(1, MAX(0, r)) * 255),
            (int)lround(MIN(1, MAX(0, g)) * 255), (int)lround(MIN(1, MAX(0, b)) * 255)];
}

// Viber, the iOS system colors, and any color from the system color picker.
@implementation UAccentController {
    NSArray<NSArray *> *_presets;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Accent color";
    _presets = UAccentPresets();
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 1 : s == 1 ? _presets.count - 1 : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 1 ? @"System Colors" : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Viber's own purple, left unchanged.";
    if (s == 2) return @"Buttons, links, badges, outgoing bubbles and Viber's purple icons take this color. Applies the next time Viber launches.";
    return nil;
}

- (NSArray *)presetAt:(NSIndexPath *)ip { return ip.section == 0 ? _presets[0] : ip.section == 1 ? _presets[ip.row + 1] : nil; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = cell.defaultContentConfiguration;
    NSString *current = UAccentID();
    NSArray *p = [self presetAt:ip];
    UIColor *swatch;
    BOOL selected;
    if (p) {
        cfg.text = p[1];
        swatch = p[2];
        selected = [current isEqual:p[0]];
    } else {
        selected = [current hasPrefix:@"#"];
        cfg.text = selected ? [NSString stringWithFormat:@"Custom (%@)", current] : @"Custom…";
        swatch = selected ? UAccentColorFor(current) : nil;
    }
    // Tinted through the image view, not imageWithTintColor:, which Accent color recolors.
    cfg.image = [UIImage systemImageNamed:swatch ? @"circle.fill" : @"paintpalette"];
    cfg.imageProperties.tintColor = swatch ?: UIColor.secondaryLabelColor;
    cell.contentConfiguration = cfg;
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)choose:(NSString *)accentID {
    UPrefSetString(@"theme.accent", accentID);
    [[UISelectionFeedbackGenerator new] selectionChanged];
    [self.tableView reloadData];
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSArray *p = [self presetAt:ip];
    if (p) { [self choose:p[0]]; return; }
    UIColorPickerViewController *picker = UIColorPickerViewController.new;
    picker.supportsAlpha = NO;
    picker.delegate = self;
    NSString *current = UAccentID();
    picker.selectedColor = UAccentColorFor([current isEqual:@"viber"] ? @"viber" : current);
    [self presentViewController:picker animated:YES completion:nil];
}

// Only a color the user picks is kept; closing the picker without picking changes nothing.
- (void)colorPickerViewController:(UIColorPickerViewController *)vc didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    if (continuously) return;
    NSString *hex = hexOf(color);
    if (hex) [self choose:hex];
}

@end

#pragma mark - presentation

UIViewController *USettingsRoot(void) { return USettingsController.new; }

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

#pragma mark - "Unslop" row in Viber's Settings

// One extra section at the end of Viber's Settings list, with a single "Unslop" row
// that pushes Unslop's settings onto Viber's navigation stack. Viber's own sections
// keep their numbers, so its code never sees an index it does not know; every table
// method answers the extra section itself and passes the rest through.
static BOOL gRowInstalled;

static IMP hookTable(Class c, SEL s, id block) {
    Method m = class_getInstanceMethod(c, s);
    if (!m) return NULL;
    IMP old = method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(block);
    // Add on the class itself so a method inherited from SettingsVC is not changed for its other screens.
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    return old;
}

static NSInteger viberSections(id vc, UITableView *tv);
static NSInteger (*oSections)(id, SEL, UITableView *);
static NSInteger viberSections(id vc, UITableView *tv) {
    return oSections(vc, @selector(numberOfSectionsInTableView:), tv);
}

static UITableViewCell *unslopCell(UITableView *tv) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = cell.defaultContentConfiguration;
    cfg.text = @"Unslop";
    // A plain symbol in the text color, like the icons of Viber's own rows.
    cfg.image = [UIImage systemImageNamed:@"puzzlepiece.extension"];
    cfg.imageProperties.tintColor = UIColor.labelColor;
    cell.contentConfiguration = cfg;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    // Match Viber's row background in its light and dark themes.
    for (UITableViewCell *v in tv.visibleCells)
        if (v.backgroundColor && v != cell) { cell.backgroundColor = v.backgroundColor; break; }
    return cell;
}

void UInstallSettingsRow(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class c = NSClassFromString(@"Viber.SettingsRootVC");
        if (!c || !class_getInstanceMethod(c, @selector(numberOfSectionsInTableView:)) ||
            !class_getInstanceMethod(c, @selector(tableView:cellForRowAtIndexPath:))) {
            ULOG(@"settings row: Viber's Settings screen not found, using the floating button");
            return;
        }
        oSections = (void *)hookTable(c, @selector(numberOfSectionsInTableView:), ^NSInteger(id me, UITableView *tv) {
            return viberSections(me, tv) + 1;
        });

        SEL sRows = @selector(tableView:numberOfRowsInSection:);
        __block NSInteger (*oRows)(id, SEL, id, NSInteger);
        oRows = (void *)hookTable(c, sRows, ^NSInteger(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? 1 : oRows(me, sRows, tv, s);
        });

        SEL sCell = @selector(tableView:cellForRowAtIndexPath:);
        __block id (*oCell)(id, SEL, id, id);
        oCell = (void *)hookTable(c, sCell, ^id(id me, UITableView *tv, NSIndexPath *ip) {
            return ip.section == viberSections(me, tv) ? unslopCell(tv) : oCell(me, sCell, tv, ip);
        });

        SEL sSel = @selector(tableView:didSelectRowAtIndexPath:);
        __block void (*oSel)(id, SEL, id, id);
        oSel = (void *)hookTable(c, sSel, ^(UIViewController *me, UITableView *tv, NSIndexPath *ip) {
            if (ip.section != viberSections(me, tv)) { if (oSel) oSel(me, sSel, tv, ip); return; }
            [tv deselectRowAtIndexPath:ip animated:YES];
            UIViewController *s = USettingsController.new;
            if (me.navigationController) [me.navigationController pushViewController:s animated:YES];
            else UPresentSettings();
        });

        SEL sWill = @selector(tableView:willDisplayCell:forRowAtIndexPath:);
        __block void (*oWill)(id, SEL, id, id, id);
        oWill = (void *)hookTable(c, sWill, ^(id me, UITableView *tv, id cell, NSIndexPath *ip) {
            if (ip.section != viberSections(me, tv) && oWill) oWill(me, sWill, tv, cell, ip);
        });

        SEL sHRow = @selector(tableView:heightForRowAtIndexPath:);
        __block CGFloat (*oHRow)(id, SEL, id, id);
        oHRow = (void *)hookTable(c, sHRow, ^CGFloat(id me, UITableView *tv, NSIndexPath *ip) {
            return ip.section == viberSections(me, tv) ? UITableViewAutomaticDimension : oHRow(me, sHRow, tv, ip);
        });

        // Header and footer: no view, and the spacing of an untitled grouped section.
        SEL sVH = @selector(tableView:viewForHeaderInSection:), sVF = @selector(tableView:viewForFooterInSection:);
        __block id (*oVH)(id, SEL, id, NSInteger), (*oVF)(id, SEL, id, NSInteger);
        oVH = (void *)hookTable(c, sVH, ^id(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? nil : oVH(me, sVH, tv, s);
        });
        oVF = (void *)hookTable(c, sVF, ^id(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? nil : oVF(me, sVF, tv, s);
        });
        SEL sHH = @selector(tableView:heightForHeaderInSection:), sHF = @selector(tableView:heightForFooterInSection:);
        __block CGFloat (*oHH)(id, SEL, id, NSInteger), (*oHF)(id, SEL, id, NSInteger);
        oHH = (void *)hookTable(c, sHH, ^CGFloat(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? 8 : oHH(me, sHH, tv, s);
        });
        oHF = (void *)hookTable(c, sHF, ^CGFloat(id me, UITableView *tv, NSInteger s) {
            return s == viberSections(me, tv) ? 24 : oHF(me, sHF, tv, s);
        });
        gRowInstalled = YES;
        ULOG(@"settings row installed");
    });
}

#pragma mark - fallback button

@interface UGestureTarget : NSObject
+ (instancetype)shared;
- (void)handle;
@end
@implementation UGestureTarget
+ (instancetype)shared { static UGestureTarget *t; static dispatch_once_t o; dispatch_once(&o, ^{ t = UGestureTarget.new; }); return t; }
- (void)handle { UPresentSettings(); }
@end

// Only when the "Unslop" row could not be added to Viber's Settings (a Viber update
// renamed the screen): a small floating button above the tab bar opens Unslop instead,
// so Unslop can always be reached.
void UInstallSettingsGesture(UITabBarController *tbc) {
    if (gRowInstalled) return;
    const NSInteger kUnslopButtonTag = 0x05104057;
    for (UIView *v in tbc.view.subviews) if (v.tag == kUnslopButtonTag) return;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = kUnslopButtonTag;
    b.frame = CGRectMake(tbc.view.bounds.size.width - 52, tbc.tabBar.frame.origin.y - 52, 36, 36);
    b.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    b.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.12];
    b.layer.cornerRadius = 18;
    b.tintColor = UIColor.labelColor;
    b.accessibilityLabel = @"Unslop settings";
    [b setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
    [b addTarget:UGestureTarget.shared action:@selector(handle) forControlEvents:UIControlEventTouchUpInside];
    [tbc.view addSubview:b];
    ULOG(@"settings button installed (fallback)");
}

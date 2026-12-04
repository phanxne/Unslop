// SPDX-License-Identifier: GPL-3.0-or-later
// App icon picker. Viber ships its alternate app icons (a Viber Plus perk) inside the
// app and lists them in Info.plist under CFBundleAlternateIcons, so any of them can be
// chosen with the system's own alternate icon API. Nothing is downloaded or added.
#import "Unslop.h"

@interface UIconChoice : NSObject
@property (copy) NSString *key;      // nil for Viber's default icon
@property (copy) NSString *title;
@property (strong) UIImage *image;
@end
@implementation UIconChoice @end

// "EightiesVibe" -> "Eighties Vibe", "BlackAndWhite" -> "Black And White".
static NSString *spaced(NSString *s) {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (i && [NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:c] &&
            ![NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:[s characterAtIndex:i - 1]])
            [out appendString:@" "];
        [out appendFormat:@"%C", c];
    }
    return out;
}

static UIImage *iconImage(NSDictionary *entry) {
    NSString *name = [entry[@"CFBundleIconFiles"] lastObject] ?: entry[@"CFBundleIconName"];
    return name.length ? UKeepImageColors([UIImage imageNamed:name]) : nil;
}

static NSArray<UIconChoice *> *iconChoices(void) {
    NSDictionary *icons = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIcons"];
    NSDictionary *alts = icons[@"CFBundleAlternateIcons"];
    NSMutableArray *named = [NSMutableArray array], *numbered = [NSMutableArray array];
    NSMutableSet *usedFiles = [NSMutableSet set];
    for (NSString *key in alts) {
        NSDictionary *e = alts[key];
        if (![e isKindOfClass:NSDictionary.class]) continue;
        UIconChoice *c = UIconChoice.new;
        c.key = key;
        c.image = iconImage(e);
        if (!c.image) continue;
        if ([key hasPrefix:@"AppIcon"]) {
            c.title = [NSString stringWithFormat:@"Icon %@", [key substringFromIndex:7]];
            [numbered addObject:c];
        } else {
            c.title = spaced(key);
            [named addObject:c];
            for (NSString *f in e[@"CFBundleIconFiles"]) [usedFiles addObject:f];
        }
    }
    // Viber lists most icons twice: under a name and as "AppIconN". Keep the named one.
    [numbered filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UIconChoice *c, id b) {
        return ![usedFiles containsObject:c.key];
    }]];
    NSSortDescriptor *byTitle = [NSSortDescriptor sortDescriptorWithKey:@"title" ascending:YES
                                                              selector:@selector(localizedStandardCompare:)];
    [named sortUsingDescriptors:@[byTitle]];
    [numbered sortUsingDescriptors:@[byTitle]];
    UIconChoice *def = UIconChoice.new;
    def.title = @"Default";
    NSString *primary = [icons[@"CFBundlePrimaryIcon"][@"CFBundleIconFiles"] lastObject];
    def.image = UKeepImageColors((primary ? [UIImage imageNamed:primary] : nil) ?: [UIImage imageNamed:@"AppIcon"]);
    NSMutableArray *all = [NSMutableArray arrayWithObject:def];
    [all addObjectsFromArray:named];
    [all addObjectsFromArray:numbered];
    return all;
}

@interface UAppIconPicker : UITableViewController
@property NSArray<UIconChoice *> *choices;
@end

@implementation UAppIconPicker
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"App Icon";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.choices = iconChoices();
    self.tableView.rowHeight = 76;
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.choices.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (!UIApplication.sharedApplication.supportsAlternateIcons) return @"This device does not support changing the app icon.";
    return @"These are the icons that come with Viber. iOS shows a short notice when the icon changes.";
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UIconChoice *c = self.choices[ip.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = cell.defaultContentConfiguration;
    cfg.text = c.title;
    cfg.image = c.image;
    cfg.imageProperties.maximumSize = CGSizeMake(56, 56);
    cfg.imageProperties.reservedLayoutSize = CGSizeMake(56, 56);
    cfg.imageProperties.cornerRadius = 12.5;
    cell.contentConfiguration = cfg;
    NSString *current = UIApplication.sharedApplication.alternateIconName;
    BOOL on = c.key ? [c.key isEqual:current] : current == nil;
    cell.accessoryType = on ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits |= on ? UIAccessibilityTraitSelected : 0;
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    UIApplication *app = UIApplication.sharedApplication;
    if (!app.supportsAlternateIcons) return;
    UIconChoice *c = self.choices[ip.row];
    NSString *current = app.alternateIconName;
    if (c.key ? [c.key isEqual:current] : current == nil) return;
    __weak typeof(self) weakSelf = self;
    [app setAlternateIconName:c.key completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ULOG(@"app icon: %@", error ? [NSString stringWithFormat:@"failed (%@)", error.localizedDescription] : @"changed");
            if (error) {
                UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Icon not changed"
                    message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
                [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
                [weakSelf presentViewController:a animated:YES completion:nil];
            }
            [weakSelf.tableView reloadData];
        });
    }];
}
@end

UIViewController *UAppIconController(void) { return UAppIconPicker.new; }

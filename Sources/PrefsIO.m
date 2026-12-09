// SPDX-License-Identifier: GPL-3.0-or-later
// Export Settings… / Import Settings…: save and load Unslop settings as a JSON file.
//
// File format:
//   { "format": "unslop-settings", "version": 1, "settings": { "unslop.ads": true, ... } }
#import "Unslop.h"
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const kFormat = @"unslop-settings";
static const NSInteger kVersion = 1;
static const NSUInteger kMaxFileSize = 256 * 1024;

// Never exported or imported: launch-argument modes, development aids, backup/restore state.
static BOOL excluded(NSString *key) {
    NSString *l = key.lowercaseString;
    return [l isEqual:@"unslop.companion"] || [l containsString:@"backup"] || [l containsString:@"restore"] ||
           [l containsString:@"touch"] || [l containsString:@"pending"];
}

// Every key that can be exported or imported, with its type:
// "bool", "string", "strings" (array of strings) or "map" (string -> string).
static NSDictionary<NSString *, NSString *> *Schema(void) {
    NSMutableDictionary *s = [NSMutableDictionary dictionary];
    // Switches: everything registered with a BOOL default in Prefs.m.
    NSDictionary *reg = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSRegistrationDomain];
    [reg enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        if ([k isKindOfClass:NSString.class] && [k hasPrefix:@"unslop."] && [v isKindOfClass:NSNumber.class]) s[k] = @"bool";
    }];
    // Tab bar layout (see Tabs.m).
    [s addEntriesFromDictionary:@{@"unslop.tabs.order": @"strings", @"unslop.tabs.removed": @"strings",
                                  @"unslop.tabs.start": @"string", @"unslop.tabs.hideLabels": @"bool",
                                  @"unslop.tabs.titles": @"map", @"unslop.tabs.icons": @"map",
                                  @"unslop.theme.accent": @"string"}];
    for (NSString *k in s.allKeys) if (excluded(k)) [s removeObjectForKey:k];
    return s;
}

static BOOL okString(id v, NSUInteger max) {
    return [v isKindOfClass:NSString.class] && [v length] > 0 && [v length] <= max;
}

// Returns a clean copy of v if it matches type, else nil.
static id sanitize(id v, NSString *type) {
    if ([type isEqual:@"bool"]) {
        if (![v isKindOfClass:NSNumber.class]) return nil;
        BOOL isBool = CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID();
        if (!isBool && ![v isEqual:@0] && ![v isEqual:@1]) return nil;
        return @([v boolValue]);
    }
    if ([type isEqual:@"string"]) return okString(v, 128) ? [v copy] : nil;
    if ([type isEqual:@"strings"]) {
        if (![v isKindOfClass:NSArray.class] || [v count] > 32) return nil;
        for (id x in v) if (!okString(x, 128)) return nil;
        return [v copy];
    }
    if ([type isEqual:@"map"]) {
        if (![v isKindOfClass:NSDictionary.class] || [v count] > 32) return nil;
        for (id k in v) if (!okString(k, 128) || !okString(v[k], 64)) return nil;
        return [v copy];
    }
    return nil;
}

static void alert(UIViewController *from, NSString *title, NSString *msg) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [from presentViewController:a animated:YES completion:nil];
}

#pragma mark - export

void UExportSettings(UIViewController *from) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSDictionary *schema = Schema();
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    for (NSString *k in schema) {
        id v = sanitize([d objectForKey:k], schema[k]);
        if (v) settings[k] = v;
    }
    NSDictionary *root = @{@"format": kFormat, @"version": @(kVersion), @"settings": settings};
    NSError *err = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:root
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:&err];
    NSURL *dir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"UnslopExport"] isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *file = [dir URLByAppendingPathComponent:@"Unslop Settings.json"];
    if (!json || ![json writeToURL:file options:NSDataWritingAtomic error:&err]) {
        alert(from, @"Export Failed", err.localizedDescription ?: @"Could not write the file.");
        return;
    }
    ULOG(@"settings exported, %lu keys", (unsigned long)settings.count);
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = from.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(from.view.bounds), CGRectGetMidY(from.view.bounds), 1, 1);
    [from presentViewController:share animated:YES completion:nil];
}

#pragma mark - import

// Reads and checks a settings file. Returns the settings to write, or nil with *problem set.
static NSDictionary *readSettingsFile(NSURL *url, NSUInteger *ignored, NSString **problem) {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSNumber *size = nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    NSData *data = size.unsignedIntegerValue <= kMaxFileSize ? [NSData dataWithContentsOfURL:url] : nil;
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data || data.length > kMaxFileSize) { *problem = @"The file could not be read, or it is too large."; return nil; }

    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![root isKindOfClass:NSDictionary.class] || ![root[@"format"] isEqual:kFormat]) {
        *problem = @"This is not an Unslop settings file."; return nil;
    }
    id version = root[@"version"];
    if (![version isKindOfClass:NSNumber.class] || [version integerValue] < 1) {
        *problem = @"The settings file has no valid version."; return nil;
    }
    if ([version integerValue] > kVersion) {
        *problem = @"This file comes from a newer version of Unslop. Update Unslop to import it."; return nil;
    }
    NSDictionary *in = root[@"settings"];
    if (![in isKindOfClass:NSDictionary.class]) { *problem = @"The file has no settings."; return nil; }

    NSDictionary *schema = Schema();
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    *ignored = 0;
    for (id k in in) {
        NSString *type = [k isKindOfClass:NSString.class] && [k hasPrefix:@"unslop."] && !excluded(k) ? schema[k] : nil;
        id v = type ? sanitize(in[k], type) : nil;
        if (v) out[k] = v; else (*ignored)++;
    }
    if (!out.count) { *problem = @"The file has no Unslop settings this version understands."; return nil; }
    return out;
}

@interface UImportPicker : NSObject <UIDocumentPickerDelegate>
@property (weak) UIViewController *from;
@end

@implementation UImportPicker
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    UIViewController *from = self.from;
    NSURL *file = urls.firstObject;
    if (!file || !from) return;
    NSUInteger ignored = 0;
    NSString *problem = nil;
    NSDictionary *settings = readSettingsFile(file, &ignored, &problem);
    if (!settings) { alert(from, @"Can't Import Settings", problem); return; }

    NSString *msg = [NSString stringWithFormat:@"%lu %@ from the file will replace your current ones.",
                     (unsigned long)settings.count, settings.count == 1 ? @"setting" : @"settings"];
    if (ignored) msg = [msg stringByAppendingFormat:@" %lu unknown %@ will be skipped.",
                        (unsigned long)ignored, ignored == 1 ? @"entry" : @"entries"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Import Settings?" message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Import" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        [settings enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) { [d setObject:v forKey:k]; }];
        ULOG(@"settings imported, %lu keys", (unsigned long)settings.count);
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
        // Show the imported values on the settings screen that is still open.
        if ([from isKindOfClass:UITableViewController.class]) [((UITableViewController *)from).tableView reloadData];
        UIAlertController *q = [UIAlertController alertControllerWithTitle:@"Settings Imported"
            message:@"They apply the next time Viber opens. Quit Viber now?"
            preferredStyle:UIAlertControllerStyleAlert];
        [q addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
        [q addAction:[UIAlertAction actionWithTitle:@"Quit Viber" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *y) { exit(0); }]];
        [from presentViewController:q animated:YES completion:nil];
    }]];
    a.preferredAction = a.actions.lastObject;
    [from presentViewController:a animated:YES completion:nil];
}
@end

static const void *kPickerDelegateKey = &kPickerDelegateKey;

void UImportSettings(UIViewController *from) {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeJSON] asCopy:YES];
    UImportPicker *d = UImportPicker.new;
    d.from = from;
    p.delegate = d;
    objc_setAssociatedObject(p, kPickerDelegateKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);   // the picker holds its delegate weakly
    [from presentViewController:p animated:YES completion:nil];
}

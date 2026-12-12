// SPDX-License-Identifier: GPL-3.0-or-later
#import "Unslop.h"

static NSString *K(NSString *key) { return [@"unslop." stringByAppendingString:key]; }

void UPrefsRegister(void) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[K(@"enabled")] = @YES;   // master switch (Safe.m)
    for (NSString *k in @[@"priv.screenshots", @"hide.callbuttons", @"hide.camerabutton"]) d[K(k)] = @NO;
    for (NSString *k in @[@"ads", @"promos", @"typing",
                          @"tab.explore", @"tab.stories", @"tab.marketplace",
                          @"tab.chatgpt", @"tab.dating", @"tab.pay",
                          @"theme.native", @"theme.chat", @"theme.chatinfo", @"theme.calls", @"theme.more", @"theme.settingspages", @"theme.chats", @"theme.search", @"theme.transcript", @"theme.tint",
                          @"hide.chatgpt", @"hide.dating", @"hide.out", @"hide.plus",
                          @"hide.esim", @"hide.business", @"skipprofile", @"tips", @"confirm.send"])
        d[K(k)] = @YES;
    for (NSString *k in @[@"confirm.call", @"confirm.video", @"confirm.react",
                          @"priv.typing", @"priv.online", @"priv.seen",
                          @"keep.deleted", @"keep.edits", @"keep.disappearing"])
        d[K(k)] = @NO;
    d[K(@"priv.seen.onreply")] = @YES;
    [NSUserDefaults.standardUserDefaults registerDefaults:d];
    // Companion mode is launch-argument only now (see Companion.m); drop any
    // value an older build stored, which would otherwise be stuck on.
    [NSUserDefaults.standardUserDefaults removeObjectForKey:K(@"companion")];
}

BOOL UPref(NSString *key) { return [NSUserDefaults.standardUserDefaults boolForKey:K(key)]; }

void UPrefSet(NSString *key, BOOL value) {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:K(key)];
}

NSString *UPrefString(NSString *key) {
    id v = [NSUserDefaults.standardUserDefaults objectForKey:K(key)];
    return [v isKindOfClass:NSString.class] ? v : nil;
}

void UPrefSetString(NSString *key, NSString *value) {
    [NSUserDefaults.standardUserDefaults setObject:value forKey:K(key)];
}

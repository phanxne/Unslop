// SPDX-License-Identifier: GPL-3.0-or-later
// Simulator test for chat backup and restore (see `make test-backup`). Writes the result to /tmp/ubk.txt.
#import <UIKit/UIKit.h>
#import <sqlite3.h>
#import "Unslop.h"
@interface AD : UIResponder <UIApplicationDelegate> @property UIWindow *window; @end
@implementation AD
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSFileManager *fm = NSFileManager.defaultManager; NSString *h = NSHomeDirectory();
    NSMutableString *log = NSMutableString.new;
    NSData *bin = [NSData dataWithBytes:(uint8_t[]){0,1,2,3,250,251,252,253,0,0,9} length:11];
    NSMutableData *big = NSMutableData.new; for (int i = 0; i < 3000000; i++) { uint8_t b = (uint8_t)(i * 31); [big appendBytes:&b length:1]; }
    [fm createDirectoryAtPath:[h stringByAppendingPathComponent:@"Documents/chats"] withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtPath:[h stringByAppendingPathComponent:@"Library/Application Support/UnslopGroups/g"] withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtPath:[h stringByAppendingPathComponent:@"Library/Preferences"] withIntermediateDirectories:YES attributes:nil error:nil];
    [bin writeToFile:[h stringByAppendingPathComponent:@"Documents/chats/a.bin"] atomically:YES];
    [big writeToFile:[h stringByAppendingPathComponent:@"Library/Application Support/UnslopGroups/g/viber.db"] atomically:YES];
    [@"pref" writeToFile:[h stringByAppendingPathComponent:@"Library/Preferences/x.plist"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    // A live-in-WAL-mode database, left open like Viber keeps its own, to
    // reproduce the header this backup must neutralize (see snapshotSQLite).
    NSString *chatPath = [h stringByAppendingPathComponent:@"Library/Application Support/UnslopGroups/g/chat.sqlite"];
    sqlite3 *wdb = NULL;
    sqlite3_open(chatPath.fileSystemRepresentation, &wdb);
    sqlite3_exec(wdb, "PRAGMA journal_mode=WAL; CREATE TABLE t(v); INSERT INTO t VALUES (1),(2),(3);", NULL, NULL, NULL);
    NSError *e = nil; NSURL *bk = UCreateBackup(&e);
    sqlite3_close(wdb);
    [log appendFormat:@"backup %@ size=%llu err=%@\n", bk.lastPathComponent, [[fm attributesOfItemAtPath:bk.path error:nil] fileSize], e];
    // wipe + corrupt
    [fm removeItemAtPath:[h stringByAppendingPathComponent:@"Documents/chats/a.bin"] error:nil];
    [@"junk" writeToFile:[h stringByAppendingPathComponent:@"Library/Application Support/UnslopGroups/g/viber.db"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"junk2" writeToFile:[h stringByAppendingPathComponent:@"Documents/extra.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"junk3" writeToFile:chatPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    BOOL staged = UStageRestore(bk, &e);
    [log appendFormat:@"staged=%d pending=%d\n", staged, UHasPendingRestore()];
    UApplyPendingRestore();
    NSData *ra = [NSData dataWithContentsOfFile:[h stringByAppendingPathComponent:@"Documents/chats/a.bin"]];
    NSData *d = [NSData dataWithContentsOfFile:[h stringByAppendingPathComponent:@"Library/Application Support/UnslopGroups/g/viber.db"]];
    [log appendFormat:@"a.bin match=%d  viber.db match=%d (len %lu)  extra removed=%d pending cleared=%d\n",
        [ra isEqualToData:bin], [d isEqualToData:big], (unsigned long)d.length,
        ![fm fileExistsAtPath:[h stringByAppendingPathComponent:@"Documents/extra.txt"]], !UHasPendingRestore()];
    // Restored chat.sqlite must be a self-contained rollback-mode file (header
    // bytes 18/19 == 1,1), not left WAL-marked (2,2) with no -wal beside it,
    // which is exactly what made real-device quick_check wrongly fail.
    NSData *restored = [NSData dataWithContentsOfFile:chatPath];
    const uint8_t *rb = restored.bytes;
    BOOL headerOK = restored.length >= 20 && rb[18] == 1 && rb[19] == 1;
    sqlite3 *rdb = NULL; BOOL quickOK = NO;
    if (sqlite3_open_v2(chatPath.fileSystemRepresentation, &rdb, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_stmt *st = NULL;
        if (sqlite3_prepare_v2(rdb, "PRAGMA quick_check(1)", -1, &st, NULL) == SQLITE_OK && sqlite3_step(st) == SQLITE_ROW)
            quickOK = strcmp((const char *)sqlite3_column_text(st, 0), "ok") == 0;
        if (st) sqlite3_finalize(st);
    }
    if (rdb) sqlite3_close(rdb);
    [log appendFormat:@"chat.sqlite header rollback-mode=%d quick_check=%d (restored bytes=%lu)\n",
        headerOK, quickOK, (unsigned long)restored.length];
    // bad file rejection
    [@"hello" writeToFile:@"/tmp/notbackup.unslopbak" atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [log appendFormat:@"reject bad file=%d\n", !UStageRestore([NSURL fileURLWithPath:@"/tmp/notbackup.unslopbak"], &e)];
    [log writeToFile:@"/tmp/ubk.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = UIViewController.new; [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int c, char **v) { @autoreleasepool { return UIApplicationMain(c, v, nil, @"AD"); } }

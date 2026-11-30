// SPDX-License-Identifier: GPL-3.0-or-later
// Development aid: ignore touches from the real touchscreen while UI automation
// (WebDriverAgent / XCTest) drives the app, so a faulty digitizer cannot tap
// anything. Launch arguments only, never stored:
//   -unslop.touchlog YES          log the HID sender ID of every touch
//   -unslop.touchallow <hex id>   drop every touch whose sender ID differs
//   -unslop.touchblock <hex id>   drop every touch from this sender ID
//                                 (the touchscreen's, found with touchlog)
// or, without relaunching, the heartbeat file described at fileBlock().
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>

typedef uint64_t (*SenderIDFn)(const void *);

static NSString *argValue(NSString *key) {
    NSDictionary *args = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    id v = args[[@"unslop." stringByAppendingString:key]];
    return v ? [v description] : nil;
}

static uint64_t senderOf(UIEvent *e) {
    static SenderIDFn fn;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fn = (SenderIDFn)dlsym(RTLD_DEFAULT, "IOHIDEventGetSenderID"); });
    SEL hs = NSSelectorFromString(@"_hidEvent");
    if (!fn || ![e respondsToSelector:hs]) return 0;
    const void *hid = ((const void *(*)(id, SEL))objc_msgSend)(e, hs);
    return hid ? fn(hid) : 0;
}

// Heartbeat file: Library/unslop-touchlock holding a hex sender ID to block.
// Honoured only while its modification date is under 10 minutes old, so a
// forgotten lock expires by itself and the screen works normally again.
// Pushed from the Mac with `devicectl device copy to`, no relaunch needed.
static uint64_t fileBlock(void) {
    static uint64_t cached;
    static CFAbsoluteTime checked;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - checked < 2) return cached;
    checked = now;
    cached = 0;
    NSString *p = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/unslop-touchlock"];
    NSDictionary *attr = [NSFileManager.defaultManager attributesOfItemAtPath:p error:nil];
    if (!attr || -[attr.fileModificationDate timeIntervalSinceNow] > 600) return 0;
    NSString *s = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (s.length) cached = strtoull(s.UTF8String, NULL, 16);
    return cached;
}

void UInstallTouchLock(void) {
    BOOL logOn = [argValue(@"touchlog") boolValue];
    NSString *allowStr = argValue(@"touchallow");
    uint64_t allow = allowStr.length ? strtoull(allowStr.UTF8String, NULL, 16) : 0;
    NSString *blockStr = argValue(@"touchblock");
    uint64_t argBlock = blockStr.length ? strtoull(blockStr.UTF8String, NULL, 16) : 0;

    Method m = class_getInstanceMethod(UIWindow.class, @selector(sendEvent:));
    void (*orig)(id, SEL, UIEvent *) = (void *)method_getImplementation(m);
    class_replaceMethod(UIWindow.class, @selector(sendEvent:), imp_implementationWithBlock(^(UIWindow *w, UIEvent *e) {
        if (e.type == UIEventTypeTouches) {
            uint64_t sid = senderOf(e);
            uint64_t block = argBlock ?: fileBlock();
            BOOL began = NO;
            for (UITouch *t in [e touchesForWindow:w]) if (t.phase == UITouchPhaseBegan) began = YES;
            if (logOn && began) ULOG(@"touch sender 0x%llx", sid);
            if ((allow && sid && sid != allow) || (block && sid == block)) {
                if (began) ULOG(@"touch lock: dropped touch from 0x%llx", sid);
                return;
            }
        }
        orig(w, @selector(sendEvent:), e);
    }), method_getTypeEncoding(m));
    ULOG(@"touch lock installed (log=%d allow=0x%llx block=0x%llx)", logOn, allow, argBlock);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Privacy (Don't send typing, Hide online status, Don't send seen).
//
// All three hooks sit at the last Objective-C layer before Viber's network library,
// so they cover every screen that produces the event. Each blocked event is logged as
// "[Unslop] priv: blocked <kind>" (rate-limited, no IDs or content).
#import "Unslop.h"
#import <objc/runtime.h>

static BOOL hook(NSString *cls, NSString *sel, const char *types, IMP *orig, id block) {
    Class c = NSClassFromString(cls);
    SEL s = NSSelectorFromString(sel);
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) { ULOG(@"priv: missing %@ -%@", cls, sel); return NO; }
    const char *have = method_getTypeEncoding(m);
    if (!have || strcmp(have, types) != 0) {
        ULOG(@"priv: missing %@ -%@ (signature changed)", cls, sel);
        return NO;
    }
    *orig = method_getImplementation(m);
    return UReplace(c, s, NO, block);
}

// At most one line per kind every 5 seconds.
static void blocked(NSString *kind) {
    static NSMutableDictionary<NSString *, NSNumber *> *last;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ last = [NSMutableDictionary dictionary]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    BOOL log = NO;
    @synchronized (last) {
        NSNumber *t = last[kind];
        if (!t || now - t.doubleValue >= 5) { last[kind] = @(now); log = YES; }
    }
    if (log) ULOG(@"priv: blocked %@", kind);
}

#pragma mark - Don't send typing

static IMP oTyping1, oTypingGroup;

// CSendUserIsTypingMsg / CSendGroupUserIsTypingMsg: typing and voice/video recording
// activity, start and stop. Incoming indicators are a different path and stay as is.
static int hookTyping(void) {
    int n = 0;
    n += hook(@"PhoneLibDirectorImpl", @"handleUserIsTypingToNumber:active:chatType:activityType:",
              "B40@0:8@16B24Q28C36", &oTyping1,
              ^BOOL(id me, id number, BOOL active, unsigned long long chatType, unsigned char activity) {
        blocked(@"typing");
        return YES;
    });
    n += hook(@"PhoneLibDirectorImpl", @"handleGroupUserIsTypingWithGroupID:active:activityType:",
              "B32@0:8Q16B24C28", &oTypingGroup,
              ^BOOL(id me, unsigned long long group, BOOL active, unsigned char activity) {
        blocked(@"typing");
        return YES;
    });
    return n;
}

#pragma mark - Hide online status

// Viber shows you online while the app tells the server it is in the foreground.
// These hooks always report background mode (1) instead of foreground (0), at
// registration and on every app state change. The connection itself is untouched.
static IMP oAppMode, oRegister;

typedef unsigned long long (*RegisterFn)(id, SEL,
    id, id, id, id, id, id, id, id, id, id,        // delegates, UDID, push tokens, device key
    unsigned short, id, unsigned short, id, id,    // AB version, country, code, number, ptt path
    BOOL, long long, id, id, id, id,               // primary, device type, config, rtp, webrtc, ad id
    unsigned long long, unsigned long long, unsigned long long,  // appMode, notification flags, pixie
    id, id, unsigned long long,                    // http provider, configuration, network status
    BOOL, BOOL, BOOL, BOOL, id, id);               // m2m, turn flow, turn ntc, dating, queue, handler

static int hookOnline(void) {
    int n = 0;
    n += hook(@"PhoneLibDirectorImpl", @"handleAppModeChangedWithBackground:", "v24@0:8Q16", &oAppMode,
              ^(id me, unsigned long long mode) {
        if (mode == 0) blocked(@"online");
        ((void (*)(id, SEL, unsigned long long))oAppMode)(me, NSSelectorFromString(@"handleAppModeChangedWithBackground:"), 1);
    });

    NSString *reg = @"registerPhoneControllerDelegate:callsDelegate:snCallNotifierDelegate:requestsHandler:"
        "backgroundTasksHandler:devEventsReporter:UDID:pushToken:voIPPushToken:deviceKey:addressBookVersion:"
        "country:myCountryCode:myCanonizedPhoneNumber:pttPath:isPrimary:deviceType:backendEnvironmentConfig:"
        "rtpDumpsPath:webRTCVersion:advertisingID:appMode:notificationFlags:pixieMode:"
        "clientHTTPConnectionProvider:configuration:networkStatus:m2mEnabled:isTurnFlowEnabled:"
        "isTurnNtcEnabled:isDatingPrimary:workingQueue:featureListHandler:";
    n += hook(@"PhoneLibDirectorImpl", reg,
              "Q252@0:8@16@24@32@40@48@56@64@72@80@88S96@100S108@112@120B128q132@140@148@156@164"
              "Q172Q180Q188@196@204Q212B220B224B228B232@236@?244", &oRegister,
              ^unsigned long long(id me, id d1, id d2, id d3, id d4, id d5, id d6,
                                  id udid, id push, id voip, id key,
                                  unsigned short abv, id country, unsigned short cc, id number, id ptt,
                                  BOOL primary, long long deviceType, id config, id rtp, id webrtc, id adid,
                                  unsigned long long appMode, unsigned long long notif, unsigned long long pixie,
                                  id http, id conf, unsigned long long net,
                                  BOOL m2m, BOOL turnFlow, BOOL turnNtc, BOOL dating, id queue, id handler) {
        if (appMode == 0) blocked(@"online");
        return ((RegisterFn)oRegister)(me, NSSelectorFromString(reg), d1, d2, d3, d4, d5, d6,
                                       udid, push, voip, key, abv, country, cc, number, ptt,
                                       primary, deviceType, config, rtp, webrtc, adid,
                                       1, notif, pixie, http, conf, net,
                                       m2m, turnFlow, turnNtc, dating, queue, handler);
    });
    return n;
}

#pragma mark - Don't send seen

// Reading a chat makes the ack manager send CSyncConversationMsg / CSyncGroupMsg, which
// the server turns into "seen" for the sender (and read state for your other devices).
// The local database is already marked read before this point, so chats still show as
// read here. The completion is called with success so nothing is queued for retry.
static IMP oRead1, oReadGroup;

static void finish(void (^done)(BOOL)) {
    if (!done) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ done(YES); });
}

static int hookSeen(void) {
    int n = 0;
    NSString *ack = @"_TtC15ViberAckManager14AckManagerImpl";
    n += hook(ack, @"conversationReadWithMemberId:lastMessageToken:isSecret:isDm:isDating:businessChatFolder:"
                   "seenSourceIndicator:dmSyncState:completion:",
              "v76@0:8@16Q24B32B36B40Q44Q52@60@?68", &oRead1,
              ^(id me, id member, unsigned long long token, BOOL secret, BOOL dm, BOOL dating,
                unsigned long long folder, unsigned long long source, id state, void (^done)(BOOL)) {
        blocked(@"seen");
        finish(done);
    });
    n += hook(ack, @"groupConversationReadWithGroupId:lastMessageToken:lastMessageId:likesOnly:senders:isDm:"
                   "dmSyncState:completion:",
              "v68@0:8Q16Q24I32B36@40B48@52@?60", &oReadGroup,
              ^(id me, unsigned long long group, unsigned long long token, unsigned int msgId, BOOL likesOnly,
                id senders, BOOL dm, id state, void (^done)(BOOL)) {
        blocked(@"seen");
        finish(done);
    });
    return n;
}

#pragma mark - entry

void UInstallPrivacy(void) {
    if (UPref(@"priv.typing")) ULOG(@"priv: typing hooked (%d of 2)", hookTyping());
    if (UPref(@"priv.online")) ULOG(@"priv: online hooked (%d of 2)", hookOnline());
    if (UPref(@"priv.seen")) ULOG(@"priv: seen hooked (%d of 2)", hookSeen());
}

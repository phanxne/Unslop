// SPDX-License-Identifier: GPL-3.0-or-later
// Privacy (Allow screenshots, Don't send typing, Hide online status, Don't send seen).
//
// The typing, online and seen hooks sit at the last Objective-C layer before Viber's network library,
// so they cover every screen that produces the event. Each blocked event is logged as
// "[Unslop] priv: blocked <kind>" (rate-limited, no IDs or content).
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>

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

// The same line at most once every 5 seconds.
static void rateLog(NSString *line) {
    static NSMutableDictionary<NSString *, NSNumber *> *last;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ last = [NSMutableDictionary dictionary]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    BOOL log = NO;
    @synchronized (last) {
        NSNumber *t = last[line];
        if (!t || now - t.doubleValue >= 5) { last[line] = @(now); log = YES; }
    }
    if (log) ULOG(@"%@", line);
}

static void blocked(NSString *kind) { rateLog([@"priv: blocked " stringByAppendingString:kind]); }

// Temporary diagnostics: "[Unslop] priv: <kind> diag <what>". Logs only method names,
// flags and enum values, never IDs. The same line is not repeated within 2 seconds.
static void diag(NSString *kind, NSString *fmt, ...) NS_FORMAT_FUNCTION(2, 3);
static void diag(NSString *kind, NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *what = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *line = [NSString stringWithFormat:@"priv: %@ diag %@", kind, what];
    static NSMutableDictionary<NSString *, NSNumber *> *last;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ last = [NSMutableDictionary dictionary]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    BOOL log = NO;
    @synchronized (last) {
        NSNumber *t = last[line];
        if (!t || now - t.doubleValue >= 2) { last[line] = @(now); log = YES; }
    }
    if (log) ULOG(@"%@", line);
}

// Reads an integer-like property without assuming its exact type. -1 if unavailable.
static long long numProp(id o, NSString *name) {
    SEL s = NSSelectorFromString(name);
    // Pure Swift objects do not implement -methodSignatureForSelector:, so
    // read the type encoding from the runtime instead of asking the object.
    Method m = o ? class_getInstanceMethod(object_getClass(o), s) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return -1;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof ret);
    switch (ret[0]) {
        case 'B': return ((BOOL (*)(id, SEL))objc_msgSend)(o, s);
        case 'c': return ((signed char (*)(id, SEL))objc_msgSend)(o, s);
        case 'C': return ((unsigned char (*)(id, SEL))objc_msgSend)(o, s);
        case 's': return ((short (*)(id, SEL))objc_msgSend)(o, s);
        case 'S': return ((unsigned short (*)(id, SEL))objc_msgSend)(o, s);
        case 'i': return ((int (*)(id, SEL))objc_msgSend)(o, s);
        case 'I': return ((unsigned int (*)(id, SEL))objc_msgSend)(o, s);
        case 'q': case 'l': return ((long long (*)(id, SEL))objc_msgSend)(o, s);
        case 'Q': case 'L': return (long long)((unsigned long long (*)(id, SEL))objc_msgSend)(o, s);
        default: return -1;
    }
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
//
// App state changes reach the network library through the Swift wrapper
// SafePhoneLibDirector, which forwards to the inner director when it is ready and
// queues the call otherwise. On a cold launch the foreground report goes through the
// queued path and never reaches -[PhoneLibDirectorImpl handleAppModeChangedWithBackground:],
// so the wrapper is the hook that matters; the inner hook stays as a second line.
static IMP oSafeAppMode, oAppMode, oRegister;

typedef unsigned long long (*RegisterFn)(id, SEL,
    id, id, id, id, id, id, id, id, id, id,        // delegates, UDID, push tokens, device key
    unsigned short, id, unsigned short, id, id,    // AB version, country, code, number, ptt path
    BOOL, long long, id, id, id, id,               // primary, device type, config, rtp, webrtc, ad id
    unsigned long long, unsigned long long, unsigned long long,  // appMode, notification flags, pixie
    id, id, unsigned long long,                    // http provider, configuration, network status
    BOOL, BOOL, BOOL, BOOL, id, id);               // m2m, turn flow, turn ntc, dating, queue, handler

static int hookOnline(void) {
    int n = 0;
    n += hook(@"_TtC13ViberVoiceLib20SafePhoneLibDirector", @"handleAppModeChangedWithBackground:", "v24@0:8Q16",
              &oSafeAppMode, ^(id me, unsigned long long mode) {
        // state 1 = forwarded to the inner director now, otherwise queued until it is ready.
        diag(@"online", @"safeDirector handleAppModeChanged mode=%llu state=%lld", mode,
             numProp(me, @"libDirectorState"));
        if (mode == 0) blocked(@"online");
        ((void (*)(id, SEL, unsigned long long))oSafeAppMode)(me,
            NSSelectorFromString(@"handleAppModeChangedWithBackground:"), 1);
    });
    n += hook(@"PhoneLibDirectorImpl", @"handleAppModeChangedWithBackground:", "v24@0:8Q16", &oAppMode,
              ^(id me, unsigned long long mode) {
        diag(@"online", @"director handleAppModeChanged mode=%llu", mode);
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
        diag(@"online", @"director register appMode=%llu", appMode);
        if (appMode == 0) blocked(@"online");
        return ((RegisterFn)oRegister)(me, NSSelectorFromString(reg), d1, d2, d3, d4, d5, d6,
                                       udid, push, voip, key, abv, country, cc, number, ptt,
                                       primary, deviceType, config, rtp, webrtc, adid,
                                       1, notif, pixie, http, conf, net,
                                       m2m, turnFlow, turnNtc, dating, queue, handler);
    });
    return n;
}

// Temporary pass-through diagnostics around the app-mode path, to find which call the
// client actually makes on launch and on background/foreground in this Viber version.
static IMP oInBg, oConnect, oDisconnect, oConnectivity, oTestConn;

static void hookOnlineDiag(void) {
    hook(@"PhoneService", @"isInBackgroundForVoiceLibStart", "B16@0:8", &oInBg, ^BOOL(id me) {
        BOOL r = ((BOOL (*)(id, SEL))oInBg)(me, NSSelectorFromString(@"isInBackgroundForVoiceLibStart"));
        diag(@"online", @"phoneService isInBackgroundForVoiceLibStart=%d", r);
        return r;
    });
    hook(@"PhoneLibDirectorImpl", @"connect", "v16@0:8", &oConnect, ^(id me) {
        diag(@"online", @"director connect");
        ((void (*)(id, SEL))oConnect)(me, NSSelectorFromString(@"connect"));
    });
    hook(@"PhoneLibDirectorImpl", @"disconnect", "v16@0:8", &oDisconnect, ^(id me) {
        diag(@"online", @"director disconnect");
        ((void (*)(id, SEL))oDisconnect)(me, NSSelectorFromString(@"disconnect"));
    });
    hook(@"PhoneLibDirectorImpl", @"handleConnectivityChangeWithStatus:", "v24@0:8Q16", &oConnectivity,
         ^(id me, unsigned long long status) {
        diag(@"online", @"director connectivity status=%llu", status);
        ((void (*)(id, SEL, unsigned long long))oConnectivity)(me,
            NSSelectorFromString(@"handleConnectivityChangeWithStatus:"), status);
    });
    hook(@"PhoneLibDirectorImpl", @"testConnectionWithReason:", "v24@0:8Q16", &oTestConn,
         ^(id me, unsigned long long reason) {
        diag(@"online", @"director testConnection reason=%llu", reason);
        ((void (*)(id, SEL, unsigned long long))oTestConn)(me, NSSelectorFromString(@"testConnectionWithReason:"), reason);
    });
    // App state markers to line the calls above up with.
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                             UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification]) {
        [nc addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            diag(@"online", @"app %@", [note.name stringByReplacingOccurrencesOfString:@"Notification" withString:@""]);
        }];
    }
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

#pragma mark - Allow screenshots

// In disappearing-message (secret) chats Viber tells the other person when you take a
// screenshot or record the screen. The chat screen observes the system screenshot
// notification (-userDidTakeScreenshot:) and, in those chats only, a screen recording
// detector (-userDidStartScreenRecording). Both go through -handleSnapshotForSecretChat to
// the disappearing-messages manager, which builds the event and hands it to
// SecretChatsControllerImpl to send. Changing the disappearing timer while recording sends
// the same event. Each step is cut here, so nothing is built, stored for retry or sent, and
// no notice appears in the chat. The system notification itself is left alone for the rest
// of the app. Viber does not black out chats or media while capturing, so there is nothing
// to undo for that. (Viber Pay card details and Viber Dating profiles have their own capture
// protection; those are deliberately left as they are.)
static IMP oShot, oRecord, oDetect, oShotAction, oTimebomb, oShotSend, oRecording, oRecStart;

static NSString *const kDMManager = @"_TtC25ViberDisappearingMessages31DisappearingMessagesManagerImpl";
static NSString *const kDMPermits = @"_TtC25ViberDisappearingMessages53DisappearingMessagesTimebombProcessingMainPermitsImpl";

static id msg0(id o, NSString *sel) {
    SEL s = NSSelectorFromString(sel);
    return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil;
}

// Whether Viber would have sent a screenshot notice from this chat screen (its own answer,
// asked through the original implementation). Only used for the log line.
static BOOL chatNotifies(id chatScreen) {
    @try {
        id conversation = msg0(msg0(chatScreen, @"dataController"), @"mntlConversation");
        id permits = msg0(msg0(chatScreen, @"injection"), @"disappearingMessagesTimebombProcessingMainPermits");
        Class pc = NSClassFromString(kDMPermits);
        if (!conversation || !oDetect || !pc || ![permits isKindOfClass:pc]) return NO;
        return ((BOOL (*)(id, SEL, id))oDetect)(permits, NSSelectorFromString(@"shouldDetectScreenRecordingIn:"), conversation);
    } @catch (NSException *e) {
        return NO;
    }
}

static void screenCaptured(id chatScreen, NSString *what) {
    if (chatNotifies(chatScreen)) blocked([what stringByAppendingString:@" notice"]);
    else rateLog([NSString stringWithFormat:@"priv: %@ in a chat without notices, nothing to block", what]);
}

static int hookScreenshots(void) {
    int n = 0;
    n += hook(@"VIBConversationDetailVC", @"userDidTakeScreenshot:", "v24@0:8@16", &oShot, ^(id me, id note) {
        screenCaptured(me, @"screenshot");
    });
    n += hook(@"VIBConversationDetailVC", @"userDidStartScreenRecording", "v16@0:8", &oRecord, ^(id me) {
        screenCaptured(me, @"screen recording");
    });
    // Asked when a chat opens (creates the recording detector) and before the event is built.
    n += hook(kDMPermits, @"shouldDetectScreenRecordingIn:", "B24@0:8@16", &oDetect, ^BOOL(id me, id conversation) {
        return NO;
    });
    n += hook(kDMManager, @"handleScreenRecordingActionIn:", "v24@0:8@16", &oShotAction, ^(id me, id conversation) {
        blocked(@"screenshot notice");
    });
    n += hook(kDMManager, @"didChangeTimebombIn:timeInterval:isPending:screenRecordingActive:entry:",
              "v48@0:8@16d24B32B36q40", &oTimebomb,
              ^(id me, id conversation, double interval, BOOL pending, BOOL recording, long long entry) {
        if (recording) blocked(@"screen recording notice");
        ((void (*)(id, SEL, id, double, BOOL, BOOL, long long))oTimebomb)(me,
            NSSelectorFromString(@"didChangeTimebombIn:timeInterval:isPending:screenRecordingActive:entry:"),
            conversation, interval, pending, NO, entry);
    });
    // Last step before the network library, also used to resend events stored earlier.
    // The completion is not called: nothing waits on it, and a failure would queue a retry.
    n += hook(@"_TtC25ViberDisappearingMessages25SecretChatsControllerImpl",
              @"sendUserTakeScreenshotEventForChatWith:timebombDuration:sequence:completion:",
              "v44@0:8@16@24I32@?36", &oShotSend,
              ^(id me, id chat, id duration, unsigned int sequence, id done) {
        blocked(@"screenshot notice");
    });
    n += hook(@"VIBScreenRecordingDetector", @"isScreenRecording", "B16@0:8", &oRecording, ^BOOL(id me) {
        return NO;
    });
    n += hook(@"VIBScreenRecordingDetector", @"startDetecting", "v16@0:8", &oRecStart, ^(id me) {});
    return n;
}

#pragma mark - entry

void UInstallPrivacy(void) {
    if (UPref(@"priv.screenshots")) ULOG(@"priv: screenshots hooked (%d of 8)", hookScreenshots());
    if (UPref(@"priv.typing")) { ULOG(@"priv: typing hooked (%d of 2)", hookTyping()); }
    if (UPref(@"priv.online")) { ULOG(@"priv: online hooked (%d of 3)", hookOnline()); hookOnlineDiag(); }
    if (UPref(@"priv.seen")) ULOG(@"priv: seen hooked (%d of 2)", hookSeen());
}

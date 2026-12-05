// SPDX-License-Identifier: GPL-3.0-or-later
// Privacy (Allow screenshots, Don't send typing, Hide online status, Don't send seen,
// Send seen when I reply, Seen exceptions…).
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

// Logs "[Unslop] priv: <what>", at most once per distinct line every 5 seconds.
static void rateLog(NSString *what) {
    static NSMutableDictionary<NSString *, NSNumber *> *last;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ last = [NSMutableDictionary dictionary]; });
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    BOOL log = NO;
    @synchronized (last) {
        NSNumber *t = last[what];
        if (!t || now - t.doubleValue >= 5) { last[what] = @(now); log = YES; }
    }
    if (log) ULOG(@"priv: %@", what);
}

static void blocked(NSString *kind) { rateLog([@"blocked " stringByAppendingString:kind]); }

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
//
// Seen exceptions: a chat is identified by the ID the ack manager itself gets, "m:<member ID>"
// for 1:1 chats and "g:<group ID>" for groups, communities and My Notes. The lists are stored
// as { chat key: conversation UID } under unslop.seen.always (used while Don't send seen is on)
// and unslop.seen.never (used while it is off). The UID is only used to look the chat's name up
// for the Seen exceptions… screen; names are never stored or logged.
//
// Send seen when I reply: the last blocked read of each chat is kept in memory with its
// original arguments. Right after your own send or reaction in that chat goes through, it is
// sent exactly as Viber would have sent it, and new reads of that chat pass for a few seconds.
static NSString *const kSeenAlways = @"unslop.seen.always";
static NSString *const kSeenNever = @"unslop.seen.never";
static const CFTimeInterval kReplyWindow = 3;

static IMP oRead1, oReadGroup;
static NSObject *gSeenLock;
static NSMutableDictionary<NSString *, dispatch_block_t> *gPending;   // chat key (+"#likes") -> send
static NSMutableDictionary<NSString *, NSNumber *> *gReplyUntil;      // chat key -> absolute time

static void seenInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gSeenLock = NSObject.new;
        gPending = [NSMutableDictionary dictionary];
        gReplyUntil = [NSMutableDictionary dictionary];
    });
}

static NSDictionary *seenList(NSString *list) {
    id v = [NSUserDefaults.standardUserDefaults objectForKey:list];
    return [v isKindOfClass:NSDictionary.class] ? v : @{};
}

static BOOL inSeenList(NSString *list, NSString *key) { return key && seenList(list)[key] != nil; }

static void setInSeenList(NSString *list, NSString *key, NSNumber *uid, BOOL on) {
    if (!key) return;
    NSMutableDictionary *d = [seenList(list) mutableCopy];
    if (on) d[key] = [uid isKindOfClass:NSNumber.class] ? uid : @0;
    else [d removeObjectForKey:key];
    [NSUserDefaults.standardUserDefaults setObject:d forKey:list];
}

static void finish(void (^done)(BOOL)) {
    if (!done) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ done(YES); });
}

#pragma mark Chat lookup (main thread)

// Reads an object property without assuming the class has it. nil if unavailable.
static id objProp(id o, NSString *name) {
    SEL s = NSSelectorFromString(name);
    Method m = o ? class_getInstanceMethod(object_getClass(o), s) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    char ret[8] = {0};
    method_getReturnType(m, ret, sizeof ret);
    if (ret[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, s);
}

static BOOL u64Prop(id o, NSString *name, unsigned long long *out) {
    SEL s = NSSelectorFromString(name);
    Method m = o ? class_getInstanceMethod(object_getClass(o), s) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    char ret[8] = {0};
    method_getReturnType(m, ret, sizeof ret);
    if (ret[0] != 'Q' && ret[0] != 'q') return NO;
    *out = ((unsigned long long (*)(id, SEL))objc_msgSend)(o, s);
    return YES;
}

static NSString *str(id v) { return [v isKindOfClass:NSString.class] && [v length] ? v : nil; }

// The chat key of a VDBConversation, in the same form the ack manager hooks build.
static NSString *chatKeyOf(id conv, NSNumber **uid) {
    if (!conv) return nil;
    if (uid) { id u = objProp(conv, @"uid"); *uid = [u isKindOfClass:NSNumber.class] ? u : nil; }
    unsigned long long g = 0;
    if (u64Prop(conv, @"groupIdValue", &g) && g) return [NSString stringWithFormat:@"g:%llu", g];
    NSString *m = str(objProp(objProp(conv, @"interlocutor"), @"memberID")) ?: str(objProp(conv, @"memberID"));
    return m ? [@"m:" stringByAppendingString:m] : nil;
}

static Class chatClass(void) {
    static Class c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = NSClassFromString(@"VIBConversationDetailVC");
        if (!c) ULOG(@"priv: missing class VIBConversationDetailVC");
    });
    return c;
}

static id chatConversation(UIViewController *chat) {
    return objProp(objProp(chat, @"dataController"), @"mntlConversation");
}

// Depth-first along the visible path; the deepest chat screen wins.
static void findChat(UIViewController *vc, UIViewController **found) {
    if (!vc) return;
    if ([vc isKindOfClass:chatClass()]) *found = vc;
    if ([vc isKindOfClass:UINavigationController.class])
        findChat(((UINavigationController *)vc).topViewController, found);
    else if ([vc isKindOfClass:UITabBarController.class])
        findChat(((UITabBarController *)vc).selectedViewController, found);
    else
        for (UIViewController *c in vc.childViewControllers) findChat(c, found);
    UIViewController *p = vc.presentedViewController;
    if (p && p.presentingViewController == vc && !p.isBeingDismissed) findChat(p, found);
}

static UIViewController *visibleChat(void) {
    if (!chatClass()) return nil;
    UIViewController *found = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows)
            if (w.isKeyWindow) findChat(w.rootViewController, &found);
    }
    return found;
}

// The chat a send or reaction came from.
static UIViewController *chatFor(id sender) {
    Class cls = chatClass();
    if (!cls) return nil;
    if ([sender isKindOfClass:cls]) return sender;
    id c = objProp(sender, @"controller");   // VIBMessageCellInteractionHandler
    if ([c isKindOfClass:cls]) return c;
    if ([sender isKindOfClass:UIResponder.class])
        for (UIResponder *r = sender; r; r = r.nextResponder)
            if ([r isKindOfClass:cls]) return (UIViewController *)r;
    return visibleChat();
}

// Temporary check that the ack manager's IDs match the chat keys built from the open chat.
static void checkOpenChat(NSString *key) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *chat = visibleChat();
        if (!chat) { diag(@"seen", @"blocked read, no open chat"); return; }
        NSString *open = chatKeyOf(chatConversation(chat), NULL);
        diag(@"seen", @"blocked read %@ the open chat", [open isEqual:key] ? @"matches" : @"does not match");
    });
}

#pragma mark Read sync hooks

typedef NS_ENUM(int, USeenAction) { USeenPass, USeenAlways, USeenReply, USeenBlock, USeenBlockNever };

static USeenAction seenAction(NSString *key) {
    if (UPref(@"priv.seen")) {
        if (inSeenList(kSeenAlways, key)) return USeenAlways;
        if (key) {
            @synchronized (gSeenLock) {
                NSNumber *t = gReplyUntil[key];
                if (t && CFAbsoluteTimeGetCurrent() < t.doubleValue) return USeenReply;
            }
        }
        return USeenBlock;
    }
    return inSeenList(kSeenNever, key) ? USeenBlockNever : USeenPass;
}

// send(completion) runs Viber's original read sync with the original arguments.
static void seenRead(NSString *key, NSString *slot, void (^done)(BOOL), void (^send)(id completion)) {
    switch (seenAction(key)) {
        case USeenPass: send(done); return;
        case USeenAlways: rateLog(@"seen sent (always list)"); send(done); return;
        case USeenReply: rateLog(@"seen sent (reply)"); send(done); return;
        case USeenBlock: blocked(@"seen"); break;
        case USeenBlockNever: blocked(@"seen (never list)"); break;
    }
    if (key) {
        @synchronized (gSeenLock) {
            if (gPending.count >= 200 && !gPending[slot]) [gPending removeAllObjects];
            gPending[slot] = ^{ send(^(BOOL ok) {}); };
        }
        checkOpenChat(key);
    }
    finish(done);
}

// Sends the held reads of a chat, if any. Returns whether there were any.
static BOOL sendHeldSeen(NSString *key) {
    if (!key || !gSeenLock) return NO;
    NSMutableArray<dispatch_block_t> *run = [NSMutableArray array];
    @synchronized (gSeenLock) {
        for (NSString *slot in @[key, [key stringByAppendingString:@"#likes"]]) {
            dispatch_block_t b = gPending[slot];
            if (b) { [run addObject:b]; [gPending removeObjectForKey:slot]; }
        }
    }
    if (!run.count) return NO;
    // A moment later, so your own message or reaction goes out first.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (dispatch_block_t b in run) b();
    });
    return YES;
}

static int hookSeen(void) {
    int n = 0;
    NSString *ack = @"_TtC15ViberAckManager14AckManagerImpl";
    NSString *sel1 = @"conversationReadWithMemberId:lastMessageToken:isSecret:isDm:isDating:businessChatFolder:"
                      "seenSourceIndicator:dmSyncState:completion:";
    n += hook(ack, sel1, "v76@0:8@16Q24B32B36B40Q44Q52@60@?68", &oRead1,
              ^(id me, id member, unsigned long long token, BOOL secret, BOOL dm, BOOL dating,
                unsigned long long folder, unsigned long long source, id state, void (^done)(BOOL)) {
        typedef void (*F)(id, SEL, id, unsigned long long, BOOL, BOOL, BOOL, unsigned long long,
                          unsigned long long, id, id);
        NSString *key = str(member) ? [@"m:" stringByAppendingString:member] : nil;
        seenRead(key, key, done, ^(id completion) {
            ((F)oRead1)(me, NSSelectorFromString(sel1), member, token, secret, dm, dating, folder, source,
                        state, completion);
        });
    });
    NSString *selG = @"groupConversationReadWithGroupId:lastMessageToken:lastMessageId:likesOnly:senders:isDm:"
                      "dmSyncState:completion:";
    n += hook(ack, selG, "v68@0:8Q16Q24I32B36@40B48@52@?60", &oReadGroup,
              ^(id me, unsigned long long group, unsigned long long token, unsigned int msgId, BOOL likesOnly,
                id senders, BOOL dm, id state, void (^done)(BOOL)) {
        typedef void (*F)(id, SEL, unsigned long long, unsigned long long, unsigned int, BOOL, id, BOOL, id, id);
        NSString *key = group ? [NSString stringWithFormat:@"g:%llu", group] : nil;
        NSString *slot = likesOnly ? [key stringByAppendingString:@"#likes"] : key;
        seenRead(key, slot, done, ^(id completion) {
            ((F)oReadGroup)(me, NSSelectorFromString(selG), group, token, msgId, likesOnly, senders, dm, state,
                            completion);
        });
    });
    return n;
}

// Installed at launch while Don't send seen is on or the Never list has chats, and on the
// first change to a list.
static void ensureSeenHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        seenInit();
        ULOG(@"priv: seen hooked (%d of 2)", hookSeen());
    });
}

#pragma mark Send seen when I reply

// Called on the main thread right after Viber's own send or reaction method ran.
static void afterOwnSend(id sender) {
    if (!UPref(@"priv.seen") || !UPref(@"priv.seen.onreply")) return;
    NSString *key = chatKeyOf(chatConversation(chatFor(sender)), NULL);
    if (!key) { diag(@"seen", @"reply, no chat found"); return; }
    @synchronized (gSeenLock) { gReplyUntil[key] = @(CFAbsoluteTimeGetCurrent() + kReplyWindow); }
    if (inSeenList(kSeenAlways, key)) return;   // already sends seen
    if (sendHeldSeen(key)) rateLog(@"seen sent (reply)");
    else diag(@"seen", @"reply, nothing held for this chat");
}

static IMP oSend, oSilent, oSticker, oStickerSearch, oGif, oBitmoji, oReact;

// The same entry points Confirm.m asks on. Privacy is installed before Confirm, so a
// confirmation wraps these hooks: Cancel never reaches them, Send / React runs them.
static int hookReply(void) {
    int n = 0;
    n += hook(@"VIBMessageInputField", @"handleNormalSendPressed", "v16@0:8", &oSend, ^(id me) {
        ((void (*)(id, SEL))oSend)(me, NSSelectorFromString(@"handleNormalSendPressed"));
        afterOwnSend(me);
    });
    n += hook(@"VIBMessageInputField", @"handleSilentSendPressed", "v16@0:8", &oSilent, ^(id me) {
        ((void (*)(id, SEL))oSilent)(me, NSSelectorFromString(@"handleSilentSendPressed"));
        afterOwnSend(me);
    });
    NSString *vc = @"VIBConversationDetailVC";
    n += hook(vc, @"sendMessageWithSticker:shouldPlayOutgoingSound:", "v28@0:8@16B24", &oSticker,
              ^(id me, id sticker, BOOL sound) {
        ((void (*)(id, SEL, id, BOOL))oSticker)(me,
            NSSelectorFromString(@"sendMessageWithSticker:shouldPlayOutgoingSound:"), sticker, sound);
        afterOwnSend(me);
    });
    n += hook(vc, @"sendMessageWithSticker:shouldPlayOutgoingSound:isFromStickerSearch:", "v32@0:8@16B24B28",
              &oStickerSearch, ^(id me, id sticker, BOOL sound, BOOL search) {
        ((void (*)(id, SEL, id, BOOL, BOOL))oStickerSearch)(me,
            NSSelectorFromString(@"sendMessageWithSticker:shouldPlayOutgoingSound:isFromStickerSearch:"),
            sticker, sound, search);
        afterOwnSend(me);
    });
    n += hook(vc, @"sendMessageWithGifItem:", "v24@0:8@16", &oGif, ^(id me, id item) {
        ((void (*)(id, SEL, id))oGif)(me, NSSelectorFromString(@"sendMessageWithGifItem:"), item);
        afterOwnSend(me);
    });
    n += hook(vc, @"sendMessageWithBitmojiURL:", "v24@0:8@16", &oBitmoji, ^(id me, id url) {
        ((void (*)(id, SEL, id))oBitmoji)(me, NSSelectorFromString(@"sendMessageWithBitmojiURL:"), url);
        afterOwnSend(me);
    });
    n += hook(@"VIBMessageCellInteractionHandler",
              @"didTapOnReaction:reaction:isFirstTimeUser:likeType:completionHandler:",
              "v52@0:8@16Q24B32Q36@?44", &oReact,
              ^(id me, id mvd, unsigned long long reaction, BOOL first, unsigned long long type, id done) {
        typedef void (*F)(id, SEL, id, unsigned long long, BOOL, unsigned long long, id);
        ((F)oReact)(me, NSSelectorFromString(@"didTapOnReaction:reaction:isFirstTimeUser:likeType:completionHandler:"),
                    mvd, reaction, first, type, done);
        afterOwnSend(me);
    });
    return n;
}

#pragma mark Chat names (Seen exceptions… screen only)

static __weak id gDB;   // ViberLegacyDBManager
static IMP oDBServices, oDBMantle;

static void captureDB(id db) {
    if (db && !gDB && [db respondsToSelector:NSSelectorFromString(@"mantleConversationWithUID:")]) gDB = db;
}

static int hookDB(void) {
    int n = 0;
    n += hook(@"ViberLegacyDBManager", @"initializeDatabaseServices", "v16@0:8", &oDBServices, ^(id me) {
        captureDB(me);
        ((void (*)(id, SEL))oDBServices)(me, NSSelectorFromString(@"initializeDatabaseServices"));
    });
    n += hook(@"ViberLegacyDBManager", @"mantleConversationWithUID:", "@24@0:8@16", &oDBMantle, ^id(id me, id uid) {
        captureDB(me);
        return ((id (*)(id, SEL, id))oDBMantle)(me, NSSelectorFromString(@"mantleConversationWithUID:"), uid);
    });
    return n;
}

// Looked up live, never stored. nil if the chat is gone or the database is not reachable.
static NSString *chatName(NSString *key, id uid) {
    id db = gDB;
    if (!db || ![uid isKindOfClass:NSNumber.class] || ![uid longLongValue]) return nil;
    id conv = ((id (*)(id, SEL, id))objc_msgSend)(db, NSSelectorFromString(@"mantleConversationWithUID:"), uid);
    if (![chatKeyOf(conv, NULL) isEqual:key]) return nil;
    if ([key hasPrefix:@"m:"]) {
        id m = objProp(conv, @"interlocutor");
        for (NSString *p in @[@"displayName", @"displayFullName", @"viberName", @"name"])
            if (str(objProp(m, p))) return objProp(m, p);
    }
    return str(objProp(conv, @"name"));
}

#pragma mark Chat info switch

// "Always send seen for this chat" (Don't send seen on) or "Never send seen for this chat"
// (off), shown as the footer of Viber's chat info table. Viber's own footer, if any, is kept
// above it.
@interface USeenChatSwitch : UIView
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) NSNumber *uid;
@property (nonatomic, strong) UIView *inner, *card;
@property (nonatomic, strong) UIStackView *row;
@property (nonatomic, strong) UILabel *title, *detail;
@property (nonatomic, strong) UISwitch *toggle;
@end

@implementation USeenChatSwitch

- (instancetype)initWithKey:(NSString *)key uid:(NSNumber *)uid inner:(UIView *)inner {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _key = [key copy]; _uid = uid; _inner = inner;
    if (inner) [self addSubview:inner];

    _card = UIView.new;
    _card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    _card.layer.cornerRadius = 10;
    _card.layer.cornerCurve = @"continuous";   // kCACornerCurveContinuous (QuartzCore is not linked)
    [self addSubview:_card];

    _title = UILabel.new;
    _title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _title.adjustsFontForContentSizeCategory = YES;
    _title.textColor = UIColor.labelColor;
    _title.numberOfLines = 0;
    _detail = UILabel.new;
    _detail.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _detail.adjustsFontForContentSizeCategory = YES;
    _detail.textColor = UIColor.secondaryLabelColor;
    _detail.numberOfLines = 0;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[_title, _detail]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 2;

    _toggle = UISwitch.new;
    [_toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_toggle addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];

    _row = [[UIStackView alloc] initWithArrangedSubviews:@[text, _toggle]];
    _row.axis = UILayoutConstraintAxisHorizontal;
    _row.alignment = UIStackViewAlignmentCenter;
    _row.spacing = 12;
    [_card addSubview:_row];
    [self refresh];
    return self;
}

- (void)refresh {
    BOOL always = UPref(@"priv.seen");
    NSString *t = always ? @"Always send seen for this chat" : @"Never send seen for this chat";
    NSString *d = always ? @"Unslop sends seen receipts here even with Don't send seen on."
                         : @"Unslop never sends seen receipts in this chat.";
    if (![_title.text isEqual:t]) _title.text = t;
    if (![_detail.text isEqual:d]) _detail.text = d;
    _toggle.accessibilityLabel = t;
    BOOL on = inSeenList(always ? kSeenAlways : kSeenNever, _key);
    if (_toggle.isOn != on) _toggle.on = on;
}

- (CGFloat)rowHeightForWidth:(CGFloat)w {
    CGSize s = [_row systemLayoutSizeFittingSize:CGSizeMake(MAX(w - 72, 100), 0)
                   withHorizontalFittingPriority:UILayoutPriorityRequired
                         verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    return MAX(ceil(s.height), 31);
}

- (CGFloat)heightForWidth:(CGFloat)w {
    return (_inner ? _inner.frame.size.height : 0) + 16 + [self rowHeightForWidth:w] + 22 + 24;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, top = 0;
    if (_inner) {
        _inner.frame = CGRectMake(0, 0, w, _inner.frame.size.height);
        top = _inner.frame.size.height;
    }
    CGFloat h = [self rowHeightForWidth:w];
    // Lined up with the table's own groups: their side margin and corner radius.
    CGFloat side = 16;
    UIView *tv = self.superview;
    while (tv && ![tv isKindOfClass:UITableView.class]) tv = tv.superview;
    if (((UITableView *)tv).style == UITableViewStyleInsetGrouped) {
        side = tv.layoutMargins.left;
        SEL r = NSSelectorFromString(@"_sectionCornerRadius");
        if ([tv respondsToSelector:r]) {
            CGFloat radius = ((CGFloat (*)(id, SEL))objc_msgSend)(tv, r);
            if (radius > 0) _card.layer.cornerRadius = radius;
        }
    }
    _card.frame = CGRectMake(side, top + 16, w - 2 * side, h + 22);
    _row.frame = CGRectMake(16, 11, w - 2 * side - 32, h);
}

- (void)changed {
    BOOL always = UPref(@"priv.seen"), on = _toggle.isOn;
    setInSeenList(always ? kSeenAlways : kSeenNever, _key, _uid, on);
    ensureSeenHooks();
    [[UISelectionFeedbackGenerator new] selectionChanged];
    ULOG(@"priv: seen %@ list %@", always ? @"always" : @"never", on ? @"added" : @"removed");
    // A read held back for this chat goes out now that the chat sends seen.
    if (always && on && sendHeldSeen(_key)) rateLog(@"seen sent (always list)");
    if (!always && !on && sendHeldSeen(_key)) rateLog(@"seen sent (never list removed)");
}
@end

static UITableView *infoTable(UIViewController *vc) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:vc.view];
    for (NSUInteger i = 0; i < queue.count && i < 64; i++) {
        UIView *v = queue[i];
        if ([v isKindOfClass:UITableView.class] && ((UITableView *)v).dataSource == (id)vc) return (UITableView *)v;
        [queue addObjectsFromArray:v.subviews];
    }
    return nil;
}

// The chat whose info screen this is: the chat screen below it, or the visible one.
static UIViewController *chatForInfo(UIViewController *vc) {
    NSArray *stack = vc.navigationController.viewControllers;
    NSUInteger i = [stack indexOfObjectIdenticalTo:vc];
    if (i == NSNotFound) i = stack.count;
    while (i-- > 0) if ([stack[i] isKindOfClass:chatClass()]) return stack[i];
    return visibleChat();
}

static char kNoChatKey;

static void placeSeenSwitch(UIViewController *vc) {
    if (objc_getAssociatedObject(vc, &kNoChatKey)) return;
    UITableView *tv = infoTable(vc);
    if (!tv) { diag(@"seen", @"chat info table not found"); return; }
    UIView *cur = tv.tableFooterView;
    USeenChatSwitch *f = [cur isKindOfClass:USeenChatSwitch.class] ? (USeenChatSwitch *)cur : nil;
    if (!f) {
        UIViewController *chat = chatForInfo(vc);
        captureDB(objProp(objProp(chat, @"injection"), @"database"));
        NSNumber *uid = nil;
        NSString *key = chatKeyOf(chatConversation(chat), &uid);
        if (!key) {
            objc_setAssociatedObject(vc, &kNoChatKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ULOG(@"priv: seen chat info switch skipped (no chat)");
            return;
        }
        f = [[USeenChatSwitch alloc] initWithKey:key uid:uid inner:cur];
        ULOG(@"priv: seen chat info switch added");
    }
    [f refresh];
    CGFloat w = tv.bounds.size.width, h = [f heightForWidth:w];
    if (w <= 0) return;
    if (tv.tableFooterView != f || fabs(f.frame.size.width - w) > 0.5 || fabs(f.frame.size.height - h) > 0.5) {
        f.frame = CGRectMake(0, 0, w, h);
        tv.tableFooterView = f;
    }
}

static IMP oInfoLayout;

static int hookChatInfo(void) {
    return hook(@"_TtC13ViberChatInfo22ChatInfoViewController", @"viewDidLayoutSubviews", "v16@0:8", &oInfoLayout,
                ^(UIViewController *me) {
        ((void (*)(id, SEL))oInfoLayout)(me, @selector(viewDidLayoutSubviews));
        placeSeenSwitch(me);
    });
}

#pragma mark Seen exceptions… screen

@interface USeenExceptionsVC : UITableViewController
@property (nonatomic, strong) NSArray<NSArray<NSDictionary *> *> *rows;   // per list: @{key, name}
@end

@implementation USeenExceptionsVC

+ (NSArray<NSString *> *)lists { return @[kSeenAlways, kSeenNever]; }

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"Seen exceptions";
    return self;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self load];
    [self.tableView reloadData];
}

- (void)load {
    NSMutableArray *all = [NSMutableArray array];
    for (NSString *list in USeenExceptionsVC.lists) {
        NSDictionary *d = seenList(list);
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *key in d) {
            if (![key isKindOfClass:NSString.class]) continue;
            [rows addObject:@{@"key": key, @"name": chatName(key, d[key]) ?: @"Unknown chat"}];
        }
        [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedStandardCompare:b[@"name"]];
        }];
        [all addObject:rows];
    }
    self.rows = all;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.rows.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return MAX(self.rows[s].count, 1); }

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return s == 0 ? @"Always send seen" : @"Never send seen";
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Used while Don't send seen is on.";
    return @"Used while Don't send seen is off. To add a chat, open it, tap its name at the top, choose "
           "Chat Info & Settings and use the switch at the bottom.";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = cell.defaultContentConfiguration;
    NSArray *rows = self.rows[ip.section];
    if (rows.count) {
        cfg.text = rows[ip.row][@"name"];
    } else {
        cfg.text = @"No chats";
        cfg.textProperties.color = UIColor.secondaryLabelColor;
    }
    cell.contentConfiguration = cfg;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    if (!self.rows[ip.section].count) return nil;
    NSString *list = USeenExceptionsVC.lists[ip.section];
    NSString *key = self.rows[ip.section][ip.row][@"key"];
    UIContextualAction *remove = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
        title:@"Remove" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        setInSeenList(list, key, nil, NO);
        ULOG(@"priv: seen %@ list removed", ip.section == 0 ? @"always" : @"never");
        if (ip.section == 1 && !UPref(@"priv.seen") && sendHeldSeen(key)) rateLog(@"seen sent (never list removed)");
        [self load];
        [tv reloadSections:[NSIndexSet indexSetWithIndex:ip.section] withRowAnimation:UITableViewRowAnimationAutomatic];
        done(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[remove]];
}
@end

UIViewController *USeenExceptionsController(void) { return USeenExceptionsVC.new; }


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
    else rateLog([NSString stringWithFormat:@"%@ in a chat without notices, nothing to block", what]);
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

// Runs before UInstallConfirm (see Unslop.m) so confirmations wrap the reply hooks.
void UInstallPrivacy(void) {
    if (UPref(@"priv.screenshots")) ULOG(@"priv: screenshots hooked (%d of 8)", hookScreenshots());
    if (UPref(@"priv.typing")) { ULOG(@"priv: typing hooked (%d of 2)", hookTyping()); }
    if (UPref(@"priv.online")) { ULOG(@"priv: online hooked (%d of 3)", hookOnline()); hookOnlineDiag(); }
    seenInit();
    if (UPref(@"priv.seen") || seenList(kSeenNever).count) ensureSeenHooks();
    if (UPref(@"priv.seen") && UPref(@"priv.seen.onreply")) ULOG(@"priv: seen reply hooked (%d of 7)", hookReply());
    ULOG(@"priv: seen exceptions hooked (%d of 3)", hookChatInfo() + hookDB());
}

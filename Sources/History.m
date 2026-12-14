// SPDX-License-Identifier: GPL-3.0-or-later
// Messages (Keep Deleted Messages, Keep Edit History, Keep Disappearing Messages).
//
// Everything here is local: the hooks sit where Viber applies an incoming change to its
// own database, after the network library has already handled (and acknowledged) the
// event. Nothing is sent, resent or acknowledged differently.
//
// Kept state lives in Library/Application Support/Unslop/History.plist (included in
// Unslop's chat backup). Logs never contain message contents, tokens or names.
#import "Unslop.h"
#import <CoreData/CoreData.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <dlfcn.h>

static BOOL hook(NSString *cls, NSString *sel, const char *types, IMP *orig, id block) {
    Class c = NSClassFromString(cls);
    SEL s = NSSelectorFromString(sel);
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) { ULOG(@"hist: missing %@ -%@", cls, sel); return NO; }
    const char *have = method_getTypeEncoding(m);
    if (!have || strcmp(have, types) != 0) {
        ULOG(@"hist: missing %@ -%@ (signature changed)", cls, sel);
        return NO;
    }
    *orig = method_getImplementation(m);
    return UReplace(c, s, NO, block);
}

// Calls a no-argument getter only if the object implements it with an object return
// type. Read from the runtime so it also works on pure Swift objects.
static id objProp(id o, NSString *name) {
    SEL s = NSSelectorFromString(name);
    Method m = o ? class_getInstanceMethod(object_getClass(o), s) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    char ret[8] = {0};
    method_getReturnType(m, ret, sizeof ret);
    if (ret[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, s);
}

static long long numProp(id o, NSString *name) {
    SEL s = NSSelectorFromString(name);
    Method m = o ? class_getInstanceMethod(object_getClass(o), s) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return -1;
    char ret[8] = {0};
    method_getReturnType(m, ret, sizeof ret);
    switch (ret[0]) {
        case 'B': return ((BOOL (*)(id, SEL))objc_msgSend)(o, s);
        case 'q': case 'l': return ((long long (*)(id, SEL))objc_msgSend)(o, s);
        case 'Q': case 'L': return (long long)((unsigned long long (*)(id, SEL))objc_msgSend)(o, s);
        default: return -1;
    }
}

static NSString *textOf(id o) {
    id t = objProp(o, @"text");
    return [t isKindOfClass:NSString.class] ? t : nil;
}

static NSString *tokenKey(id o) {
    id t = objProp(o, @"token");
    if ([t isKindOfClass:NSNumber.class] && [t unsignedLongLongValue]) return [t stringValue];
    return nil;
}

// ViberMessage -isOutgoing. Unknown objects count as outgoing, so they are left alone.
static BOOL isIncoming(id msg) { return numProp(msg, @"isOutgoing") == 0; }

#pragma mark - Store

static const NSUInteger kMaxMarked = 5000, kMaxEdited = 2000, kMaxVersions = 20, kMaxText = 4000;

static NSMutableDictionary<NSString *, NSNumber *> *gDeleted, *gExpired;   // token -> time kept
static NSMutableDictionary<NSString *, NSArray *> *gEdits;                 // token -> [{t, d}]
static BOOL gSaveQueued;

static NSURL *storeURL(void) {
    NSURL *dir = [[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                       inDomains:NSUserDomainMask].firstObject
                  URLByAppendingPathComponent:@"Unslop" isDirectory:YES];
    return [dir URLByAppendingPathComponent:@"History.plist"];
}

static NSObject *storeLock(void) {
    static NSObject *l;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ l = NSObject.new; });
    return l;
}

static void loadStore(void) {
    @synchronized (storeLock()) {
        if (gDeleted) return;
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfURL:storeURL()];
        id del = d[@"deleted"], exp = d[@"expired"], ed = d[@"edits"];
        gDeleted = [del isKindOfClass:NSDictionary.class] ? [del mutableCopy] : [NSMutableDictionary dictionary];
        gExpired = [exp isKindOfClass:NSDictionary.class] ? [exp mutableCopy] : [NSMutableDictionary dictionary];
        gEdits = [ed isKindOfClass:NSDictionary.class] ? [ed mutableCopy] : [NSMutableDictionary dictionary];
    }
}

// Writes at most once a second, off the calling thread.
static void saveSoon(void) {
    @synchronized (storeLock()) {
        if (gSaveQueued) return;
        gSaveQueued = YES;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSDictionary *snap;
        @synchronized (storeLock()) {
            gSaveQueued = NO;
            snap = @{@"deleted": [gDeleted copy], @"expired": [gExpired copy], @"edits": [gEdits copy]};
        }
        NSURL *url = storeURL();
        [NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
                               withIntermediateDirectories:YES attributes:nil error:nil];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:snap format:NSPropertyListBinaryFormat_v1_0
                                                                 options:0 error:nil];
        if (![data writeToURL:url options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication
                        error:nil])
            ULOG(@"hist: could not save");
    });
}

static void trim(NSMutableDictionary *d, NSUInteger max) {
    if (d.count <= max) return;
    NSArray *keys = [d keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) {
        id x = [a isKindOfClass:NSArray.class] ? [[a lastObject] objectForKey:@"d"] : a;
        id y = [b isKindOfClass:NSArray.class] ? [[b lastObject] objectForKey:@"d"] : b;
        return [x compare:y];
    }];
    [d removeObjectsForKeys:[keys subarrayWithRange:NSMakeRange(0, d.count - max)]];
}

// Returns YES if the token was not marked before.
static BOOL mark(NSMutableDictionary *set, NSString *key) {
    if (!key) return NO;
    @synchronized (storeLock()) {
        if (set[key]) return NO;
        set[key] = @(NSDate.date.timeIntervalSince1970);
        trim(set, kMaxMarked);
    }
    saveSoon();
    return YES;
}

static BOOL isMarked(NSMutableDictionary *set, NSString *key) {
    if (!key) return NO;
    @synchronized (storeLock()) { return set[key] != nil; }
}

static void addVersion(NSString *key, NSString *text) {
    if (!key || !text.length) return;
    if (text.length > kMaxText) text = [text substringToIndex:kMaxText];
    @synchronized (storeLock()) {
        NSMutableArray *v = [gEdits[key] mutableCopy] ?: [NSMutableArray array];
        if ([[v.lastObject objectForKey:@"t"] isEqual:text]) return;
        [v addObject:@{@"t": text, @"d": @(NSDate.date.timeIntervalSince1970)}];
        while (v.count > kMaxVersions) [v removeObjectAtIndex:0];
        gEdits[key] = v;
        trim(gEdits, kMaxEdited);
    }
    saveSoon();
}

static NSArray *versionsFor(NSString *key) {
    if (!key) return nil;
    @synchronized (storeLock()) { return gEdits[key]; }
}

#pragma mark - Keep Deleted Messages

// Tokens of delete events received from the network in the last few minutes.
static NSMutableDictionary<NSNumber *, NSDate *> *gPending;
static uintptr_t gApplySite;   // return address of the message lookup inside Viber's delete-apply step

static void addPending(unsigned long long token) {
    if (!token) return;
    @synchronized (gPending) {
        NSDate *now = NSDate.date;
        for (NSNumber *k in gPending.allKeys)
            if ([now timeIntervalSinceDate:gPending[k]] > 600) [gPending removeObjectForKey:k];
        gPending[@(token)] = now;
    }
    ULOG(@"hist: delete event received");
}

static BOOL takePending(unsigned long long token) {
    @synchronized (gPending) {
        NSNumber *k = @(token);
        if (!gPending[k]) return NO;
        [gPending removeObjectForKey:k];
        return YES;
    }
}

// Viber 28.6.2 (adapted build), ViberMessaging: the incoming delete/update handler
// applies a delete in one function that first looks the message up with
// -[MessagesCoreStorageImpl syncMessageWithUIntToken:inContext:] and returns without
// touching anything when the lookup finds nothing. The same lookup is used in many
// other places, so only the call at this one site is answered with "not found".
// The instruction is checked before use: any other build leaves the feature off.
// Site identified in 28.6.2 by its syncMessageWithUIntToken:inContext: call in the
// function that also applies setBeingDeleted: (BL at __TEXT+0xaea44).
static const uintptr_t kApplyCall = 0xaea44;     // bl objc_msgSend$syncMessageWithUIntToken:inContext:
static const uint32_t kApplyInsn = 0x9404cccf;

static uintptr_t findApplySite(void) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, "/ViberMessaging.framework/ViberMessaging")) continue;
        const struct mach_header_64 *h = (const struct mach_header_64 *)_dyld_get_image_header(i);
        if (!h || h->magic != MH_MAGIC_64) return 0;
        const struct load_command *lc = (const struct load_command *)(h + 1);
        for (uint32_t n = 0; n < h->ncmds; n++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
            if (lc->cmd != LC_SEGMENT_64) continue;
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, "__TEXT") != 0) continue;
            if (kApplyCall < seg->vmaddr || kApplyCall + 8 > seg->vmaddr + seg->vmsize) return 0;
            uintptr_t at = (uintptr_t)_dyld_get_image_vmaddr_slide(i) + kApplyCall;
            uint32_t insn;
            memcpy(&insn, (const void *)at, sizeof insn);
            return insn == kApplyInsn ? at + 4 : 0;
        }
        return 0;
    }
    return 0;
}

static IMP oEvent1, oEventGroup, oLookup;

static int hookDeleted(void) {
    int n = 0;
    gPending = [NSMutableDictionary dictionary];

    // Every incoming "delete for everyone" from the network becomes a DeletedMessageEvent,
    // created in -[VLReceivedMessagesHandler deletedMessageForTunnelMessage:].
    NSString *ev = @"_TtC18ViberVoiceLibTypes19DeletedMessageEvent";
    n += hook(ev, @"initWithMessageToken:peerMemberId:isSilent:", "@36@0:8Q16@24B32", &oEvent1,
              ^id(id me, unsigned long long token, id peer, BOOL silent) {
        addPending(token);
        return ((id (*)(id, SEL, unsigned long long, id, BOOL))oEvent1)(me,
            NSSelectorFromString(@"initWithMessageToken:peerMemberId:isSilent:"), token, peer, silent);
    });
    n += hook(ev, @"initWithMessageToken:groupId:peerMemberId:isSilent:", "@44@0:8Q16Q24@32B40", &oEventGroup,
              ^id(id me, unsigned long long token, unsigned long long group, id peer, BOOL silent) {
        addPending(token);
        return ((id (*)(id, SEL, unsigned long long, unsigned long long, id, BOOL))oEventGroup)(me,
            NSSelectorFromString(@"initWithMessageToken:groupId:peerMemberId:isSilent:"), token, group, peer, silent);
    });

    gApplySite = findApplySite();
    if (!gApplySite) { ULOG(@"hist: missing delete apply step (Viber build changed)"); return n; }
    n++;

    n += hook(@"_TtC17ViberCoreDatabase23MessagesCoreStorageImpl", @"syncMessageWithUIntToken:inContext:",
              "@32@0:8Q16@24", &oLookup, ^id(id me, unsigned long long token, id ctx) {
        uintptr_t from = (uintptr_t)__builtin_return_address(0);
        id msg = ((id (*)(id, SEL, unsigned long long, id))oLookup)(me,
            NSSelectorFromString(@"syncMessageWithUIntToken:inContext:"), token, ctx);
        if (!msg || from != gApplySite || !takePending(token)) return msg;
        if (!isIncoming(msg)) { ULOG(@"hist: delete passed through (own message)"); return msg; }
        mark(gDeleted, [@(token) stringValue]);
        ULOG(@"hist: kept a deleted message");
        return nil;
    });
    return n;
}

#pragma mark - Keep Edit History

static IMP oUpdateFrom, oUpdateContents, oMenu, oMenuPerform;
static char kOurItem;

// Original message, the incoming edit, database context. Records the text the
// original had before Viber replaces it.
static id updateOriginal(IMP orig, NSString *sel, id me, id original, id edit, id ctx) {
    BOOL incoming = original && isIncoming(original);
    NSString *before = incoming ? [textOf(original) copy] : nil;
    NSString *key = incoming ? tokenKey(original) : nil;
    NSString *incomingText = textOf(edit);
    id r = ((id (*)(id, SEL, id, id, id))orig)(me, NSSelectorFromString(sel), original, edit, ctx);
    if (before.length && key) {
        NSString *after = incomingText ?: textOf(r ?: original);
        if (after && ![after isEqualToString:before]) {
            addVersion(key, before);
            NSString *now = tokenKey(r);   // the edited message can take over a new token
            if (now && ![now isEqualToString:key]) addVersion(now, before);
            ULOG(@"hist: kept an edit");
        }
    }
    return r;
}

static UIViewController *topViewController(void) {
    UIWindow *win = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows)
            if (w.isKeyWindow) { win = w; break; }
        if (win) break;
    }
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed)
        vc = vc.presentedViewController;
    return vc;
}

static void showHistory(NSArray *versions, NSString *current) {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateStyle = NSDateFormatterShortStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    NSMutableString *body = [NSMutableString string];
    for (NSDictionary *v in versions) {
        if (![v isKindOfClass:NSDictionary.class]) continue;
        NSDate *d = [NSDate dateWithTimeIntervalSince1970:[v[@"d"] doubleValue]];
        [body appendFormat:@"Before %@:\n%@\n\n", [f stringFromDate:d], v[@"t"]];
    }
    if (current.length) [body appendFormat:@"Now:\n%@", current];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Edit history"
        message:[body stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [topViewController() presentViewController:a animated:YES completion:nil];
}

static id historyItem(id mvd, NSArray *versions) {
    Class c = NSClassFromString(@"_TtC21ViberChatUIInterfaces15ContextMenuItem");
    SEL init = NSSelectorFromString(@"initWithTitle:type:action:");
    if (!c || ![c instancesRespondToSelector:init]) return nil;
    NSString *current = [textOf(mvd) copy];
    void (^action)(void) = ^{
        // Let the menu finish closing first.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            showHistory(versions, current);
        });
    };
    // Type 0 is the empty action set: no Viber action matches it.
    id item = ((id (*)(id, SEL, id, unsigned long long, id))objc_msgSend)([c alloc], init, @"Edit history", 0, action);
    if (!item) return nil;
    SEL setIcon = NSSelectorFromString(@"setIcon:");
    if ([item respondsToSelector:setIcon])
        ((void (*)(id, SEL, id))objc_msgSend)(item, setIcon, [UIImage systemImageNamed:@"clock.arrow.circlepath"]);
    objc_setAssociatedObject(item, &kOurItem, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return item;
}

static int hookEdits(void) {
    int n = 0;
    NSString *svc = @"_TtC14ViberMessaging35SyncEditMessagesDatabaseServiceImpl";
    n += hook(svc, @"syncUpdateOriginalMessage:from:in:", "@40@0:8@16@24@32", &oUpdateFrom,
              ^id(id me, id original, id edit, id ctx) {
        return updateOriginal(oUpdateFrom, @"syncUpdateOriginalMessage:from:in:", me, original, edit, ctx);
    });
    n += hook(svc, @"syncUpdateOriginalMessage:fromContentsOf:in:", "@40@0:8@16@24@32", &oUpdateContents,
              ^id(id me, id original, id edit, id ctx) {
        return updateOriginal(oUpdateContents, @"syncUpdateOriginalMessage:fromContentsOf:in:", me, original, edit, ctx);
    });

    // Long-press menu of a message: "Edit history" when earlier versions are known.
    NSString *menuSel = @"contextMenuActionsForCellWithMvd:fromView:frame:availableActions:enabledActions:";
    n += hook(@"VIBMessageCellInteractionHandler", menuSel,
              "@80@0:8@16@24{CGRect={CGPoint=dd}{CGSize=dd}}32Q64Q72", &oMenu,
              ^id(id me, id mvd, id view, CGRect frame, unsigned long long avail, unsigned long long enabled) {
        typedef id (*F)(id, SEL, id, id, CGRect, unsigned long long, unsigned long long);
        id items = ((F)oMenu)(me, NSSelectorFromString(menuSel), mvd, view, frame, avail, enabled);
        NSArray *versions = versionsFor(tokenKey(mvd));
        if (!versions.count || ![items isKindOfClass:NSArray.class]) return items;
        id item = historyItem(mvd, versions);
        return item ? [items arrayByAddingObject:item] : items;
    });
    // Viber's own handling after a menu tap only does analytics; skip it for our item.
    n += hook(@"VIBConversationDetailVC", @"contextMenuItemDidPerformAction:", "v24@0:8@16", &oMenuPerform,
              ^(id me, id item) {
        if (objc_getAssociatedObject(item, &kOurItem)) return;
        ((void (*)(id, SEL, id))oMenuPerform)(me, NSSelectorFromString(@"contextMenuItemDidPerformAction:"), item);
    });
    return n;
}

#pragma mark - Keep Disappearing Messages

// Viber deletes expired timed messages after fetching ViberMessage rows whose
// timebombTimestamp is in the past. That fetch is narrowed to leave out incoming
// messages, so they stay in the database.
static IMP oFetch;
static NSString *gReceived;        // ViberDBModels MESSAGE_RECEIVED: the state of every incoming message
static __thread BOOL tProbing;

static BOOL isExpiryPredicate(NSPredicate *p) {
    if ([p isKindOfClass:NSCompoundPredicate.class]) {
        NSCompoundPredicate *c = (NSCompoundPredicate *)p;
        if (c.compoundPredicateType != NSAndPredicateType) return NO;
        for (NSPredicate *s in c.subpredicates) if (isExpiryPredicate(s)) return YES;
        return NO;
    }
    if (![p isKindOfClass:NSComparisonPredicate.class]) return NO;
    NSComparisonPredicate *c = (NSComparisonPredicate *)p;
    NSPredicateOperatorType op = c.predicateOperatorType;
    NSExpression *l = c.leftExpression, *r = c.rightExpression;
    BOOL less = op == NSLessThanPredicateOperatorType || op == NSLessThanOrEqualToPredicateOperatorType;
    BOOL greater = op == NSGreaterThanPredicateOperatorType || op == NSGreaterThanOrEqualToPredicateOperatorType;
    if (!less && !greater) return NO;
    if (greater) { NSExpression *x = l; l = r; r = x; }   // "now > timebombTimestamp"
    return l.expressionType == NSKeyPathExpressionType && [l.keyPath isEqualToString:@"timebombTimestamp"] &&
           r.expressionType == NSConstantValueExpressionType && [r.constantValue isKindOfClass:NSDate.class];
}

static BOOL isExpiryFetch(NSFetchRequest *req) {
    if (![req isKindOfClass:NSFetchRequest.class] || !req.predicate) return NO;
    NSString *entity = req.entityName ?: req.entity.name;
    return [entity isEqualToString:@"ViberMessage"] && isExpiryPredicate(req.predicate);
}

static int hookDisappearing(void) {
    NSString *__unsafe_unretained *rcv = (NSString *__unsafe_unretained *)dlsym(RTLD_DEFAULT, "MESSAGE_RECEIVED");
    gReceived = rcv ? *rcv : nil;
    if (![gReceived isKindOfClass:NSString.class]) { ULOG(@"hist: missing MESSAGE_RECEIVED"); return 0; }

    return hook(@"NSManagedObjectContext", @"executeFetchRequest:error:", "@32@0:8@16^@24", &oFetch,
                ^id(NSManagedObjectContext *me, NSFetchRequest *req, NSError *__autoreleasing *err) {
        typedef id (*F)(id, SEL, id, NSError *__autoreleasing *);
        SEL s = @selector(executeFetchRequest:error:);
        if (tProbing || !isExpiryFetch(req)) return ((F)oFetch)(me, s, req, err);

        NSPredicate *incoming = [NSPredicate predicateWithFormat:@"%K == %@", @"state", gReceived];
        NSPredicate *other = [NSPredicate predicateWithFormat:@"%K == nil OR %K != %@", @"state", @"state", gReceived];

        // Note which incoming messages are being kept, for the marker and the log.
        NSFetchRequest *probe = [NSFetchRequest fetchRequestWithEntityName:@"ViberMessage"];
        probe.predicate = [NSCompoundPredicate andPredicateWithSubpredicates:@[req.predicate, incoming]];
        probe.fetchLimit = 500;
        tProbing = YES;
        NSArray *kept = ((F)oFetch)(me, s, probe, nil);
        tProbing = NO;
        for (id m in kept)
            if (mark(gExpired, tokenKey(m))) ULOG(@"hist: kept an expired message");

        NSFetchRequest *narrowed = [req copy];
        narrowed.predicate = [NSCompoundPredicate andPredicateWithSubpredicates:@[req.predicate, other]];
        return ((F)oFetch)(me, s, narrowed, err);
    });
}

#pragma mark - Marker

// The time label of a message bubble: "🗑 Deleted · 12:34" / "⏱ Expired · 12:34".
static IMP oDateText;
static BOOL gMarkDeleted, gMarkExpired;

static int hookMarker(void) {
    return hook(@"VIBMessageViewData", @"dateText", "@16@0:8", &oDateText, ^id(id me) {
        NSString *t = ((id (*)(id, SEL))oDateText)(me, @selector(dateText));
        if (![t isKindOfClass:NSString.class]) return t;
        NSString *key = tokenKey(me);
        if (gMarkDeleted && isMarked(gDeleted, key)) return [@"🗑 Deleted · " stringByAppendingString:t];
        if (gMarkExpired && isMarked(gExpired, key)) return [@"⏱ Expired · " stringByAppendingString:t];
        return t;
    });
}

#pragma mark - entry

void UInstallHistory(void) {
    gMarkDeleted = UPref(@"keep.deleted");
    gMarkExpired = UPref(@"keep.disappearing");
    BOOL edits = UPref(@"keep.edits");
    if (!gMarkDeleted && !gMarkExpired && !edits) return;
    loadStore();
    int marker = (gMarkDeleted || gMarkExpired) ? hookMarker() : 0;
    if (gMarkDeleted) ULOG(@"hist: deleted hooked (%d of 5)", hookDeleted() + marker);
    if (edits) ULOG(@"hist: edits hooked (%d of 4)", hookEdits());
    if (gMarkExpired) ULOG(@"hist: disappearing hooked (%d of 2)", hookDisappearing() + marker);
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Confirmations (Confirm calls, Confirm video calls, Confirm sending messages, Confirm reactions).
//
// Each hook asks first and only then runs Viber's original method, exactly once, with
// the same arguments. Cancel runs nothing. A hook whose class or method is missing, or
// whose signature differs from the one it was written for, is not installed (logged as
// "missing"), so Viber keeps its normal behaviour in that case.
#import "Unslop.h"
#import <objc/runtime.h>
#import <objc/message.h>

static BOOL gPassing;                      // main thread: an allowed original is running
static __weak UIAlertController *gAlert;   // the confirmation currently on screen

// Replaces -sel on cls after checking the method's type encoding. The original IMP is
// stored in *orig before the replacement goes live.
static BOOL hook(NSString *cls, NSString *sel, const char *types, IMP *orig, id block) {
    Class c = NSClassFromString(cls);
    SEL s = NSSelectorFromString(sel);
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m) { ULOG(@"confirm: missing %@ -%@", cls, sel); return NO; }
    const char *have = method_getTypeEncoding(m);
    if (!have || strcmp(have, types) != 0) {
        ULOG(@"confirm: missing %@ -%@ (signature changed)", cls, sel);
        return NO;
    }
    *orig = method_getImplementation(m);
    return UReplace(c, s, NO, block);
}

static UIViewController *topViewController(void) {
    UIWindow *win = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows)
            if (w.isKeyWindow) { win = w; break; }
        if (win) break;
    }
    if (!win) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows)
                if (!w.hidden && w.rootViewController) { win = w; break; }
            if (win) break;
        }
    }
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed)
        vc = vc.presentedViewController;
    return vc;
}

// Shows "title" with Cancel and `action`. `run` is called once, on the main thread,
// only when the user taps `action`.
static void ask(NSString *kind, NSString *title, NSString *action, dispatch_block_t run) {
    dispatch_block_t show = ^{
        ULOG(@"confirm: asked %@", kind);
        UIAlertController *busy = gAlert;
        if (busy && busy.presentingViewController) {   // one confirmation at a time
            ULOG(@"confirm: %@ cancelled", kind);
            return;
        }
        UIViewController *top = topViewController();
        if (!top) { ULOG(@"confirm: %@ cancelled", kind); return; }

        UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
        __block BOOL done = NO;
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *x) {
            if (done) return;
            done = YES;
            ULOG(@"confirm: %@ cancelled", kind);
        }]];
        [a addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *x) {
            if (done) return;
            done = YES;
            ULOG(@"confirm: %@ allowed", kind);
            gPassing = YES;
            run();
            gPassing = NO;
        }]];
        gAlert = a;
        [top presentViewController:a animated:YES completion:nil];
        // If UIKit refused to present (e.g. mid-transition), treat it as Cancel.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (!done && !a.presentingViewController && !a.isBeingPresented) {
                done = YES;
                ULOG(@"confirm: %@ cancelled", kind);
            }
        });
    };
    if (NSThread.isMainThread) show(); else dispatch_async(dispatch_get_main_queue(), show);
}

#pragma mark - Calls

static BOOL boolProp(id o, NSArray<NSString *> *names) {
    for (NSString *n in names) {
        SEL s = NSSelectorFromString(n);
        // Read the encoding from the runtime: pure Swift objects do not
        // implement -methodSignatureForSelector:.
        Method m = o ? class_getInstanceMethod(object_getClass(o), s) : NULL;
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof ret);
        if (ret[0] != 'B' && ret[0] != 'c') continue;
        return ((BOOL (*)(id, SEL))objc_msgSend)(o, s);
    }
    return NO;
}

static BOOL wantCall(BOOL video) { return UPref(video ? @"confirm.video" : @"confirm.call"); }

static void askCall(BOOL video, dispatch_block_t run) {
    if (video) ask(@"video", @"Start video call?", @"Call", run);
    else ask(@"call", @"Start voice call?", @"Call", run);
}

static IMP oDial, oDialCheck, oRedial, oVideoReq, oJoin;

static int hookCalls(void) {
    NSString *cls = @"_TtC10ViberCalls23CallsHandlerServiceImpl";
    int n = 0;

    // Chat header, contact info, Calls tab, call-back buttons, group calls (DialRequest).
    n += hook(cls, @"dialWithRequest:", "v24@0:8@16", &oDial, ^(id me, id req) {
        SEL s = NSSelectorFromString(@"dialWithRequest:");
        BOOL video = boolProp(req, @[@"isVideoCall"]);
        if (gPassing || !wantCall(video)) { ((void (*)(id, SEL, id))oDial)(me, s, req); return; }
        askCall(video, ^{ ((void (*)(id, SEL, id))oDial)(me, s, req); });
    });

    // Chat header (1:1), keypad, deep links and system call intents.
    n += hook(cls, @"dialNumberCheckIfRegisteredWithNumber:memberId:fromKeypad:video:coldStart:context:",
              "v52@0:8@16@24B32B36B40@44", &oDialCheck,
              ^(id me, id num, id mid, BOOL keypad, BOOL video, BOOL cold, id ctx) {
        SEL s = NSSelectorFromString(@"dialNumberCheckIfRegisteredWithNumber:memberId:fromKeypad:video:coldStart:context:");
        typedef void (*F)(id, SEL, id, id, BOOL, BOOL, BOOL, id);
        if (gPassing || !wantCall(video)) { ((F)oDialCheck)(me, s, num, mid, keypad, video, cold, ctx); return; }
        askCall(video, ^{ ((F)oDialCheck)(me, s, num, mid, keypad, video, cold, ctx); });
    });

    // "Call again" after a call ends.
    n += hook(cls, @"redialViberNumberWithPreviousCall:", "v24@0:8@16", &oRedial, ^(id me, id call) {
        SEL s = NSSelectorFromString(@"redialViberNumberWithPreviousCall:");
        BOOL video = boolProp(call, @[@"isVideoCall", @"isVideo"]);
        if (gPassing || !wantCall(video)) { ((void (*)(id, SEL, id))oRedial)(me, s, call); return; }
        askCall(video, ^{ ((void (*)(id, SEL, id))oRedial)(me, s, call); });
    });

    // Video call requests from outside the chat screen (system call intents).
    n += hook(cls, @"requestVideoCallWithNumber:coldStart:context:", "v36@0:8@16B24@28", &oVideoReq,
              ^(id me, id num, BOOL cold, id ctx) {
        SEL s = NSSelectorFromString(@"requestVideoCallWithNumber:coldStart:context:");
        typedef void (*F)(id, SEL, id, BOOL, id);
        if (gPassing || !wantCall(YES)) { ((F)oVideoReq)(me, s, num, cold, ctx); return; }
        askCall(YES, ^{ ((F)oVideoReq)(me, s, num, cold, ctx); });
    });

    // Joining an ongoing group call (chat banner, chat list, notification action).
    n += hook(cls, @"joinConferenceCallWithItem:", "v24@0:8@16", &oJoin, ^(id me, id item) {
        SEL s = NSSelectorFromString(@"joinConferenceCallWithItem:");
        BOOL video = boolProp(item, @[@"isVideoCall", @"isVideo"]);
        if (gPassing || !wantCall(video)) { ((void (*)(id, SEL, id))oJoin)(me, s, item); return; }
        ask(video ? @"video" : @"call", @"Join group call?", @"Join",
            ^{ ((void (*)(id, SEL, id))oJoin)(me, s, item); });
    });
    return n;
}

#pragma mark - Messages

static IMP oSend, oSilent, oSticker, oStickerSearch, oGif, oBitmoji;

static void askSend(dispatch_block_t run) { ask(@"send", @"Send message?", @"Send", run); }

static int hookSend(void) {
    int n = 0;
    // Send button / Enter key in the composer: text, and photos or videos picked in the
    // composer gallery. Nothing touches the input field before the original runs.
    n += hook(@"VIBMessageInputField", @"handleNormalSendPressed", "v16@0:8", &oSend, ^(id me) {
        SEL s = NSSelectorFromString(@"handleNormalSendPressed");
        if (gPassing) { ((void (*)(id, SEL))oSend)(me, s); return; }
        askSend(^{ ((void (*)(id, SEL))oSend)(me, s); });
    });
    n += hook(@"VIBMessageInputField", @"handleSilentSendPressed", "v16@0:8", &oSilent, ^(id me) {
        SEL s = NSSelectorFromString(@"handleSilentSendPressed");
        if (gPassing) { ((void (*)(id, SEL))oSilent)(me, s); return; }
        askSend(^{ ((void (*)(id, SEL))oSilent)(me, s); });
    });

    // Stickers, GIFs and Bitmoji, which send on tap.
    NSString *vc = @"VIBConversationDetailVC";
    n += hook(vc, @"sendMessageWithSticker:shouldPlayOutgoingSound:", "v28@0:8@16B24", &oSticker,
              ^(id me, id sticker, BOOL sound) {
        SEL s = NSSelectorFromString(@"sendMessageWithSticker:shouldPlayOutgoingSound:");
        typedef void (*F)(id, SEL, id, BOOL);
        if (gPassing) { ((F)oSticker)(me, s, sticker, sound); return; }
        askSend(^{ ((F)oSticker)(me, s, sticker, sound); });
    });
    n += hook(vc, @"sendMessageWithSticker:shouldPlayOutgoingSound:isFromStickerSearch:", "v32@0:8@16B24B28",
              &oStickerSearch, ^(id me, id sticker, BOOL sound, BOOL search) {
        SEL s = NSSelectorFromString(@"sendMessageWithSticker:shouldPlayOutgoingSound:isFromStickerSearch:");
        typedef void (*F)(id, SEL, id, BOOL, BOOL);
        if (gPassing) { ((F)oStickerSearch)(me, s, sticker, sound, search); return; }
        askSend(^{ ((F)oStickerSearch)(me, s, sticker, sound, search); });
    });
    n += hook(vc, @"sendMessageWithGifItem:", "v24@0:8@16", &oGif, ^(id me, id item) {
        SEL s = NSSelectorFromString(@"sendMessageWithGifItem:");
        if (gPassing) { ((void (*)(id, SEL, id))oGif)(me, s, item); return; }
        askSend(^{ ((void (*)(id, SEL, id))oGif)(me, s, item); });
    });
    n += hook(vc, @"sendMessageWithBitmojiURL:", "v24@0:8@16", &oBitmoji, ^(id me, id url) {
        SEL s = NSSelectorFromString(@"sendMessageWithBitmojiURL:");
        if (gPassing) { ((void (*)(id, SEL, id))oBitmoji)(me, s, url); return; }
        askSend(^{ ((void (*)(id, SEL, id))oBitmoji)(me, s, url); });
    });
    return n;
}

#pragma mark - Reactions

static IMP oReact;

static int hookReactions(void) {
    // Every reaction tap in a chat (reaction menu, double tap, reaction capsule, media
    // viewer) goes through this method before Viber updates anything.
    return hook(@"VIBMessageCellInteractionHandler",
                @"didTapOnReaction:reaction:isFirstTimeUser:likeType:completionHandler:",
                "v52@0:8@16Q24B32Q36@?44", &oReact,
                ^(id me, id mvd, unsigned long long reaction, BOOL first, unsigned long long type, id done) {
        SEL s = NSSelectorFromString(@"didTapOnReaction:reaction:isFirstTimeUser:likeType:completionHandler:");
        typedef void (*F)(id, SEL, id, unsigned long long, BOOL, unsigned long long, id);
        if (gPassing) { ((F)oReact)(me, s, mvd, reaction, first, type, done); return; }
        ask(@"react", @"Send reaction?", @"React", ^{ ((F)oReact)(me, s, mvd, reaction, first, type, done); });
    });
}

#pragma mark - entry

void UInstallConfirm(void) {
    if (UPref(@"confirm.call") || UPref(@"confirm.video"))
        ULOG(@"confirm: calls hooked (%d of 5)", hookCalls());
    if (UPref(@"confirm.send"))
        ULOG(@"confirm: send hooked (%d of 6)", hookSend());
    if (UPref(@"confirm.react"))
        ULOG(@"confirm: reactions hooked (%d of 1)", hookReactions());
}

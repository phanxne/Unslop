// SPDX-License-Identifier: GPL-3.0-or-later
// Confirmations (Confirm Calls, Confirm Video Calls, Confirm Sending Messages, Confirm Reactions).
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
// only when the user taps `action`; otherwise `cancelled` (if any) is called once.
static void askOr(NSString *kind, NSString *title, NSString *action, dispatch_block_t run, dispatch_block_t cancelled) {
    dispatch_block_t show = ^{
        ULOG(@"confirm: asked %@", kind);
        UIAlertController *busy = gAlert;
        if (busy && busy.presentingViewController) {   // one confirmation at a time
            ULOG(@"confirm: %@ cancelled", kind);
            if (cancelled) cancelled();
            return;
        }
        UIViewController *top = topViewController();
        if (!top) { ULOG(@"confirm: %@ cancelled", kind); if (cancelled) cancelled(); return; }

        UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
        __block BOOL done = NO;
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *x) {
            if (done) return;
            done = YES;
            ULOG(@"confirm: %@ cancelled", kind);
            if (cancelled) cancelled();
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
                if (cancelled) cancelled();
            }
        });
    };
    if (NSThread.isMainThread) show(); else dispatch_async(dispatch_get_main_queue(), show);
}

static void ask(NSString *kind, NSString *title, NSString *action, dispatch_block_t run) {
    askOr(kind, title, action, run, nil);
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

static IMP oSend, oSilent, oSticker, oStickerSearch, oGif, oBitmoji, oInstant, oMedia, oAttach, oAIText, oAITray, oContact, oFinish, oFinishSize, oFiles;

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

    // Voice and video messages: asked once the recording has finished, before the
    // recorded message is sent. Cancel drops the recording.
    n += hook(@"_TtC5Viber26VoiceMessageSessionManager", @"sendInstantMediaMessageForSession:isFromContacts:",
              "v28@0:8@16B24", &oInstant, ^(id me, id session, BOOL contacts) {
        SEL s = NSSelectorFromString(@"sendInstantMediaMessageForSession:isFromContacts:");
        typedef void (*F)(id, SEL, id, BOOL);
        if (gPassing) { ((F)oInstant)(me, s, session, contacts); return; }
        askSend(^{ ((F)oInstant)(me, s, session, contacts); });
    });
    // Media editor and attachment preview: the session's send step.
    NSString *as = @"_TtC17ViberMediaSending21AttachmentSessionImpl";
    n += hook(as, @"finishSessionWithSend", "v16@0:8", &oFinish, ^(id me) {
        SEL s = NSSelectorFromString(@"finishSessionWithSend");
        if (gPassing) { ((void (*)(id, SEL))oFinish)(me, s); return; }
        askSend(^{ ((void (*)(id, SEL))oFinish)(me, s); });
    });
    n += hook(as, @"finishSessionAndSendWithSizeVerification:entrySource:forceSkipDatePickerForScheduledMessages:callback:",
              "v40@0:8B16q20B28@?32", &oFinishSize, ^(id me, BOOL verify, long long src, BOOL skip, id cb) {
        SEL s = NSSelectorFromString(@"finishSessionAndSendWithSizeVerification:entrySource:forceSkipDatePickerForScheduledMessages:callback:");
        typedef void (*F)(id, SEL, BOOL, long long, BOOL, id);
        if (gPassing) { ((F)oFinishSize)(me, s, verify, src, skip, cb); return; }
        askSend(^{ ((F)oFinishSize)(me, s, verify, src, skip, cb); });
    });
    // Files, which Viber sends as soon as they are picked. The question waits for the document
    // picker to finish closing, which would take it along. Viber's own modal around the picker
    // stays up under the question: closing it first ends the attachment session, after which
    // Send would send nothing. Cancel closes it, as Viber's own Cancel does.
    n += hook(as, @"mediaPickerViewController:didFinishWith:originalFileNames:", "v40@0:8@16@24@32", &oFiles,
              ^(id me, UIViewController *picker, id files, id names) {
        SEL s = NSSelectorFromString(@"mediaPickerViewController:didFinishWith:originalFileNames:");
        dispatch_block_t send = ^{ ((void (*)(id, SEL, id, id, id))oFiles)(me, s, picker, files, names); };
        if (gPassing) { send(); return; }
        BOOL many = [files isKindOfClass:NSArray.class] && [files count] > 1;
        UIViewController *modal = [picker isKindOfClass:UIViewController.class] ? picker.presentingViewController.presentedViewController : nil;
        __block void (^question)(int);
        __weak __block void (^weakQuestion)(int);
        weakQuestion = question = ^(int tries) {
            UIViewController *t = topViewController();
            if (tries < 20 && (t.isBeingDismissed || t.isBeingPresented || t.presentingViewController.isBeingDismissed)) {
                void (^again)(int) = weakQuestion;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (again) again(tries + 1); });
                return;
            }
            askOr(@"send", many ? @"Send files?" : @"Send file?", @"Send", send, ^{
                if (modal.presentingViewController && !modal.isBeingDismissed) [modal.presentingViewController dismissViewControllerAnimated:YES completion:nil];
            });
        };
        void (^start)(int) = question;
        dispatch_async(dispatch_get_main_queue(), ^{ start(0); });
    });
    // Attachment screens that finish their session through the chat screen.
    n += hook(vc, @"finishCurrentAttachmentSessionAndSendWithMetadataItems:source:", "v32@0:8@16@24", &oAttach,
              ^(id me, id items, id source) {
        SEL s = NSSelectorFromString(@"finishCurrentAttachmentSessionAndSendWithMetadataItems:source:");
        typedef void (*F)(id, SEL, id, id);
        if (gPassing) { ((F)oAttach)(me, s, items, source); return; }
        askSend(^{ ((F)oAttach)(me, s, items, source); });
    });
    // AI reply suggestions, which send on tap.
    for (NSString *name in @[@"aiReplySendText:", @"aiReplyTrayDidSendSuggestion:"]) {
        IMP *slot = [name hasPrefix:@"aiReplySend"] ? &oAIText : &oAITray;
        n += hook(vc, name, "v24@0:8@16", slot, ^(id me, id arg) {
            SEL s = NSSelectorFromString(name);
            IMP o = [name hasPrefix:@"aiReplySend"] ? oAIText : oAITray;
            if (gPassing) { ((void (*)(id, SEL, id))o)(me, s, arg); return; }
            askSend(^{ ((void (*)(id, SEL, id))o)(me, s, arg); });
        });
    }
    // Sharing a contact card.
    n += hook(vc, @"sendContactWithID:fromView:fromContactsTVC:", "v40@0:8@16@24@32", &oContact,
              ^(id me, id cid, id view, id tvc) {
        SEL s = NSSelectorFromString(@"sendContactWithID:fromView:fromContactsTVC:");
        typedef void (*F)(id, SEL, id, id, id);
        if (gPassing) { ((F)oContact)(me, s, cid, view, tvc); return; }
        askSend(^{ ((F)oContact)(me, s, cid, view, tvc); });
    });
    // Photos, videos and files from the media editor and gallery screens.
    n += hook(@"_TtC17ViberMediaSending20MediaItemsSenderImpl",
              @"sendWithTargetConversations:metadataItems:sendMessageSource:", "v40@0:8@16@24@32", &oMedia,
              ^(id me, id targets, id items, id source) {
        SEL s = NSSelectorFromString(@"sendWithTargetConversations:metadataItems:sendMessageSource:");
        typedef void (*F)(id, SEL, id, id, id);
        if (gPassing) { ((F)oMedia)(me, s, targets, items, source); return; }
        askSend(^{ ((F)oMedia)(me, s, targets, items, source); });
    });
    return n;
}

#pragma mark - Forwarding

static IMP oForward, oForwardUids;

static UIViewController *findVC(UIViewController *vc, Class c, int depth) {
    if (!vc || !c || depth > 8) return nil;
    if ([vc isKindOfClass:c]) return vc;
    for (UIViewController *k in vc.childViewControllers) {
        UIViewController *f = findVC(k, c, depth + 1);
        if (f) return f;
    }
    return findVC(vc.presentedViewController, c, depth + 1);
}

// Viber's chat picker shows a spinner and turns its Done button off before it forwards.
// After Cancel the picker is put back as it was, so other chats can be picked or the
// picker closed.
static void restorePicker(void) {
    Class c = NSClassFromString(@"_TtC26ViberMultiSelectController25MultiSelectViewController");
    UIViewController *top = topViewController();
    UIViewController *p = findVC(top, c, 0);
    if (!p) return;
    SEL hide = NSSelectorFromString(@"hideActivityView");
    if ([p respondsToSelector:hide]) ((void (*)(id, SEL))objc_msgSend)(p, hide);
    for (UIBarButtonItem *b in p.navigationItem.rightBarButtonItems) b.enabled = YES;
    for (UIBarButtonItem *b in p.navigationItem.leftBarButtonItems) b.enabled = YES;
    p.view.userInteractionEnabled = YES;
}

static void askForward(dispatch_block_t run) {
    askOr(@"forward", @"Forward message?", @"Forward", run, ^{ restorePicker(); });
}

static int hookForward(void) {
    // Every forward from the chat screen (single and multi select) ends in one of these.
    int n = 0;
    NSString *c = @"_TtC5Viber23MultiForwardHandlerImpl";
    const char *t = "v64@0:8@16@24@32B40B44@?48@?56";
    typedef void (*F)(id, SEL, id, id, id, BOOL, BOOL, id, id);
    n += hook(c, @"forwardMessages:from:to:convertToCustomLocation:hideAttachmentDescription:onStartHandler:completion:",
              t, &oForward, ^(id me, id msgs, id from, id to, BOOL loc, BOOL hide, id start, id done) {
        SEL s = NSSelectorFromString(@"forwardMessages:from:to:convertToCustomLocation:hideAttachmentDescription:onStartHandler:completion:");
        if (gPassing) { ((F)oForward)(me, s, msgs, from, to, loc, hide, start, done); return; }
        askForward(^{ ((F)oForward)(me, s, msgs, from, to, loc, hide, start, done); });
    });
    n += hook(c, @"forwardMessagesWithUids:from:to:convertToCustomLocation:hideAttachmentDescription:onStartHandler:completion:",
              t, &oForwardUids, ^(id me, id uids, id from, id to, BOOL loc, BOOL hide, id start, id done) {
        SEL s = NSSelectorFromString(@"forwardMessagesWithUids:from:to:convertToCustomLocation:hideAttachmentDescription:onStartHandler:completion:");
        if (gPassing) { ((F)oForwardUids)(me, s, uids, from, to, loc, hide, start, done); return; }
        askForward(^{ ((F)oForwardUids)(me, s, uids, from, to, loc, hide, start, done); });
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
        { ULOG(@"confirm: send hooked (%d of 15)", hookSend()); ULOG(@"confirm: forward hooked (%d of 2)", hookForward()); }
    if (UPref(@"confirm.react"))
        ULOG(@"confirm: reactions hooked (%d of 1)", hookReactions());
}

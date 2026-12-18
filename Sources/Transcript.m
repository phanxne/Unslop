// SPDX-License-Identifier: GPL-3.0-or-later
// Native Conversation: Viber's side of the transcript in TranscriptUI.swift. Reads Viber's
// message data, passes taps and the message menu on to Viber's own list, and lays the
// transcript over that list, which keeps loading, sending and updating messages.
#import <objc/runtime.h>
#import <objc/message.h>
#import "Unslop.h"

static UIWindow *keyWin(void) {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) if ([sc isKindOfClass:UIWindowScene.class])
        for (UIWindow *w in ((UIWindowScene *)sc).windows) if (w.isKeyWindow) return w;
    return nil;
}

static NSArray<UIView *> *messageViews(void) {
    Class mvc = NSClassFromString(@"VIBMessageView");
    NSMutableArray *out = [NSMutableArray array], *stack = [NSMutableArray arrayWithObject:keyWin() ?: UIView.new];
    while (stack.count) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([v isKindOfClass:mvc]) { [out addObject:v]; continue; }
        [stack addObjectsFromArray:v.subviews];
    }
    return [out sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:nil].y) compare:@([b convertPoint:CGPointZero toView:nil].y)];
    }];
}

static id get(id o, NSString *k);

static NSString *props(Class k, NSString *filter) {
    NSMutableArray *o = [NSMutableArray array];
    for (Class c = k; c && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned n = 0; objc_property_t *pl = class_copyPropertyList(c, &n);
        for (unsigned i = 0; i < n; i++) {
            NSString *name = @(property_getName(pl[i]));
            if (!filter.length || [name.lowercaseString containsString:filter]) [o addObject:[NSString stringWithFormat:@"%@:%s", name, property_getAttributes(pl[i])]];
        }
        free(pl);
    }
    return [o componentsJoinedByString:@" "];
}

// For -unslop.devscript (open a chat first): "views" lists message views top to bottom
// with their classes, "props=CLASS[~filter]" lists a class's properties, "data=N" logs
// message N's data values for simple properties.
static id UTranscriptMVD(UIViewController *chat, NSInteger section, NSInteger item);

// Logs the value at a key path (array indexes allowed) under a message's data.
static void dumpPath(id d, NSArray *q, NSString *label) {
    NSInteger i = [q[0] integerValue];
    @try {
        for (NSUInteger k = 1; k < q.count; k++) {
            NSString *key = q[k];
            if (key.length && isdigit([key characterAtIndex:0]) && [d isKindOfClass:NSArray.class]) d = [d count] > (NSUInteger)key.integerValue ? d[key.integerValue] : nil;
            else d = [d valueForKey:key];
        }
    } @catch (id e) { d = nil; }
    if (q.count > 1 && (!d || [d isKindOfClass:NSNumber.class] || [d isKindOfClass:NSString.class] || [d isKindOfClass:NSArray.class] || [d isKindOfClass:NSAttributedString.class] || [d isKindOfClass:NSURL.class] || [d isKindOfClass:NSDictionary.class])) {
        NSString *t = [d isKindOfClass:NSAttributedString.class] ? [d string] : [d description];
        UDevLog([NSString stringWithFormat:@"conv dev: data %@ <%@> %@", label, [d class], t.length > 300 ? [t substringToIndex:300] : t]);
        return;
    }
    NSMutableArray *o = [NSMutableArray array];
    for (Class c = [d class]; c && c != NSObject.class; c = class_getSuperclass(c)) {
        unsigned n = 0; objc_property_t *pl = class_copyPropertyList(c, &n);
        for (unsigned k = 0; k < n; k++) {
            const char *a = property_getAttributes(pl[k]);
            NSString *name = @(property_getName(pl[k]));
            if (a[1] == '@' && !strstr(a, "NSString") && !strstr(a, "NSNumber") && !strstr(a, "NSDate") && !strstr(a, "NSAttributedString")) {
                id v = nil; @try { v = [d valueForKey:name]; } @catch (id e) {}
                [o addObject:[NSString stringWithFormat:@"%@=<%@>", name, [v class]]];
                continue;
            }
            @try { id v = [d valueForKey:name]; NSString *t = [v description]; if (t.length > 60) t = [[t substringToIndex:60] stringByAppendingString:@"…"]; [o addObject:[NSString stringWithFormat:@"%@=%@", name, t]]; } @catch (id e) {}
        }
        free(pl);
    }
    UDevLog([NSString stringWithFormat:@"conv dev: data %ld %@ %@", (long)i, [d class], [o componentsJoinedByString:@" | "]]);
}

static NSString *cardDev(UIViewController *chat, NSString *cmd);   // the card's own dev ops (TranscriptUI.swift)
static UICollectionView *viberList(UIViewController *chat);
// TranscriptUI.swift's one list of taps forwarded to Viber: where in the bubble a tap on a
// row of UTranscriptRows goes (0 top, 1 bottom), or -1 when it stays in the transcript.
CGFloat UTranscriptTapPoint(NSDictionary *row);
// The open chat, for dev ops: through a message view, or the visible chat screen.
static UIViewController *devChat(NSArray *mvs) {
    Class c = NSClassFromString(@"VIBConversationDetailVC");
    for (UIResponder *r = mvs.firstObject; r; r = r.nextResponder) if ([r isKindOfClass:c]) return (UIViewController *)r;
    NSMutableArray *q = [NSMutableArray array];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *w in UIApplication.sharedApplication.windows) if (w.rootViewController) [q addObject:w.rootViewController];
#pragma clang diagnostic pop
    while (q.count) {
        UIViewController *v = q.firstObject; [q removeObjectAtIndex:0];
        if ([v isKindOfClass:c] && v.viewIfLoaded.window) return v;
        [q addObjectsFromArray:v.childViewControllers];
        if (v.presentedViewController) [q addObject:v.presentedViewController];
    }
    return nil;
}

static BOOL gCardHidden;   // dev: "card=off" shows Viber's own list for comparison

// What VoiceOver reads in a view: labels of accessibility elements, [H] headers, [B] buttons,
// {custom actions}.
static void a11yLabels(id e, NSMutableArray *out, int depth) {
    if (!e || depth > 14) return;
    if ([e isAccessibilityElement]) {
        UIAccessibilityTraits t = [e accessibilityTraits];
        NSString *l = [e accessibilityLabel] ?: @"";
        NSString *acts = [[[e accessibilityCustomActions] valueForKey:@"name"] componentsJoinedByString:@", "];
        [out addObject:[NSString stringWithFormat:@"%@%@%@%@", t & UIAccessibilityTraitHeader ? @"[H]" : @"", t & UIAccessibilityTraitButton ? @"[B]" : @"", l, acts.length ? [NSString stringWithFormat:@" {%@}", acts] : @""]];
        return;
    }
    NSArray *kids = [e accessibilityElements];
    if (!kids.count) {
        NSInteger n = [e accessibilityElementCount];
        if (n > 0 && n != NSNotFound) { NSMutableArray *k = [NSMutableArray array]; for (NSInteger i = 0; i < n; i++) { id x = [e accessibilityElementAtIndex:i]; if (x) [k addObject:x]; } kids = k; }
    }
    if (!kids.count && [e isKindOfClass:UIView.class]) kids = [e subviews];
    for (id k in kids) a11yLabels(k, out, depth + 1);
}

void UTranscriptDev(NSString *cmd) {
    NSArray *mvs = messageViews();
    if ([cmd isEqual:@"a11y"]) {   // the transcript's visible rows: height, then what VoiceOver reads (local log only)
        UIViewController *chat = devChat(mvs);
        UICollectionView *list = nil;
        NSMutableArray *st = chat.view ? [NSMutableArray arrayWithObject:chat.view] : [NSMutableArray array];
        while (st.count && !list) {
            UIView *v = st.firstObject; [st removeObjectAtIndex:0]; [st addObjectsFromArray:v.subviews];
            if ([v isKindOfClass:UICollectionView.class] && [NSStringFromClass([((UICollectionView *)v).delegate class]) containsString:@"TranscriptCard"]) list = (UICollectionView *)v;
        }
        NSArray *cells = [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return [@(a.frame.origin.y) compare:@(b.frame.origin.y)]; }];
        NSMutableArray *o = [NSMutableArray array];
        for (UICollectionViewCell *c in cells) {
            NSMutableArray *l = [NSMutableArray array];
            a11yLabels(c.contentView, l, 0);
            [o addObject:[NSString stringWithFormat:@"h=%.1f %@", c.frame.size.height, [l componentsJoinedByString:@" | "]]];
        }
        UDevLog([NSString stringWithFormat:@"conv dev: a11y %lu rows\n%@", (unsigned long)cells.count, [o componentsJoinedByString:@"\n"]]);
        return;
    }
    if ([cmd isEqual:@"files"]) {   // file messages: download state and whether the file is on disk
        UIViewController *chat = devChat(mvs);
        NSArray *rows = UTranscriptRows(chat);
        NSMutableArray *o = [NSMutableArray array];
        for (NSUInteger i = 0; i < rows.count; i++) {
            if (![rows[i][@"type"] containsString:@"file"]) continue;
            id d = UTranscriptMVD(chat, [rows[i][@"section"] integerValue], [rows[i][@"item"] integerValue]);
            id st2 = nil, url = nil;
            @try { st2 = [d valueForKey:@"attachmentStateValue"]; url = [d valueForKey:@"attachmentFullContentURL"]; } @catch (id e) {}
            BOOL onDisk = [url isKindOfClass:NSURL.class] && [url isFileURL] && [NSFileManager.defaultManager fileExistsAtPath:[url path]];
            [o addObject:[NSString stringWithFormat:@"%lu state=%@ onDisk=%d", (unsigned long)i, st2, onDisk]];
        }
        UDevLog([NSString stringWithFormat:@"conv dev: files %@", [o componentsJoinedByString:@" "]]);
        return;
    }
    if ([cmd isEqual:@"jump"]) {   // what Viber's jump-to-bottom button does (scrolls Viber's list)
        UIViewController *chat = devChat(mvs);
        SEL s = NSSelectorFromString(@"jumpToLastMessageOrFirstUnreadMessage");
        BOOL ok = [chat respondsToSelector:s];
        if (ok) ((void (*)(id, SEL))objc_msgSend)(chat, s);
        UDevLog([NSString stringWithFormat:@"conv dev: jump %@", ok ? @"done" : @"missing"]);
        return;
    }
    if ([cmd isEqual:@"viberpos"]) {   // the card's placement against Viber's own list
        UDevLog([@"conv dev: " stringByAppendingString:cardDev(devChat(mvs), cmd) ?: @"no card"]);
        return;
    }
    if ([cmd isEqual:@"menufirst"]) {   // asks for the first loaded message's menu (not run), logging Viber's list offset
        UIViewController *chat = devChat(mvs);
        NSDictionary *first = UTranscriptRows(chat).firstObject;
        UICollectionView *cv = viberList(chat);
        CGFloat before = cv.contentOffset.y;
        UIContextMenuConfiguration *m = first ? UTranscriptMenu(chat, [first[@"section"] integerValue], [first[@"item"] integerValue], first[@"uid"]) : nil;
        UDevLog([NSString stringWithFormat:@"conv dev: menufirst %@ viber y %.0f -> %.0f", m ? @"yes" : @"no", before, cv.contentOffset.y]);
        return;
    }
    if ([cmd isEqual:@"closereply"]) {   // My Notes only: closes Viber's reply bar and clears the field
        UIViewController *chat = UDevMyNotesChat();
        if (!chat) { UDevLog(@"conv dev: refused outside My Notes"); return; }
        SEL close = NSSelectorFromString(@"messageInputFieldDidTapOnCloseReplyButton");
        BOOL closed = [chat respondsToSelector:close];
        if (closed) ((void (*)(id, SEL))objc_msgSend)(chat, close);
        SEL set = NSSelectorFromString(@"setMessageTextAndSetCursorToEnd:force:");
        Class field = NSClassFromString(@"VIBMessageInputField");
        BOOL cleared = NO;
        NSMutableArray *st = chat.view ? [NSMutableArray arrayWithObject:chat.view] : [NSMutableArray array];
        while (st.count && !cleared) {
            UIView *v = st.firstObject; [st removeObjectAtIndex:0]; [st addObjectsFromArray:v.subviews];
            if ([v isKindOfClass:field] && [v respondsToSelector:set]) { ((void (*)(id, SEL, id, BOOL))objc_msgSend)(v, set, @"", YES); cleared = YES; }
        }
        [chat.view endEditing:YES];
        UDevLog([NSString stringWithFormat:@"conv dev: closereply bar=%@ field=%@", closed ? @"closed" : @"missing", cleared ? @"cleared" : @"missing"]);
        return;
    }
    if ([cmd hasPrefix:@"card="]) {
        gCardHidden = [cmd isEqual:@"card=off"];
        UIViewController *chat = devChat(mvs);
        [chat.view setNeedsLayout]; [chat.view layoutIfNeeded];
        UDevLog([@"conv dev: " stringByAppendingString:cmd]);
        return;
    }
    if ([cmd hasPrefix:@"scroll="] || [cmd hasPrefix:@"text="] || [@[@"count", @"last", @"dismiss", @"reactions", @"replies", @"links", @"polls"] containsObject:cmd]) {
        UIViewController *chat = devChat(mvs);
        UDevLog([@"conv dev: " stringByAppendingString:cardDev(chat, cmd) ?: @"no card"]);
        return;
    }
    if ([cmd isEqual:@"translate"]) {   // presses the last bot reply's Translate, then says what its consent model is
        UIViewController *chat = devChat(mvs);
        NSArray *rows = UTranscriptRows(chat);
        NSDictionary *r = nil;
        for (NSDictionary *x in rows) if ([x[@"translate"] boolValue]) r = x;
        if (r) UTranscriptFooterTap(chat, [r[@"section"] integerValue], [r[@"item"] integerValue], r[@"uid"], 0);
        Class sb = NSClassFromString(@"ViberChatUI.TranslateSparkleButton");
    NSMutableArray *ch = [NSMutableArray array];
    for (Class c = sb; c; c = class_getSuperclass(c)) [ch addObject:NSStringFromClass(c)];
    UDevLog([NSString stringWithFormat:@"conv dev: sparkle chain %@", [ch componentsJoinedByString:@">"]]);
    UDevLog([NSString stringWithFormat:@"conv dev: translate pressed=%d", r != nil]);
        return;
    }
    if ([cmd isEqual:@"consent"]) {
        UIViewController *chat = devChat(mvs);
        for (NSDictionary *x in UTranscriptRows(chat)) {
            id d = UTranscriptMVD(chat, [x[@"section"] integerValue], [x[@"item"] integerValue]);
            id m = get(d, @"translateConsentInChatFooterViewModel");
            if (!m) continue;
            NSMutableArray *o = [NSMutableArray array];
            for (Class c = [m class]; c && c != NSObject.class; c = class_getSuperclass(c)) {
                unsigned n = 0; objc_property_t *pl = class_copyPropertyList(c, &n);
                for (unsigned i = 0; i < n; i++) [o addObject:[NSString stringWithUTF8String:property_getName(pl[i])]];
                free(pl);
            }
            UDevLog([NSString stringWithFormat:@"conv dev: consent %@ props %@", [m class], [o componentsJoinedByString:@" "]]);
        }
        return;
    }
    if ([cmd isEqual:@"footers"]) {
        for (UIView *mv in mvs) {
            NSMutableArray *st = [NSMutableArray arrayWithObject:mv];
            while (st.count) {
                UIView *v = st.firstObject; [st removeObjectAtIndex:0];
                if ([NSStringFromClass(v.class) containsString:@"CombinedFooter"]) { UDevTree(v, @"footer"); continue; }
                [st addObjectsFromArray:v.subviews];
            }
        }
        return;
    }
    if ([cmd isEqual:@"views"]) {
        NSMutableArray *o = [NSMutableArray array];
        for (UIView *mv in mvs) {
            id d = [mv respondsToSelector:@selector(data)] ? [mv valueForKey:@"data"] : nil;
            UIView *b = [mv respondsToSelector:NSSelectorFromString(@"bubbleContentView")] ? [mv valueForKey:@"bubbleContentView"] : nil;
            NSMutableArray *sub = [NSMutableArray array];
            for (UIView *s in b.subviews) [sub addObject:NSStringFromClass(s.class)];
            [o addObject:[NSString stringWithFormat:@"%@ data=%@ bubble=%@ [%@]", mv.class, [d class], b.class, [sub componentsJoinedByString:@","]]];
        }
        UDevLog([NSString stringWithFormat:@"conv dev: %lu views\n%@", (unsigned long)mvs.count, [o componentsJoinedByString:@"\n"]]);
    } else if ([cmd hasPrefix:@"methods="]) {   // methods of a class whose names contain a filter
        NSArray *p = [[cmd substringFromIndex:8] componentsSeparatedByString:@"~"];
        NSMutableArray *o = [NSMutableArray array];
        for (Class c = NSClassFromString(p[0]); c && c != NSObject.class; c = class_getSuperclass(c)) {
            unsigned n = 0; Method *ml = class_copyMethodList(c, &n);
            for (unsigned i = 0; i < n; i++) { NSString *x = NSStringFromSelector(method_getName(ml[i])); if (p.count < 2 || [x.lowercaseString containsString:p[1]]) [o addObject:x]; }
            free(ml);
        }
        UDevLog([NSString stringWithFormat:@"conv dev: methods %@ %@", p[0], [o componentsJoinedByString:@" "]]);
    } else if ([cmd isEqual:@"list"]) {   // the conversation list and its data source
        UIView *mv = mvs.firstObject; UICollectionView *cv = nil;
        for (UIView *v = mv; v; v = v.superview) if ([v isKindOfClass:UICollectionView.class]) { cv = (UICollectionView *)v; break; }
        NSMutableArray *secs = [NSMutableArray array];
        for (NSInteger s = 0; s < cv.numberOfSections; s++) [secs addObject:@([cv numberOfItemsInSection:s])];
        UICollectionViewCell *c = nil; for (UIView *v = mv; v; v = v.superview) if ([v isKindOfClass:UICollectionViewCell.class]) { c = (UICollectionViewCell *)v; break; }
        UDevLog([NSString stringWithFormat:@"conv dev: list %@ ds=%@ del=%@ layout=%@ sections=%@ cell=%@ inverted=%@", cv.class, [cv.dataSource class], [cv.delegate class], cv.collectionViewLayout.class, secs, c.class, NSStringFromCGAffineTransform(cv.transform)]);
    } else if ([cmd hasPrefix:@"tap="]) {
        // Taps the last message of a type, if the card would forward that tap (its one list,
        // UTranscriptTapPoint). Photos and videos only open Viber's viewer (never a view-once
        // "wink": opening one tells its sender); voice messages, files, locations and links are
        // tapped in My Notes only.
        NSMutableArray *types = [NSMutableArray array];
        for (NSDictionary *r in UTranscriptRows(devChat(mvs))) [types addObject:r[@"type"]];
        UDevLog([NSString stringWithFormat:@"conv dev: types %@", [types componentsJoinedByString:@","]]);
        NSString *want = [cmd substringFromIndex:4];
        if (![@[@"picture", @"video", @"audio", @"file", @"location", @"url"] containsObject:want]) { UDevLog(@"conv dev: tap refused for that type"); return; }
        UIViewController *chat = [@[@"picture", @"video"] containsObject:want] ? devChat(mvs) : UDevMyNotesChat();
        if (!chat) { UDevLog(@"conv dev: tap refused outside My Notes"); return; }
        if ([want isEqual:@"file"]) { UDevLog([@"conv dev: " stringByAppendingString:cardDev(chat, @"openfile") ?: @"no card"]); return; }
        NSDictionary *last = nil;
        for (NSDictionary *r in UTranscriptRows(chat).reverseObjectEnumerator) if ([r[@"type"] containsString:want]) { last = r; break; }
        CGFloat fy = last ? UTranscriptTapPoint(last) : -1;
        if (fy < 0 || [[last[@"type"] lowercaseString] containsString:@"wink"]) { UDevLog([NSString stringWithFormat:@"conv dev: tap %@", last ? @"not forwarded" : @"found no such message"]); return; }
        UTranscriptSelect(chat, [last[@"section"] integerValue], [last[@"item"] integerValue], last[@"uid"], fy);
        cardDev(chat, @"settle");   // puts Viber's list back as a tap on the card does
        UDevLog([NSString stringWithFormat:@"conv dev: tapped %@", last[@"type"]]);
    } else if ([cmd hasPrefix:@"act="] || [cmd hasPrefix:@"type="] || [cmd isEqual:@"send"]) {
        // My Notes only: "act=TITLE" runs an item of the last message's menu, "type=TEXT" types
        // into the message field, "send" taps the send button.
        UIViewController *chat = UDevMyNotesChat();
        if (!chat) { UDevLog(@"conv dev: refused outside My Notes"); return; }
        if ([cmd hasPrefix:@"act="]) {
            NSDictionary *last = UTranscriptRows(chat).lastObject;
            UIContextMenuConfiguration *m = last ? UTranscriptMenu(chat, [last[@"section"] integerValue], [last[@"item"] integerValue], last[@"uid"]) : nil;
            UIMenu *(^prov)(NSArray *) = m ? [m valueForKey:@"actionProvider"] : nil;
            NSMutableArray *all = [NSMutableArray arrayWithArray:(prov ? prov(@[]) : nil).children ?: @[]];
            for (NSUInteger k = 0; k < all.count; k++) if ([all[k] isKindOfClass:UIMenu.class]) [all addObjectsFromArray:((UIMenu *)all[k]).children];
            for (UIMenuElement *e in all) if ([e isKindOfClass:UIAction.class] && [e.title isEqual:[cmd substringFromIndex:4]]) {
                ((void (*)(id, SEL, id, id))objc_msgSend)(e, NSSelectorFromString(@"performWithSender:target:"), nil, nil);
                UDevLog(@"conv dev: acted");
                return;
            }
            UDevLog(@"conv dev: no such action");
            return;
        }
        Class tf = NSClassFromString(@"VIBMessageTextField"), sb = NSClassFromString(@"VIBMessageInputField");
        NSMutableArray *st = chat.view ? [NSMutableArray arrayWithObject:chat.view] : [NSMutableArray array];
        while (st.count) {
            UIView *v = st.firstObject; [st removeObjectAtIndex:0]; [st addObjectsFromArray:v.subviews];
            if ([cmd hasPrefix:@"type="] && [v isKindOfClass:tf] && [v conformsToProtocol:@protocol(UITextInput)]) {
                [v becomeFirstResponder]; [(id<UITextInput>)v insertText:[cmd substringFromIndex:5]]; UDevLog(@"conv dev: typed"); return;
            }
            if ([cmd isEqual:@"send"] && [v isKindOfClass:sb] && [v respondsToSelector:NSSelectorFromString(@"handleNormalSendPressed")]) {
                ((void (*)(id, SEL))objc_msgSend)(v, NSSelectorFromString(@"handleNormalSendPressed")); UDevLog(@"conv dev: sent"); return;
            }
        }
        UDevLog(@"conv dev: field part missing");
    } else if ([cmd isEqual:@"menu"]) {   // the message menu the card offers for its last message (not run)
        UIViewController *chat = devChat(mvs);
        NSDictionary *last = UTranscriptRows(chat).lastObject;
        UIContextMenuConfiguration *m = last ? UTranscriptMenu(chat, [last[@"section"] integerValue], [last[@"item"] integerValue], last[@"uid"]) : nil;
        UIMenu *(^prov)(NSArray *) = m ? [m valueForKey:@"actionProvider"] : nil;
        UIMenu *menu = prov ? prov(@[]) : nil;
        NSMutableArray *t = [NSMutableArray array];
        for (UIMenuElement *e in menu.children) {
            if ([e isKindOfClass:UIMenu.class]) for (UIMenuElement *x in ((UIMenu *)e).children) [t addObject:x.title ?: @"?"];
            else [t addObject:e.title ?: @"?"];
        }
        UDevLog([NSString stringWithFormat:@"conv dev: menu %@ [%@]", m ? @"yes" : @"no", [t componentsJoinedByString:@", "]]);
    } else if ([cmd hasPrefix:@"gestures"]) {   // gestures and interactions on message N's views (default: last)
        NSMutableArray *o = [NSMutableArray array];
        NSInteger gi = [cmd hasPrefix:@"gestures="] ? [cmd substringFromIndex:9].integerValue : (NSInteger)mvs.count - 1;
        if (gi < 0 || gi >= (NSInteger)mvs.count) { UDevLog(@"conv dev: no such message"); return; }
        UIView *mv = mvs[gi];
        UIView *top = mv; while (top && ![top isKindOfClass:UICollectionViewCell.class]) top = top.superview;
        NSMutableArray *st = [NSMutableArray arrayWithObject:top ?: mv];
        while (st.count) { UIView *v = st.lastObject; [st removeLastObject]; [st addObjectsFromArray:v.subviews];
            for (UIGestureRecognizer *g in v.gestureRecognizers) {
                NSMutableArray *acts = [NSMutableArray array];
                for (id t in [g valueForKey:@"_targets"]) {
                    Ivar ti = class_getInstanceVariable([t class], "_target"), ai = class_getInstanceVariable([t class], "_action");
                    id tg = ti ? object_getIvar(t, ti) : nil; SEL a = ai ? *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(ai)) : NULL;
                    [acts addObject:[NSString stringWithFormat:@"%@.%@", [tg class], a ? NSStringFromSelector(a) : @"-"]];
                }
                [o addObject:[NSString stringWithFormat:@"%@ on %@: %@", g.class, v.class, [acts componentsJoinedByString:@","]]];
            }
            for (id<UIInteraction> i in v.interactions) [o addObject:[NSString stringWithFormat:@"interaction %@ on %@", [(id)i class], v.class]];
        }
        UDevLog([NSString stringWithFormat:@"conv dev: gestures\n%@", [o componentsJoinedByString:@"\n"]]);
    } else if ([cmd isEqual:@"sticker"]) {   // the last sticker message's sticker data
        for (UIView *mv in mvs.reverseObjectEnumerator) {
            id d = [mv valueForKey:@"data"];
            id sd = get(d, @"stickerData");
            if (!sd) continue;
            UDevLog([NSString stringWithFormat:@"conv dev: sticker %@ %@ | methods %@", [sd class], props([sd class], nil), [sd description]]);
            break;
        }
    } else if ([cmd isEqual:@"stack"]) {   // where the list, the card and the message field sit
        UIView *mv = mvs.firstObject; UIView *cv = nil;
        for (UIView *v = mv; v; v = v.superview) if ([v isKindOfClass:UICollectionView.class]) { cv = v; break; }
        NSMutableArray *o = [NSMutableArray array];
        for (UIView *v = cv; v; v = v.superview) {
            NSMutableArray *sib = [NSMutableArray array];
            for (UIView *x in v.superview.subviews) [sib addObject:[NSString stringWithFormat:@"%@%@%@%@ %@", x == v ? @"*" : @"", NSStringFromClass(x.class), x.hidden ? @"(h)" : @"", [x.nextResponder isKindOfClass:UIViewController.class] && x.nextResponder != v.superview.nextResponder ? [@"/" stringByAppendingString:NSStringFromClass(x.nextResponder.class)] : @"", NSStringFromCGRect(x.frame)]];
            [o addObject:[NSString stringWithFormat:@"%@ in %@: [%@]", v.class, v.superview.class, [sib componentsJoinedByString:@", "]]];
            if ([v.superview isKindOfClass:UIWindow.class]) break;
        }
        Class f = NSClassFromString(@"ViberInputField.RoundedDesignInputFieldView");
        NSMutableArray *st = [NSMutableArray arrayWithArray:UIApplication.sharedApplication.windows];
        while (st.count) { UIView *v = st.lastObject; [st removeLastObject]; [st addObjectsFromArray:v.subviews];
            if ([v isKindOfClass:f]) { NSMutableArray *c = [NSMutableArray array]; for (UIView *p = v; p; p = p.superview) [c addObject:NSStringFromClass(p.class)]; [o addObject:[@"field: " stringByAppendingString:[c componentsJoinedByString:@" < "]]]; } }
        UDevLog([NSString stringWithFormat:@"conv dev: stack\n%@", [o componentsJoinedByString:@"\n"]]);
    } else if ([cmd hasPrefix:@"props="]) {
        NSArray *p = [[cmd substringFromIndex:6] componentsSeparatedByString:@"~"];
        UDevLog([NSString stringWithFormat:@"conv dev: props %@ super=%@ %@", p[0], class_getSuperclass(NSClassFromString(p[0])), props(NSClassFromString(p[0]), p.count > 1 ? p[1] : nil)]);
    } else if ([cmd hasPrefix:@"proto="]) {   // a protocol's methods
        NSString *want = [cmd substringFromIndex:6];
        Protocol *pr = objc_getProtocol(want.UTF8String);
        NSMutableArray *o = [NSMutableArray array];
        if (!pr) {
            unsigned n = 0; Protocol * __unsafe_unretained *pl = objc_copyProtocolList(&n);
            for (unsigned k = 0; k < n; k++) { NSString *nm = @(protocol_getName(pl[k])); if ([nm containsString:want]) { if (!pr) pr = pl[k]; [o addObject:nm]; } }
            free(pl);
        }
        for (int req = 1; req >= 0; req--) {
            unsigned n = 0; struct objc_method_description *ml = protocol_copyMethodDescriptionList(pr, req, YES, &n);
            for (unsigned k = 0; k < n; k++) [o addObject:NSStringFromSelector(ml[k].name)];
            free(ml);
        }
        UDevLog([NSString stringWithFormat:@"conv dev: proto %@ %@", pr ? @"" : @"(missing)", [o componentsJoinedByString:@" "]]);
    } else if ([cmd isEqual:@"scan"]) {   // which visible messages carry replies, reactions, links or polls
        NSMutableArray *o = [NSMutableArray array];
        for (NSUInteger i = 0; i < mvs.count; i++) {
            id d = [mvs[i] valueForKey:@"data"]; NSMutableArray *f = [NSMutableArray array];
            for (NSString *k in @[@"messageReplyViewData", @"reactionsViewModel", @"urlMessageViewData", @"pollViewData"]) {
                id v = nil; @try { v = [d valueForKey:k]; } @catch (id e) {}
                if (v) [f addObject:[NSString stringWithFormat:@"%@<%@>", k, [v class]]];
            }
            if (f.count) [o addObject:[NSString stringWithFormat:@"%lu:%@", (unsigned long)i, [f componentsJoinedByString:@","]]];
        }
        UDevLog([NSString stringWithFormat:@"conv dev: scan %lu %@", (unsigned long)mvs.count, [o componentsJoinedByString:@" "]]);
    } else if ([cmd hasPrefix:@"data="] || [cmd hasPrefix:@"row="]) {
        // data=N[.keyPath]: visible message view N; row=K[.keyPath]: loaded message K (negative
        // counts from the end), read through Viber's data controller.
        BOOL row = [cmd hasPrefix:@"row="];
        NSString *arg = [cmd substringFromIndex:row ? 4 : 5];
        NSArray *q = [arg componentsSeparatedByString:@"."];
        NSInteger i = [q[0] integerValue];
        id d = nil;
        if (row) {
            UIViewController *chat = devChat(mvs);
            NSArray *rows = UTranscriptRows(chat);
            if (i < 0) i += rows.count;
            if (i < 0 || i >= (NSInteger)rows.count) { UDevLog(@"conv dev: no such message"); return; }
            d = UTranscriptMVD(chat, [rows[i][@"section"] integerValue], [rows[i][@"item"] integerValue]);
        } else {
            if (i < 0 || i >= (NSInteger)mvs.count) { UDevLog(@"conv dev: no such message"); return; }
            d = [mvs[i] valueForKey:@"data"];
        }
        dumpPath(d, q, arg);
    }
}

#pragma mark - reading Viber's messages

NSString *const UTranscriptChangedNotification = @"UTranscriptChanged";

// Viber's list in a chat screen, found once and then kept (weakly) on the screen: hosting
// asks on every layout pass.
static const void *kListKey = &kListKey;

static UICollectionView *viberList(UIViewController *chat) {
    UIView *root = chat.viewIfLoaded;
    if (!root) return nil;
    UICollectionView *(^cached)(void) = objc_getAssociatedObject(chat, kListKey);
    UICollectionView *hit = cached ? cached() : nil;
    if (hit && [hit isDescendantOfView:root]) return hit;
    Class c = NSClassFromString(@"ViberChatUI.ConversationCollectionViewImpl");
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count) {
        UIView *v = stack.firstObject; [stack removeObjectAtIndex:0];
        if ([v isKindOfClass:c]) {
            __weak UICollectionView *w = (UICollectionView *)v;
            objc_setAssociatedObject(chat, kListKey, ^UICollectionView *{ return w; }, OBJC_ASSOCIATION_COPY_NONATOMIC);
            return (UICollectionView *)v;
        }
        [stack addObjectsFromArray:v.subviews];
    }
    return nil;
}

static id dataControllerOf(UIViewController *chat) {
    SEL s = NSSelectorFromString(@"dataController");
    return [chat respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(chat, s) : nil;
}

static id UTranscriptMVD(UIViewController *chat, NSInteger section, NSInteger item) {
    id dc = dataControllerOf(chat);
    SEL mvd = NSSelectorFromString(@"mvdForIndexPath:");
    if (![dc respondsToSelector:mvd]) return nil;
    @try { return ((id (*)(id, SEL, id))objc_msgSend)(dc, mvd, [NSIndexPath indexPathForItem:item inSection:section]); } @catch (id e) { return nil; }
}

static id get(id o, NSString *k) {
    if (!o || ![o respondsToSelector:NSSelectorFromString(k)]) return nil;
    @try { return [o valueForKey:k]; } @catch (id e) { return nil; }
}

static NSString *str(id v) { return [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSAttributedString.class] ? [v string] : nil; }

static NSString *path(id url) { return [url isKindOfClass:NSURL.class] && [url isFileURL] ? [url path] : nil; }

// Viber's reaction types, for reactions that come without their own emoji.
static NSString *reactionEmoji(id x) {
    id e = get(x, @"emoji");
    if ([e isKindOfClass:NSString.class] && [e length] && !isdigit([e characterAtIndex:0])) return e;
    switch ([get(x, @"reaction") integerValue]) {
        case 1: return @"\u2764\uFE0F";      // heart
        case 2: return @"\U0001F602";         // laughing
        case 3: return @"\U0001F62E";         // surprised
        case 4: return @"\U0001F622";         // sad
        case 5: return @"\U0001F621";         // angry
        default: return nil;
    }
}

// Replies, reactions, link previews and polls.
static void addExtras(NSMutableDictionary *r, id d) {
    id rm = [get(d, @"shouldShowReplyHeader") boolValue] ? get(get(d, @"metadata"), @"replyMetadata") : nil;
    if (rm) {
        r[@"replyUID"] = [get(rm, @"uid") description] ?: @"?";
        r[@"replyName"] = str(get(rm, @"name")) ?: @"";
        r[@"replyText"] = str(get(rm, @"text")) ?: str(get(rm, @"backwardCompatibilityText")) ?: @"";
        r[@"replyType"] = get(rm, @"type") ?: @0;
        r[@"replyPreview"] = str(get(rm, @"attachmentPreviewPath")) ?: str(get(rm, @"locationPreviewPath")) ?: @"";
        r[@"replyMember"] = str(get(rm, @"memberID")) ?: @"";
    }
    id rv = get(d, @"reactionsViewModel");
    NSInteger total = [get(rv, @"totalCount") integerValue];
    if (total > 0) {
        NSMutableArray *em = [NSMutableArray array];
        id top = get(rv, @"topReactions");
        if ([top isKindOfClass:NSArray.class]) for (id x in top) { NSString *e = reactionEmoji(x); if (e && ![em containsObject:e]) [em addObject:e]; }
        if (!em.count) [em addObject:@"\u2764\uFE0F"];
        r[@"reactions"] = em;
        r[@"reactionCount"] = @(total);
        r[@"reactionMine"] = @([get(rv, @"hasActiveReaction") boolValue]);
    }
    // Under a bot's reply: Viber's Translate button and its thumbs up / down.
    if ([get(d, @"shouldShowTranslateBubbleButton") boolValue]) r[@"translate"] = @YES;
    if ([str(get(d, @"translatedText")) length]) r[@"translated"] = str(get(d, @"translatedText"));
    if (get(d, @"messageRatingFooterViewModel")) r[@"rating"] = @YES;
    // After Translate is pressed: Viber asks first, with a legal note and a button.
    id cm = get(d, @"translateConsentInChatFooterViewModel");
    if (cm) {
        r[@"consentButton"] = str(get(cm, @"buttonTitle")) ?: @"";
        r[@"consentLegal"] = str(get(cm, @"legalText")) ?: @"";
        r[@"consentLoading"] = @([get(cm, @"isLoading") boolValue]);
    }
    id u = get(d, @"urlMessageViewData");
    if (u && [get(u, @"shouldShowTitle") boolValue]) {
        r[@"linkTitle"] = str(get(u, @"title")) ?: @"";
        r[@"linkDomain"] = str(get(u, @"domainAttributedString")) ?: @"";
        if ([get(u, @"shouldShowThumbnail") boolValue]) r[@"linkThumb"] = path(get(d, @"contentPreviewURL")) ?: @"";
    }
    id pv = get(d, @"pollViewData");
    id opts = get(pv, @"options");
    if ([opts isKindOfClass:NSArray.class] && [opts count]) {
        NSMutableArray *o = [NSMutableArray array];
        for (id x in opts) [o addObject:@{
            @"title": str(get(x, @"title")) ?: @"", @"votes": get(x, @"votesCount") ?: @0,
            @"percent": str(get(x, @"percentageText")) ?: @"", @"progress": get(x, @"relativeProgress") ?: @0,
            @"mine": @([get(x, @"isVotedByMe") boolValue]), @"correct": @([get(x, @"correct") boolValue])}];
        r[@"poll"] = o;
        r[@"pollVotes"] = get(pv, @"votesCount") ?: @0;
        r[@"pollMultiple"] = @([get(pv, @"isMultiple") boolValue]);
        r[@"pollQuiz"] = @([get(pv, @"quiz") boolValue]);
    }
}

// Viber's voice message player, known once it has told a chat about a state change.
static __weak id gPlayer;

// One message as a dictionary of plain values, or nil when d isn't a message.
static NSDictionary *rowFor(id d, NSInteger s, NSInteger i) {
    if (![NSStringFromClass([d class]) isEqual:@"VIBMessageViewData"]) return nil;
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    r[@"section"] = @(s); r[@"item"] = @(i);
    r[@"uid"] = [get(d, @"uid") description] ?: [NSString stringWithFormat:@"%ld.%ld", (long)s, (long)i];
    r[@"out"] = @([get(d, @"isOutgoing") boolValue]);
    NSString *kind = @"normal";
    if ([get(d, @"isSystemMessage") boolValue]) kind = @"system";
    else if ([get(d, @"isCallLogMessage") boolValue]) kind = @"call";
    else if ([get(d, @"isMessageWasDeleted") boolValue]) kind = @"deleted";
    else if ([get(d, @"isUnsupportedMessage") boolValue]) kind = @"unsupported";
    r[@"kind"] = kind;
    r[@"type"] = [get(d, @"normalMessageTypeValue") description] ?: @"";
    r[@"text"] = str(get(d, @"text")) ?: @"";
    r[@"time"] = str(get(d, @"dateText")) ?: @"";
    id date = get(d, @"date");
    if ([date isKindOfClass:NSDate.class]) r[@"date"] = date;
    r[@"state"] = [get(d, @"messageState") description] ?: @"";
    r[@"edited"] = @([get(d, @"isEdited") boolValue]);
    r[@"forwarded"] = @([get(d, @"forwardType") integerValue] != 0);
    r[@"name"] = str(get(d, @"personName")) ?: @"";
    r[@"showName"] = @([get(d, @"shouldShowPersonName") boolValue]);
    r[@"preview"] = path(get(get(d, @"stickerData"), @"imageURL")) ?: path(get(d, @"contentPreviewURL")) ?: path(get(d, @"locationPreviewURL")) ?: @"";
    id px = get(d, @"attachmentImageSizeInPx");
    if ([px isKindOfClass:NSValue.class]) r[@"size"] = px;
    r[@"duration"] = get(d, @"attachmentDuration") ?: @0;
    r[@"file"] = str(get(d, @"attachmentName")) ?: @"";
    r[@"fileSize"] = get(d, @"attachmentFileSize") ?: @0;
    r[@"member"] = str(get(d, @"memberID")) ?: @"";
    // The state of an attachment's download: "dowloading" (Viber's spelling), "complite", ...
    if ([r[@"preview"] length] || [r[@"file"] length]) r[@"attachment"] = [get(d, @"attachmentStateValue") description] ?: @"";
    // A file: where it is once it is all there, and how far its download or upload is.
    if ([r[@"type"] containsString:@"file"]) {
        NSString *content = path(get(d, @"attachmentFullContentURL"));
        BOOL there = [r[@"attachment"] isEqual:@"complite"] || [r[@"attachment"] isEqual:@"complete"] || [r[@"out"] boolValue];
        if (there && content.length && [NSFileManager.defaultManager fileExistsAtPath:content]) r[@"content"] = content;
        double p = MAX([get(d, @"downloadProgress") doubleValue], [get(d, @"uploadProgress") doubleValue]);
        r[@"progress"] = @(isfinite(p) ? MIN(MAX(p, 0), 1) : 0);
    }
    // A voice message being played: how far it is, to the half second.
    id player = gPlayer;
    if ([r[@"type"] containsString:@"audio"] && [get(player, @"playing") boolValue] && [[get(player, @"playingMessageUID") description] isEqual:r[@"uid"]])
        r[@"played"] = @(round([get(player, @"timePlaying") doubleValue] * 2) / 2);
    addExtras(r, d);
    return r;
}

// One dictionary of plain values per message Viber has loaded, oldest first.
NSArray<NSDictionary *> *UTranscriptRows(UIViewController *chat) {
    UICollectionView *cv = viberList(chat);
    id dc = dataControllerOf(chat);
    SEL mvd = NSSelectorFromString(@"mvdForIndexPath:");
    if (!cv || ![dc respondsToSelector:mvd]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    // Counts from Viber's data source: the list's own may lag behind an update.
    id<UICollectionViewDataSource> ds = cv.dataSource;
    NSInteger sections = [ds respondsToSelector:@selector(numberOfSectionsInCollectionView:)] ? [ds numberOfSectionsInCollectionView:cv] : 1;
    for (NSInteger s = 0; s < sections; s++) {
        for (NSInteger i = 0, n = [ds collectionView:cv numberOfItemsInSection:s]; i < n; i++) {
            NSIndexPath *ip = [NSIndexPath indexPathForItem:i inSection:s];
            id d = nil;
            @try { d = ((id (*)(id, SEL, id))objc_msgSend)(dc, mvd, ip); } @catch (id e) {}
            NSDictionary *r = rowFor(d, s, i);
            if (r) [out addObject:r];
        }
    }
    return out;
}

static UICollectionViewCell *viberCell(UIViewController *chat, NSInteger section, NSInteger item) {
    UICollectionView *cv = viberList(chat);
    NSIndexPath *ip = [NSIndexPath indexPathForItem:item inSection:section];
    if (!cv || section >= cv.numberOfSections || item >= [cv numberOfItemsInSection:section]) return nil;
    UICollectionViewCell *c = [cv cellForItemAtIndexPath:ip];
    if (!c) {
        [cv scrollToItemAtIndexPath:ip atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
        [cv layoutIfNeeded];
        c = [cv cellForItemAtIndexPath:ip];
    }
    return c;
}

// The VIBMessageView inside one of Viber's cells.
static UIView *messageViewIn(UIView *cell) {
    Class mvc = NSClassFromString(@"VIBMessageView");
    NSMutableArray *st = cell ? [NSMutableArray arrayWithObject:cell] : [NSMutableArray array];
    while (st.count) { UIView *v = st.firstObject; [st removeObjectAtIndex:0]; if ([v isKindOfClass:mvc]) return v; [st addObjectsFromArray:v.subviews]; }
    return nil;
}

static UIView *bubbleOf(UIView *mv) {
    UIView *b = [mv respondsToSelector:NSSelectorFromString(@"bubbleContentView")] ? [mv valueForKey:@"bubbleContentView"] : nil;
    return b.superview ? b : mv;
}

// Where the message with this uid is in Viber's list now: the stored path while it still
// holds that message, else wherever it moved; nil when it is gone. The transcript may
// repeat a uid with "+" appended.
static NSIndexPath *pathOf(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid) {
    while ([uid hasSuffix:@"+"]) uid = [uid substringToIndex:uid.length - 1];
    if (!uid.length) return nil;
    if ([[get(UTranscriptMVD(chat, section, item), @"uid") description] isEqual:uid]) return [NSIndexPath indexPathForItem:item inSection:section];
    for (NSDictionary *r in UTranscriptRows(chat))
        if ([r[@"uid"] isEqual:uid]) return [NSIndexPath indexPathForItem:[r[@"item"] integerValue] inSection:[r[@"section"] integerValue]];
    return nil;
}

// The message view of the message with this uid, checked again after Viber's list
// scrolled to it (which can load messages and move it). nil when it can't be sure.
static UIView *messageViewFor(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid, NSIndexPath **found) {
    NSIndexPath *ip = pathOf(chat, section, item, uid);
    if (!ip) return nil;
    UICollectionViewCell *cell = viberCell(chat, ip.section, ip.item);
    NSIndexPath *again = pathOf(chat, ip.section, ip.item, uid);
    if (!again) return nil;
    if (![again isEqual:ip]) { ip = again; cell = viberCell(chat, ip.section, ip.item); }
    UIView *mv = messageViewIn(cell);
    id data = [mv respondsToSelector:@selector(data)] ? [mv valueForKey:@"data"] : nil;
    NSString *bare = uid;
    while ([bare hasSuffix:@"+"]) bare = [bare substringToIndex:bare.length - 1];
    if (!mv || ![[get(data, @"uid") description] isEqual:bare]) return nil;
    if (found) *found = ip;
    return mv;
}

// A tap on a message: Viber's message view handles taps itself (opening media, files,
// locations, links) at a point inside its bubble, fy from its top (0) to its bottom (1).
// Only taps on the transcript's one list (UTranscriptTapPoint) reach Viber, checked again
// here on the message as it is now.
void UTranscriptSelect(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid, CGFloat fy) {
    NSIndexPath *ip = nil;
    UIView *mv = messageViewFor(chat, section, item, uid, &ip);
    SEL tap = NSSelectorFromString(@"handleTapAtPoint:");
    if (![mv respondsToSelector:tap] || !ip) return;
    NSDictionary *now = rowFor(UTranscriptMVD(chat, ip.section, ip.item), ip.section, ip.item);
    if (!now || UTranscriptTapPoint(now) < 0) { ULOG(@"transcript: tap kept in the transcript"); return; }
    UIView *b = bubbleOf(mv);
    // A file bubble opens or downloads from its icon at the leading side.
    BOOL file = [[get([mv valueForKey:@"data"], @"normalMessageTypeValue") description] containsString:@"file"];
    CGFloat x = file ? CGRectGetMinX(b.bounds) + 30 : CGRectGetMidX(b.bounds);
    CGPoint p = [b convertPoint:CGPointMake(x, CGRectGetMinY(b.bounds) + fy * CGRectGetHeight(b.bounds)) toView:mv];
    // A voice message plays and pauses from its button; elsewhere a tap seeks.
    Ivar play = class_getInstanceVariable(mv.class, "playPauseButton");
    id button = play ? object_getIvar(mv, play) : nil;
    if ([button isKindOfClass:UIView.class]) p = [button convertPoint:CGPointMake(CGRectGetMidX([button bounds]), CGRectGetMidY([button bounds])) toView:mv];
    @try { ((void (*)(id, SEL, CGPoint))objc_msgSend)(mv, tap, p); } @catch (id e) {}
}

// Presses a control under a bot's reply in Viber's own message view: 0 Translate, 1 thumbs
// up, 2 thumbs down.
void UTranscriptFooterTap(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid, NSInteger which) {
    NSIndexPath *ip = nil;
    UIView *mv = messageViewFor(chat, section, item, uid, &ip);
    NSString *holder = which == 0 ? @"TranslateBubbleAccessoryView" : which == 3 ? @"CombinedFooterView" : @"MessageRatingFooterView";
    NSMutableArray *st = mv ? [NSMutableArray arrayWithObject:mv] : [NSMutableArray array], *controls = [NSMutableArray array];
    BOOL inside = NO;
    while (st.count) {
        UIView *v = st.firstObject; [st removeObjectAtIndex:0];
        if (!inside && [NSStringFromClass(v.class) containsString:holder]) { inside = YES; [st setArray:v.subviews]; continue; }
        if (which == 3 && [NSStringFromClass(v.class) containsString:@"RatingFooter"]) continue;
        if (inside && [v isKindOfClass:UIControl.class]) [controls addObject:v];
        [st addObjectsFromArray:v.subviews];
    }
    [controls sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:nil].x) compare:@([b convertPoint:CGPointZero toView:nil].x)];
    }];
    NSUInteger k = which == 2 ? 1 : 0;
    if (which == 3 && mv) {   // the consent's button is SwiftUI: find it in the accessibility tree and activate it
        NSString *title = str(get([mv valueForKey:@"data"], @"translateConsentInChatFooterViewModel") ? get(get([mv valueForKey:@"data"], @"translateConsentInChatFooterViewModel"), @"buttonTitle") : nil);
        __block BOOL done = NO;
        __block void (^walk)(id, int);
        walk = ^(id o, int depth) {
            if (done || !o || depth > 12) return;
            if ([o respondsToSelector:@selector(accessibilityLabel)] && title.length && [[o accessibilityLabel] isEqual:title] && [o accessibilityActivate]) { done = YES; return; }
            NSArray *kids = nil;
            if ([o isKindOfClass:UIView.class] && [(UIView *)o accessibilityElementCount] != NSNotFound) {
                NSMutableArray *a = [NSMutableArray array];
                for (NSInteger i = 0, n = [o accessibilityElementCount]; i < n; i++) { id e = [o accessibilityElementAtIndex:i]; if (e) [a addObject:e]; }
                kids = a;
            }
            if (!kids.count && [o respondsToSelector:@selector(accessibilityElements)]) kids = [o accessibilityElements];
            for (id e in kids) walk(e, depth + 1);
            if (!done && [o isKindOfClass:UIView.class]) for (UIView *v in [o subviews]) walk(v, depth + 1);
        };
        walk(mv, 0);
        walk = nil;
        if (!done) ULOG(@"transcript: consent button not found");
        return;
    }
    if (which == 3 && inside && controls.count) {   // the consent's button: the first control in the footer
        [(UIControl *)controls[0] sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    if (inside && k < controls.count) {
        UIControl *c = controls[k];
        // Viber's Translate button answers to an accessibility activation; the thumbs are plain buttons.
        // The message view's own tap handler gets Translate presses, as a touch on the button.
        SEL tap = NSSelectorFromString(@"handleTapAtPoint:");
        if (which == 0 && [mv respondsToSelector:tap]) {
            CGPoint p = [c convertPoint:CGPointMake(CGRectGetMidX(c.bounds), CGRectGetMidY(c.bounds)) toView:mv];
            @try { ((void (*)(id, SEL, CGPoint))objc_msgSend)(mv, tap, p); } @catch (id e) {}
            return;
        }
        [c sendActionsForControlEvents:UIControlEventTouchUpInside];
    }
    else ULOG(@"transcript: no footer control");
}

// Viber's message menu: the context menu its list offers for the message's cell, asked
// for at the middle of the message's bubble.
UIContextMenuConfiguration *UTranscriptMenu(UIViewController *chat, NSInteger section, NSInteger item, NSString *uid) {
    UICollectionView *cv = viberList(chat);
    NSIndexPath *ip = nil;
    UIView *mv = messageViewFor(chat, section, item, uid, &ip);
    if (!mv || !ip) return nil;
    UIView *target = bubbleOf(mv);
    CGPoint p = [target convertPoint:CGPointMake(CGRectGetMidX(target.bounds), CGRectGetMidY(target.bounds)) toView:cv];
    id<UICollectionViewDelegate> d = cv.delegate;
    @try {
        if ([d respondsToSelector:@selector(collectionView:contextMenuConfigurationForItemsAtIndexPaths:point:)])
            return [d collectionView:cv contextMenuConfigurationForItemsAtIndexPaths:@[ip] point:p];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        if ([d respondsToSelector:@selector(collectionView:contextMenuConfigurationForItemAtIndexPath:point:)])
            return [d collectionView:cv contextMenuConfigurationForItemAtIndexPath:ip point:p];
#pragma clang diagnostic pop
    } @catch (id e) {}
    return nil;
}

// Keeps Viber's own list at its end while the card is there, so Viber marks messages
// seen and hides its jump-to-bottom button as it would.
void UTranscriptViberToEnd(UIViewController *chat) {
    UICollectionView *cv = viberList(chat);
    if (!cv || cv.isTracking || cv.contentSize.height <= 0) return;
    CGFloat y = MAX(cv.contentSize.height + cv.adjustedContentInset.bottom - cv.bounds.size.height, -cv.adjustedContentInset.top);
    if (fabs(cv.contentOffset.y - y) < 1) return;
    [cv setContentOffset:CGPointMake(cv.contentOffset.x, y) animated:NO];   // tells its delegate itself
}

// Where Viber's own list stands: the top visible message (section, item, uid) and how far
// its top is below the list's top inset, and whether the list is at its end. Viber opens a
// chat at the first unread message; the transcript opens at the same place.
NSDictionary *UTranscriptViberPosition(UIViewController *chat) {
    UICollectionView *cv = viberList(chat);
    if (!cv || cv.contentSize.height <= 0) return nil;
    [cv layoutIfNeeded];
    CGFloat end = MAX(cv.contentSize.height + cv.adjustedContentInset.bottom - cv.bounds.size.height, -cv.adjustedContentInset.top);
    BOOL atEnd = cv.contentOffset.y >= end - 40;
    CGFloat top = cv.contentOffset.y + cv.adjustedContentInset.top;
    NSIndexPath *best = nil; CGFloat bestY = CGFLOAT_MAX;
    for (NSIndexPath *ip in cv.indexPathsForVisibleItems) {
        UICollectionViewLayoutAttributes *a = [cv layoutAttributesForItemAtIndexPath:ip];
        if (!a || a.frame.size.height < 1 || CGRectGetMaxY(a.frame) <= top) continue;
        if (a.frame.origin.y < bestY) { bestY = a.frame.origin.y; best = ip; }
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject:@(atEnd) forKey:@"atEnd"];
    if (best) {
        d[@"section"] = @(best.section); d[@"item"] = @(best.item); d[@"dy"] = @(bestY - top);
        id dc = dataControllerOf(chat);
        SEL s = NSSelectorFromString(@"mvdForIndexPath:");
        id mvd = nil;
        @try { if ([dc respondsToSelector:s]) mvd = ((id (*)(id, SEL, id))objc_msgSend)(dc, s, best); } @catch (id e) {}
        id uid = nil;
        @try { if ([mvd respondsToSelector:NSSelectorFromString(@"uid")]) uid = [[mvd valueForKey:@"uid"] description]; } @catch (id e) {}
        if (uid) d[@"uid"] = uid;   // as UTranscriptRows reports it
    }
    return d;
}

// Viber's list itself, for the transcript to follow when Viber scrolls it (its
// jump-to-bottom button).
UIScrollView *UTranscriptViberList(UIViewController *chat) { return viberList(chat); }

// The context menu shown for a message is Viber's own configuration: tell Viber's list
// delegate when it appears and goes, as its list would (it tracks a shown menu).
void UTranscriptMenuEvent(UIViewController *chat, UIContextMenuConfiguration *config, id animator, BOOL shown) {
    UICollectionView *cv = viberList(chat);
    id<UICollectionViewDelegate> d = cv.delegate;
    if (!cv || !config) return;
    @try {
        if (shown && [d respondsToSelector:@selector(collectionView:willDisplayContextMenuWithConfiguration:animator:)])
            [d collectionView:cv willDisplayContextMenuWithConfiguration:config animator:animator];
        if (!shown && [d respondsToSelector:@selector(collectionView:willEndContextMenuInteractionWithConfiguration:animator:)])
            [d collectionView:cv willEndContextMenuInteractionWithConfiguration:config animator:animator];
    } @catch (id e) {}
}

// Viber fetches older messages as its own list nears the top.
void UTranscriptLoadOlder(UIViewController *chat) {
    // Viber's own fetch of earlier messages, as its list asks for them.
    id dc = dataControllerOf(chat);
    SEL load = NSSelectorFromString(@"loadEarlierMessagesCountIfPossible:");
    Method lm = dc ? class_getInstanceMethod([dc class], load) : NULL;
    char *t = lm ? method_copyArgumentType(lm, 2) : NULL;
    if (t) {
        // An object (not a block, "@?") or an integer count.
        BOOL object = t[0] == '@' && t[1] != '?', integer = t[0] && strchr("qQiIlL", t[0]) != NULL;
        free(t);
        @try {
            if (object) { ((void (*)(id, SEL, id))objc_msgSend)(dc, load, @50); return; }
            if (integer) { ((void (*)(id, SEL, NSInteger))objc_msgSend)(dc, load, 50); return; }
        } @catch (id e) {}
    }
    UICollectionView *cv = viberList(chat);
    if (!cv) return;
    CGFloat top = -cv.adjustedContentInset.top;
    if (cv.contentOffset.y <= top + 1) return;
    [cv setContentOffset:CGPointMake(0, top) animated:NO];   // tells its delegate itself
    [cv layoutIfNeeded];
}

#pragma mark - hosting

UIViewController *UTranscriptCard(UIViewController *chat);   // TranscriptUI.swift
static const void *kCardKey = &kCardKey;

// Native Conversation turned off while a chat is open: take the card away completely and
// give Viber's list back its place.
static void removeCard(UIViewController *chat, UICollectionView *cv) {
    UIViewController *card = objc_getAssociatedObject(chat, kCardKey);
    if (!card) return;
    [card willMoveToParentViewController:nil];
    [card.view removeFromSuperview];
    [card removeFromParentViewController];
    objc_setAssociatedObject(chat, kCardKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (cv) {
        [chat setContentScrollView:cv forEdge:NSDirectionalRectEdgeTop | NSDirectionalRectEdgeBottom];
        cv.accessibilityElementsHidden = NO;
    }
    ULOG(@"transcript: off");
}

static void syncCard(UIViewController *chat) {
    if (!UPref(@"theme.transcript")) { if (objc_getAssociatedObject(chat, kCardKey)) removeCard(chat, viberList(chat)); return; }
    UICollectionView *cv = viberList(chat);
    if (!cv) return;
    UIViewController *card = objc_getAssociatedObject(chat, kCardKey);
    if (!card) {
        card = UTranscriptCard(chat);
        if (!card) return;
        objc_setAssociatedObject(chat, kCardKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [chat addChildViewController:card];
        [cv.superview insertSubview:card.view aboveSubview:cv];
        [card didMoveToParentViewController:chat];
        ULOG(@"transcript: on");
    }
    // Right above Viber's list, under the message field and the other floating parts.
    NSArray *sib = cv.superview.subviews;
    NSUInteger ci = [sib indexOfObject:cv];
    if (card.view.superview != cv.superview || ci == NSNotFound || ci + 1 >= sib.count || sib[ci + 1] != card.view)
        [cv.superview insertSubview:card.view aboveSubview:cv];
    if (!CGRectEqualToRect(card.view.frame, cv.frame)) card.view.frame = cv.frame;
    // A chat without messages keeps Viber's own empty-chat banner.
    SEL empty = NSSelectorFromString(@"unslopIsEmpty");
    BOOL none = [card respondsToSelector:empty] && ((BOOL (*)(id, SEL))objc_msgSend)(card, empty);
    card.view.hidden = gCardHidden || none;
    // Viber's list stays underneath; VoiceOver would otherwise read every message twice
    // (and Viber's hidden intro cards), so it hears only the transcript while it shows.
    if (cv.accessibilityElementsHidden != !card.view.hidden) cv.accessibilityElementsHidden = !card.view.hidden;
    ((void (*)(id, SEL, id))objc_msgSend)(card, NSSelectorFromString(@"unslopSyncWithInsets:"), [NSValue valueWithUIEdgeInsets:cv.adjustedContentInset]);
}

static NSString *cardDev(UIViewController *chat, NSString *cmd) {
    UIViewController *card = chat ? objc_getAssociatedObject(chat, kCardKey) : nil;
    SEL s = NSSelectorFromString(@"unslopDev:");
    if (![card respondsToSelector:s]) return nil;
    return ((NSString *(*)(id, SEL, NSString *))objc_msgSend)(card, s, cmd);
}

static void postFor(UIView *list) {
    UIResponder *r = list;
    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    if (r) [NSNotificationCenter.defaultCenter postNotificationName:UTranscriptChangedNotification object:r];
}

static void afterLayout(Class c) {
    SEL s = @selector(viewDidLayoutSubviews);
    Method m = class_getInstanceMethod(c, s);
    IMP o = method_getImplementation(m);
    IMP imp = imp_implementationWithBlock(^(UIViewController *vc) { ((void (*)(id, SEL))o)(vc, s); syncCard(vc); });
    if (!class_addMethod(c, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
}

// Viber's list changes (new, changed, removed or fetched messages) go through these.
static void watchList(Class list) {
    for (NSString *name in @[@"reloadData", @"reloadItemsAtIndexPaths:", @"reconfigureItemsAtIndexPaths:", @"performBatchUpdates:completion:",
                             @"insertItemsAtIndexPaths:", @"deleteItemsAtIndexPaths:", @"moveItemAtIndexPath:toIndexPath:",
                             @"insertSections:", @"deleteSections:", @"reloadSections:"]) {   // object arguments only
        SEL s = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(list, s);
        if (!m) continue;
        IMP o = method_getImplementation(m);
        NSUInteger args = [name componentsSeparatedByString:@":"].count - 1;
        IMP imp = args == 0 ? imp_implementationWithBlock(^(UICollectionView *cv) { ((void (*)(id, SEL))o)(cv, s); postFor(cv); })
                : args == 1 ? imp_implementationWithBlock(^(UICollectionView *cv, id a) { ((void (*)(id, SEL, id))o)(cv, s, a); postFor(cv); })
                : imp_implementationWithBlock(^(UICollectionView *cv, id a, id b) { ((void (*)(id, SEL, id, id))o)(cv, s, a, b); postFor(cv); });
        if (!class_addMethod(list, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    }
}

// Viber moves its list's insets for the keyboard and the reply and edit bars: follow.
static void watchInsets(Class list) {
    for (NSString *name in @[@"adjustedContentInsetDidChange", @"layoutSubviews"]) {
        SEL s = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(list, s);
        if (!m) continue;
        IMP o = method_getImplementation(m);
        IMP imp = imp_implementationWithBlock(^(UICollectionView *cv) {
            ((void (*)(id, SEL))o)(cv, s);
            static BOOL busy;
            if (busy) return;
            busy = YES;
            Class chatClass = NSClassFromString(@"VIBConversationDetailVC");
            for (UIResponder *r = cv.nextResponder; r; r = r.nextResponder) if ([r isKindOfClass:chatClass]) { syncCard((UIViewController *)r); break; }
            busy = NO;
        });
        if (!class_addMethod(list, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
    }
}

// Viber's jump-to-bottom button scrolls Viber's own (hidden) list to the first unread or
// the last message: the transcript follows it there.
static void watchJump(Class chatClass) {
    int n = 0;
    for (NSString *name in @[@"jumpToLastMessageOrFirstUnreadMessage", @"quickScrollToBottom"]) {
        SEL s = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(chatClass, s);
        if (!m || method_getNumberOfArguments(m) != 2) continue;   // no arguments
        char *ret = method_copyReturnType(m);
        BOOL isVoid = ret && ret[0] == 'v';
        free(ret);
        if (!isVoid) continue;
        IMP o = method_getImplementation(m);
        IMP imp = imp_implementationWithBlock(^(UIViewController *chat) {
            ((void (*)(id, SEL))o)(chat, s);
            for (NSNumber *delay in @[@0.45, @1.0]) {
                __weak UIViewController *w = chat;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    UIViewController *card = w ? objc_getAssociatedObject(w, kCardKey) : nil;
                    SEL f = NSSelectorFromString(@"unslopFollowViber");
                    if ([card respondsToSelector:f]) ((void (*)(id, SEL))objc_msgSend)(card, f);
                });
            }
        });
        if (!class_addMethod(chatClass, s, imp, method_getTypeEncoding(m))) method_setImplementation(m, imp);
        n++;
    }
    ULOG(@"transcript: jump button followed (%d of 2)", n);
}

// Viber's player tells the open chat when a voice message starts, pauses or ends.
static void watchPlayer(Class chatClass) {
    SEL s = NSSelectorFromString(@"PTTPlayer:didChangeState:forMessageWithUID:");
    Method m = class_getInstanceMethod(chatClass, s);
    if (!m) { ULOG(@"transcript: voice player callback missing"); return; }
    void (*o)(id, SEL, id, NSInteger, id) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UIViewController *chat, id player, NSInteger state, id uid) {
        o(chat, s, player, state, uid);
        gPlayer = player;
        ULOG(@"transcript: voice player state %ld playing=%d", (long)state, [get(player, @"playing") boolValue]);
        [NSNotificationCenter.defaultCenter postNotificationName:UTranscriptChangedNotification object:chat];
    }));
}

void UInstallTranscript(void) {
    if (!UPref(@"theme.transcript")) return;
    Class c = NSClassFromString(@"VIBConversationDetailVC");
    Class list = NSClassFromString(@"ViberChatUI.ConversationCollectionViewImpl");
    if (!c || !list) { ULOG(@"transcript: Viber classes missing"); return; }
    afterLayout(c);
    watchList(list);
    watchInsets(list);
    watchJump(c);
    watchPlayer(c);
    ULOG(@"transcript: hooked");
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Native Look, part two: SF fonts and SF Symbols in place of Viber's own fonts and icons.
//
// Fonts: any font Viber asks for by name becomes the system font (SF Pro) at the same size
// and weight; monospaced fonts become SF Mono. Emoji and icon fonts are left alone.
//
// Icons: Viber's icons come from its asset catalog by name. Known names are drawn as the
// matching SF Symbol, in the original icon's size and color, so Viber's layout and its own
// light and dark colors stay as they were. Names with no match are left as they are.
#import "Unslop.h"
#import <objc/runtime.h>
#import <dlfcn.h>

#pragma mark - fonts

static UIFontWeight weightOf(NSString *l) {
    if ([l containsString:@"ultralight"] || [l containsString:@"extralight"]) return UIFontWeightUltraLight;
    if ([l containsString:@"thin"]) return UIFontWeightThin;
    if ([l containsString:@"light"]) return UIFontWeightLight;
    if ([l containsString:@"semibold"] || [l containsString:@"demibold"]) return UIFontWeightSemibold;
    if ([l containsString:@"extrabold"] || [l containsString:@"heavy"]) return UIFontWeightHeavy;
    if ([l containsString:@"black"]) return UIFontWeightBlack;
    if ([l containsString:@"bold"]) return UIFontWeightBold;
    if ([l containsString:@"medium"]) return UIFontWeightMedium;
    return UIFontWeightRegular;
}

static UIFont *systemFontFor(NSString *name, CGFloat size) {
    if (!name.length || [name hasPrefix:@"."]) return nil;                 // already a system font
    NSString *l = name.lowercaseString;
    if ([l hasPrefix:@"sfpro"] || [l hasPrefix:@"sfui"] || [l hasPrefix:@"sfcompact"] ||
        [l hasPrefix:@"sfmono"] || [l containsString:@"emoji"] || [l containsString:@"fontawesome"] ||
        [l containsString:@"symbol"]) return nil;
    if (size <= 0) size = UIFont.systemFontSize;
    UIFontWeight w = weightOf(l);
    if ([l containsString:@"mono"] || [l containsString:@"menlo"] || [l containsString:@"courier"])
        return [UIFont monospacedSystemFontOfSize:size weight:w];
    UIFont *f = [UIFont systemFontOfSize:size weight:w];
    if ([l containsString:@"italic"] || [l containsString:@"oblique"]) {
        UIFontDescriptor *d = [f.fontDescriptor fontDescriptorWithSymbolicTraits:
                               f.fontDescriptor.symbolicTraits | UIFontDescriptorTraitItalic];
        if (d) f = UScaledFont([UIFont fontWithDescriptor:d size:size]);
    }
    return f;
}

#pragma mark - Dynamic Type

// Viber sets every font at a fixed size. Each size is matched to the nearest system text
// style at the default text size, and scaled the way that style scales, so text follows
// the Text Size setting like Apple's apps. The size category is cached on the main thread,
// since fonts are also made on background threads.
static UITraitCollection *gSizeTraits;

static UIFontTextStyle styleFor(CGFloat size) {
    if (size >= 31) return UIFontTextStyleLargeTitle;
    if (size >= 25) return UIFontTextStyleTitle1;
    if (size >= 21) return UIFontTextStyleTitle2;
    if (size >= 18.5) return UIFontTextStyleTitle3;
    if (size >= 16.5) return UIFontTextStyleBody;
    if (size >= 15.5) return UIFontTextStyleCallout;
    if (size >= 14) return UIFontTextStyleSubheadline;
    if (size >= 12.5) return UIFontTextStyleFootnote;
    if (size >= 11.5) return UIFontTextStyleCaption1;
    return UIFontTextStyleCaption2;
}

static const void *kUnscaledKey = &kUnscaledKey;

UIFont *UScaledFont(UIFont *f) {
    UITraitCollection *t = gSizeTraits;
    if (!f || !t || objc_getAssociatedObject(f, kUnscaledKey)) return f;
    UIFont *out = f;
    @try {
        out = [[UIFontMetrics metricsForTextStyle:styleFor(f.pointSize)] scaledFontForFont:f compatibleWithTraitCollection:t];
    } @catch (NSException *e) {
        return f;   // a font UIKit had already scaled
    }
    if (out != f) objc_setAssociatedObject(out, kUnscaledKey, f, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return out;
}

// Viber scales some fonts with UIFontMetrics itself, and UIKit throws when a scaled font is
// scaled again: Viber's own scaling gets the font as Viber made it.
static void hookFontMetrics(void) {
    SEL s = @selector(scaledFontForFont:maximumPointSize:compatibleWithTraitCollection:);
    Method m = class_getInstanceMethod(UIFontMetrics.class, s);
    if (!m) return;
    UIFont *(*orig)(id, SEL, UIFont *, CGFloat, UITraitCollection *) = (void *)method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^UIFont *(id me, UIFont *f, CGFloat max, UITraitCollection *t) {
        UIFont *raw = f ? objc_getAssociatedObject(f, kUnscaledKey) : nil;
        @try {
            return orig(me, s, raw ?: f, max, t);
        } @catch (NSException *e) {
            return f;
        }
    }));
    // The shorter forms may not go through the full one.
    SEL s1 = @selector(scaledFontForFont:);
    Method m1 = class_getInstanceMethod(UIFontMetrics.class, s1);
    UIFont *(*o1)(id, SEL, UIFont *) = (void *)method_getImplementation(m1);
    method_setImplementation(m1, imp_implementationWithBlock(^UIFont *(id me, UIFont *f) {
        UIFont *raw = f ? objc_getAssociatedObject(f, kUnscaledKey) : nil;
        @try { return o1(me, s1, raw ?: f); } @catch (NSException *e) { return f; }
    }));
    SEL s2 = @selector(scaledFontForFont:maximumPointSize:);
    Method m2 = class_getInstanceMethod(UIFontMetrics.class, s2);
    UIFont *(*o2)(id, SEL, UIFont *, CGFloat) = (void *)method_getImplementation(m2);
    method_setImplementation(m2, imp_implementationWithBlock(^UIFont *(id me, UIFont *f, CGFloat max) {
        UIFont *raw = f ? objc_getAssociatedObject(f, kUnscaledKey) : nil;
        @try { return o2(me, s2, raw ?: f, max); } @catch (NSException *e) { return f; }
    }));
    SEL s3 = @selector(scaledFontForFont:compatibleWithTraitCollection:);
    Method m3 = class_getInstanceMethod(UIFontMetrics.class, s3);
    UIFont *(*o3)(id, SEL, UIFont *, UITraitCollection *) = (void *)method_getImplementation(m3);
    method_setImplementation(m3, imp_implementationWithBlock(^UIFont *(id me, UIFont *f, UITraitCollection *t) {
        UIFont *raw = f ? objc_getAssociatedObject(f, kUnscaledKey) : nil;
        @try { return o3(me, s3, raw ?: f, t); } @catch (NSException *e) { return f; }
    }));
}

static void trackSizeCategory(void) {
    void (^update)(void) = ^{
        gSizeTraits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIApplication.sharedApplication.preferredContentSizeCategory];
    };
    if (NSThread.isMainThread) update(); else dispatch_sync(dispatch_get_main_queue(), update);
    [NSNotificationCenter.defaultCenter addObserverForName:UIContentSizeCategoryDidChangeNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { update(); }];
}

// Called from code inside the app bundle (Viber's frameworks and Unslop), not from the
// system's own frameworks, which size their fonts themselves.
static BOOL fromApp(void *ret) {
    static const char *marker;   // "/Viber.app/": bundle paths can start with /var or /private/var
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *m = [NSString stringWithFormat:@"/%@/", NSBundle.mainBundle.bundlePath.lastPathComponent];
        marker = strdup(m.fileSystemRepresentation);
    });
    Dl_info info;
    return dladdr(ret, &info) && info.dli_fname && strstr(info.dli_fname, marker);
}

static void hookSystemFonts(void) {
    Class meta = object_getClass(UIFont.class);
    SEL sw = @selector(systemFontOfSize:weight:);
    Method mw = class_getInstanceMethod(meta, sw);
    UIFont *(*ow)(id, SEL, CGFloat, UIFontWeight) = (void *)method_getImplementation(mw);
    method_setImplementation(mw, imp_implementationWithBlock(^UIFont *(id cls, CGFloat size, UIFontWeight w) {
        UIFont *f = ow(cls, sw, size, w);
        return fromApp(__builtin_return_address(0)) ? UScaledFont(f) : f;
    }));
    for (NSString *name in @[@"systemFontOfSize:", @"boldSystemFontOfSize:", @"italicSystemFontOfSize:"]) {
        SEL s = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(meta, s);
        if (!m) continue;
        UIFont *(*o)(id, SEL, CGFloat) = (void *)method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^UIFont *(id cls, CGFloat size) {
            UIFont *f = o(cls, s, size);
            return fromApp(__builtin_return_address(0)) ? UScaledFont(f) : f;
        }));
    }
    SEL sm = @selector(monospacedSystemFontOfSize:weight:);
    Method mm = class_getInstanceMethod(meta, sm);
    UIFont *(*om)(id, SEL, CGFloat, UIFontWeight) = (void *)method_getImplementation(mm);
    method_setImplementation(mm, imp_implementationWithBlock(^UIFont *(id cls, CGFloat size, UIFontWeight w) {
        UIFont *f = om(cls, sm, size, w);
        return fromApp(__builtin_return_address(0)) ? UScaledFont(f) : f;
    }));
}

static void hookFonts(void) {
    Class meta = object_getClass(UIFont.class);
    SEL s = @selector(fontWithName:size:);
    Method m = class_getInstanceMethod(meta, s);
    if (!m) return;
    UIFont *(*orig)(id, SEL, NSString *, CGFloat) = (void *)method_getImplementation(m);
    BOOL log = [NSUserDefaults.standardUserDefaults boolForKey:@"unslop.iconlog"];
    static NSMutableSet *seen;
    seen = [NSMutableSet set];
    method_setImplementation(m, imp_implementationWithBlock(^UIFont *(id cls, NSString *name, CGFloat size) {
        UIFont *f = systemFontFor(name, size);
        if (log && f && name) @synchronized (seen) {   // fonts are also made on background threads
            if (![seen containsObject:name]) { [seen addObject:name]; ULOG(@"native: font %@ -> system", name); }
        }
        return f ?: orig(cls, s, name, size);
    }));
}

#pragma mark - icons

// Viber asset name -> SF Symbol name.
static NSDictionary<NSString *, NSString *> *SymbolMap(void) {
    static NSDictionary *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        m = @{
            // Tab bar
            @"tab_chatslist": @"message", @"tab_chatslist_pressed": @"message.fill",
            @"tab_calls": @"phone", @"tab_calls_pressed": @"phone.fill",
            @"tab_explore": @"square.grid.2x2", @"tab_explore_pressed": @"square.grid.2x2.fill",
            @"tab_more": @"ellipsis|25x25", @"tab_more_pressed": @"ellipsis|25x25",
            // Navigation
            @"nav_bar_back_button": @"^chevron.backward",
            @"back_icon_regular": @"^chevron.backward", @"back_icon_regular_left": @"^chevron.backward",
            @"back_icon_noTail": @"^chevron.backward", @"back_icon_noTail_new": @"^chevron.backward",
            @"back_icon_left_noTail": @"^chevron.backward",
            @"closeXButton": @"xmark", @"close_icon_pop_up": @"xmark", @"close_icon_pop_up_black": @"xmark",
            @"close_icon_banner": @"xmark",
            @"compose_icon": @"square.and.pencil",
            @"nav_bar_audio_call_button": @"phone", @"nav_bar_combined_call_button": @"phone",
            // Chat bar
            @"InputGallery": @"photo", @"InputGallery_s": @"photo.fill",
            @"InputGallery_small": @"photo", @"InputGallery_small_s": @"photo.fill",
            @"RoundedDesignInputGallery": @"photo",
            @"InputCamera": @"camera", @"InputCamera_s": @"camera.fill",
            @"InputCamera_small": @"camera", @"InputCamera_small_s": @"camera.fill",
            @"InputStickers": @"face.smiling", @"InputStickers_s": @"face.smiling.inverse",
            @"InputStickersOld": @"face.smiling", @"InputStickersOld_s": @"face.smiling.inverse",
            @"InputStickersSmallOld": @"face.smiling", @"InputStickersSmallOld_s": @"face.smiling.inverse",
            @"RoundedDesignInputStickers": @"face.smiling",
            @"InputMore": @"ellipsis", @"InputMore_s": @"ellipsis",
            @"InputMore_small": @"ellipsis", @"InputMore_small_s": @"ellipsis",
            @"InputAttachments": @"paperclip", @"InputAttachments_s": @"paperclip",
            @"RoundedDesignInputAttachments": @"plus",   // the + of Messages
            @"InputLocation": @"location", @"InputLocation_s": @"location.fill", @"InputLocation_small_s": @"location.fill",
            @"InputFile": @"doc", @"InputFileTransfer": @"doc",
            @"InputCreatePoll": @"chart.bar", @"InputCreatePoll_s": @"chart.bar.fill",
            @"InputShareContact": @"person.crop.circle", @"InputShareContact_s": @"person.crop.circle.fill",
            @"InputShareGroupLink": @"link",
            @"RoundedDesignInputEditClose": @"xmark",
            @"SendButton_Default": @"arrow.up", @"SendButton_Default_h": @"arrow.up",
            @"SendButton_Default_Small": @"arrow.up", @"SendButton_Default_Small_h": @"arrow.up",
            @"SendButton_EditMessage": @"checkmark", @"SendButton_EditMessage_h": @"checkmark",
            @"SendButton_EditMessage_Small": @"checkmark", @"SendButton_EditMessage_Small_h": @"checkmark",
            @"SendButton_Ptt": @"mic", @"SendButton_Ptt_h": @"mic.fill", @"SendButton_Ptt_Redesign": @"mic",
            @"SendButton_Ptt_Small": @"mic", @"SendButton_Ptt_Small_h": @"mic.fill",
            @"SendButton_VideoPtt": @"video", @"SendButton_VideoPtt_h": @"video.fill",
            @"SendButton_VideoPtt_Small": @"video", @"SendButton_VideoPtt_Small_h": @"video.fill",
            // Chat list
            @"chat_list_pinned_icon": @"pin.fill", @"chat_mute_icon": @"bell.slash.fill",
            @"chat_list_draft_icon": @"pencil", @"chat_list_photo_icon": @"photo",
            @"chat_list_video_icon": @"video", @"chat_list_voice_icon": @"mic",
            @"chat_list_file_icon": @"doc", @"chat_list_sticker_icon": @"face.smiling",
            @"chat_list_poll_icon": @"chart.bar", @"chat_list_share_contact_icon": @"person.crop.circle",
            @"chat_list_incoming_call_icon": @"phone.arrow.down.left", @"chat_list_outgoing_call_icon": @"phone.arrow.up.right",
            @"chat_list_delete_icon": @"trash",
            @"exclamation_mark_icon": @"exclamationmark.circle.fill", @"last_message_failed": @"exclamationmark.circle.fill",
            @"foldersAddPlus": @"plus", @"pushpin_fat_idle": @"pin.fill", @"birthday_reminder_gift_icon": @"gift",
            @"calltacts_call_icon": @"phone.fill", @"calltacts_video_icon": @"video.fill",
            @"community_verified_mark": @"checkmark.seal.fill",
            // More screen
            @"manageFolders": @"folder.fill@blue",
            // More screen and Settings: iOS Settings tiles ("symbol@color")
            @"moreScreenSettingsIcon": @"gear@gray", @"moreScreenMyNotesIcon": @"note.text@orange",
            @"moreScreenAddFriendIcon": @"person.badge.plus@green", @"moreScreenInviteFriendsIcon": @"person.2.fill@blue",
            @"moreScreenAboutIcon": @"info@gray", @"moreScreenQRCodeIcon": @"qrcode",
            @"moreScreenEditDetailsIcon": @"pencil", @"moreScreenGetDesktop": @"desktopcomputer@indigo",
            @"moreScreenStickerMarketIcon": @"face.smiling.inverse@yellow", @"moreScreenCallerId": @"person.text.rectangle.fill@green",
            @"moreScreenVOIcon": @"phone.fill@green", @"moreScreenEsimIcon": @"simcard.fill@green",
            @"moreScreenCreateCommercialAccountIcon": @"briefcase.fill@brown", @"moreScreenManageCommercialAccountIcon": @"briefcase.fill@brown",
            @"account_icon": @"person.fill@blue|28x28", @"appearance_icon": @"sun.max.fill@blue|28x28", @"about_icon": @"info@gray|28x28",
            @"changeAppIcon": @"app.badge.fill@indigo|28x28",
            @"privacy_icon": @"hand.raised.fill@blue|28x28", @"notifications_icon": @"bell.badge.fill@red|28x28", @"messages_icon": @"message.fill@green|28x28",
            @"media_icon": @"photo.fill@teal|28x28", @"memory_management": @"internaldrive.fill@gray|28x28", @"settingsLanguageIcon": @"globe@blue|28x28",
            @"general_icon": @"gear@gray|28x28",
            // Conversation
            @"Trash_icon": @"trash", @"Trash_icon_pressed": @"trash.fill", @"Forward": @"arrowshape.turn.up.right",
            @"Translate": @"character.bubble", @"Undo": @"arrow.uturn.backward", @"Refresh": @"arrow.clockwise",
            @"context_menu_info_icon": @"info.circle", @"context_menu_clock_icon": @"clock",
            @"conversation_bottom_forward_icon": @"arrowshape.turn.up.right",
            @"chat_info_audio_call_button": @"phone.fill", @"chat_info_video_call_button": @"video.fill",
            @"chat_info_add_contact_button": @"person.badge.plus", @"chat_info_share_contact_button": @"square.and.arrow.up",
            @"chat_info_add_to_group_button": @"person.badge.plus",
            @"chatInfoMediaIcon": @"photo.on.rectangle", @"chatInfoPhoneNumberIcon": @"iphone",
            @"chatInfoDisappearingMessagesIcon": @"timer", @"chatInfoGroupInCommonIcon": @"person.3",
            @"chatInfoAddMembersIcon": @"plus", @"chatInfoAddMembersViaLinkIcon": @"link",
            @"e2eShieldIcon": @"lock.shield", @"infoIconBusinessChat": @"info.circle", @"navbar_title_icon": @"chevron.right",
            @"messageResendRefreshBoldIcon": @"arrow.clockwise", @"reminder-refresh": @"arrow.clockwise",
            @"chatex_inputfield_close_btn": @"xmark.circle.fill", @"chatex_inputfield_close_btn_h": @"xmark.circle.fill",
            @"notesRemindersBannerIcon": @"calendar.badge.clock", @"check_mark_notes_black": @"checkmark",
            @"messageReminderCapsuleIcon": @"bell", @"scheduledDateIcon": @"calendar",
            @"swipe_reply_outgoing_black": @"arrowshape.turn.up.left", @"swipe_forward_outgoing_black": @"arrowshape.turn.up.right",
            @"swipe_multiselect_outgoing_black": @"ellipsis",
            @"mediaBubbleForwardIcon": @"arrowshape.turn.up.right.fill",
            @"voicePlayIcon": @"play.fill", @"voiceToTextIcon": @"text.bubble",
            @"videoDownloadingStop": @"stop.fill", @"videoDownloadingPlayButton": @"play.fill",
            @"viber_icon_hidden_eye_stroke": @"eye.slash", @"state_sent": @"checkmark",
            @"InputChatEx_alternative": @"paperclip", @"InputChatEx_alternative_s": @"paperclip",
            @"plus_menu_gallery": @"photo.fill", @"plus_menu_camera": @"camera.fill", @"plus_menu_contact": @"person.fill",
            @"plus_menu_location": @"location.fill", @"plus_menu_file": @"doc.fill", @"plus_menu_apps": @"square.grid.2x2.fill",
            @"browser_forward": @"arrowshape.turn.up.right", @"save_to_my_notes": @"bookmark",
            // Chat info, contact info, Calls
            @"add_participants": @"person.badge.plus", @"approved_message": @"=checkmark.seal.fill",
            @"calls_tab_balance_in_header_icon": @"phone.fill", @"calls_tab_contact_info_green": @"info",
            @"calls_tab_free_call": @"phone.fill", @"calls_tab_free_call_ftux": @"phone.fill",
            @"calls_tab_free_video_call": @"video.fill", @"calls_tab_invite_to_viber": @"square.and.arrow.up",
            @"calls_tab_send_message": @"message.fill", @"calls_tab_viber_out_call": @"phone.fill",
            @"calls_tab_viber_out_call_ftux": @"phone.fill", @"calltactsStartNewCallFlowIcon": @"phone.badge.plus",
            @"calltacts_ftue_calls": @"phone.fill", @"calltacts_ftue_close": @"xmark",
            @"calltacts_viberout_icon": @"phone.fill", @"calltacts_viberout_icon_green": @"phone.fill",
            @"calltacts_vo_balance_arrow": @"arrow.right", @"calltacts_vo_banner_arrow": @"arrow.right",
            @"calltacts_vo_banner_icon": @"phone.fill",
            @"chatInfoAddToGroupsIcon": @"person.2.fill", @"chatInfoAliasPlaceholderIcon": @"person.fill",
            @"chatInfoBottomChevron": @"chevron.down", @"chatInfoChatWithBotIcon": @"bubble.left.fill",
            @"chatInfoCommunityInsightsIcon": @"chart.line.uptrend.xyaxis", @"chatInfoEditGroupRemovePhotoIcon": @"trash.fill",
            @"chatInfoMediaPlaceholderIcon": @"photo", @"chatInfoMediaPlayIcon": @"=play.circle",
            @"chatInfoPostApiIcon": @"chevron.left.forwardslash.chevron.right", @"chatInfoRightChevron": @"chevron.right",
            @"chatInfoScheduledMessages": @"calendar.badge.clock", @"chatInfoSend": @"arrowshape.turn.up.right.fill",
            @"chatInfoShareBMIcon": @"arrowshape.turn.up.right.fill", @"chatInfoVerifiedIcon": @"=checkmark.seal.fill",
            @"chatInfoViberPay": @"creditcard.fill",
            @"checkbox_selected": @"=checkmark.circle.fill", @"checkmark_selected": @"=checkmark.circle.fill",
            @"contactInfo_editPencil_idle": @"pencil", @"contact_info_mobile_call_icon": @"antenna.radiowaves.left.and.right",
            @"contact_info_send_money_icon": @"creditcard", @"contact_info_video_call_icon": @"video",
            @"contact_info_vo_call_icon": @"phone.arrow.up.right", @"contact_info_mobile_call_icon_black": @"antenna.radiowaves.left.and.right",
            @"copy_link": @"link", @"deleteReminderIcon": @"trash", @"editReminderIcon": @"pencil",
            @"edit_icon": @"square.and.pencil", @"forward_activity_icon": @"arrow.right.square",
            @"gallery_button_15sec": @"goforward.15", @"gallery_button_pause": @"pause.fill", @"gallery_button_play": @"play.fill",
            @"gallery_button_rewind_backward": @"backward.fill", @"gallery_button_rewind_forward": @"forward.fill",
            @"groupIconPlaceholder_30": @"person.3.fill", @"groupIconPlaceholder_40": @"person.3.fill",
            @"location_pin": @"=mappin", @"mediaGaleryCheckbox": @"=checkmark.circle.fill",
            @"messageForwardBoldIcon": @"arrowshape.turn.up.right",
            @"multipleSelectionToolbarDelete": @"trash", @"multipleSelectionToolbarDeleteForAll": @"trash",
            @"multipleSelectionToolbarDeletePressed": @"trash.fill",
            @"nav_bar_business_chat_shop_button": @"bag", @"nav_bar_commercial_account_button": @"bag",
            @"nav_bar_conversation_1on1_button": @"text.bubble", @"nav_bar_folder_button": @"folder",
            @"nav_bar_info_button": @"info.circle", @"nav_bar_invite_new_user_button": @"person.badge.plus",
            @"nav_bar_linked_community_button": @"person.3", @"nav_bar_more_button": @"ellipsis",
            @"nav_bar_search_button": @"magnifyingglass", @"nav_bar_share_button": @"square.and.arrow.up",
            @"nav_bar_video_call_button": @"video",
            @"open_keyboard_icon_idle_bg": @"circle.grid.3x3.fill",
            @"pushpin_idle": @"pin", @"pushunpin_idle": @"pin.slash", @"unpin_icon": @"pin.slash",
            @"reminderComplete": @"=calendar.badge.checkmark", @"reminderIconGreen": @"calendar.badge.clock",
            @"reminderIconPurple": @"calendar.badge.clock", @"reminder_remove": @"xmark", @"replyCloseIcon": @"xmark",
            @"reply_contact_icon": @"person", @"reply_video_icon": @"video",
            @"roundCheckboxSelected": @"=checkmark.circle.fill", @"roundCheckboxUnselected": @"=circle",
            @"search_in_chat_option_icon": @"magnifyingglass", @"shareTrigger": @"square.and.arrow.up",
            @"stickerDelete": @"xmark", @"swipe_forward_incoming": @"arrowshape.turn.up.right",
            @"swipe_multiselect_incoming": @"ellipsis", @"swipe_reply_incoming": @"arrowshape.turn.up.left",
            @"swipe_forward_outgoing": @"arrowshape.turn.up.right", @"swipe_reply_outgoing": @"arrowshape.turn.up.left",
            @"swipe_multiselect_outgoing": @"ellipsis", @"undoDeleteMessagesClose": @"xmark",
            @"vp_wallet": @"wallet.pass", @"moreScreenAvatarPlaceholder": @"person.crop.circle.fill",
            @"setReminderIcon": @"calendar.badge.clock", @"chevron_right_arrow": @"chevron.right",
            @"accesory_options": @"chevron.right", @"playIcon": @"play.fill",
            // Viber's own design-system icons (menus, sheets)
            @"viber-icon-clear-close-delete": @"xmark.circle.fill", @"viber_icon_add_plus": @"plus",
            @"viber_icon_block": @"nosign", @"viber_icon_chat_message_bubble": @"message",
            @"viber_icon_check_circle": @"checkmark.circle", @"viber_icon_check_circle_multiple": @"checklist",
            @"viber_icon_close": @"xmark", @"viber_icon_copy": @"doc.on.doc", @"viber_icon_delete_trash": @"trash",
            @"viber_icon_disappearing_message": @"timer", @"viber_icon_dollar": @"dollarsign.circle",
            @"viber_icon_exit": @"rectangle.portrait.and.arrow.right", @"viber_icon_hidden-eye": @"eye.slash",
            @"viber_icon_light-bulb": @"lightbulb", @"viber_icon_location_pin": @"mappin",
            @"viber_icon_more_four_squares": @"square.grid.2x2", @"viber_icon_pending_pay": @"clock",
            @"viber_icon_reminder_calendar": @"calendar.badge.clock", @"viber_icon_secure_lock": @"lock",
            @"viber_icon_visible_seen_eye": @"eye", @"viber_icon_warning": @"exclamationmark.triangle",
            // Media editor
            @"MediaSendingFlow_close_btn": @"xmark", @"MediaSendingFlow_back_btn": @"chevron.backward",
            @"MediaSendingFlow_header_crop_btn": @"crop.rotate", @"MediaSendingFlow_header_doodle_btn": @"scribble",
            @"MediaSendingFlow_header_text_btn": @"textformat", @"MediaSendingFlow_header_sticker_btn": @"face.smiling",
            @"MediaSendingFlow_trash_ico": @"trash", @"MediaSendingFlow_bin": @"trash",
            @"MediaSendingFlow_plus_ico": @"plus",
        };
        // Viber's dark-theme ("_black") copies of an icon get the same symbol.
        NSMutableDictionary *all = [m mutableCopy];
        for (NSString *k in m) {
            NSString *dark = [k stringByAppendingString:@"_black"];
            if (!all[dark]) all[dark] = m[k];
        }
        // The rest of Viber's icons (Symbols.m); the entries above win.
        NSDictionary *rest = USymbolTable();
        for (NSString *k in rest) if (!all[k]) all[k] = rest[k];
        m = all;
    });
    return m;
}

// What an icon looks like: a plain glyph, or a glyph on a filled disc or rounded square
// (Viber's colored circle icons). Colors are the most common ones, not averages, so a
// white glyph on a purple disc stays white on purple.
typedef struct {
    BOOL backed;          // glyph on a filled shape
    BOOL round;           // the shape is a circle (else a rounded square)
    UIColor *glyph, *back;
} UIconLook;

static UIColor *rgbColor(uint32_t key) {
    return [UIColor colorWithRed:((key >> 8) & 0xf) / 15.0 green:((key >> 4) & 0xf) / 15.0 blue:(key & 0xf) / 15.0 alpha:1];
}

static UIconLook lookOf(UIImage *img) {
    UIconLook look = {NO, NO, nil, nil};
    CGImageRef cg = img.CGImage;
    if (!cg) return look;
    const int n = 40;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, n, n, 8, n * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return look;
    CGContextDrawImage(ctx, CGRectMake(0, 0, n, n), cg);
    uint8_t *px = CGBitmapContextGetData(ctx);
    // Colors quantized to 4 bits per channel; count them.
    static const int kBuckets = 4096;
    int *count = calloc(kBuckets, sizeof(int));
    int opaque = 0;
    for (int i = 0; i < n * n; i++) {
        uint8_t *p = px + i * 4;
        if (p[3] < 200) continue;
        opaque++;
        int r = MIN(255, p[0] * 255 / p[3]), g = MIN(255, p[1] * 255 / p[3]), b = MIN(255, p[2] * 255 / p[3]);
        count[((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4)]++;
    }
    int top = -1;
    for (int k = 0; k < kBuckets; k++) if (count[k] && (top < 0 || count[k] > count[top])) top = k;
    if (top >= 0) {
        // Second color: the most common one clearly different from the first.
        int second = -1;
        for (int k = 0; k < kBuckets; k++) {
            if (!count[k]) continue;
            int dr = ((k >> 8) & 0xf) - ((top >> 8) & 0xf), dg = ((k >> 4) & 0xf) - ((top >> 4) & 0xf), db = (k & 0xf) - (top & 0xf);
            if (dr * dr + dg * dg + db * db < 40) continue;
            if (second < 0 || count[k] > count[second]) second = k;
        }
        double coverage = (double)opaque / (n * n);
        BOOL cornerClear = px[(1 * n + 1) * 4 + 3] < 60 && px[(1 * n + n - 2) * 4 + 3] < 60;
        if (coverage > 0.55 && second >= 0 && count[second] > n * n / 60) {
            look.backed = YES;
            look.round = cornerClear && coverage < 0.86;
            look.back = rgbColor(top);
            look.glyph = rgbColor(second);
        } else {
            look.glyph = rgbColor(top);
        }
    }
    free(count);
    CGContextRelease(ctx);
    return look;
}

static char kTileKey;   // a tile keeps its colors when Viber asks for a template of it
static char kSourceKey; // the name of the Viber icon an image replaces
static char kBackedKey; // that icon was a glyph on a colored shape, which the replacement keeps

// The Viber icon a replacement image stands for, so code that recognizes rows by their
// icon (Hide.m) still does when Native Look has swapped the icon.
NSString *UImageSourceName(UIImage *img) {
    return img ? objc_getAssociatedObject(img, &kSourceKey) : nil;
}

static NSDictionary<NSString *, UIColor *> *TileColors(void) {
    static NSDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = @{@"blue": UIColor.systemBlueColor, @"gray": UIColor.systemGrayColor, @"red": UIColor.systemRedColor,
              @"green": UIColor.systemGreenColor, @"orange": UIColor.systemOrangeColor, @"yellow": UIColor.systemYellowColor,
              @"indigo": UIColor.systemIndigoColor, @"purple": UIColor.systemPurpleColor, @"pink": UIColor.systemPinkColor,
              @"teal": UIColor.systemTealColor, @"cyan": UIColor.systemCyanColor, @"mint": UIColor.systemMintColor,
              @"brown": UIColor.systemBrownColor};
    });
    return d;
}

// An iOS Settings icon: a white symbol on a rounded square of a system color, filling the
// original's box (29 pt in Settings; Viber's boxes are a little smaller).
static UIImage *tileImage(UIImage *sym, UIColor *color, CGSize box, CGFloat scale) {
    CGFloat side = MIN(box.width, box.height);
    if (side < 4) return nil;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.55
                                                                                     weight:UIImageSymbolWeightMedium];
    UIImage *g = [[sym imageByApplyingSymbolConfiguration:cfg] imageWithTintColor:UIColor.whiteColor
                                                                    renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize gs = g.size;
    CGFloat k = MIN(1, MIN(side * 0.72 / gs.width, side * 0.72 / gs.height));
    CGSize d = CGSizeMake(gs.width * k, gs.height * k);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = scale > 0 ? scale : UIScreen.mainScreen.scale;
    fmt.opaque = NO;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:box format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGRect r = CGRectMake((box.width - side) / 2, (box.height - side) / 2, side, side);
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:side * 0.235] fill];
        [g drawInRect:CGRectMake((box.width - d.width) / 2, (box.height - d.height) / 2, d.width, d.height)];
    }];
    out = [out imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    objc_setAssociatedObject(out, &kTileKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return out;
}

// An iOS Settings tile for Unslop's own rows: "symbol@color" in a side x side box.
UIImage *UTileImage(NSString *spec, CGFloat side) {
    NSRange at = [spec rangeOfString:@"@"];
    if (at.location == NSNotFound) return nil;
    UIImage *sym = [UIImage systemImageNamed:[spec substringToIndex:at.location]];
    UIColor *color = TileColors()[[spec substringFromIndex:at.location + 1]];
    return sym && color ? tileImage(sym, color, CGSizeMake(side, side), 0) : nil;
}

// The symbol drawn into a canvas the size of the original. A plain glyph keeps the
// original's color; a glyph on a shape keeps the shape and its color, with the symbol
// in the glyph's color. A template original gives a template result, so Viber's tint
// still colors it. Spec: "symbol", "=symbol" (always a plain glyph), "^symbol" (a plain
// semibold glyph filling the box, for narrow boxes such as Viber's 10x18 back chevron) and an
// optional "|WxH" canvas size (for Viber icons whose box does not fit the symbol, such as the
// 24x7 More tab dots).
static UIImage *symbolImage(NSString *spec, UIImage *orig) {
    CGSize box = orig.size;
    // "~symbol": the system's gray in light and dark, for icons whose one picture is white.
    if ([spec hasPrefix:@"~"]) {
        UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:MIN(box.width, box.height) * 0.8];
        return [[UIImage systemImageNamed:[spec substringFromIndex:1] withConfiguration:c] imageWithTintColor:UIColor.secondaryLabelColor
                                                                                                 renderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    BOOL fit = [spec hasPrefix:@"^"];
    BOOL plain = fit || [spec hasPrefix:@"="];
    NSString *symbol = plain ? [spec substringFromIndex:1] : spec;
    NSRange bar = [symbol rangeOfString:@"|"];
    if (bar.location != NSNotFound) {
        NSArray *wh = [[symbol substringFromIndex:bar.location + 1] componentsSeparatedByString:@"x"];
        if (wh.count == 2) box = CGSizeMake([wh[0] doubleValue], [wh[1] doubleValue]);
        symbol = [symbol substringToIndex:bar.location];
    }
    UIColor *tile = nil;   // "symbol@color": a white symbol on a rounded square, like iOS Settings
    NSRange at = [symbol rangeOfString:@"@"];
    if (at.location != NSNotFound) {
        tile = TileColors()[[symbol substringFromIndex:at.location + 1]];
        symbol = [symbol substringToIndex:at.location];
    }
    UIImage *sym = [UIImage systemImageNamed:symbol];
    if (sym && tile) return tileImage(sym, tile, box, orig.scale);
    BOOL vertical = NO;   // "name.vertical" with no such symbol: "name" turned upright
    if (!sym && [symbol hasSuffix:@".vertical"]) {
        sym = [UIImage systemImageNamed:[symbol substringToIndex:symbol.length - 9]];
        vertical = YES;
    }
    if (!sym || box.width < 4 || box.height < 4) return nil;
    BOOL tmpl = orig.renderingMode == UIImageRenderingModeAlwaysTemplate;
    UIconLook look = tmpl ? (UIconLook){NO, NO, UIColor.blackColor, nil} : lookOf(orig);
    if (plain) look.backed = NO;
    UIColor *color = look.glyph ?: UIColor.labelColor;
    CGFloat side = MIN(box.width, box.height);
    CGFloat fill = look.backed ? 0.56 : 0.92;   // glyph share of the box
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:fit ? MAX(box.width, box.height) : side * (look.backed ? 0.52 : 0.8)
                                                                                     weight:look.backed || fit ? UIImageSymbolWeightSemibold
                                                                                                               : UIImageSymbolWeightRegular];
    UIImage *g = [[sym imageByApplyingSymbolConfiguration:cfg] imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (vertical) {
        CGSize s0 = g.size;
        UIImage *flat = g;
        g = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(s0.height, s0.width)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            CGContextTranslateCTM(c.CGContext, s0.height / 2, s0.width / 2);
            CGContextRotateCTM(c.CGContext, M_PI_2);
            [flat drawInRect:CGRectMake(-s0.width / 2, -s0.height / 2, s0.width, s0.height)];
        }];
    }
    CGSize gs = g.size;
    CGFloat k = MIN(1, MIN(box.width * fill / gs.width, box.height * fill / gs.height));
    CGSize d = CGSizeMake(gs.width * k, gs.height * k);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = orig.scale > 0 ? orig.scale : UIScreen.mainScreen.scale;
    fmt.opaque = NO;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:box format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        if (look.backed) {
            CGRect r = CGRectMake((box.width - side) / 2, (box.height - side) / 2, side, side);
            [look.back setFill];
            [(look.round ? [UIBezierPath bezierPathWithOvalInRect:r] : [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:side * 0.225]) fill];
        }
        [g drawInRect:CGRectMake((box.width - d.width) / 2, (box.height - d.height) / 2, d.width, d.height)];
    }];
    // Strict monochrome: a plain glyph in the accent takes the tint of where it is shown
    // (the label color on bars) instead of keeping the accent.
    BOOL accentGlyph = !look.backed && UPref(@"theme.native") && UIsAccentColor(look.glyph);
    UIImage *res = [out imageWithRenderingMode:tmpl || accentGlyph ? UIImageRenderingModeAlwaysTemplate : orig.renderingMode];
    if (look.backed) objc_setAssociatedObject(res, &kBackedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return res;
}

static __thread int gInImageNamed;
static BOOL gIconLog;

// -unslop.iconlog YES: icons with no symbol yet go to the console and to
// Library/Caches/unslop-icons.txt in Viber's container (readable with devicectl
// when the console is not available). Names only, nothing about the user.
static void noteUnmapped(NSString *line) {
    ULOG(@"native: icon %@ unmapped", line);
    static dispatch_queue_t q; static NSString *path; static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("unslop.iconlog", DISPATCH_QUEUE_SERIAL);
        path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/unslop-icons.txt"];
        [NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:nil];
    });
    dispatch_async(q, ^{
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        [h seekToEndOfFile];
        [h writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    });
}

static UIImage *nativeIcon(NSString *name, UIImage *orig) {
    if (!orig || !name || gInImageNamed > 1 || orig.isSymbolImage) return orig;
    NSString *symbol = SymbolMap()[name];
    if (!symbol) {
        if (gIconLog && MAX(orig.size.width, orig.size.height) <= 44) {
            static NSMutableSet *seen; static dispatch_once_t once; dispatch_once(&once, ^{ seen = [NSMutableSet set]; });
            @synchronized (seen) {
                if (![seen containsObject:name]) {
                    [seen addObject:name];
                    noteUnmapped([NSString stringWithFormat:@"%@ %.0fx%.0f", name, orig.size.width, orig.size.height]);
                }
            }
        }
        return orig;
    }
    static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = NSCache.new; });
    NSString *key = [NSString stringWithFormat:@"%@|%p", name, orig];
    UIImage *hit = [cache objectForKey:key];
    if (hit) return hit;
    UIImage *out = symbolImage(symbol, orig) ?: orig;
    if (out != orig) objc_setAssociatedObject(out, &kSourceKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [cache setObject:out forKey:key];
    return out;
}

// The plain system symbol a Native Look image stands for, unsized, for places that size
// symbols themselves (bar buttons), taking the bar's tint. Nil for tiles, glyphs on a
// shape and fixed canvases.
UIImage *UPlainSymbolFor(UIImage *img) {
    if (!img || img.isSymbolImage || objc_getAssociatedObject(img, &kBackedKey) || objc_getAssociatedObject(img, &kTileKey)) return nil;
    NSString *name = UImageSourceName(img);
    NSString *spec = name ? SymbolMap()[name] : nil;
    if (!spec || [spec containsString:@"@"] || [spec containsString:@"|"] || [spec hasSuffix:@".vertical"]) return nil;
    if ([spec hasPrefix:@"="] || [spec hasPrefix:@"^"] || [spec hasPrefix:@"~"]) spec = [spec substringFromIndex:1];
    UIImage *sym = [UIImage systemImageNamed:spec];
    if (sym) objc_setAssociatedObject(sym, &kSourceKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return sym;
}

static void hookImages(void) {
    Method rm = class_getInstanceMethod(UIImage.class, @selector(imageWithRenderingMode:));
    UIImage *(*oRM)(id, SEL, UIImageRenderingMode) = (void *)method_getImplementation(rm);
    method_setImplementation(rm, imp_implementationWithBlock(^UIImage *(UIImage *img, UIImageRenderingMode mode) {
        if (mode == UIImageRenderingModeAlwaysTemplate && objc_getAssociatedObject(img, &kTileKey)) return img;
        UIImage *out = oRM(img, @selector(imageWithRenderingMode:), mode);
        id source = objc_getAssociatedObject(img, &kSourceKey);
        if (source && out != img) objc_setAssociatedObject(out, &kSourceKey, source, OBJC_ASSOCIATION_COPY_NONATOMIC);
        if (out != img && objc_getAssociatedObject(img, &kBackedKey)) objc_setAssociatedObject(out, &kBackedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return out;
    }));
    Class meta = object_getClass(UIImage.class);
    SEL s1 = @selector(imageNamed:);
    Method m1 = class_getInstanceMethod(meta, s1);
    UIImage *(*o1)(id, SEL, NSString *) = (void *)method_getImplementation(m1);
    method_setImplementation(m1, imp_implementationWithBlock(^UIImage *(id cls, NSString *name) {
        gInImageNamed++;
        UIImage *img = nativeIcon(name, o1(cls, s1, name));
        gInImageNamed--;
        return img;
    }));
    SEL s2 = @selector(imageNamed:inBundle:compatibleWithTraitCollection:);
    Method m2 = class_getInstanceMethod(meta, s2);
    UIImage *(*o2)(id, SEL, NSString *, NSBundle *, UITraitCollection *) = (void *)method_getImplementation(m2);
    method_setImplementation(m2, imp_implementationWithBlock(^UIImage *(id cls, NSString *name, NSBundle *b, UITraitCollection *t) {
        gInImageNamed++;
        UIImage *img = nativeIcon(name, o2(cls, s2, name, b, t));
        gInImageNamed--;
        return img;
    }));
    SEL s3 = @selector(imageNamed:inBundle:withConfiguration:);
    Method m3 = class_getInstanceMethod(meta, s3);
    if (m3) {
        UIImage *(*o3)(id, SEL, NSString *, NSBundle *, UIImageConfiguration *) = (void *)method_getImplementation(m3);
        method_setImplementation(m3, imp_implementationWithBlock(^UIImage *(id cls, NSString *name, NSBundle *b, UIImageConfiguration *c) {
            gInImageNamed++;
            UIImage *img = nativeIcon(name, o3(cls, s3, name, b, c));
            gInImageNamed--;
            return img;
        }));
    }
}

void UInstallNativeAssets(void) {
    gIconLog = [NSUserDefaults.standardUserDefaults boolForKey:@"unslop.iconlog"];
    trackSizeCategory();
    hookFontMetrics();
    hookSystemFonts();
    hookFonts();
    hookImages();
    ULOG(@"native fonts and icons hooked (%lu symbols)", (unsigned long)SymbolMap().count);
}

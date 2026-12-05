// SPDX-License-Identifier: GPL-3.0-or-later
// Native look, part two: SF fonts and SF Symbols in place of Viber's own fonts and icons.
//
// Fonts: any font Viber asks for by name becomes the system font (SF Pro) at the same size
// and weight; monospaced fonts become SF Mono. Emoji and icon fonts are left alone.
//
// Icons: Viber's icons come from its asset catalog by name. Known names are drawn as the
// matching SF Symbol, in the original icon's size and color, so Viber's layout and its own
// light and dark colors stay as they were. Names with no match are left as they are.
#import "Unslop.h"
#import <objc/runtime.h>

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
        if (d) f = [UIFont fontWithDescriptor:d size:size];
    }
    return f;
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
            @"nav_bar_back_button": @"chevron.backward",
            @"back_icon_regular": @"chevron.backward", @"back_icon_regular_left": @"chevron.backward",
            @"back_icon_noTail": @"chevron.backward", @"back_icon_noTail_new": @"chevron.backward",
            @"back_icon_left_noTail": @"chevron.backward",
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
            @"RoundedDesignInputAttachments": @"paperclip",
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
            @"manageFolders": @"folder",
            @"moreScreenSettingsIcon": @"gearshape", @"moreScreenMyNotesIcon": @"note.text",
            @"moreScreenAddFriendIcon": @"person.badge.plus", @"moreScreenInviteFriendsIcon": @"person.2",
            @"moreScreenAboutIcon": @"info.circle", @"moreScreenQRCodeIcon": @"qrcode",
            @"moreScreenEditDetailsIcon": @"pencil", @"moreScreenGetDesktop": @"desktopcomputer",
            @"moreScreenStickerMarketIcon": @"face.smiling", @"moreScreenCallerId": @"person.text.rectangle",
            @"moreScreenVOIcon": @"phone.circle", @"moreScreenEsimIcon": @"simcard",
            @"moreScreenCreateCommercialAccountIcon": @"briefcase", @"moreScreenManageCommercialAccountIcon": @"briefcase",
            // Settings screen
            @"account_icon": @"person.crop.circle", @"appearance_icon": @"paintbrush", @"about_icon": @"info.circle",
            @"changeAppIcon": @"app.badge",
            @"privacy_icon": @"lock", @"notifications_icon": @"bell", @"messages_icon": @"bubble.left",
            @"media_icon": @"photo", @"memory_management": @"internaldrive", @"settingsLanguageIcon": @"globe",
            @"general_icon": @"gearshape",
            // Conversation
            @"Trash_icon": @"trash", @"Trash_icon_pressed": @"trash.fill", @"Forward": @"arrowshape.turn.up.right",
            @"Translate": @"character.bubble", @"Undo": @"arrow.uturn.backward", @"Refresh": @"arrow.clockwise",
            @"context_menu_info_icon": @"info.circle", @"context_menu_clock_icon": @"clock",
            @"conversation_bottom_forward_icon": @"arrowshape.turn.up.right",
            @"chat_info_audio_call_button": @"phone", @"chat_info_video_call_button": @"video",
            @"chat_info_add_contact_button": @"person.badge.plus", @"chat_info_share_contact_button": @"square.and.arrow.up",
            @"chat_info_add_to_group_button": @"person.2.badge.plus" ,
            @"chatInfoMediaIcon": @"photo.on.rectangle", @"chatInfoPhoneNumberIcon": @"phone",
            @"chatInfoDisappearingMessagesIcon": @"timer", @"chatInfoGroupInCommonIcon": @"person.3",
            @"chatInfoAddMembersIcon": @"person.badge.plus", @"chatInfoAddMembersViaLinkIcon": @"link",
            @"e2eShieldIcon": @"lock.shield", @"infoIconBusinessChat": @"info.circle", @"navbar_title_icon": @"chevron.right",
            @"messageResendRefreshBoldIcon": @"arrow.clockwise", @"reminder-refresh": @"arrow.clockwise",
            @"chatex_inputfield_close_btn": @"xmark.circle.fill", @"chatex_inputfield_close_btn_h": @"xmark.circle.fill",
            @"notesRemindersBannerIcon": @"calendar.badge.clock", @"check_mark_notes_black": @"checkmark",
            @"messageReminderCapsuleIcon": @"bell", @"scheduledDateIcon": @"calendar",
            @"swipe_reply_outgoing_black": @"arrowshape.turn.up.left", @"swipe_forward_outgoing_black": @"arrowshape.turn.up.right",
            @"swipe_multiselect_outgoing_black": @"checkmark.circle",
            @"mediaBubbleForwardIcon": @"arrowshape.turn.up.right.fill",
            @"voicePlayIcon": @"play.fill", @"voiceToTextIcon": @"text.bubble",
            @"videoDownloadingStop": @"stop.fill", @"videoDownloadingPlayButton": @"play.fill",
            @"viber_icon_hidden_eye_stroke": @"eye.slash", @"state_sent": @"checkmark",
            @"InputChatEx_alternative": @"paperclip", @"InputChatEx_alternative_s": @"paperclip",
            @"plus_menu_gallery": @"photo.fill", @"plus_menu_camera": @"camera.fill", @"plus_menu_contact": @"person.fill",
            @"plus_menu_location": @"location.fill", @"plus_menu_file": @"doc.fill", @"plus_menu_apps": @"square.grid.2x2.fill",
            @"browser_forward": @"arrowshape.turn.up.right", @"save_to_my_notes": @"bookmark",
            // Media editor
            @"MediaSendingFlow_close_btn": @"xmark", @"MediaSendingFlow_back_btn": @"chevron.backward",
            @"MediaSendingFlow_header_crop_btn": @"crop.rotate", @"MediaSendingFlow_header_doodle_btn": @"scribble",
            @"MediaSendingFlow_header_text_btn": @"textformat", @"MediaSendingFlow_header_sticker_btn": @"face.smiling",
            @"MediaSendingFlow_trash_ico": @"trash", @"MediaSendingFlow_bin": @"trash",
            @"MediaSendingFlow_plus_ico": @"plus",
        };
    });
    return m;
}

// The main color of an icon: the average of its clearly visible pixels.
static UIColor *mainColor(UIImage *img) {
    CGImageRef cg = img.CGImage;
    if (!cg) return nil;
    size_t w = 24, h = 24;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!ctx) return nil;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    uint8_t *px = CGBitmapContextGetData(ctx);
    double r = 0, g = 0, b = 0, n = 0;
    for (size_t i = 0; i < w * h; i++) {
        uint8_t *p = px + i * 4;
        if (p[3] < 160) continue;
        double a = p[3] / 255.0;
        r += p[0] / 255.0 / a; g += p[1] / 255.0 / a; b += p[2] / 255.0 / a; n++;
    }
    CGContextRelease(ctx);
    if (n < 1) return nil;
    return [UIColor colorWithRed:MIN(1, r / n) green:MIN(1, g / n) blue:MIN(1, b / n) alpha:1];
}

// The symbol drawn into a canvas the size of the original, in the original's color. A
// template original gives a template result, so Viber's tint still colors it.
// "symbol|WxH" draws into a canvas of that size instead (for Viber icons whose box does not
// fit the symbol, such as the 24x7 More tab dots).
static UIImage *symbolImage(NSString *symbol, UIImage *orig) {
    CGSize box = orig.size;
    NSRange bar = [symbol rangeOfString:@"|"];
    if (bar.location != NSNotFound) {
        NSArray *wh = [[symbol substringFromIndex:bar.location + 1] componentsSeparatedByString:@"x"];
        if (wh.count == 2) box = CGSizeMake([wh[0] doubleValue], [wh[1] doubleValue]);
        symbol = [symbol substringToIndex:bar.location];
    }
    UIImage *sym = [UIImage systemImageNamed:symbol];
    if (!sym || box.width < 4 || box.height < 4) return nil;
    BOOL tmpl = orig.renderingMode == UIImageRenderingModeAlwaysTemplate;
    UIColor *color = tmpl ? UIColor.blackColor : (mainColor(orig) ?: UIColor.labelColor);
    // Fill most of the box: Viber's glyphs fill theirs, with a little room for the symbol's own margins.
    CGFloat side = MIN(box.width, box.height);
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.8
                                                                                     weight:UIImageSymbolWeightRegular];
    UIImage *g = [[sym imageByApplyingSymbolConfiguration:cfg] imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize gs = g.size;
    CGFloat k = MIN(1, MIN(box.width * 0.92 / gs.width, box.height * 0.92 / gs.height));
    CGSize d = CGSizeMake(gs.width * k, gs.height * k);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = orig.scale > 0 ? orig.scale : UIScreen.mainScreen.scale;
    fmt.opaque = NO;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:box format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [g drawInRect:CGRectMake((box.width - d.width) / 2, (box.height - d.height) / 2, d.width, d.height)];
    }];
    return [out imageWithRenderingMode:tmpl ? UIImageRenderingModeAlwaysTemplate : orig.renderingMode];
}

static __thread int gInImageNamed;
static BOOL gIconLog;

static UIImage *nativeIcon(NSString *name, UIImage *orig) {
    if (!orig || !name || gInImageNamed > 1 || orig.isSymbolImage) return orig;
    NSString *symbol = SymbolMap()[name];
    if (!symbol) {
        if (gIconLog && MAX(orig.size.width, orig.size.height) <= 44) {
            static NSMutableSet *seen; static dispatch_once_t once; dispatch_once(&once, ^{ seen = [NSMutableSet set]; });
            @synchronized (seen) {
                if (![seen containsObject:name]) { [seen addObject:name]; ULOG(@"native: icon %@ %.0fx%.0f unmapped", name, orig.size.width, orig.size.height); }
            }
        }
        return orig;
    }
    static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = NSCache.new; });
    NSString *key = [NSString stringWithFormat:@"%@|%p", name, orig];
    UIImage *hit = [cache objectForKey:key];
    if (hit) return hit;
    UIImage *out = symbolImage(symbol, orig) ?: orig;
    [cache setObject:out forKey:key];
    return out;
}

static void hookImages(void) {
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
    hookFonts();
    hookImages();
    ULOG(@"native fonts and icons hooked (%lu symbols)", (unsigned long)SymbolMap().count);
}

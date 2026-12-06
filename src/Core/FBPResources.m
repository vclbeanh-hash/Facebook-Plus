// Resource-bundle location and the image, tint, and font helper implementations.

#import "FBPResources.h"
#import "FBPPrefs.h"

#import <dlfcn.h>

#if __has_include(<rootless.h>)
#import <rootless.h>
#endif

static NSString *const kBundleName = @"FacebookPlus.bundle";

/// The bundle ships beside the dylib in every packaging layout, so asking the
/// loader where this code came from finds it whatever the jailbreak root is
/// called. A roothide root is named afresh on each jailbreak, so no path baked
/// in at build time can name it.
static NSString *FBPBundleBesideCode(void) {
    Dl_info info;
    if (!dladdr((const void *)&FBPBundleBesideCode, &info) || !info.dli_fname) return nil;
    NSString *image = @(info.dli_fname);
    if (image.length == 0) return nil;
    // <root>/Library/MobileSubstrate/DynamicLibraries/FacebookPlus.dylib
    NSString *library = image.stringByDeletingLastPathComponent
                             .stringByDeletingLastPathComponent
                             .stringByDeletingLastPathComponent;
    if (![library.lastPathComponent isEqualToString:@"Library"]) return nil;
    return [library stringByAppendingPathComponent:
        [@"Application Support" stringByAppendingPathComponent:kBundleName]];
}

@implementation NSBundle (FBPlus)

+ (NSBundle *)fbp_resourceBundle {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];

        // Sideload tools may put the bundle beside the dylib, under Frameworks,
        // or in the embedded Library/Application Support directory.
        Dl_info info;
        if (dladdr((const void *)&FBPBundleBesideCode, &info) && info.dli_fname) {
            NSString *directory = [@(info.dli_fname) stringByDeletingLastPathComponent];
            for (NSUInteger i = 0; i < 4 && directory.length > 1; i++) {
                [candidates addObject:[directory stringByAppendingPathComponent:kBundleName]];
                [candidates addObject:[directory stringByAppendingPathComponent:@"Library/Application Support/FacebookPlus.bundle"]];
                directory = directory.stringByDeletingLastPathComponent;
            }
        }
        NSString *app = NSBundle.mainBundle.bundlePath;
        for (NSString *relative in @[ @"FacebookPlus.bundle", @"Frameworks/FacebookPlus.bundle",
            @"Bundles/FacebookPlus.bundle", @"Resources/FacebookPlus.bundle",
            @"Library/Application Support/FacebookPlus.bundle" ]) {
            [candidates addObject:[app stringByAppendingPathComponent:relative]];
        }
        NSString *beside = FBPBundleBesideCode();
        if (beside) [candidates addObject:beside];

#if __has_include(<rootless.h>)
        // Rootless / roothide: the real path is prefixed at build time.
        [candidates addObject:ROOT_PATH_NS(@"/Library/Application Support/FacebookPlus.bundle")];
#endif
        [candidates addObject:@"/var/jb/Library/Application Support/FacebookPlus.bundle"];
        [candidates addObject:@"/Library/Application Support/FacebookPlus.bundle"];

        for (NSString *path in candidates) {
            if ([NSFileManager.defaultManager fileExistsAtPath:path]) {
                bundle = [NSBundle bundleWithPath:path];
                if (bundle && [NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingPathComponent:@"Base.lproj/Localizable.strings"]]) break;
                bundle = nil;
            }
        }

        if (!bundle) {
            // Embedded-in-IPA layout: the bundle sits next to the executable.
            NSString *embedded = [NSBundle.mainBundle.bundlePath
                stringByAppendingPathComponent:kBundleName];
            bundle = [NSBundle bundleWithPath:embedded];
        }

        if (!bundle) {
            FBPLog(@"resource bundle not found — falling back to main bundle");
            bundle = NSBundle.mainBundle;
        }
    });
    return bundle;
}

@end

// Rootless CI compiles the original settings PNGs into the dylib as a fallback.
#if __has_include("FBPEmbeddedImages.generated.h")
#import "FBPEmbeddedImages.generated.h"
#else
static UIImage *FBPEmbeddedImage(NSString *name) { (void)name; return nil; }
#endif

@implementation UIImage (FBPlus)

+ (UIImage *)fbp_imageNamed:(NSString *)name {
    UIImage *image = [UIImage imageNamed:name
                                inBundle:NSBundle.fbp_resourceBundle
           compatibleWithTraitCollection:nil];
    if (!image) image = FBPEmbeddedImage(name);
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

+ (UIImage *)fbp_symbolNamed:(NSString *)name size:(CGFloat)size {
    return [self fbp_symbolNamed:name size:size weight:UIImageSymbolWeightRegular];
}

+ (UIImage *)fbp_symbolNamed:(NSString *)name
                        size:(CGFloat)size
                      weight:(UIImageSymbolWeight)weight {
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:config];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@end

UIColor *FBPTintColor(void) {
    static UIColor *tint;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tint = [UIColor colorWithRed:0.710 green:0.855 blue:0.988 alpha:1.0]; // #B5DAFC
    });
    return tint;
}

UIColor *FBPPanelColor(void) { return UIColor.blackColor; }

UIColor *FBPCardColor(void) {
    static UIColor *card;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        card = [UIColor colorWithRed:28.0/255.0 green:28.0/255.0 blue:30.0/255.0 alpha:1.0]; // #1C1C1E
    });
    return card;
}

UIColor *FBPIconColor(void) { return UIColor.whiteColor; }

#pragma mark - Localization

// Loads <lang>.lproj/Localizable.strings from the resource bundle for the
// language picked inside the tweak (not the system language) and caches the two
// dictionaries currently in play: the chosen language and Base (the fallback).

// Compiled upstream translations for resource-less injection.
static NSDictionary<NSString *, NSString *> *FBPEmbeddedBaseStrings(void) {
    static NSDictionary *strings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        strings = @{
            @"alert.metaplus.confirm": @"Enable",
            @"alert.metaplus.message": @"This unlocks paid features for preview only. If you use features that interact with Facebook servers (such as diamond or heart reactions on stories), your account may be suspended.",
            @"alert.metaplus.title": @"Enable Facebook Plus?",
            @"appicon.applied": @"%@ icon applied",
            @"appicon.default": @"Default",
            @"appicon.error.failed": @"The icon could not be changed.",
            @"appicon.error.unsupported": @"This app does not allow changing its icon.",
            @"cat.ads.summary": @"Remove ads, recommendations and clutter",
            @"cat.ads.title": @"Ads & Feed",
            @"cat.appearance.summary": @"OLED dark mode and app icon",
            @"cat.appearance.title": @"Appearance",
            @"cat.confirm.summary": @"Ask before accidental actions",
            @"cat.confirm.title": @"Confirmations",
            @"cat.downloads.summary": @"Save Reels and Stories",
            @"cat.downloads.title": @"Downloads",
            @"cat.general.summary": @"Links, language, cache and more",
            @"cat.general.title": @"General",
            @"cat.logs.summary": @"Diagnostic log",
            @"cat.logs.title": @"Logs",
            @"cat.plus.summary": @"Preview paid subscriber features",
            @"cat.plus.title": @"Facebook Plus",
            @"cat.sidebar.summary": @"Tidy the left menu",
            @"cat.sidebar.title": @"Sidebar",
            @"cat.stories.summary": @"Hide the tray, watch privately",
            @"cat.stories.title": @"Stories",
            @"common.cancel": @"Cancel",
            @"common.confirm": @"Confirm",
            @"common.ok": @"OK",
            @"confirm.comment.message": @"Publish this comment now?",
            @"confirm.comment.title": @"Post comment?",
            @"confirm.comment.verb": @"Post",
            @"confirm.follow.message": @"Apply this follow / join change?",
            @"confirm.follow.verb": @"Continue",
            @"confirm.friend.message": @"Apply this friend-request change?",
            @"confirm.friend.title": @"Confirm friend request",
            @"confirm.like.message": @"Send this reaction?",
            @"confirm.like.title": @"Confirm Like",
            @"confirm.like.verb": @"Like",
            @"confirm.post.message": @"Publish this now?",
            @"confirm.post.title": @"Confirm post",
            @"confirm.post.verb": @"Publish",
            @"confirm.share.message": @"Share this now?",
            @"confirm.share.title": @"Confirm share",
            @"confirm.share.verb": @"Share",
            @"download.appName": @"Facebook Plus",
            @"download.convert.failed": @"Couldn’t convert this video for Photos.\n%@",
            @"download.convert.unsupported": @"This iPhone can’t convert this quality. Try a different one.",
            @"download.error.unknown": @"Unknown error",
            @"download.job.bytes": @"%@ / %@",
            @"download.job.stage.cancelled": @"Stopped",
            @"download.job.stage.converting": @"Converting for Photos…",
            @"download.job.stage.done": @"Saved to Photos",
            @"download.job.stage.failed": @"Download failed",
            @"download.job.stage.fetching": @"Downloading…",
            @"download.job.stage.fetchingBoth": @"Downloading video and audio…",
            @"download.job.stage.queued": @"Waiting…",
            @"download.job.stage.saving": @"Saving to Photos…",
            @"download.manager.activeCount": @"%ld running",
            @"download.manager.cancel": @"Stop",
            @"download.manager.clear": @"Clear",
            @"download.manager.cleared": @"Finished downloads cleared",
            @"download.manager.delete": @"Delete",
            @"download.manager.delete.message": @"“%@” will be removed from the list and deleted from Photos.",
            @"download.manager.delete.title": @"Delete Download?",
            @"download.manager.deleteKept": @"Removed from the list. Photos kept the video.",
            @"download.manager.deleted": @"Download deleted",
            @"download.manager.empty": @"Nothing here yet. Reels and Stories you save show up while they download, and stay until you clear them.",
            @"download.manager.retry": @"Try again",
            @"download.manager.reveal": @"View in Photos",
            @"download.manager.revealFailed": @"Couldn’t open Photos.",
            @"download.manager.revealMissing": @"That item is no longer in Photos.",
            @"download.manager.rowDesc": @"Watch, stop and retry every download.",
            @"download.manager.source.reel": @"Reel",
            @"download.manager.source.story": @"Story",
            @"download.manager.title": @"Download Manager",
            @"download.merge.failed": @"Couldn’t merge this video’s audio and picture.\n%@",
            @"download.merge.progress": @"Merging audio and video…",
            @"download.permission.granted": @"Granted",
            @"download.permission.request": @"Request",
            @"download.permission.title": @"Request Permission",
            @"download.quality.badge.best": @"Best",
            @"download.quality.badge.smallest": @"Smallest",
            @"download.quality.badge.spherical": @"360°",
            @"download.quality.original": @"Original",
            @"download.quality.progressive.hd": @"HD",
            @"download.quality.progressive.sd": @"SD",
            @"download.quality.select.title": @"Select Quality",
            @"download.quality.spherical.detail": @"Full 360° source",
            @"download.quality.spherical.hd": @"360° HD",
            @"download.quality.spherical.sd": @"360° SD",
            @"download.reel.a11y": @"Download Reel",
            @"download.reel.expired": @"This download link has expired. Tap download again.",
            @"download.reel.failed": @"Reel download failed.",
            @"download.reel.failedDetail": @"Reel download failed.\n%@",
            @"download.reel.httpError": @"Facebook CDN returned HTTP %ld.",
            @"download.reel.noLink": @"Couldn’t get this video’s link.",
            @"download.reel.saveFailed": @"Couldn’t save to Photos.\n%@",
            @"download.reel.tmpFailed": @"Couldn’t create the temporary video file.",
            @"download.story.a11y": @"Download Story",
            @"download.story.saved": @"Saved to Photos",
            @"download.stream.audioFailed": @"The audio stream didn’t download.\n%@",
            @"download.stream.videoFailed": @"The picture stream didn’t download.\n%@",
            @"download.toast.finished": @"Download Completed",
            @"download.toast.started": @"Downloading",
            @"fonts.added": @"Font added",
            @"fonts.applied": @"%@ font applied",
            @"fonts.default": @"Default",
            @"fonts.delete.confirm": @"Delete",
            @"fonts.delete.message": @"“%@” will be removed.",
            @"fonts.delete.title": @"Delete Font?",
            @"fonts.deleted": @"Font removed",
            @"fonts.importFailed": @"Couldn’t import the font.",
            @"footer.confirm": @"A prompt appears before the action goes through. Cancel stops it.",
            @"footer.feedClutter": @"Hides the “you may know / should join / for you” units.",
            @"footer.metaplus": @"Preview only. Server-side features will not work.",
            @"footer.plusmode": @"Direct forces the features on outright.\nTrial makes the app simulate an active trial.",
            @"info.developer": @"Developer Name",
            @"info.deviceName": @"Device",
            @"info.fbPlusVersion": @"Facebook Plus Version",
            @"info.fbVersion": @"Facebook Version",
            @"info.github": @"GitHub",
            @"info.iosVersion": @"iOS Version",
            @"info.telegram": @"Telegram Channel",
            @"logs.recordedlines": @"Recorded Lines",
            @"nav.settings": @"Tweak Preference",
            @"reels.hideOverlay.a11y": @"Hide Reel overlay",
            @"reset.confirm": @"Reset",
            @"reset.message": @"Every option returns to its default. This cannot be undone.",
            @"reset.title": @"Reset All Settings",
            @"row.anonstories.desc": @"View stories without sending a read receipt.",
            @"row.anonstories.title": @"Watch Stories Anonymously",
            @"row.appicon.desc": @"Choose an alternate app icon.",
            @"row.appicon.title": @"App Icon",
            @"row.autoclear.title": @"Clear Cache on Launch",
            @"row.cacheschedule.12h": @"12 hours",
            @"row.cacheschedule.24h": @"24 hours",
            @"row.cacheschedule.desc": @"Clears the cache on the first launch after each scheduled time.",
            @"row.cacheschedule.off": @"Off",
            @"row.cacheschedule.title": @"Scheduled Cleanup Every",
            @"row.checkupdate.desc": @"See if a newer version is available.",
            @"row.checkupdate.title": @"Check for Update",
            @"row.clearcache.title": @"Clear Cache Now",
            @"row.confirmcomment.desc": @"Asks before a comment is posted.",
            @"row.confirmcomment.title": @"Confirm Comments",
            @"row.confirmfollow.desc": @"Asks before following a page or joining a group.",
            @"row.confirmfollow.title": @"Confirm Follow / Join",
            @"row.confirmfriend.desc": @"Asks before adding or cancelling a friend request.",
            @"row.confirmfriend.title": @"Confirm Friend Actions",
            @"row.confirmpost.desc": @"Asks before a post is published.",
            @"row.confirmpost.title": @"Confirm Posting",
            @"row.confirmshare.desc": @"Asks before anything is shared.",
            @"row.confirmshare.title": @"Confirm Sharing",
            @"row.disablehdr.desc": @"Shows photos and videos in standard range instead of extra-bright HDR.",
            @"row.disablehdr.title": @"Disable HDR",
            @"row.downloadquality.desc": @"Choose a quality and size before saving, when more than one is available.",
            @"row.downloadquality.title": @"Ask for Quality",
            @"row.downloadreels.desc": @"Show the download button while viewing Reels.",
            @"row.downloadreels.title": @"Download Reels",
            @"row.downloadstories.desc": @"Show the download button while viewing Stories.",
            @"row.downloadstories.title": @"Download Stories",
            @"row.feedlike.desc": @"Asks before sending a like on feed posts and Reels.",
            @"row.feedlike.title": @"Confirm Like",
            @"row.fonts.desc": @"Change the app’s text font.",
            @"row.fonts.title": @"Font",
            @"row.hidesidebaralsometa.title": @"Hide Also from Meta",
            @"row.hidesidebarupgrades.title": @"Hide Upgrades",
            @"row.language.title": @"Language",
            @"row.linksinsafari.desc": @"Opens external links in your default browser instead of the in-app browser.",
            @"row.linksinsafari.title": @"Open Links in Safari",
            @"row.logclear.desc": @"Empty the recorded diagnostic log.",
            @"row.logclear.title": @"Clear Logs",
            @"row.logexport.desc": @"Share the diagnostic log as a text file.",
            @"row.logexport.title": @"Export Logs",
            @"row.logskeep.desc": @"Keep the diagnostic log when the app restarts.",
            @"row.logskeep.title": @"Keep Logs Across Launches",
            @"row.metaplus.desc": @"Preview every paid feature without subscribing.",
            @"row.metaplus.title": @"Enable Facebook Plus",
            @"row.noads.desc": @"Removes ads from the feed, video and stories.",
            @"row.noads.title": @"Remove Ads",
            @"row.noautonext.title": @"Disable Auto-Advance",
            @"row.nocommentbanner.desc": @"Hides the affiliate / product link banner pinned in the comment sheet.",
            @"row.nocommentbanner.title": @"Remove Comment Product Banner",
            @"row.nocommentemojibar.desc": @"Hides the quick reaction emoji strip above the comment box while commenting.",
            @"row.nocommentemojibar.title": @"Remove Comment Quick Emoji Bar",
            @"row.nogroups.title": @"Remove Group Suggestions",
            @"row.nomainstories.desc": @"Hides the main horizontal Stories bar at the very top of the feed.",
            @"row.nomainstories.title": @"Remove Top Stories Tray",
            @"row.nopymk.title": @"Remove People You May Know",
            @"row.norecs.desc": @"Hides algorithmically suggested posts.",
            @"row.norecs.title": @"Remove Recommendations",
            @"row.noreels.title": @"Remove Reels from Feed",
            @"row.noreelsrecommended.desc": @"Hides the full-screen “Recommended” card shown between Reels.",
            @"row.noreelsrecommended.title": @"Remove Reels Recommended Card",
            @"row.nostories.desc": @"Hides inline story cards and ephemeral story recommendations from the feed.",
            @"row.nostories.title": @"Remove Stories from Feed",
            @"row.nostorypymk.desc": @"Removes “people you may know” from the story tray.",
            @"row.nostorypymk.title": @"Hide Story Suggestions",
            @"row.nosuggestedpages.title": @"Remove Suggested Pages",
            @"row.nosurveys.desc": @"Hides the “are you interested in this post?” cards.",
            @"row.nosurveys.title": @"Remove Survey Prompts",
            @"row.nothreads.desc": @"Hides the “discover new threads” card.",
            @"row.nothreads.title": @"Remove Threads Promo",
            @"row.oled.desc": @"Turns the whole app true black.",
            @"row.oled.title": @"OLED Dark Mode",
            @"row.oleddividers.desc": @"Keeps the faint lines between posts in OLED mode. Turn off for a fully black feed.",
            @"row.oleddividers.title": @"Show Post Dividers",
            @"row.oledgreydiag.desc": @"Logs large surfaces OLED left grey, for bug reports. Diagnostic builds only.",
            @"row.oledgreydiag.title": @"Log Grey Surfaces",
            @"row.plusmode.desc": @"How the Plus features are unlocked. If one does not work, try the other.",
            @"row.plusmode.direct": @"Direct hook",
            @"row.plusmode.title": @"Unlock Method",
            @"row.plusmode.trial": @"Trial",
            @"row.reset.title": @"Reset All Settings",
            @"row.suspend.desc": @"Force-close Facebook; reopen it to apply changes.",
            @"row.suspend.title": @"Suspend App",
            @"row.welcome.title": @"Show Welcome Screen",
            @"save.photos.denied": @"Facebook Plus needs permission to add to Photos. Turn it on in Settings.",
            @"toast.cacheCleared": @"Cache cleared",
            @"toast.logCleared": @"Logs cleared.",
            @"toast.logEmpty": @"No logs recorded yet.",
            @"toast.settingsReset": @"Settings reset",
            @"update.failed": @"Couldn't check for updates.",
            @"update.github": @"Download from GitHub",
            @"update.later": @"Later",
            @"update.nochangelog": @"No changelog provided for this release.",
            @"update.subtitle": @"Version %@ is now available.",
            @"update.telegram": @"Download from Telegram",
            @"update.title": @"Update Available",
            @"update.uptodate": @"You're on the latest version.",
            @"update.whatsnew": @"What's New",
            @"vp9.error.badArguments": @"The video or save location was missing.",
            @"vp9.error.cancelled": @"Converting was cancelled.",
            @"vp9.error.encoder": @"This iPhone wouldn’t accept these encoder settings.",
            @"vp9.error.finalize": @"The converted file couldn’t be finished.",
            @"vp9.error.mismatch": @"The decoded video didn’t match its track.",
            @"vp9.error.noFrames": @"No video frames could be decoded.",
            @"vp9.error.output": @"The output file couldn’t be created.",
            @"vp9.error.read": @"Reading the downloaded video failed.",
            @"vp9.error.setup": @"The video couldn’t be opened for reading.",
            @"vp9.error.tracks": @"The output file wouldn’t accept these tracks.",
            @"vp9.error.unavailable": @"This iPhone can’t convert this video.",
            @"vp9.error.undecodable": @"This video couldn’t be read on this iPhone.",
            @"vp9.error.unreadable": @"The downloaded video couldn’t be read.",
            @"vp9.error.write": @"The encoder rejected a frame.",
        };
    });
    return strings;
}

static NSDictionary<NSString *, NSString *> *FBPEmbeddedVIStrings(void) {
    static NSDictionary *strings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        strings = @{
            @"alert.metaplus.confirm": @"Bật",
            @"alert.metaplus.message": @"Tùy chọn này mở khóa các tính năng trả phí chỉ để xem trước. Nếu bạn sử dụng tính năng gửi dữ liệu đến máy chủ Facebook (chẳng hạn như thả cảm xúc kim cương hoặc tim trên tin), tài khoản của bạn có thể bị tạm khóa.",
            @"alert.metaplus.title": @"Bật Facebook Plus?",
            @"appicon.applied": @"Đã áp dụng biểu tượng %@",
            @"appicon.default": @"Mặc định",
            @"appicon.error.failed": @"Không thể thay đổi biểu tượng.",
            @"appicon.error.unsupported": @"Ứng dụng này không cho phép thay đổi biểu tượng.",
            @"cat.ads.summary": @"Xóa quảng cáo, đề xuất và nội dung rối",
            @"cat.ads.title": @"Quảng cáo & Bảng tin",
            @"cat.appearance.summary": @"Chế độ tối OLED và biểu tượng ứng dụng",
            @"cat.appearance.title": @"Giao diện",
            @"cat.confirm.summary": @"Hỏi trước khi thao tác nhầm",
            @"cat.confirm.title": @"Xác nhận",
            @"cat.downloads.summary": @"Lưu Reels và tin",
            @"cat.downloads.title": @"Tải xuống",
            @"cat.general.summary": @"Liên kết, ngôn ngữ, bộ nhớ đệm và khác",
            @"cat.general.title": @"Chung",
            @"cat.logs.summary": @"Nhật ký chẩn đoán",
            @"cat.logs.title": @"Nhật ký",
            @"cat.plus.summary": @"Xem trước tính năng trả phí",
            @"cat.plus.title": @"Facebook Plus",
            @"cat.sidebar.summary": @"Dọn gọn menu bên trái",
            @"cat.sidebar.title": @"Menu bên",
            @"cat.stories.summary": @"Ẩn thanh tin, xem ẩn danh",
            @"cat.stories.title": @"Tin",
            @"common.cancel": @"Hủy",
            @"common.confirm": @"Xác nhận",
            @"common.ok": @"OK",
            @"confirm.comment.message": @"Đăng bình luận này ngay bây giờ?",
            @"confirm.comment.title": @"Đăng bình luận?",
            @"confirm.comment.verb": @"Đăng",
            @"confirm.follow.message": @"Thực hiện thao tác theo dõi / tham gia này?",
            @"confirm.follow.verb": @"Tiếp tục",
            @"confirm.friend.message": @"Thực hiện thao tác lời mời kết bạn này?",
            @"confirm.friend.title": @"Xác nhận lời mời kết bạn",
            @"confirm.like.message": @"Gửi biểu cảm này?",
            @"confirm.like.title": @"Xác nhận lượt thích",
            @"confirm.like.verb": @"Thích",
            @"confirm.post.message": @"Đăng ngay bây giờ?",
            @"confirm.post.title": @"Xác nhận đăng bài",
            @"confirm.post.verb": @"Đăng",
            @"confirm.share.message": @"Chia sẻ ngay bây giờ?",
            @"confirm.share.title": @"Xác nhận chia sẻ",
            @"confirm.share.verb": @"Chia sẻ",
            @"download.appName": @"Facebook Plus",
            @"download.convert.failed": @"Không thể chuyển đổi video này cho Ảnh.\n%@",
            @"download.convert.unsupported": @"iPhone này không chuyển đổi được chất lượng này. Hãy chọn mức khác.",
            @"download.error.unknown": @"Lỗi không xác định",
            @"download.job.bytes": @"%@ / %@",
            @"download.job.stage.cancelled": @"Đã dừng",
            @"download.job.stage.converting": @"Đang chuyển đổi cho Ảnh…",
            @"download.job.stage.done": @"Đã lưu vào Photos",
            @"download.job.stage.failed": @"Tải xuống thất bại",
            @"download.job.stage.fetching": @"Đang tải…",
            @"download.job.stage.fetchingBoth": @"Đang tải hình và tiếng…",
            @"download.job.stage.queued": @"Đang chờ…",
            @"download.job.stage.saving": @"Đang lưu vào Photos…",
            @"download.manager.activeCount": @"%ld đang tải",
            @"download.manager.cancel": @"Dừng",
            @"download.manager.clear": @"Xoá",
            @"download.manager.cleared": @"Đã xoá các lượt tải đã xong",
            @"download.manager.delete": @"Xoá",
            @"download.manager.delete.message": @"“%@” sẽ bị xóa khỏi danh sách và xóa khỏi ứng dụng Ảnh.",
            @"download.manager.delete.title": @"Xoá mục đã tải?",
            @"download.manager.deleteKept": @"Đã gỡ khỏi danh sách. Ảnh vẫn giữ video.",
            @"download.manager.deleted": @"Đã xoá mục tải xuống",
            @"download.manager.empty": @"Chưa có gì ở đây. Reels và tin bạn lưu sẽ hiện trong lúc tải và ở lại đến khi bạn xoá.",
            @"download.manager.retry": @"Thử lại",
            @"download.manager.reveal": @"Xem trong Photos",
            @"download.manager.revealFailed": @"Không mở được Photos.",
            @"download.manager.revealMissing": @"Mục đó không còn trong Photos.",
            @"download.manager.rowDesc": @"Theo dõi, dừng hoặc thử lại từng lượt tải.",
            @"download.manager.source.reel": @"Reel",
            @"download.manager.source.story": @"Tin",
            @"download.manager.title": @"Trình quản lý tải xuống",
            @"download.merge.failed": @"Không thể ghép âm thanh và hình ảnh của video này.\n%@",
            @"download.merge.progress": @"Đang ghép âm thanh và hình ảnh…",
            @"download.permission.granted": @"Đã cấp",
            @"download.permission.request": @"Yêu cầu",
            @"download.permission.title": @"Yêu cầu quyền",
            @"download.quality.badge.best": @"Tốt nhất",
            @"download.quality.badge.smallest": @"Nhỏ nhất",
            @"download.quality.badge.spherical": @"360°",
            @"download.quality.original": @"Bản gốc",
            @"download.quality.progressive.hd": @"HD",
            @"download.quality.progressive.sd": @"SD",
            @"download.quality.select.title": @"Chọn chất lượng",
            @"download.quality.spherical.detail": @"Nguồn 360° đầy đủ",
            @"download.quality.spherical.hd": @"360° HD",
            @"download.quality.spherical.sd": @"360° SD",
            @"download.reel.a11y": @"Tải Reel",
            @"download.reel.expired": @"Link tải này đã hết hạn. Hãy nhấn tải lại.",
            @"download.reel.failed": @"Tải Reel thất bại.",
            @"download.reel.failedDetail": @"Tải Reel thất bại.\n%@",
            @"download.reel.httpError": @"Facebook CDN trả HTTP %ld.",
            @"download.reel.noLink": @"Chưa lấy được link của video này.",
            @"download.reel.saveFailed": @"Không lưu được vào Photos.\n%@",
            @"download.reel.tmpFailed": @"Không tạo được file video tạm.",
            @"download.story.a11y": @"Tải Story",
            @"download.story.saved": @"Đã lưu vào Photos",
            @"download.stream.audioFailed": @"Không tải được luồng âm thanh.\n%@",
            @"download.stream.videoFailed": @"Không tải được luồng hình ảnh.\n%@",
            @"download.toast.finished": @"Đã tải xuống xong",
            @"download.toast.started": @"Đang tải xuống",
            @"fonts.added": @"Đã thêm phông chữ",
            @"fonts.applied": @"Đã áp dụng phông chữ %@",
            @"fonts.default": @"Mặc định",
            @"fonts.delete.confirm": @"Xóa",
            @"fonts.delete.message": @"“%@” sẽ bị xóa.",
            @"fonts.delete.title": @"Xóa phông chữ?",
            @"fonts.deleted": @"Đã xóa phông chữ",
            @"fonts.importFailed": @"Không thể nhập phông chữ.",
            @"footer.confirm": @"Một lời nhắc xuất hiện trước khi thao tác diễn ra. Hủy sẽ dừng lại.",
            @"footer.feedClutter": @"Ẩn các mục “Những người bạn có thể biết / Nhóm nên tham gia / Dành cho bạn” trên bảng tin.",
            @"footer.metaplus": @"Chỉ xem trước. Các tính năng phía máy chủ sẽ không hoạt động.",
            @"footer.plusmode": @"Trực tiếp kích hoạt tính năng ngay lập tức.\nDùng thử mô phỏng thời gian dùng thử đang hoạt động trong ứng dụng.",
            @"info.developer": @"Nhà phát triển",
            @"info.deviceName": @"Thiết bị",
            @"info.fbPlusVersion": @"Phiên bản Facebook Plus",
            @"info.fbVersion": @"Phiên bản Facebook",
            @"info.github": @"GitHub",
            @"info.iosVersion": @"Phiên bản iOS",
            @"info.telegram": @"Kênh Telegram",
            @"logs.recordedlines": @"Số dòng đã ghi",
            @"nav.settings": @"Tùy chọn tinh chỉnh",
            @"reels.hideOverlay.a11y": @"Ẩn lớp phủ Reel",
            @"reset.confirm": @"Đặt lại",
            @"reset.message": @"Mọi tùy chọn sẽ trở về mặc định. Không thể hoàn tác thao tác này.",
            @"reset.title": @"Đặt lại tất cả cài đặt",
            @"row.anonstories.desc": @"Xem tin mà không gửi xác nhận đã đọc.",
            @"row.anonstories.title": @"Xem tin ẩn danh",
            @"row.appicon.desc": @"Chọn biểu tượng ứng dụng thay thế.",
            @"row.appicon.title": @"Biểu tượng ứng dụng",
            @"row.autoclear.title": @"Xóa bộ nhớ đệm khi khởi chạy",
            @"row.cacheschedule.12h": @"12 giờ",
            @"row.cacheschedule.24h": @"24 giờ",
            @"row.cacheschedule.desc": @"Xoá bộ nhớ đệm trong lần mở đầu tiên sau mỗi mốc giờ đã định.",
            @"row.cacheschedule.off": @"Tắt",
            @"row.cacheschedule.title": @"Dọn theo lịch mỗi",
            @"row.checkupdate.desc": @"Xem có phiên bản mới hơn không.",
            @"row.checkupdate.title": @"Kiểm tra cập nhật",
            @"row.clearcache.title": @"Xóa bộ nhớ đệm ngay",
            @"row.confirmcomment.desc": @"Hỏi trước khi đăng một bình luận.",
            @"row.confirmcomment.title": @"Xác nhận bình luận",
            @"row.confirmfollow.desc": @"Hỏi trước khi theo dõi một trang hoặc tham gia một nhóm.",
            @"row.confirmfollow.title": @"Xác nhận theo dõi / tham gia",
            @"row.confirmfriend.desc": @"Hỏi trước khi gửi hoặc hủy lời mời kết bạn.",
            @"row.confirmfriend.title": @"Xác nhận thao tác kết bạn",
            @"row.confirmpost.desc": @"Hỏi trước khi đăng một bài viết.",
            @"row.confirmpost.title": @"Xác nhận đăng bài",
            @"row.confirmshare.desc": @"Hỏi trước khi chia sẻ bất cứ điều gì.",
            @"row.confirmshare.title": @"Xác nhận chia sẻ",
            @"row.disablehdr.desc": @"Hiển thị ảnh và video ở dải chuẩn thay vì HDR quá sáng.",
            @"row.disablehdr.title": @"Tắt HDR",
            @"row.downloadquality.desc": @"Chọn chất lượng và dung lượng trước khi lưu, khi có nhiều hơn một.",
            @"row.downloadquality.title": @"Hỏi chất lượng",
            @"row.downloadreels.desc": @"Hiện nút tải xuống khi xem Reels.",
            @"row.downloadreels.title": @"Tải Reels",
            @"row.downloadstories.desc": @"Hiện nút tải xuống khi xem Story.",
            @"row.downloadstories.title": @"Tải Story",
            @"row.feedlike.desc": @"Yêu cầu xác nhận trước khi gửi lượt thích trên bảng tin và Reels.",
            @"row.feedlike.title": @"Xác nhận lượt thích",
            @"row.fonts.desc": @"Đổi phông chữ văn bản của ứng dụng.",
            @"row.fonts.title": @"Phông chữ",
            @"row.hidesidebaralsometa.title": @"Ẩn “Sản phẩm khác từ Meta”",
            @"row.hidesidebarupgrades.title": @"Ẩn nâng cấp",
            @"row.language.title": @"Ngôn ngữ",
            @"row.linksinsafari.desc": @"Mở liên kết ngoài trong trình duyệt mặc định thay vì trình duyệt trong ứng dụng.",
            @"row.linksinsafari.title": @"Mở liên kết trong Safari",
            @"row.logclear.desc": @"Xóa toàn bộ nhật ký chẩn đoán đã lưu.",
            @"row.logclear.title": @"Xóa nhật ký",
            @"row.logexport.desc": @"Chia sẻ nhật ký chẩn đoán dưới dạng tệp văn bản.",
            @"row.logexport.title": @"Xuất nhật ký",
            @"row.logskeep.desc": @"Giữ lại nhật ký chẩn đoán sau khi ứng dụng khởi động lại.",
            @"row.logskeep.title": @"Giữ nhật ký khi khởi động lại",
            @"row.metaplus.desc": @"Xem trước mọi tính năng trả phí mà không cần đăng ký.",
            @"row.metaplus.title": @"Bật Facebook Plus",
            @"row.noads.desc": @"Xóa quảng cáo khỏi bảng tin, video và tin.",
            @"row.noads.title": @"Xóa quảng cáo",
            @"row.noautonext.title": @"Tắt tự động chuyển tiếp",
            @"row.nocommentbanner.desc": @"Ẩn biểu ngữ liên kết tiếp thị / sản phẩm được ghim trong trang bình luận.",
            @"row.nocommentbanner.title": @"Xóa biểu ngữ sản phẩm trong bình luận",
            @"row.nocommentemojibar.desc": @"Ẩn dải icon biểu cảm nhanh phía trên ô nhập chữ khi đang bình luận.",
            @"row.nocommentemojibar.title": @"Chặn hàng quick icon khi bình luận",
            @"row.nogroups.title": @"Xóa đề xuất nhóm",
            @"row.nomainstories.desc": @"Ẩn thanh tin chính ở đầu bảng tin.",
            @"row.nomainstories.title": @"Xóa thanh tin đầu bảng tin",
            @"row.nopymk.title": @"Ẩn “Những người bạn có thể biết”",
            @"row.norecs.desc": @"Ẩn các bài viết được đề xuất theo thuật toán.",
            @"row.norecs.title": @"Xóa đề xuất",
            @"row.noreels.title": @"Xóa Reels khỏi bảng tin",
            @"row.noreelsrecommended.desc": @"Ẩn thẻ toàn màn hình “Được đề xuất” giữa các thước phim Reels.",
            @"row.noreelsrecommended.title": @"Ẩn thẻ Đề xuất trong Reels",
            @"row.nostories.desc": @"Ẩn các thẻ tin đơn lẻ và gợi ý tin khỏi bảng tin.",
            @"row.nostories.title": @"Xóa tin khỏi bảng tin",
            @"row.nostorypymk.desc": @"Xóa mục “Những người bạn có thể biết” khỏi khay tin story.",
            @"row.nostorypymk.title": @"Ẩn đề xuất tin",
            @"row.nosuggestedpages.title": @"Xóa Trang được đề xuất",
            @"row.nosurveys.desc": @"Ẩn các thẻ khảo sát “Bạn có quan tâm đến bài viết này không?”.",
            @"row.nosurveys.title": @"Xóa thẻ khảo sát",
            @"row.nothreads.desc": @"Ẩn thẻ quảng bá Threads.",
            @"row.nothreads.title": @"Xóa quảng bá Threads",
            @"row.oled.desc": @"Chuyển toàn bộ ứng dụng sang màu đen thực sự.",
            @"row.oled.title": @"Chế độ tối OLED",
            @"row.oleddividers.desc": @"Giữ các đường mảnh giữa các bài viết ở chế độ OLED. Tắt để có bảng tin đen hoàn toàn.",
            @"row.oleddividers.title": @"Hiện đường phân cách bài viết",
            @"row.plusmode.desc": @"Cách mở khóa các tính năng Plus. Nếu cách này không hiệu quả, hãy thử cách còn lại.",
            @"row.plusmode.direct": @"Hook trực tiếp",
            @"row.plusmode.title": @"Cách mở khóa",
            @"row.plusmode.trial": @"Dùng thử",
            @"row.reset.title": @"Đặt lại tất cả cài đặt",
            @"row.suspend.desc": @"Buộc đóng Facebook; mở lại để áp dụng thay đổi.",
            @"row.suspend.title": @"Thoát ứng dụng",
            @"row.welcome.title": @"Hiển thị màn hình chào mừng",
            @"save.photos.denied": @"Facebook Plus cần quyền để thêm vào Ảnh. Hãy bật trong Cài đặt.",
            @"toast.cacheCleared": @"Đã xóa bộ nhớ đệm",
            @"toast.logCleared": @"Đã xóa nhật ký.",
            @"toast.logEmpty": @"Chưa có nhật ký nào được ghi.",
            @"toast.settingsReset": @"Đã đặt lại cài đặt",
            @"update.failed": @"Không thể kiểm tra cập nhật.",
            @"update.github": @"Tải từ GitHub",
            @"update.later": @"Để sau",
            @"update.nochangelog": @"Không có nhật ký thay đổi cho bản phát hành này.",
            @"update.subtitle": @"Phiên bản %@ hiện đã có.",
            @"update.telegram": @"Tải từ Telegram",
            @"update.title": @"Đã có bản cập nhật",
            @"update.uptodate": @"Bạn đang dùng phiên bản mới nhất.",
            @"update.whatsnew": @"Có gì mới",
            @"vp9.error.badArguments": @"Thiếu video hoặc vị trí lưu.",
            @"vp9.error.cancelled": @"Đã hủy chuyển đổi.",
            @"vp9.error.encoder": @"iPhone này không chấp nhận các thiết lập mã hóa này.",
            @"vp9.error.finalize": @"Không hoàn tất được file đã chuyển đổi.",
            @"vp9.error.mismatch": @"Video đã giải mã không khớp với track của nó.",
            @"vp9.error.noFrames": @"Không giải mã được khung hình nào của video.",
            @"vp9.error.output": @"Không tạo được file đầu ra.",
            @"vp9.error.read": @"Đọc video đã tải thất bại.",
            @"vp9.error.setup": @"Không mở được video để đọc.",
            @"vp9.error.tracks": @"File đầu ra không chấp nhận các track này.",
            @"vp9.error.unavailable": @"iPhone này không chuyển đổi được video này.",
            @"vp9.error.undecodable": @"Không đọc được video này trên iPhone này.",
            @"vp9.error.unreadable": @"Không đọc được video đã tải.",
            @"vp9.error.write": @"Bộ mã hóa đã từ chối một khung hình.",
        };
    });
    return strings;
}

static NSDictionary<NSString *, NSString *> *FBPStringsForLanguage(NSString *language) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });

    if (language.length == 0 || [language containsString:@"/"] || [language containsString:@".."]) language = @"Base";

    @synchronized(cache) {
        NSDictionary *strings = cache[language];
        if (strings) return strings;

        NSString *path = [NSBundle.fbp_resourceBundle pathForResource:@"Localizable"
                                                               ofType:@"strings"
                                                          inDirectory:nil
                                                      forLocalization:language];
        NSString *direct = [NSBundle.fbp_resourceBundle.bundlePath stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.lproj/Localizable.strings", language]];
        strings = [NSDictionary dictionaryWithContentsOfFile:direct];
        if (!strings && path) strings = [NSDictionary dictionaryWithContentsOfFile:path];
        if (!strings) strings = @{};   // negative-cache so a missing file is not re-probed
        cache[language] = strings;
        return strings;
    }
}

NSString *FBPLocalizedString(NSString *key) {
    if (key.length == 0) return key;
    NSString *language = [FBPPrefs.shared stringForKey:FBPKeyLanguage];

    if (language.length == 0 || [language isEqualToString:@"system"] || [language isEqualToString:@"auto"]) {
        language = NSLocale.preferredLanguages.firstObject ?: @"Base";
    }
    if ([language.lowercaseString hasPrefix:@"vi"]) language = @"vi";
    if ([language.lowercaseString hasPrefix:@"en"]) language = @"Base";
    if (NSBundle.fbp_resourceBundle == NSBundle.mainBundle) {
        NSString *embedded = [language isEqualToString:@"vi"] ? FBPEmbeddedVIStrings()[key] : nil;
        return embedded ?: FBPEmbeddedBaseStrings()[key] ?: key;
    }
    NSString *value = FBPStringsForLanguage(language)[key];
    if (value && ![value isEqualToString:key]) return value;
    if ([language isEqualToString:@"vi"]) {
        value = FBPEmbeddedVIStrings()[key];
        if (value) return value;
    }
    value = FBPStringsForLanguage(@"Base")[key];
    if (value && ![value isEqualToString:key]) return value;
    return FBPEmbeddedBaseStrings()[key] ?: key;
}

UIFont *FBPFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    if (@available(iOS 13.0, *)) {
        UIFontDescriptor *rounded = [base.fontDescriptor
            fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
        if (rounded) return [UIFont fontWithDescriptor:rounded size:size];
    }
    return base;
}

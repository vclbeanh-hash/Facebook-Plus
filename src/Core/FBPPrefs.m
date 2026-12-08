// Preference store implementation. Registers default values at launch and posts
// a change notification on commit.

#import "FBPPrefs.h"

static NSString *const kSuiteName = @"com.shajon.fbplus";

@implementation FBPPrefs {
    NSUserDefaults *_defaults;
}

+ (FBPPrefs *)shared {
    static FBPPrefs *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[self alloc] init]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuiteName];
        NSDictionary *saved=[_defaults persistentDomainForName:kSuiteName] ?: @{};
        // Preserve effective settings from versions with the hidden master gate.
        if (![saved[@"lemStudioIndependentV1"] boolValue]) {
            BOOL oldOn=[saved[@"lemStudioEnabled"] boolValue];
            BOOL oldSakura=oldOn && (saved[@"lemStudioSakura"] ? [saved[@"lemStudioSakura"] boolValue] : YES);
            BOOL oldPink=oldOn && (saved[@"lemStudioPink"] ? [saved[@"lemStudioPink"] boolValue] : YES);
            [_defaults setBool:oldSakura forKey:@"lemStudioSakura"];
            [_defaults setBool:oldPink && !oldSakura forKey:@"lemStudioPink"];
            [_defaults setBool:oldOn && (saved[@"lemStudioBranding"] ? [saved[@"lemStudioBranding"] boolValue] : YES) forKey:@"lemStudioBranding"];
            if (!oldOn) {
                [_defaults setDouble:0 forKey:@"lemStudioMotion"];
                [_defaults setBool:NO forKey:@"lemStudioRotate"];
            }
            if (!oldSakura) [_defaults setBool:NO forKey:@"lemSakuraPetals"];
            [_defaults setBool:YES forKey:@"lemStudioIndependentV1"];
        }
        // Pure Edition: clear old seasonal flags even on upgrades.
        for (NSString *key in @[@"lemStudioSakura", @"lemStudioPink", @"lemSakuraPetals",
                                @"lemSakuraAccent", @"lemStudioBranding", @"lemStudioRotate"]) {
            [_defaults setBool:NO forKey:key];
        }
        [_defaults setDouble:0 forKey:@"lemStudioMotion"];
        // Retire the legacy live name-decoration controls in the preview-only edition.
        [_defaults setBool:NO forKey:@"lemProfileDecorationEnabled"];
        [_defaults setBool:NO forKey:@"lemBadgeEverywhere"];
        [_defaults setBool:NO forKey:@"lemOpticalDecorationEnabled"];
        [_defaults removeObjectForKey:@"lemBadgeEmoji"];
        [_defaults removeObjectForKey:@"lemBadgePreviewImage"];
        [_defaults registerDefaults:[self.class defaultValues]];
    }
    return self;
}

+ (NSDictionary<NSString *, id> *)defaultValues {
    // Every feature ships enabled, so the tweak works out of the box; the user
    // turns off whatever they do not want. Only onboarding state starts off.
    return @{
        FBPKeyNoAds            : @YES,
        FBPKeyNoRecs           : @YES,
        FBPKeyNoPYMK           : @YES,
        FBPKeyNoReels          : @YES,
        FBPKeyNoStories        : @YES,
        // Off: the tray is the one piece of feed clutter people often want,
        // so removing it is opt-in rather than something an update does.
        FBPKeyNoMainStories    : @NO,
        FBPKeyNoStoryPYMK      : @YES,
        FBPKeyNoThreads        : @YES,
        FBPKeyNoGroupSuggestions : @YES,
        FBPKeyNoSuggestedPages : @YES,
        FBPKeyNoSurveys        : @YES,
        FBPKeyNoCommentProductBanner : @YES,
        FBPKeyNoCommentEmojiBar : @YES,
        FBPKeyNoReelsRecommended : @YES,
        FBPKeyConfirmComment   : @NO,
        FBPKeyConfirmFriend    : @NO,
        FBPKeyConfirmShare     : @YES,
        FBPKeyConfirmFollow    : @NO,
        FBPKeyConfirmPost      : @NO,
        FBPKeyReelsDownloaderEnabled : @YES,
        FBPKeyStoryDownloaderEnabled : @YES,
        FBPKeyDownloadQualityPicker : @YES,
        FBPKeyReelsHideOverlay : @YES,
        FBPKeyAnonymousStories : @YES,
        FBPKeyNoAutoNext       : @YES,
        FBPKeyFeedLike         : @YES,
        FBPKeyOLED             : @YES,
        FBPKeyOLEDDividers     : @YES,
        // Off by default: both hide a whole left-menu section, and a section
        // whose run cannot be bounded took the rest of the menu with it.
        FBPKeyHideSidebarUpgrades     : @NO,
        FBPKeyHideSidebarAlsoFromMeta : @NO,
        FBPKeyGlassTabBar      : @NO,
        FBPKeyDisableHDR       : @YES,
        // Off by default: this unlocks Facebook's paid subscriber UI (and the
        // Meta AI quotas) for preview, so it stays a deliberate opt-in rather
        // than something installing the tweak silently switches on.
        FBPKeyMetaPlus         : @NO,
        // "direct" forces the reveal gate outright; "trial" makes the app believe
        // an active Facebook Plus trial is running. Default direct — the most
        // reliable reveal.
        FBPKeyMetaPlusMode     : @"direct",
        FBPKeyLinksInSafari    : @YES,
        // The diagnostic log is kept across launches by default; everything the
        // tweak does is captured into it, so there are no per-feature log toggles.
        FBPKeyLogsKeep         : @NO,
        FBPKeyOLEDGreyDiag     : @NO,
        FBPKeyKeychainRebind   : @YES,
        FBPKeyNotifClientSync  : @YES,
        FBPKeyNotifyUpdates    : @NO,
        // Off: sweeping on every launch makes a cold start of every start, and
        // the schedule below covers the same ground without that cost.
        FBPKeyAutoClearCache   : @NO,
        // "off", "12" or "24": the UTC clock times an automatic sweep runs at.
        // A day is enough to keep the caches from growing without throwing
        // away what the app just prefetched.
        FBPKeyCacheSchedule    : @"24",
        FBPKeyIntroduced       : @YES,
        FBPKeyLanguage         : @"vi",
        @"lemGlassEnabled"     : @YES,
        @"lemGlassTransparency": @0.70,
        @"lemGlassElastic": @YES,
        @"lemGlassAutoCompact": @YES,
        @"lemGlassHeader": @YES,
        @"lemGlassSecondaryHeaders": @YES,
        @"lemGlassReelsControls": @YES,
        @"lemFullGlass": @NO,
        @"lemLocalCheck": @NO,
        @"lemLocalCheckName": @"",
        @"lemOpticalHighlights": @YES,
        @"lemGraphicsSafeMode": @NO,
        @"lemThermalGuard": @YES,
        @"lemAnalyzerSnapshotsV1": @"",
        @"lemSmartPerformance" : @YES,
        @"lemPureGlass"        : @YES,
        @"lemGlassComments"    : @NO,
        @"lemHideReelsTab"     : @NO,
        @"lemHideGroupsTab"    : @NO,
        @"lemHideMarketplaceTab": @NO,
        @"lemHideFriendsTab"   : @NO,
        @"lemFaceIDLock"       : @NO,
        @"lemStudioIndependentV1": @YES,
        @"lemStudioPink": @NO,
        @"lemStudioSakura": @NO,
        @"lemThemeName": @"Sakura",
        @"lemThemeBase": @"#160E18",
        @"lemThemeCard": @"#251925",
        @"lemSakuraAccent": @NO,
        @"lemSakuraPetals": @NO,
        @"lemSakuraFlowerStyle": @0,
        @"lemSakuraDensity": @1,
        @"lemStudioColor": @"#FF79B0",
        @"lemStudioBranding": @NO,
        @"lemStudioBrand": @"lembook",
        @"lemStudioMotion": @0,
        @"lemStudioSpeed": @1.0,
        @"lemStudioRotate": @NO,
        @"lemStudioSequence": @"🐰 🌸 🦋 💖",
        @"lemOpticalBadgeColor": @0,
        @"lemOpticalBadgeSize": @16,
        @"lemOpticalDecorationEnabled": @NO,
        @"lemOpticalDecorationName": @"",
        @"lemBadgePreviewIndex": @0,
        @"lemBadgePreviewPalette": @0,
        @"lemBadgePreviewSize" : @19,
        @"lemBadgePreviewGlow" : @NO,
        @"lemBadgeEmoji"       : @"",
        @"lemBadgePreviewImage": @"",
        @"lemBadgeGap"         : @14,
        @"lemBadgeVertical"    : @0,
        @"lemProfileDecorationEnabled": @NO,
        @"lemBadgeEverywhere": @NO,
        @"lemProfileDecorationName": @"",
    };
}

- (BOOL)boolForKey:(NSString *)key {
    return [_defaults boolForKey:key];
}

- (void)setBool:(BOOL)value forKey:(NSString *)key {
    [_defaults setBool:value forKey:key];
}

- (double)doubleForKey:(NSString *)key {
    return [_defaults doubleForKey:key];
}

- (void)setDouble:(double)value forKey:(NSString *)key {
    [_defaults setDouble:value forKey:key];
}

- (NSString *)stringForKey:(NSString *)key {
    id value = [_defaults objectForKey:key];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

- (void)setString:(NSString *)value forKey:(NSString *)key {
    if (value) {
        [_defaults setObject:value forKey:key];
    } else {
        [_defaults removeObjectForKey:key];
    }
}

- (void)commit {
    [_defaults synchronize];
    [NSNotificationCenter.defaultCenter
        postNotificationName:FBPSettingsDidChangeNotification
                      object:nil];
}

- (void)resetToDefaults {
    BOOL introduced = [self boolForKey:FBPKeyIntroduced];
    [_defaults removePersistentDomainForName:kSuiteName];
    [_defaults registerDefaults:[self.class defaultValues]];
    [_defaults setBool:introduced forKey:FBPKeyIntroduced];
    [_defaults setBool:YES forKey:@"lemStudioIndependentV1"];
    [self commit];
}

@end

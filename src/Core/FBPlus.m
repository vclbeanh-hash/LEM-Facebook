// Definitions of the shared constants declared in FBPlus.h: notification
// names, preference keys, and Facebook accessibility identifiers.

#define FBP_PLAIN_RUNTIME
#undef class_getInstanceMethod
#undef class_getClassMethod
#import "FBPlus.h"

#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>

// Read from the method lists, never resolved. An installer runs from a dyld
// initializer, before main, and -instancesRespondToSelector: or
// class_getInstanceMethod resolves through lookUpImpOrForward, which runs the
// class's +initialize. +[UIScreen initialize] waits on a UIKit dispatch_once
// that cannot complete until the app has started, so the launch parks there
// until the watchdog kills it at twenty seconds. Reported on iOS 16.3.1, and
// again on 17.1.1 from the telemetry installer.
// Others follow from it: any class made from one of UIKit's is started together
// with its parents. So every lookup of the installers comes through here.
static _Atomic BOOL gFBPStarted;
void FBPAppHasStarted(void) { atomic_store(&gFBPStarted, YES); }

static Method FBPReadMethod(Class cls, SEL sel, BOOL *own) {
    for (Class c = cls; c; c = class_getSuperclass(c)) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(c, &count), found = NULL;
        for (unsigned int i = 0; i < count && !found; i++) {
            if (method_getName(methods[i]) == sel) found = methods[i];
        }
        free(methods);
        if (found) { *own = c == cls; return found; }
    }
    return NULL;
}

Method FBPFindMethod(Class cls, SEL sel) {
    if (!cls || !sel) return NULL;
    if (atomic_load(&gFBPStarted)) return class_getInstanceMethod(cls, sel);
    // The installers run again for each of the hundreds of images dyld reports, so the
    // answers are kept until the app runs. One found in a parent is not: a hook may since
    // have given the class a method of its own.
    enum { kSlots = 1024 };
    static struct { const void *cls; SEL sel; Method method; } kept[kSlots];
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    uintptr_t key = ((uintptr_t)cls >> 4) * 31 + ((uintptr_t)sel_getName(sel) >> 1);
    NSUInteger slot = (key ^ (key >> 13)) % kSlots;
    os_unfair_lock_lock(&lock);
    BOOL hit = kept[slot].cls == (__bridge const void *)cls && kept[slot].sel == sel;
    Method method = kept[slot].method;
    os_unfair_lock_unlock(&lock);
    if (hit) return method;
    BOOL own = NO;
    method = FBPReadMethod(cls, sel, &own);
    if (method && !own) return method;
    os_unfair_lock_lock(&lock);
    kept[slot].cls = (__bridge const void *)cls;
    kept[slot].sel = sel;
    kept[slot].method = method;
    os_unfair_lock_unlock(&lock);
    return method;
}

BOOL FBPClassDefinesSelector(Class cls, SEL sel) { return FBPFindMethod(cls, sel) != NULL; }

BOOL FBPClassIsKind(Class cls, const char *base) {
    Class wanted = objc_getClass(base);
    if (!wanted) return NO;
    for (Class c = cls; c; c = class_getSuperclass(c)) if (c == wanted) return YES;
    return NO;
}

// Shared latch: a confirmation is on screen. Both confirmation paths read and
// set this so a second prompt never stacks on the first.
static BOOL gFBPConfirmPromptVisible = NO;
BOOL FBPConfirmPromptVisible(void) { return gFBPConfirmPromptVisible; }
void FBPSetConfirmPromptVisible(BOOL visible) { gFBPConfirmPromptVisible = visible; }

// Font-replacement self-exclusion guard (see FBPlus.h). Thread-local so building
// a replacement font on one thread never disables replacement on another.
static _Thread_local BOOL gFBPFontScopeActive = NO;
BOOL FBPFontScopeActive(void) { return gFBPFontScopeActive; }
void FBPSetFontScopeActive(BOOL active) { gFBPFontScopeActive = active; }

NSNotificationName const FBPSettingsDidChangeNotification =
    @"FBPlusSettingsDidChangeNotification";
NSNotificationName const FBPTabBarVisibilityDidChangeNotification =
    @"FBPlusTabBarVisibilityDidChangeNotification";
NSString *const FBPTabBarFractionKey = @"fraction";
NSString *const FBPKeyNoAds            = @"noAds";
NSString *const FBPKeyNoRecs           = @"noRecs";
NSString *const FBPKeyNoPYMK           = @"noPYMK";
NSString *const FBPKeyNoReels          = @"noReels";
NSString *const FBPKeyNoStories        = @"noStories";
NSString *const FBPKeyNoMainStories    = @"noMainStories";
NSString *const FBPKeyNoStoryPYMK      = @"noStoryPYMK";
NSString *const FBPKeyNoThreads        = @"noThreads";
NSString *const FBPKeyNoGroupSuggestions = @"noGroupSuggestions";
NSString *const FBPKeyNoSuggestedPages = @"noSuggestedPages";
NSString *const FBPKeyNoSurveys        = @"noSurveys";
NSString *const FBPKeyNoAILabels       = @"noAILabels";
NSString *const FBPKeyKeepFeedPosition = @"keepFeedPosition";
NSString *const FBPKeyNoSeenPosts      = @"noSeenPosts";
NSString *const FBPKeyNoAutoRefresh    = @"noAutoRefresh";
NSString *const FBPKeyNoTelemetry      = @"noTelemetry";
NSString *const FBPKeyNoWatchHistory   = @"noWatchHistory";
NSString *const FBPKeyNoCommentProductBanner = @"noCommentProductBanner";
NSString *const FBPKeyNoReelsRecommended = @"noReelsRecommended";
NSString *const FBPKeyNoReelsSearchBar = @"noReelsSearchBar";
NSString *const FBPKeyNoReelsCards = @"noReelsCards";
NSString *const FBPKeyNoReelsFollow = @"noReelsFollow";
NSString *const FBPKeyConfirmComment   = @"confirmComment";
NSString *const FBPKeyConfirmFriend    = @"confirmFriend";
NSString *const FBPKeyConfirmShare     = @"confirmShare";
NSString *const FBPKeyConfirmFollow    = @"confirmFollow";
NSString *const FBPKeyConfirmPost      = @"confirmPost";
NSString *const FBPKeyReelsDownloaderEnabled = @"reelsDownloaderEnabled";
NSString *const FBPKeyStoryDownloaderEnabled = @"storyDownloaderEnabled";
NSString *const FBPKeyDownloadQualityPicker = @"downloadQualityPicker";
NSString *const FBPKeyReelsHideOverlay = @"reelsHideOverlay";
NSString *const FBPKeyReelsPiPEnabled = @"reelsPiPEnabled";
NSString *const FBPKeyReelsCinema     = @"reelsCinema";
NSString *const FBPKeyAnonymousStories = @"anonymousStories";
NSString *const FBPKeyNoCommentEmojiBar = @"noCommentEmojiBar";
NSString *const FBPKeyAllComments = @"allComments";
NSString *const FBPKeyNoAutoNext       = @"noAutoNext";
NSString *const FBPKeyFeedLike         = @"feedLike";
NSString *const FBPKeyOLED             = @"oledMode";
NSString *const FBPKeyOLEDDividers     = @"oledDividers";
NSString *const FBPKeyHideSidebarUpgrades     = @"hideSidebarUpgrades";
NSString *const FBPKeyHideSidebarAlsoFromMeta = @"hideSidebarAlsoFromMeta";
NSString *const FBPKeyGlassTabBar      = @"glassTabBar";
NSString *const FBPKeyDisableHDR       = @"disableHDR";
NSString *const FBPKeyFont             = @"uiFont";
NSString *const FBPKeyFontScale        = @"uiFontScale";
NSString *const FBPKeyMetaPlus         = @"metaFacebookPlus";
NSString *const FBPKeyMetaPlusMode     = @"metaFacebookPlusMode";
NSString *const FBPKeyAudioFocus       = @"audioFocus";
NSString *const FBPKeyLinksInSafari    = @"linksInSafari";
NSString *const FBPKeyLogsKeep         = @"logsKeep";
NSString *const FBPKeyOLEDGreyDiag     = @"oledGreyDiag";
NSString *const FBPKeyKeychainRebind   = @"keychainRebind";
NSString *const FBPKeyNotifClientSync  = @"notifClientSync";
NSString *const FBPKeyNotifFlatList    = @"notifFlatList";
NSString *const FBPKeyNotifNewestFirst = @"notifNewestFirst";
NSString *const FBPKeyLogFeedUnits     = @"logFeedUnits";
NSString *const FBPKeyLogKeychain      = @"logKeychain";
NSString *const FBPKeyNotifyUpdates    = @"notifyUpdates";
NSString *const FBPKeyAutoClearCache   = @"autoClearCache";
NSString *const FBPKeyCacheSchedule    = @"cacheSchedule";
NSString *const FBPKeyLanguage         = @"uiLanguage";
NSString *const FBPKeyIntroduced       = @"introduced";
NSString *const FBPKeyLastNotifiedVersion = @"lastNotifiedVersion";
NSString *const FBPKeyLastCacheSweep   = @"lastCacheSweep";
NSString *const FBPKeyHideOSNotice     = @"lemHideOSNotice";
NSString *const FBPKeyHideAppNotice    = @"lemHideAppNotice";
NSString *const FBPKeyLemHiddenWords   = @"lemHiddenWords";
NSString *const FBPKeyLemKeepSpeed     = @"lemKeepSpeed";
NSString *const FBPKeyLemSpeed         = @"lemSpeed";
NSString *const FBPKeyLemPhotoHD       = @"lemPhotoHD";
NSString *const FBPKeyLemVideoHD       = @"lemVideoHD";
NSString *const FBPKeyLemLiveVideo     = @"lemLiveVideo";
NSString *const FBPKeyLemLiveVideoPath = @"lemLiveVideoPath";
NSString *const FBPKeyLemHideTyping    = @"lemHideTyping";
NSString *const FBPKeyFakeFollowers    = @"fakeFollowers";
NSString *const FBPKeyFakeFollowerCount = @"fakeFollowerCount";
NSString *const FBPKeyFakeFollowingCount = @"fakeFollowingCount";
NSString *const FBPKeyLemGlassButtons  = @"lemGlassButtons";
NSString *const FBPKeyLemGlassReels    = @"lemGlassReels";
NSString *const FBPKeyLemGlassMenu     = @"lemGlassMenu";
NSString *const FBPKeyLemGlassComposer = @"lemGlassComposer";
NSString *const FBPKeyLemFrame         = @"lemFrame";
NSString *const FBPKeyLemPlate         = @"lemPlate";
NSString *const FBPKeyLemTitleShimmer  = @"lemTitleShimmer";
NSString *const FBPKeyLemLogoShimmer   = @"lemLogoShimmer";
NSString *const FBPKeyLemNameShimmer   = @"lemNameShimmer";
NSString *const FBPKeyLemLookBefore    = @"lemLookBefore";
NSString *const FBPKeyLemSeason        = @"lemSeason";
NSString *const FBPKeyLemSeasonClear   = @"lemSeasonClear";
NSString *const FBPKeyLemSeasonButtons = @"lemSeasonButtons";
NSString *const FBPKeyLemSeasonFall    = @"lemSeasonFall";
NSString *const FBPKeyLemTextColor     = @"lemTextColor";
NSString *const FBPKeyLemTextCustomColor = @"lemTextCustomColor";
NSString *const FBPKeyLemLogoFont      = @"lemLogoFont";
NSString *const FBPKeyLemNameFont      = @"lemNameFont";
NSString *const FBPKeyLemTitleFont     = @"lemTitleFont";
NSString *const FBPKeyLemTitleColor    = @"lemTitleColor";
NSString *const FBPKeyLemTitle         = @"lemTitle";
NSString *const FBPKeyLemLogoText      = @"lemLogoText";
NSString *const FBPKeyLemLogoColor     = @"lemLogoColor";
NSString *const FBPKeyLemLogoCustomColor = @"lemLogoCustomColor";
NSString *const FBPKeyLemOwnName       = @"lemOwnNameTyped";
NSString *const FBPKeyFakeVerifiedBadge = @"fakeVerifiedBadge";
NSString *const FBPKeyFakeVerifiedLift  = @"fakeVerifiedLift";
NSString *const FBPKeyFakeVerifiedSizeOffset = @"fakeVerifiedSizeOffset";
NSString *const FBPKeyFakeVerifiedColor = @"fakeVerifiedColor";
NSString *const FBPKeyFakeVerifiedCustomColor = @"fakeVerifiedCustomColor";
NSString *const FBPKeyFakeVerifiedTickColor   = @"fakeVerifiedTickColor";
NSString *const FBPKeyFakeVerifiedIcon  = @"fakeVerifiedIcon";
NSString *const FBPKeyLemBadgeAdvanced = @"lemBadgeAdvanced";
NSString *const FBPKeyLemNameColorMode  = @"lemNameColorMode";
NSString *const FBPKeyLemNameCustomColor = @"lemNameCustomColor";
NSString *const FBPAXFeedLikeButton    = @"cell-ufi-like-button";
NSString *const FBPAXReelsLikeButton   = @"shorts-like-top-button";
NSString *const FBPAXNavSettingsButton = @"nav-settings-button";

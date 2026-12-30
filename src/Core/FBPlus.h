#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "FBPTrace.h"

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Logging

// Recorded to the exportable log in release as well as debug; DEBUG also prints.
#ifdef DEBUG
#define FBPLog(fmt, ...)                                                       \
    do {                                                                       \
        NSLog(@"[Facebook Plus] " fmt, ##__VA_ARGS__);                          \
        FBPTraceEmit([NSString stringWithFormat:(fmt), ##__VA_ARGS__]);         \
    } while (0)
#else
#define FBPLog(fmt, ...) FBPTraceEmit([NSString stringWithFormat:(fmt), ##__VA_ARGS__])
#endif

#pragma mark - Deferred hook installation

/// Installs a hook group once: FBPEntry re-runs the installers per dyld image.
#define FBP_ONCE(name) static BOOL name = NO; if (!name && (name = YES))

/// Used inside an FBPInit*, not FBPLog: installers re-run per dyld image.
#define FBPLogOnce(fmt, ...)                                                   \
    do {                                                                       \
        static BOOL _fbp_logged_once = NO;                                     \
        if (!_fbp_logged_once) {                                               \
            _fbp_logged_once = YES;                                            \
            FBPLog(fmt, ##__VA_ARGS__);                                        \
        }                                                                      \
    } while (0)

#pragma mark - Notifications

extern NSNotificationName const FBPSettingsDidChangeNotification;

/// userInfo carries @c FBPTabBarFractionKey, an NSNumber<double>, 0 = visible.
extern NSNotificationName const FBPTabBarVisibilityDidChangeNotification;
extern NSString *const FBPTabBarFractionKey;

#pragma mark - Preference keys

// Feed
extern NSString *const FBPKeyNoAds;             // Remove sponsored units
extern NSString *const FBPKeyNoRecs;            // Remove ENGAGEMENT recommendations
extern NSString *const FBPKeyNoPYMK;            // Remove "People you may know"
extern NSString *const FBPKeyNoReels;           // Remove Reels from the feed
extern NSString *const FBPKeyNoStories;         // Remove stories from the feed
extern NSString *const FBPKeyNoMainStories;     // Remove top Stories tray
extern NSString *const FBPKeyNoStoryPYMK;       // Remove PYMK from the story tray
extern NSString *const FBPKeyNoThreads;         // Remove the Threads promo unit
extern NSString *const FBPKeyNoGroupSuggestions;// Remove "groups you should join"
extern NSString *const FBPKeyNoSuggestedPages;  // Remove "suggested pages for you"
extern NSString *const FBPKeyNoSurveys;         // Remove "are you interested in this post?" surveys
extern NSString *const FBPKeyNoAILabels;        // Hide the "made with AI" badge
extern NSString *const FBPKeyKeepFeedPosition;  // Come back to the feed where you left it
extern NSString *const FBPKeyNoSeenPosts;       // Keep posts already scrolled past out of the feed
extern NSString *const FBPKeyNoAutoRefresh;     // Serve the feed that was left, not a fresh one
extern NSString *const FBPKeyNoTelemetry;       // Hold back the background ad and usage reports
extern NSString *const FBPKeyNoWatchHistory;    // Stop reporting which Reels were watched
extern NSString *const FBPKeyNoCommentProductBanner; // Remove the affiliate/product link banner in the comment sheet
extern NSString *const FBPKeyNoCommentEmojiBar; // Remove the quick reaction emoji bar above the comment composer
extern NSString *const FBPKeyAllComments;       // Open a post's comments on All comments rather than Most relevant
extern NSString *const FBPKeyNoReelsRecommended; // Remove the "Recommended" mid-card interstitial in Reels
extern NSString *const FBPKeyNoReelsSearchBar;  // Remove the search suggestion bar under a reel's description
extern NSString *const FBPKeyNoReelsCards;      // Remove the full-page cards wedged between reels
extern NSString *const FBPKeyNoReelsFollow;     // Remove the Follow pill beside a reel author's name

// Confirmations (opt-in: guard an action behind a prompt)
extern NSString *const FBPKeyConfirmComment;    // Confirm before posting a comment
extern NSString *const FBPKeyConfirmFriend;     // Confirm before a friend-request action
extern NSString *const FBPKeyConfirmShare;      // Confirm before sharing
extern NSString *const FBPKeyConfirmFollow;     // Confirm before following / joining
extern NSString *const FBPKeyConfirmPost;       // Confirm before publishing a post

// Downloads
extern NSString *const FBPKeyReelsDownloaderEnabled;
extern NSString *const FBPKeyStoryDownloaderEnabled;
extern NSString *const FBPKeyDownloadQualityPicker;

// Reels
extern NSString *const FBPKeyReelsHideOverlay;  // Strip the Reels overlay (always on; no toggle)
extern NSString *const FBPKeyReelsPiPEnabled;   // Show the Reels picture-in-picture button
extern NSString *const FBPKeyReelsCinema;       // Full-screen Reels: hide the tab bar and fill the gap

// Stories
extern NSString *const FBPKeyAnonymousStories;
extern NSString *const FBPKeyNoAutoNext;

extern NSString *const FBPKeyFeedLike;          // Confirm every like (feed + Reels)

// Appearance
extern NSString *const FBPKeyOLED;              // True-black background in dark mode
extern NSString *const FBPKeyOLEDDividers;      // Show the faint post separators in OLED mode (off = fully black feed)
extern NSString *const FBPKeyHideSidebarUpgrades;     // Hide the "Upgrades" row in the left menu
extern NSString *const FBPKeyHideSidebarAlsoFromMeta; // Hide the "Also from Meta" row in the left menu
extern NSString *const FBPKeyGlassTabBar;       // Liquid glass behind the floating tab bar (iOS 26+)
extern NSString *const FBPKeyDisableHDR;        // Force SDR rendering (clamp HDR photos and video)
extern NSString *const FBPKeyFont;              // Chosen UI font family ("" / unset = original)
extern NSString *const FBPKeyFontScale;         // Custom-font size multiplier ("" / unset = 1.0)

// Facebook Plus
extern NSString *const FBPKeyMetaPlus;          // Unlock paid subscriber benefits for preview
extern NSString *const FBPKeyMetaPlusMode;      // Unlock method: "direct" (force gates) or "trial" (simulate an active trial)

// Audio
extern NSString *const FBPKeyAudioFocus;        // Leave other apps' audio alone during passive playback

// Links
extern NSString *const FBPKeyLinksInSafari;     // Open external links in the default browser

// Diagnostics
extern NSString *const FBPKeyLogsKeep;          // keep the diagnostic log across launches
extern NSString *const FBPKeyOLEDGreyDiag;      // log OLED surfaces left grey (FBP_DIAG only)
// Sideload compatibility
/// Pins keychain calls to the probed access group. SecRebinds.xm cannot see
/// this header and reads the raw @c "keychainRebind" key: keep the two in step.
extern NSString *const FBPKeyKeychainRebind;

extern NSString *const FBPKeyNotifClientSync;

/// Flatten the notifications page: no header row, no "See previous" fold.
extern NSString *const FBPKeyNotifFlatList;

/// Put the notifications page newest-first within each of its groups.
extern NSString *const FBPKeyNotifNewestFirst;

/// Diagnostic only: probes every feed model, costs a launch, defaults off.
extern NSString *const FBPKeyLogFeedUnits;

/// Diagnostic builds only: log every SecItem call the process makes. These
/// shims see the whole app's keychain traffic, so it defaults off.
extern NSString *const FBPKeyLogKeychain;

extern NSString *const FBPKeyNotifyUpdates;
extern NSString *const FBPKeyAutoClearCache;    // Sweep the caches on every launch
extern NSString *const FBPKeyCacheSchedule;     // Sweep on a UTC schedule instead: "off", "12" or "24" hours
extern NSString *const FBPKeyLanguage;          // In-tweak UI language ("" = English/Base, "fr", …)

extern NSString *const FBPKeyIntroduced;        // Onboarding has been shown
extern NSString *const FBPKeyLastNotifiedVersion; // Latest release the user was told about
extern NSString *const FBPKeyLastCacheSweep;    // When the caches were last swept, as a Unix time
extern NSString *const FBPKeyHideOSNotice; // Facebook's own "update your iPhone" page and strip
extern NSString *const FBPKeyHideAppNotice;     // Facebook asking to be updated itself
extern NSString *const FBPKeyLemHiddenWords;    // Words and @names whose posts are hidden, one a line
extern NSString *const FBPKeyLemKeepSpeed;      // A reel speed stays for the next reels
extern NSString *const FBPKeyLemSpeed;          // The speed last picked
extern NSString *const FBPKeyLemPhotoHD;        // Post photos through Facebook's HD setting
extern NSString *const FBPKeyLemVideoHD;        // Post videos and stories through Facebook's HD setting
extern NSString *const FBPKeyLemLiveVideo;      // Livestream from a chosen video instead of the camera
extern NSString *const FBPKeyLemLiveVideoPath;  // Path of the video to livestream
extern NSString *const FBPKeyLemHideTyping;     // Chats inside Facebook do not say "typing"
// LEM mod: drawn on this device only
extern NSString *const FBPKeyFakeFollowers;     // Custom follower/following counts on own profile (local only)
extern NSString *const FBPKeyFakeFollowerCount; // Followers text shown verbatim ("" = real number)
extern NSString *const FBPKeyFakeFollowingCount;// Following text shown verbatim ("" = real number)
extern NSString *const FBPKeyLemGlassButtons;   // Liquid glass behind the round buttons at the head of a page (iOS 26+)
extern NSString *const FBPKeyLemGlassReels;     // Liquid glass for play and skip on a paused reel (iOS 26+)
extern NSString *const FBPKeyLemGlassMenu;      // Liquid glass for the cards of the side menu (iOS 26+)
extern NSString *const FBPKeyLemGlassComposer;  // Liquid glass behind the box for a comment (iOS 26+)
extern NSString *const FBPKeyLemFrame;          // Frame around one's own picture: "none", "tet", "rainbow", "glass", "firework"
extern NSString *const FBPKeyLemPlate;          // The plate the title stands on: "plain", "season" or one of LEMPlateStyles()
extern NSString *const FBPKeyLemTitleShimmer;   // Colours flow through the title
extern NSString *const FBPKeyLemLogoShimmer;    // ... through the word at the head of the home page
extern NSString *const FBPKeyLemNameShimmer;    // ... through one's own name on the profile
extern NSString *const FBPKeyLemSeason;         // Season theme: "off", "auto" (by the calendar), "xuan", "ha", "thu", "dong"
extern NSString *const FBPKeyLemLookBefore;     // What was worn before a plain theme brought its own frame, fonts and colours, as JSON
extern NSString *const FBPKeyLemSeasonClear;    // How clearly its picture shows, 0.2 to 0.95
extern NSString *const FBPKeyLemSeasonButtons;  // Buttons and tab bar in the colours of the theme
extern NSString *const FBPKeyLemSeasonFall;     // Petals, bubbles, leaves or snow when a page opens
extern NSString *const FBPKeyLemTextColor;      // Colour of all of Facebook's words: "default" or one of LEMColorModes()
extern NSString *const FBPKeyLemTextCustomColor; // ... its own as "#RRGGBB"
extern NSString *const FBPKeyLemLogoFont;       // Font family of the word at the head of the home page ("" = as before)
extern NSString *const FBPKeyLemNameFont;       // ... of one's own name on the profile
extern NSString *const FBPKeyLemTitleFont;      // ... of the title
extern NSString *const FBPKeyLemTitleColor;     // "plate", or one of LEMColorModes()
extern NSString *const FBPKeyLemTitle;          // Title on one's own picture; "" = none
extern NSString *const FBPKeyLemLogoText;       // Words in place of the "facebook" logo at home; "" = the logo
extern NSString *const FBPKeyLemLogoColor;      // Its colour: "default", "tet", "sea", "rainbow", "custom"
extern NSString *const FBPKeyLemLogoCustomColor; // As "#RRGGBB", for "custom"
extern NSString *const FBPKeyLemOwnName;       // Own name typed by hand; "" = read from the profile
extern NSString *const FBPKeyFakeVerifiedBadge; // Local-only cosmetic verified badge next to own display name (LEM mod)
extern NSString *const FBPKeyFakeVerifiedLift;  // Points to lift the profile main-name badge upward (default 2)
extern NSString *const FBPKeyFakeVerifiedSizeOffset; // Points added to default badge size (default 0)
extern NSString *const FBPKeyFakeVerifiedColor; // Badge colour: "blue" (default), "gold", "pink", "rainbow", "custom"
extern NSString *const FBPKeyFakeVerifiedCustomColor; // Badge custom colour as "#RRGGBB" (used when colour is "custom")
extern NSString *const FBPKeyFakeVerifiedTickColor;   // Colour of the tick inside the seal, "#RRGGBB" (default white)
extern NSString *const FBPKeyFakeVerifiedIcon;  // Badge icon: emoji or SF Symbol name (default "checkmark.seal.fill")
extern NSString *const FBPKeyLemBadgeAdvanced; // Show advanced badge rows in LEM mod (default off, collapsed)
extern NSString *const FBPKeyLemNameColorMode;  // Own-name colour: "default" (untouched, default), "rainbow", "custom"
extern NSString *const FBPKeyLemNameCustomColor; // Own-name custom colour as "#RRGGBB" (used when mode is "custom")

#pragma mark - Confirmations

/// One shared latch, so the two confirmation paths (the ComponentKit forwarder
/// and the method-swizzle commit hooks) never stack a second prompt on a first.
#ifdef __cplusplus
extern "C" {
#endif
BOOL FBPConfirmPromptVisible(void);
void FBPSetConfirmPromptVisible(BOOL visible);
#ifdef __cplusplus
}
#endif

#pragma mark - Fonts

/// Reentrancy guard: the tweak's own UI and the font hooks themselves build
/// UIFont objects, which must fall through instead of being replaced again.
#ifdef __cplusplus
extern "C" {
#endif
BOOL FBPFontScopeActive(void);
void FBPSetFontScopeActive(BOOL active);
#ifdef __cplusplus
}
#endif

#pragma mark - Ads

/// Defined in FBPAdsHooks.xm and called from the single FBMemModelObject filter
/// in FBPFeedHooks, so that model stays hooked exactly once.
#ifdef __cplusplus
extern "C" BOOL FBPModelIsBlockedAd(id model);
#else
extern BOOL FBPModelIsBlockedAd(id model);
#endif

#pragma mark - Accessibility identifiers used to locate Facebook views
// Stable across app versions because Facebook's own UI tests depend on them.

extern NSString *const FBPAXFeedLikeButton;     // cell-ufi-like-button
extern NSString *const FBPAXReelsLikeButton;    // shorts-like-top-button
extern NSString *const FBPAXNavSettingsButton;  // nav-settings-button

#pragma mark - Pre-main selector probe

/// Does @c cls, or a class it inherits from, define @c sel? Read rather than
/// resolved, for the reason written beside the definition in FBPlus.m.
#ifdef __cplusplus
extern "C" BOOL FBPClassDefinesSelector(Class _Nullable cls, SEL sel);
#else
extern BOOL FBPClassDefinesSelector(Class _Nullable cls, SEL sel);
#endif

#pragma mark - View tags
// Found again with -viewWithTag: rather than re-created, so repeated layout
// passes cannot stack duplicate buttons.

typedef NS_ENUM(NSInteger, FBPViewTag) {
    FBPViewTagStoryButton  = 0x7B902,
};

NS_ASSUME_NONNULL_END

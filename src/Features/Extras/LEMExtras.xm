// Four small things: posts hidden by word, a reel speed that stays, photos sent through
// Facebook's own HD setting, and chats inside Facebook that do not say "typing".
// (Checked against Facebook 591.0.0.)

#import "LEMWords.h"

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "LEMOwnProfile.h"

#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>

static BOOL lemHas(const char *name, SEL selector, BOOL ofClass) {
    Class owner = objc_getClass(name);
    if (owner && ofClass) owner = object_getClass(owner);
    return owner && class_getInstanceMethod(owner, selector) != NULL;
}

#pragma mark - Posts hidden by word

static os_unfair_lock gWordsLock = OS_UNFAIR_LOCK_INIT;
static NSArray<NSString *> *gWords;
static atomic_bool gHasWords = false;

static void lemReadWords(void) {
    NSArray *words = LEMWordsFromText([FBPPrefs.shared stringForKey:FBPKeyLemHiddenWords]);
    os_unfair_lock_lock(&gWordsLock);
    gWords = words;
    os_unfair_lock_unlock(&gWordsLock);
    atomic_store_explicit(&gHasWords, words.count > 0, memory_order_relaxed);
}

BOOL LEMModelHasHiddenWord(id model) {
    // Every object of the feed comes by here, so the cheap questions come first.
    if (!atomic_load_explicit(&gHasWords, memory_order_relaxed)) return NO;
    NSString *kind = NSStringFromClass([model class]);
    if (![kind hasSuffix:@"FeedEdge"] && ![kind hasSuffix:@"FeedUnitEdge"]) return NO;

    os_unfair_lock_lock(&gWordsLock);
    NSArray<NSString *> *words = gWords;
    os_unfair_lock_unlock(&gWordsLock);

    id story = nil;
    @try {
        story = [model valueForKey:@"node"];
    } @catch (__unused NSException *exception) {}
    if (!story) return NO;
    NSMutableArray *texts = [NSMutableArray array], *authors = [NSMutableArray array], *numbers = [NSMutableArray array];
    LEMReadStory(story, texts, authors, numbers);
    if (texts.count) FBPTraceFire("feed.words.textRead");
    if (authors.count) FBPTraceFire("feed.words.authorRead");
    // One's own posts stay, or a word would seem to swallow what was just posted.
    if ([numbers containsObject:LEMAccountNumber()]) return NO;
    if (!LEMWordHit(words, texts, authors)) return NO;
    FBPTraceFire("feed.words.postHidden");
    return YES;
}

#pragma mark - A reel speed that stays

// The speed picked in a reel's menu or in clear mode is kept, and every reel that starts
// is brought to it. Facebook puts the speed back to 1 in several places; for a reel's own
// player each of these is answered with the kept speed. Holding a finger for 2x goes by
// the same name as the menu does, so what happens during a hold is not taken for a choice.

@interface FBVideoPlaybackController : NSObject
- (double)rate;
- (void)setRate:(double)rate callsite:(NSString *)callsite;
@end
@interface FBShortsViewerVideoPlayerComponentController : NSObject
@end

static const void *kLEMReelPlayer = &kLEMReelPlayer;
static double gSpeed = 1;
static NSInteger gHolding;      // main thread, like the players

static BOOL lemKeepsSpeed(void) { return gSpeed != 1 && FBPEnabled(FBPKeyLemKeepSpeed); }

static void lemPickSpeed(double speed) {
    if (speed < 0.25 || speed > 4 || speed == gSpeed) return;
    gSpeed = speed;
    // Not through commit: that tells the whole mod its settings changed.
    [FBPPrefs.shared setDouble:speed forKey:FBPKeyLemSpeed];
    FBPTraceLine(@"reel speed kept · %.2f", speed);
}

static void lemBringToSpeed(FBVideoPlaybackController *player) {
    if (!lemKeepsSpeed() || gHolding || [player rate] != 1) return;
    [player setRate:gSpeed callsite:@"PlayerRateResetVDDComponent"];
    FBPTraceFire("reels.speed.applied");
}

#import "LEM130.h"
%group LEMAutoNext
%hook FBShortsViewerVideoPlayerComponentController
- (void)videoPlaybackControllerDidFinishPlayback:(id)player {
    %orig;
    LEMReelEnded(self);
}
%end
%end

%group LEMReelSpeed

%hook FBVideoPlaybackController

- (void)setRate:(double)rate callsite:(NSString *)callsite {
    if (!objc_getAssociatedObject(self, kLEMReelPlayer) || !FBPEnabled(FBPKeyLemKeepSpeed)) { %orig; return; }
    if (!gHolding && [callsite isKindOfClass:NSString.class] && [callsite hasPrefix:@"PlayerRateToggle"]) {
        lemPickSpeed(rate);
        %orig;
        return;
    }
    if (rate == 1 && lemKeepsSpeed()) %orig(gSpeed, callsite);
    else %orig;
}

%end

%hook FBShortsViewerVideoPlayerComponentController

- (void)videoPlaybackControllerDidStartPlayback:(id)player info:(id)info {
    BOOL known = [player isKindOfClass:objc_getClass("FBVideoPlaybackController")];
    if (known) objc_setAssociatedObject(player, kLEMReelPlayer, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
    if (known) lemBringToSpeed(player);
}

- (void)didLongPressVideo:(id)video withGestureRecognizer:(id)recognizer {
    gHolding++;
    %orig;
    gHolding--;
}

- (void)_undoPlaybackSpeedLockFromToast {
    gHolding++;
    %orig;
    gHolding--;
}

- (void)didCancelPlaybackSpeedLockUpFooter:(BOOL)cancelled videoID:(id)number {
    gHolding++;
    %orig;
    gHolding--;
}

%end

%end // LEMReelSpeed

#pragma mark - Photos in HD

// Facebook's own setting. With it on, a post's photos go up at 2048 on the long side
// where they would have gone at 1280. The preparer is told the same for the few places
// that never ask the setting.

%group LEMPhotoHDSetting

%hook FBMediaUploadQualitySettingsService

- (BOOL)isHDPhotoUploadEnabled {
    return FBPEnabled(FBPKeyLemPhotoHD) ? YES : %orig;
}

%end

%end // LEMPhotoHDSetting

%group LEMPhotoHDSize

%hook FBPhotoAssetUploadDataPreparer

- (void)prepareUploadDataForPhotoAttachment:(id)photo uploadDimension:(int)dimension compressionRate:(float)rate
    shouldRequestSSIMScore:(BOOL)score skipsMediaProcessing:(BOOL)skips session:(id)session waterfallId:(id)waterfall
    logger:(id)logger loggingBlock:(id)logging includeProvenance:(BOOL)provenance completionBlock:(id)completion {
    if (FBPEnabled(FBPKeyLemPhotoHD)) {
        int asked = dimension;
        float quality = rate;
        if (dimension > 0 && dimension < 2048) dimension = 2048;
        if (rate > 0 && rate < 0.9f) rate = 0.9f;
        FBPTraceLine(@"photo upload · %d -> %d px · quality %.2f -> %.2f", asked, dimension, quality, rate);
    }
    %orig(photo, dimension, rate, score, skips, session, waterfall, logger, logging, provenance, completion);
}

%end

%end // LEMPhotoHDSize

#pragma mark - Videos (and story) in HD

// Facebook's own "Upload videos in HD" switch. With it on, videos and story clips go up at
// full resolution/bitrate instead of being squeezed down. Same service as the photo one.

%group LEMVideoHDSetting

%hook FBMediaUploadQualitySettingsService

- (BOOL)isHDVideoUploadEnabled {
    return FBPEnabled(FBPKeyLemVideoHD) ? YES : %orig;
}

%end

%end // LEMVideoHDSetting

#pragma mark - No "typing" from chats in Facebook

static BOOL lemHidesTyping(void) {
    if (!FBPEnabled(FBPKeyLemHideTyping)) return NO;
    FBPTraceFire("chat.typing.kept");
    return YES;
}

%group LEMChatTyping

%hook MSGTypingIndicatorSender

+ (void)sendTypingIndicatorWithMailbox:(id)mailbox threadViewContext:(id)context isTyping:(BOOL)typing {
    if (!lemHidesTyping()) %orig;
}

+ (void)_sendTypingIndicatorViaGraphQLWithMailbox:(id)mailbox threadKey:(id)thread isTyping:(BOOL)typing {
    if (!lemHidesTyping()) %orig;
}

%end

%end // LEMChatTyping

%group LEMChatTypingKit

%hook MSGMailboxSDKMessagingExtensionsImpl

+ (void)sendTypingIndicatorWithContext:(id)context input:(id)input {
    if (!lemHidesTyping()) %orig;
}

%end

%end // LEMChatTypingKit

#pragma mark - Init

void FBPInitExtras(void) {
    static BOOL ready;
    if (!ready) {
        ready = YES;
        double speed = [FBPPrefs.shared doubleForKey:FBPKeyLemSpeed];
        if (speed >= 0.25 && speed <= 4) gSpeed = speed;
        lemReadWords();
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification
                                                        object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            lemReadWords();
            double kept = [FBPPrefs.shared doubleForKey:FBPKeyLemSpeed];
            gSpeed = kept >= 0.25 && kept <= 4 ? kept : 1; // a reset of all settings clears it
        }];
    }

    if (lemHas("FBShortsViewerVideoPlayerComponentController", @selector(videoPlaybackControllerDidFinishPlayback:), NO)) {
        FBP_ONCE(gAutoNextLEM) { %init(LEMAutoNext); }
    }
    if (lemHas("FBVideoPlaybackController", @selector(setRate:callsite:), NO) &&
        lemHas("FBVideoPlaybackController", @selector(rate), NO) &&
        lemHas("FBShortsViewerVideoPlayerComponentController", @selector(videoPlaybackControllerDidStartPlayback:info:), NO) &&
        lemHas("FBShortsViewerVideoPlayerComponentController", @selector(didLongPressVideo:withGestureRecognizer:), NO) &&
        lemHas("FBShortsViewerVideoPlayerComponentController", @selector(_undoPlaybackSpeedLockFromToast), NO) &&
        lemHas("FBShortsViewerVideoPlayerComponentController", @selector(didCancelPlaybackSpeedLockUpFooter:videoID:), NO)) {
        FBP_ONCE(gReelSpeed) { %init(LEMReelSpeed); }
    }
    if (lemHas("FBMediaUploadQualitySettingsService", @selector(isHDPhotoUploadEnabled), NO)) {
        FBP_ONCE(gSetting) { %init(LEMPhotoHDSetting); }
    }
    if (lemHas("FBMediaUploadQualitySettingsService", @selector(isHDVideoUploadEnabled), NO)) {
        FBP_ONCE(gVideoHD) { %init(LEMVideoHDSetting); }
    }
    if (lemHas("FBPhotoAssetUploadDataPreparer",
               @selector(prepareUploadDataForPhotoAttachment:uploadDimension:compressionRate:shouldRequestSSIMScore:skipsMediaProcessing:session:waterfallId:logger:loggingBlock:includeProvenance:completionBlock:), NO)) {
        FBP_ONCE(gSize) { %init(LEMPhotoHDSize); }
    }
    if (lemHas("MSGTypingIndicatorSender", @selector(sendTypingIndicatorWithMailbox:threadViewContext:isTyping:), YES) &&
        lemHas("MSGTypingIndicatorSender", @selector(_sendTypingIndicatorViaGraphQLWithMailbox:threadKey:isTyping:), YES)) {
        FBP_ONCE(gTyping) { %init(LEMChatTyping); }
    }
    if (lemHas("MSGMailboxSDKMessagingExtensionsImpl", @selector(sendTypingIndicatorWithContext:input:), YES)) {
        FBP_ONCE(gTypingKit) { %init(LEMChatTypingKit); }
    }
}

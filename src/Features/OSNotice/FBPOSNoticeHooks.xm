// Facebook's own "Security alert: update your iPhone" page, off when asked.
//
// It is a promotion the server sends to phones on an older iOS, and it comes back
// however often it is closed. Before showing one, Facebook asks each of the
// promotion's filters; the two below exist only for the iOS notice, the whole page
// and the strip in the feed. They already answer NO by themselves when the phone has
// no room for the update, so NO is an answer the caller expects.
// (Facebook 591.0.0: FBNuxHealthCheckFilterPlugins in the main executable.)
//
// The warning itself is true, and the switch says so. It is on from the start because
// the page can stand in the way of Settings, where it would be turned on.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface FBQuickPromotionFBOSUpgradeInterstitialFilter : NSObject
@end
@interface FBQuickPromotionFBOSUpgradeMegaphoneFilter : NSObject
@end

%group FBPOSNoticePage

%hook FBQuickPromotionFBOSUpgradeInterstitialFilter

- (BOOL)passesFilterWithEligibilityContext:(id)context
                            triggerContext:(id)trigger
                             withDebugInfo:(NSDictionary **)info
                              forPromotion:(id)promotion {
    if (!FBPEnabled(FBPKeyHideOSNotice)) return %orig;
    FBPTraceFire("osNotice.page.hidden");
    if (info) *info = @{};
    return NO;
}

%end

%end // FBPOSNoticePage

%group FBPOSNoticeStrip

%hook FBQuickPromotionFBOSUpgradeMegaphoneFilter

- (BOOL)passesFilterWithEligibilityContext:(id)context
                            triggerContext:(id)trigger
                             withDebugInfo:(NSDictionary **)info
                              forPromotion:(id)promotion {
    if (!FBPEnabled(FBPKeyHideOSNotice)) return %orig;
    FBPTraceFire("osNotice.strip.hidden");
    if (info) *info = @{};
    return NO;
}

%end

%end // FBPOSNoticeStrip

// The same pair for "a new version of Facebook is out". A re-signed app cannot take the
// App Store's update, so the reminder only gets in the way.

@interface FBQuickPromotionFBAppUpgradeInterstitialFilter : NSObject
@end
@interface FBQuickPromotionFBAppUpgradeMegaphoneFilter : NSObject
@end

%group FBPAppNotice

%hook FBQuickPromotionFBAppUpgradeInterstitialFilter

- (BOOL)passesFilterWithEligibilityContext:(id)context
                            triggerContext:(id)trigger
                             withDebugInfo:(NSDictionary **)info
                              forPromotion:(id)promotion {
    if (!FBPEnabled(FBPKeyHideAppNotice)) return %orig;
    FBPTraceFire("appNotice.page.hidden");
    if (info) *info = @{};
    return NO;
}

%end

%hook FBQuickPromotionFBAppUpgradeMegaphoneFilter

- (BOOL)passesFilterWithEligibilityContext:(id)context
                            triggerContext:(id)trigger
                             withDebugInfo:(NSDictionary **)info
                              forPromotion:(id)promotion {
    if (!FBPEnabled(FBPKeyHideAppNotice)) return %orig;
    FBPTraceFire("appNotice.strip.hidden");
    if (info) *info = @{};
    return NO;
}

%end

%end // FBPAppNotice

// Any other full page the server sends: only its number goes to the log, so that a
// notice which comes by another road can be told from this one.
@interface FBQuickPromotionInterstitialViewController : UIViewController
- (NSString *)promotionID;
@end

%group FBPOSNoticeOther

%hook FBQuickPromotionInterstitialViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    id number = [self promotionID];
    FBPTraceLine(@"promotion page shown · %@ · hide iOS notice %d", number ?: @"-",
                 FBPEnabled(FBPKeyHideOSNotice) ? 1 : 0);
}

%end

%end // FBPOSNoticeOther

static BOOL FBPOSNoticeHas(const char *name, SEL selector) {
    Class cls = objc_getClass(name);
    return cls && class_getInstanceMethod(cls, selector);
}

void FBPInitOSNoticeHooks(void) {
    SEL passes = @selector(passesFilterWithEligibilityContext:triggerContext:withDebugInfo:forPromotion:);
    if (FBPOSNoticeHas("FBQuickPromotionFBOSUpgradeInterstitialFilter", passes)) {
        FBP_ONCE(gPage) { %init(FBPOSNoticePage); }
    }
    if (FBPOSNoticeHas("FBQuickPromotionFBOSUpgradeMegaphoneFilter", passes)) {
        FBP_ONCE(gStrip) { %init(FBPOSNoticeStrip); }
    }
    if (FBPOSNoticeHas("FBQuickPromotionFBAppUpgradeInterstitialFilter", passes) &&
        FBPOSNoticeHas("FBQuickPromotionFBAppUpgradeMegaphoneFilter", passes)) {
        FBP_ONCE(gApp) { %init(FBPAppNotice); }
    }
    if (FBPOSNoticeHas("FBQuickPromotionInterstitialViewController", @selector(promotionID))) {
        FBP_ONCE(gOther) { %init(FBPOSNoticeOther); }
    }
}

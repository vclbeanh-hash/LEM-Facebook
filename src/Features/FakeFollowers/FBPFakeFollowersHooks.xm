// "Fake Followers": custom follower/following counts on the user's own
// profile header, on this device only.
//
// Ported from the legacy fake-verified-badge line (e03dabf), FoA layer
// only: the profile subtitle ("10 người theo dõi · 4 đang theo dõi") is
// drawn by Swift FOALabel hosting a FoATextKitView, and the text reaches
// it through -setFoAContext: — exactly one caller in the Facebook
// 588.1.0 binary (FOALabel -layoutSubviews). The numbers are rewritten
// inside the context's text storage after %orig, before the layer
// draws, so the fake counts render natively with the subtitle's own
// font and colour. No view is added and nothing is painted over the
// real text ("không đè chữ").
//
// Scope: only the head of the signed-in person's own profile, known by the button only
// it has (LEMOwnProfile.h); other people keep their real numbers. Where Facebook writes
// "N friends" and no followers, the line takes that place, so the counts never stand
// twice on a page and never over anything else. Logs flags only, never text.

#import "FBPlus.h"
#import "LEMOwnProfile.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>

// FoATextKit (FBSharedFramework), forward-declared: neither class is in
// the tweak's headers, and only the hooked methods are used. Verified
// against the Facebook 588.1.0 IPA: FoATextKitView is a UIView subclass
// with _ctx (FoATextKitContext), whose _textStorage holds the drawn
// string.
@class FoATextKitContext;
@interface FoATextKitView : UIView
@end

static NSString *FBPFakeFollowersTargetName(void) { return LEMOwnName(); }

/// Stored count text: missing key = shipped default, explicitly cleared
/// (empty string) = keep the real number.
static NSString *FBPFakeFollowersCountValue(NSString *key, NSString *fallback) {
    NSString *value = [FBPPrefs.shared stringForKey:key];
    if (!value) value = fallback;
    return [value stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

/// The plain string a label displays. Facebook names are usually set via
/// attributedText, in which case label.text is nil/empty.
static NSString *FBPFakeFollowersLabelText(UILabel *label) {
    NSAttributedString *attr = nil;
    if ([label respondsToSelector:@selector(attributedText)]) {
        id v = [(id)label attributedText];
        if ([v isKindOfClass:NSAttributedString.class]) attr = v;
    }
    NSString *attributed = attr.string;
    if (attributed.length) return attributed;
    return label.text;
}

/// The string a view displays, from any source it offers. Prefers real
/// text, then the accessibility label (often the only place a hosting
/// view exposes its painted string).
static NSString *FBPFakeFollowersViewDisplayText(UIView *view) {
    // Called on arbitrary header subviews during BFS; a private view
    // whose text-ish getter throws must not take Facebook down.
    @try {
    if ([view isKindOfClass:UILabel.class]) {
        return FBPFakeFollowersLabelText((UILabel *)view);
    }
    if ([view respondsToSelector:@selector(attributedText)]) {
        id attr = [(id)view attributedText];
        if ([attr isKindOfClass:NSAttributedString.class]) {
            NSString *s = ((NSAttributedString *)attr).string;
            if (s.length) return s;
        }
    }
    if ([view respondsToSelector:@selector(attributedString)]) {
        id str = [(id)view attributedString];
        if ([str isKindOfClass:NSAttributedString.class]) {
            NSString *s = ((NSAttributedString *)str).string;
            if (s.length) return s;
        }
    }
    if ([view respondsToSelector:@selector(text)]) {
        id text = [(id)view text];
        if ([text isKindOfClass:NSString.class] && ((NSString *)text).length) {
            return (NSString *)text;
        }
    }
    NSString *label = view.accessibilityLabel;
    if (label.length) return label;
    id value = view.accessibilityValue;
    if ([value isKindOfClass:NSString.class] && ((NSString *)value).length) {
        return (NSString *)value;
    }
    } @catch (NSException *exception) {
        return nil;
    }
    return nil;
}

/// YES when `candidate` contains `target` as a standalone name: the
/// character before and after the match must not be alphanumeric. Long
/// strings (a post body mentioning the name) are rejected.
static BOOL FBPFakeFollowersNameRangeInString(NSString *candidate,
                                              NSString *target) {
    if (!candidate.length || !target.length) return NO;
    if (candidate.length > 400) return NO;
    NSRange range = [candidate rangeOfString:target];
    if (range.location == NSNotFound) return NO;
    NSCharacterSet *alnum = NSCharacterSet.alphanumericCharacterSet;
    if (range.location > 0 &&
        [alnum characterIsMember:[candidate characterAtIndex:range.location - 1]]) {
        return NO;
    }
    NSUInteger after = NSMaxRange(range);
    if (after < candidate.length &&
        [alnum characterIsMember:[candidate characterAtIndex:after]]) {
        return NO;
    }
    return YES;
}

static BOOL FBPFakeFollowersViewMatchesName(UIView *view, NSString *target) {
    NSString *text = FBPFakeFollowersViewDisplayText(view);
    if (!text) return NO;
    return FBPFakeFollowersNameRangeInString(text, target);
}

/// Range of the number immediately before `marker` in `string`, or
/// NSNotFound. Walks backwards from the marker over spaces, then over
/// digits, "." and ",". A space between two digit runs counts as a
/// thousands separator, so "10 234" replaces as one number.
static NSRange FBPFakeFollowersNumberRangeBeforeMarker(NSString *string,
                                                       NSString *marker) {
    NSRange markerRange = [string rangeOfString:marker
                                        options:NSCaseInsensitiveSearch];
    if (markerRange.location == NSNotFound) return NSMakeRange(NSNotFound, 0);
    NSUInteger end = markerRange.location;
    NSCharacterSet *spaces = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    while (end > 0 && [spaces characterIsMember:[string characterAtIndex:end - 1]]) end--;
    NSUInteger tokenEnd = end;
    // Abbreviated counts carry a suffix the digit walk cannot cross:
    // "3,8K người theo dõi" (2026-12-13 screenshot) and word forms
    // "1,2 triệu người theo dõi". Step over a known suffix (and the
    // space before a word suffix) so the whole token is replaced;
    // without this the real half survived and the one-sided
    // completion appended the fake half after it, duplicating the
    // line ("3,8K người theo dõi· 1 triệu người theo dõi · 0 ...").
    if (end > 0) {
        NSString *before = [string substringToIndex:end].lowercaseString;
        for (NSString *suffix in @[ @"nghìn", @"triệu", @"tỷ" ]) {
            if ([before hasSuffix:suffix]) {
                end -= suffix.length;
                while (end > 0 &&
                       [spaces characterIsMember:[string characterAtIndex:end - 1]])
                    end--;
                break;
            }
        }
        if (end > 1) {
            unichar last = [string characterAtIndex:end - 1];
            unichar prev = [string characterAtIndex:end - 2];
            if ((last == 'K' || last == 'k' || last == 'M' || last == 'm' ||
                 last == 'B' || last == 'b') &&
                [[NSCharacterSet decimalDigitCharacterSet]
                    characterIsMember:prev]) {
                end--;
            }
        }
    }
    NSCharacterSet *numberChars =
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789.,"];
    NSUInteger start = end;
    while (start > 0) {
        unichar c = [string characterAtIndex:start - 1];
        if ([numberChars characterIsMember:c]) { start--; continue; }
        if ([spaces characterIsMember:c] && start > 1 &&
            [numberChars characterIsMember:[string characterAtIndex:start - 2]]) {
            start--;
            continue;
        }
        break;
    }
    if (start == end) return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(start, tokenEnd - start);
}

/// The real counts carried by a followers subtitle line, or nil for the
/// one that is absent. Vietnamese markers first, then English.
static void FBPFakeFollowersRealCounts(NSString *line,
                                       NSString * _Nullable *outFollowers,
                                       NSString * _Nullable *outFollowing) {
    if (outFollowers) *outFollowers = nil;
    if (outFollowing) *outFollowing = nil;
    if (!line.length) return;
    NSString *followers = nil;
    NSRange followersRange =
        FBPFakeFollowersNumberRangeBeforeMarker(line, @"người theo dõi");
    if (followersRange.location != NSNotFound)
        followers = [line substringWithRange:followersRange];
    if (!followers) {
        followersRange =
            FBPFakeFollowersNumberRangeBeforeMarker(line, @"followers");
        if (followersRange.location != NSNotFound)
            followers = [line substringWithRange:followersRange];
    }
    NSString *following = nil;
    NSRange followingRange =
        FBPFakeFollowersNumberRangeBeforeMarker(line, @"đang theo dõi");
    if (followingRange.location != NSNotFound)
        following = [line substringWithRange:followingRange];
    if (!following) {
        followingRange =
            FBPFakeFollowersNumberRangeBeforeMarker(line, @"Following");
        if (followingRange.location != NSNotFound)
            following = [line substringWithRange:followingRange];
    }
    if (outFollowers) *outFollowers = followers;
    if (outFollowing) *outFollowing = following;
}

/// YES when `value` looks like a followers subtitle line: short, starts
/// with a digit, carries a followers marker.
static BOOL FBPFakeFollowersStringIsFollowersLine(NSString *value) {
    if (!value.length || value.length > 120) return NO;
    if (![[NSCharacterSet decimalDigitCharacterSet]
            characterIsMember:[value characterAtIndex:0]]) return NO;
    return ([value rangeOfString:@"người theo dõi"
                          options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [value rangeOfString:@"followers"
                          options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [value rangeOfString:@"đang theo dõi"
                          options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [value rangeOfString:@"Following"
                          options:NSCaseInsensitiveSearch].location != NSNotFound);
}

/// `attr` with the follower/following numbers replaced in place by the
/// stored fake counts, or `attr` itself when nothing changes. Following
/// is replaced first (it sits to the right, so replacing it cannot shift
/// the followers number's range), keeping every attribute of the
/// original string.
static NSAttributedString *FBPFakeFollowersRewriteAttributedString(
        NSAttributedString *attr,
        NSString * _Nullable fakeFollowers,
        NSString * _Nullable fakeFollowing,
        BOOL *didRewrite) {
    NSString *plain = attr.string;
    // Dedupe: a line already carrying a marker twice ("3,8K người
    // theo dõi· 1 triệu người theo dõi · 0 đang theo dõi",
    // 2026-12-13 screenshot) collapses to the single fake line
    // instead of rewriting the first real half and keeping the
    // duplicate. Only reached for short digit-led subtitle lines.
    if (fakeFollowers.length && fakeFollowing.length) {
        NSString *lowerPlain = plain.lowercaseString;
        NSUInteger followersMarkers =
            [lowerPlain componentsSeparatedByString:@"người theo dõi"].count - 1 +
            [lowerPlain componentsSeparatedByString:@"followers"].count - 1;
        NSUInteger followingMarkers =
            [lowerPlain componentsSeparatedByString:@"đang theo dõi"].count - 1 +
            [lowerPlain componentsSeparatedByString:@"following"].count - 1;
        if (followersMarkers > 1 || followingMarkers > 1) {
            NSString *followersPart =
                [fakeFollowers.lowercaseString containsString:@"theo dõi"]
                    ? fakeFollowers
                    : [fakeFollowers
                          stringByAppendingString:@" người theo dõi"];
            NSString *followingPart =
                [fakeFollowing.lowercaseString containsString:@"theo dõi"]
                    ? fakeFollowing
                    : [fakeFollowing
                          stringByAppendingString:@" đang theo dõi"];
            NSDictionary *attrs = attr.length
                ? [attr attributesAtIndex:0 effectiveRange:NULL] : @{};
            if (didRewrite) *didRewrite = YES;
            FBPDiag(@"fakeFollowers", @"foa dedupe line=1");
            return [[NSAttributedString alloc]
                initWithString:[NSString stringWithFormat:@"%@ · %@",
                                    followersPart, followingPart]
                    attributes:attrs];
        }
    }
    NSMutableAttributedString *working = nil;
    NSArray *steps = @[
        @{ @"fake": fakeFollowing ?: @"",
           @"markers": @[ @"đang theo dõi", @"Following" ] },
        @{ @"fake": fakeFollowers ?: @"",
           @"markers": @[ @"người theo dõi", @"followers" ] },
    ];
    for (NSDictionary *step in steps) {
        NSString *fake = step[@"fake"];
        if (!fake.length) continue;
        for (NSString *marker in step[@"markers"]) {
            NSString *current = working ? working.string : plain;
            NSRange numberRange =
                FBPFakeFollowersNumberRangeBeforeMarker(current, marker);
            if (numberRange.location == NSNotFound) continue;
            NSString *number = [current substringWithRange:numberRange];
            if ([number isEqualToString:fake]) continue;
            if (!working) working = [attr mutableCopy];
            [working replaceCharactersInRange:numberRange withString:fake];
            if (didRewrite) *didRewrite = YES;
            break;
        }
    }
    // One-sided subtitle (iPhone 13 regular report, 2026-12-13: only
    // "0 đang theo dõi" shown): Facebook sometimes renders just the
    // following half, so replacing numbers in place can never show
    // the followers half. Complete the missing half in the same
    // string; after this both markers exist, so re-applying is a
    // no-op and nothing duplicates.
    NSString *current = working ? working.string : plain;
    NSString *lower = current.lowercaseString;
    BOOL hasFollowersMarker =
        [lower containsString:@"người theo dõi"] ||
        [lower containsString:@"followers"];
    BOOL hasFollowingMarker =
        [lower containsString:@"đang theo dõi"] ||
        [lower containsString:@"following"];
    if (fakeFollowers.length && fakeFollowing.length &&
        hasFollowersMarker != hasFollowingMarker) {
        if (!working) working = [attr mutableCopy];
        if (!hasFollowersMarker) {
            NSString *part =
                [fakeFollowers.lowercaseString containsString:@"theo dõi"]
                    ? fakeFollowers
                    : [fakeFollowers
                          stringByAppendingString:@" người theo dõi"];
            NSDictionary *attrs = working.length
                ? [working attributesAtIndex:0 effectiveRange:NULL] : @{};
            NSAttributedString *prefix = [[NSAttributedString alloc]
                initWithString:[part stringByAppendingString:@" · "]
                    attributes:attrs];
            [working insertAttributedString:prefix atIndex:0];
        } else {
            NSString *part =
                [fakeFollowing.lowercaseString containsString:@"theo dõi"]
                    ? fakeFollowing
                    : [fakeFollowing
                          stringByAppendingString:@" đang theo dõi"];
            NSDictionary *attrs = working.length
                ? [working attributesAtIndex:working.length - 1
                              effectiveRange:NULL] : @{};
            NSAttributedString *suffix = [[NSAttributedString alloc]
                initWithString:[@" · " stringByAppendingString:part]
                    attributes:attrs];
            [working appendAttributedString:suffix];
        }
        if (didRewrite) *didRewrite = YES;
    }
    return working ?: attr;
}

/// YES when any view in `root`'s subtree displays `target` as a
/// standalone name. BFS, capped, so a huge cell cannot stall a text-set
/// path; only called after a followers line is actually found.
static BOOL FBPFakeFollowersSubtreeContainsName(UIView *root, NSString *target) {
    if (!root || !target.length) return NO;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    while (queue.count && visited < 200) {
        UIView *candidate = queue[0];
        [queue removeObjectAtIndex:0];
        visited++;
        if (FBPFakeFollowersViewMatchesName(candidate, target)) return YES;
        [queue addObjectsFromArray:candidate.subviews];
    }
    return NO;
}

/// YES when the stored name is displayed anywhere in the same container
/// as `view`: walk up at most 8 levels, checking each ancestor's
/// subtree. The subtitle never contains the name — it lives in a
/// sibling text view of the same profile header.
static BOOL FBPFakeFollowersAncestorContainsName(UIView *view, NSString *target) {
    UIView *ancestor = view;
    for (NSInteger level = 0; level < 8 && ancestor; level++) {
        if (FBPFakeFollowersSubtreeContainsName(ancestor, target)) return YES;
        ancestor = ancestor.superview;
    }
    return NO;
}

static NSString *FBPFakeFollowersFoAViewText(UIView *view);

// --- Fast apply: timing + bounded retry ---------------------------------
//
// The counts used to take 5-10s to appear: the followers fragments
// mount before the own-profile marker button, the gate failed, the
// shift was cleared, and nothing retried until an incidental layout
// or scroll seconds later. Now a gate miss remembers the fragment
// views (weakly) and retries on a short ladder (50/100/200/400/800ms,
// ~1.5s worst case), and noting the marker re-applies immediately.
// First-seen -> applied is logged so the next device log proves the
// <1s target instead of guessing.

static CFAbsoluteTime gFBPFakeFollowersFirstSeen = 0;
static BOOL gFBPFakeFollowersAppliedLogged = NO;
static NSHashTable<UIView *> *gFBPFakeFollowersPendingViews;
static NSInteger gFBPFakeFollowersRetryStep = 0;
static BOOL gFBPFakeFollowersRetryPending = NO;

static void FBPFakeFollowersApplyToFoAContext(FoATextKitContext *ctx,
                                              UIView * _Nullable view);
static NSTextStorage *FBPFakeFollowersFoAStorage(UIView *view);

static void FBPFakeFollowersNoteFirstSeen(void) {
    if (!gFBPFakeFollowersFirstSeen) {
        gFBPFakeFollowersFirstSeen = CFAbsoluteTimeGetCurrent();
        gFBPFakeFollowersAppliedLogged = NO;
    }
}

static void FBPFakeFollowersNoteApplied(void) {
    if (gFBPFakeFollowersFirstSeen && !gFBPFakeFollowersAppliedLogged) {
        gFBPFakeFollowersAppliedLogged = YES;
        long ms = (long)lround(
            (CFAbsoluteTimeGetCurrent() - gFBPFakeFollowersFirstSeen) * 1000.0);
        FBPDiag(@"fakeFollowers", @"applied after %ldms", ms);
    }
    gFBPFakeFollowersFirstSeen = 0;
    gFBPFakeFollowersRetryStep = 0;
    [gFBPFakeFollowersPendingViews removeAllObjects];
}

static void FBPFakeFollowersRetryPendingNow(void) {
    if (!gFBPFakeFollowersPendingViews.count) return;
    NSArray<UIView *> *views = gFBPFakeFollowersPendingViews.allObjects;
    [gFBPFakeFollowersPendingViews removeAllObjects];
    for (UIView *view in views) {
        if (!view.window) continue;
        NSTextStorage *storage = FBPFakeFollowersFoAStorage(view);
        if (!storage) continue;
        // Re-enter through the context path: rebuild a context handle
        // from the view's ivar the same class-checked way.
        Class foaViewClass = objc_getClass("FoATextKitView");
        Ivar ctxIvar = foaViewClass
            ? class_getInstanceVariable(foaViewClass, "_ctx") : NULL;
        id ctx = ctxIvar ? object_getIvar(view, ctxIvar) : nil;
        if (ctx) FBPFakeFollowersApplyToFoAContext(ctx, view);
    }
}

static void FBPFakeFollowersScheduleRetry(UIView *view) {
    FBPFakeFollowersNoteFirstSeen();
    if (!gFBPFakeFollowersPendingViews)
        gFBPFakeFollowersPendingViews =
            [NSHashTable weakObjectsHashTable];
    if (view) [gFBPFakeFollowersPendingViews addObject:view];
    if (gFBPFakeFollowersRetryPending) return;
    static const double ladder[] = {0.02, 0.05, 0.10, 0.20, 0.40, 0.80};
    if (gFBPFakeFollowersRetryStep >= 6) return;
    double delay = ladder[gFBPFakeFollowersRetryStep++];
    gFBPFakeFollowersRetryPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        gFBPFakeFollowersRetryPending = NO;
        @try { FBPFakeFollowersRetryPendingNow(); }
        @catch (NSException *exception) {}
    });
}

// --- Auto own-profile gate (no name needed) -------------------------------
//
// Switching accounts broke the exact-name gate (CU Gấu vs Nguyễn An
// Khánh). Auto mode ignores the saved name and instead requires an
// own-profile-only button near the header: Bảng điều khiển / Chỉnh sửa
// trang cá nhân / Thêm vào tin (Dashboard / Edit profile / Add to
// story). Other people's profiles show Nhắn tin / Theo dõi instead, so
// no marker = no rewrite and no injected line. The marker view is
// cached weakly and revalidated (still in the same window, visible)
// on every gate check, so navigating to another profile invalidates
// it immediately instead of leaking through a time-based cache.

/// Always: nobody types a name any more.
static BOOL FBPFakeFollowersAutoEnabled(void) { return YES; }

static BOOL FBPFakeFollowersTextIsOwnMarker(NSString *text) { return LEMTextIsOwnMarker(text); }

static __weak UIView *gFBPFakeFollowersOwnMarkerView;
static BOOL gFBPFakeFollowersAutoLogged = NO;

static void FBPFakeFollowersNoteOwnMarker(UIView *markerView) {
    if (markerView) gFBPFakeFollowersOwnMarkerView = markerView;
    // The marker landing is the event the pending fragments were
    // waiting for: apply in this same runloop, not on the ladder.
    if (gFBPFakeFollowersPendingViews.count)
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { FBPFakeFollowersRetryPendingNow(); }
            @catch (NSException *exception) {}
        });
    if (!gFBPFakeFollowersAutoLogged) {
        gFBPFakeFollowersAutoLogged = YES;
        FBPDiag(@"fakeFollowers", @"auto own=1 applied");
    }
}

/// Cached marker still on screen in the same window as `view`?
static BOOL FBPFakeFollowersCachedOwnMarkerValid(UIView *view) {
    UIView *marker = gFBPFakeFollowersOwnMarkerView;
    if (!marker || !marker.window || marker.hidden || marker.alpha < 0.05)
        return NO;
    if (view.window && marker.window != view.window) return NO;
    CGRect frame = [marker convertRect:marker.bounds toView:nil];
    return CGRectIntersectsRect(frame, marker.window.bounds);
}

static UIWindow *FBPFakeFollowersKeyWindow(void);

/// Bounded key-window scan for an own-profile marker (throttled).
static BOOL FBPFakeFollowersWindowHasOwnMarker(void) {
    static CFAbsoluteTime lastScan = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastScan < 0.03) return NO;
    lastScan = now;
    UIWindow *window = FBPFakeFollowersKeyWindow();
    if (!window) return NO;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
    NSInteger visited = 0;
    while (queue.count && visited < 3000) {
        UIView *candidate = queue[0];
        [queue removeObjectAtIndex:0];
        visited++;
        if (candidate != window && candidate.window && !candidate.hidden) {
            NSString *text = FBPFakeFollowersFoAViewText(candidate);
            if (!text.length) text = FBPFakeFollowersViewDisplayText(candidate);
            if (FBPFakeFollowersTextIsOwnMarker(text)) {
                FBPFakeFollowersNoteOwnMarker(candidate);
                return YES;
            }
        }
        [queue addObjectsFromArray:candidate.subviews];
    }
    gFBPFakeFollowersOwnMarkerView = nil;
    gFBPFakeFollowersAutoLogged = NO;
    return NO;
}

/// The gate for both rewrite paths. Auto on: own-profile marker only,
/// saved name ignored. Auto off: exact saved name (manual fallback).
static BOOL FBPFakeFollowersGatePasses(UIView *view, NSString *name) {
    if (!FBPFakeFollowersAutoEnabled())
        return name.length &&
               FBPFakeFollowersAncestorContainsName(view, name);
    if (FBPFakeFollowersCachedOwnMarkerValid(view)) return YES;
    // Marker in an ancestor subtree (header container branch).
    UIView *ancestor = view;
    for (NSInteger level = 0; level < 8 && ancestor; level++) {
        NSMutableArray<UIView *> *queue =
            [NSMutableArray arrayWithObject:ancestor];
        NSInteger visited = 0;
        while (queue.count && visited < 200) {
            UIView *candidate = queue[0];
            [queue removeObjectAtIndex:0];
            visited++;
            NSString *text = FBPFakeFollowersViewDisplayText(candidate);
            if (FBPFakeFollowersTextIsOwnMarker(text)) {
                FBPFakeFollowersNoteOwnMarker(candidate);
                return YES;
            }
            [queue addObjectsFromArray:candidate.subviews];
        }
        ancestor = ancestor.superview;
    }
    return FBPFakeFollowersWindowHasOwnMarker();
}


/// YES when `value` is a bare count token ("10", "1.234", "10 234",
/// or abbreviated "3,8K" / "1,2M" / "1,2 triệu" — the K form was
/// missed before, so its half looked absent and the fake half was
/// appended after the real one, duplicating the line):
/// on the current profile header each piece of the subtitle is its own
/// FoATextKitView (Profile Lab dump: the count view is 16x17pt), so the
/// whole-line rewrite never sees a followers line.
static BOOL FBPFakeFollowersStringIsPureNumber(NSString *value) {
    NSString *trimmed = [value stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmed.length || trimmed.length > 16) return NO;
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    if (![digits characterIsMember:[trimmed characterAtIndex:0]]) return NO;
    NSString *core = trimmed;
    NSString *lower = trimmed.lowercaseString;
    for (NSString *suffix in @[ @" nghìn", @" triệu", @" tỷ" ]) {
        if ([lower hasSuffix:suffix]) {
            core = [trimmed substringToIndex:trimmed.length - suffix.length];
            break;
        }
    }
    if (core == trimmed && trimmed.length > 1) {
        unichar last = [trimmed characterAtIndex:trimmed.length - 1];
        if (last == 'K' || last == 'k' || last == 'M' || last == 'm' ||
            last == 'B' || last == 'b')
            core = [trimmed substringToIndex:trimmed.length - 1];
    }
    if (!core.length ||
        ![digits characterIsMember:[core characterAtIndex:core.length - 1]])
        return NO;
    NSCharacterSet *allowed =
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789., "];
    return [core rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}

/// The text a FoATextKitView currently draws, via its context storage.
/// Fail-safe: the fragment BFS calls this on every subview in the
/// header, most of which are NOT FoATextKitViews. Reading the _ctx
/// ivar at its FoATextKitView offset from a foreign view returns a
/// garbage pointer, and object_getIvar on that garbage crashed
/// Facebook entering the profile (18:28 crash, _class_lookUpIvar
/// SIGSEGV at 0x20). Every step is class-checked before the next
/// ivar read, so a wrong-class view simply yields nil.
static NSString *FBPFakeFollowersFoAViewText(UIView *view) {
    @try {
        Class foaViewClass = objc_getClass("FoATextKitView");
        if (!foaViewClass || ![view isKindOfClass:foaViewClass]) return nil;
        Ivar ctxIvar = class_getInstanceVariable(foaViewClass, "_ctx");
        if (!ctxIvar) return nil;
        id ctx = object_getIvar(view, ctxIvar);
        Class foaCtxClass = objc_getClass("FoATextKitContext");
        if (!foaCtxClass || ![ctx isKindOfClass:foaCtxClass]) return nil;
        Ivar storageIvar =
            class_getInstanceVariable(foaCtxClass, "_textStorage");
        if (!storageIvar) return nil;
        id storage = object_getIvar(ctx, storageIvar);
        if (![storage isKindOfClass:NSAttributedString.class]) return nil;
        return ((NSAttributedString *)storage).string;
    } @catch (NSException *exception) {
        return nil;
    }
}

// --- Fragment row layout -------------------------------------------------
//
// The subtitle row is separate FoATextKitView fragments laid out by
// flexbox (ComponentKit). Flexbox reassigns the original frames on
// every layout pass, so a one-time frame shift is wiped and the wider
// fake text overlaps its neighbours (18:42 screenshot: "1000" over
// "người theo dõi · 199" over "đang theo dõi"). Instead each fragment
// carries a stored shift relative to whatever frame flexbox assigned,
// re-applied after every layout pass of the row container and of the
// fragment itself. lastApplied distinguishes "flexbox reset the frame"
// from "our shift is already in place", so re-applying never
// accumulates.

static const void *kFBPFakeFollowersShiftX = &kFBPFakeFollowersShiftX;
static const void *kFBPFakeFollowersWidthDelta = &kFBPFakeFollowersWidthDelta;
static const void *kFBPFakeFollowersLastApplied = &kFBPFakeFollowersLastApplied;
static const void *kFBPFakeFollowersNumberDelta = &kFBPFakeFollowersNumberDelta;
static const void *kFBPFakeFollowersScaleX = &kFBPFakeFollowersScaleX;
static const void *kFBPFakeFollowersRowFragments = &kFBPFakeFollowersRowFragments;
static const void *kFBPFakeFollowersOverlay = &kFBPFakeFollowersOverlay;
static const void *kFBPFakeFollowersHiddenAlpha = &kFBPFakeFollowersHiddenAlpha;
static const void *kFBPFakeFollowersHiddenText = &kFBPFakeFollowersHiddenText;
static BOOL gFBPFakeFollowersOnFriends = NO; // the line stands in for "N friends"
static const void *kFBPFakeFollowersOverlayBaseFont =
    &kFBPFakeFollowersOverlayBaseFont;
static __weak UILabel *gFBPFakeFollowersOverlayLabel;
static NSHashTable<UIView *> *gFBPFakeFollowersHiddenViews;

static void FBPFakeFollowersRestoreFrame(UIView *view) {
    NSNumber *shift = objc_getAssociatedObject(view, kFBPFakeFollowersShiftX);
    if (!shift) return;
    NSValue *last = objc_getAssociatedObject(view, kFBPFakeFollowersLastApplied);
    if (!last) return;
    CGRect frame = view.frame;
    if (fabs(frame.origin.x - last.CGRectValue.origin.x) <= 0.5)
        frame.origin.x -= shift.doubleValue;
    CGFloat widthDelta =
        [objc_getAssociatedObject(view, kFBPFakeFollowersWidthDelta) doubleValue];
    if (fabs(frame.size.width - last.CGRectValue.size.width) <= 0.5)
        frame.size.width = MAX(1, frame.size.width - widthDelta);
    view.frame = frame;
}

static void FBPFakeFollowersClearShift(UIView *view) {
    FBPFakeFollowersRestoreFrame(view);
    objc_setAssociatedObject(view, kFBPFakeFollowersShiftX, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersWidthDelta, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersLastApplied, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersNumberDelta, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersScaleX, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.transform = CGAffineTransformIdentity;
    NSNumber *hiddenAlpha =
        objc_getAssociatedObject(view, kFBPFakeFollowersHiddenAlpha);
    if (hiddenAlpha) {
        view.alpha = hiddenAlpha.doubleValue;
        objc_setAssociatedObject(view, kFBPFakeFollowersHiddenAlpha, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, kFBPFakeFollowersHiddenText, nil,
                                 OBJC_ASSOCIATION_COPY_NONATOMIC);
        LEMSetCovered(view, NO);
        [gFBPFakeFollowersHiddenViews removeObject:view];
    }
}

static void FBPFakeFollowersSwizzleContainerLayout(Class cls);
static void FBPFakeFollowersTeardownOverlay(void) {
    UILabel *label = gFBPFakeFollowersOverlayLabel;
    if (label) {
        [label removeFromSuperview];
        gFBPFakeFollowersOverlayLabel = nil;
    }
    gFBPFakeFollowersOnFriends = NO;
    for (UIView *hidden in gFBPFakeFollowersHiddenViews.allObjects)
        FBPFakeFollowersClearShift(hidden);
    [gFBPFakeFollowersHiddenViews removeAllObjects];
}

/// Measured shrink-to-fit: UILabel's adjustsFontSizeToFitWidth did
/// not save the overlay when its frame was the narrow flexbox row
/// width (2026-12-13 23:48 screenshot: "0 đang theo..." at pt=18.8).
/// Measure the text at the big font and scale the font down by
/// exactly avail/measured when needed, with no floor that could
/// re-introduce truncation, and clip instead of ellipsizing.
static void FBPFakeFollowersFitLabel(UILabel *label, NSString *text,
                                     UIFont *bigFont, CGFloat availWidth) {
    CGFloat scale = 1;
    if (availWidth > 0 && text.length) {
        CGSize measured =
            [text sizeWithAttributes:@{NSFontAttributeName: bigFont}];
        if (measured.width > availWidth)
            scale = availWidth / measured.width;
    }
    label.font = [bigFont fontWithSize:bigFont.pointSize * scale];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.50;
    label.lineBreakMode = NSLineBreakByClipping;
}

/// Frame spanning the full window width minus 16pt margins, centred,
/// expressed in host coordinates. The host (flexbox row container)
/// is only ~222pt wide and centred, so a host-width label truncates;
/// the label must extend beyond the host bounds (host clipsToBounds
/// is forced off by the caller) while still scrolling with it.
static CGRect FBPFakeFollowersFullWidthFrame(UIView *host, CGFloat centerY,
                                             CGFloat height) {
    UIWindow *window = host.window;
    CGFloat windowWidth = window ? window.bounds.size.width
                                 : host.bounds.size.width;
    CGFloat width = MAX(0, windowWidth - 32);
    CGFloat x = window ? [host convertPoint:CGPointMake(16, 0)
                                   fromView:nil].x
                       : 16;
    return CGRectMake(x, centerY - height / 2, width, height);
}

/// Overlay takeover: ONE centred UILabel carries the exact full line
/// and every original fragment is hidden. Fragment-by-fragment
/// rewriting lost the "người theo dõi" marker fragment on relayout/
/// reuse (2026-12-13 23:27 screenshot: "11,9 triệu    · 0 đang theo
/// dõi", flickering). A single label cannot lose half its text, its
/// width is the host width with shrink-to-fit, and re-applying is
/// idempotent (frame/text only change when they actually differ),
/// so flexbox relayouts produce no flicker.

/// Font for the followers line, based on the sibling "Người sáng tạo
/// nội dung số · …" line read live from that view: exact creator font
/// read thin/regular on device while the creator line itself renders
/// bold. User 2026-12-21 12:27: small like the followers-small build
/// (~13.5pt) but bold like Beatvn — so semibold at creator size
/// clamped 13.5-14pt, NOT the 15.5pt bold-instant size.
/// Cached: overlay re-apply runs on every layout. Fallback 13.5pt.
static UIFont *FBPFakeFollowersFontFromAttrs(NSDictionary *attrs) {
    id font = attrs[NSFontAttributeName];
    if ([font isKindOfClass:UIFont.class]) return font;
    id ctFont = attrs[(NSString *)kCTFontAttributeName];
    if (ctFont && CFGetTypeID((CFTypeRef)ctFont) == CTFontGetTypeID()) {
        CTFontDescriptorRef desc = CTFontCopyFontDescriptor((CTFontRef)ctFont);
        UIFont *converted = [UIFont fontWithDescriptor:
            (__bridge UIFontDescriptor *)desc size:CTFontGetSize((CTFontRef)ctFont)];
        CFRelease(desc);
        return converted;
    }
    return nil;
}

static UIFont *FBPFakeFollowersCreatorLineFont(UIView *nearView) {
    static UIFont *cachedFont;
    static CFAbsoluteTime cachedAt = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (cachedFont && now - cachedAt < 5.0) return cachedFont;
    UIFont *found = nil;
    @try {
        UIWindow *window = nearView.window;
        if (window) {
            NSMutableArray<UIView *> *queue =
                [NSMutableArray arrayWithObject:window];
            NSInteger visited = 0;
            while (queue.count && visited < 2000 && !found) {
                UIView *view = queue[0];
                [queue removeObjectAtIndex:0];
                visited++;
                if (view.tag == 0x4C454D4F) continue;
                NSString *text = FBPFakeFollowersFoAViewText(view);
                if (!text.length) text = FBPFakeFollowersViewDisplayText(view);
                NSString *lower = text.lowercaseString;
                if ([lower containsString:@"sáng tạo nội dung"] ||
                    [lower containsString:@"digital creator"] ||
                    [lower containsString:@"content creator"]) {
                    if ([view isKindOfClass:UILabel.class])
                        found = ((UILabel *)view).font;
                    if (!found) {
                        // FoA storage attributes.
                        Class foaViewClass = objc_getClass("FoATextKitView");
                        if (foaViewClass && [view isKindOfClass:foaViewClass]) {
                            Ivar ctxIvar = class_getInstanceVariable(foaViewClass, "_ctx");
                            id ctx = ctxIvar ? object_getIvar(view, ctxIvar) : nil;
                            Class foaCtxClass = objc_getClass("FoATextKitContext");
                            if (foaCtxClass && [ctx isKindOfClass:foaCtxClass]) {
                                Ivar storageIvar = class_getInstanceVariable(foaCtxClass, "_textStorage");
                                id storage = storageIvar ? object_getIvar(ctx, storageIvar) : nil;
                                if ([storage isKindOfClass:NSAttributedString.class] &&
                                    ((NSAttributedString *)storage).length)
                                    found = FBPFakeFollowersFontFromAttrs(
                                        [(NSAttributedString *)storage
                                            attributesAtIndex:0 effectiveRange:NULL]);
                            }
                        }
                    }
                    if (!found && [view respondsToSelector:@selector(attributedText)]) {
                        id attr = [(id)view attributedText];
                        if ([attr isKindOfClass:NSAttributedString.class] &&
                            ((NSAttributedString *)attr).length)
                            found = FBPFakeFollowersFontFromAttrs(
                                [(NSAttributedString *)attr
                                    attributesAtIndex:0 effectiveRange:NULL]);
                    }
                    if (found && (found.pointSize < 11 || found.pointSize > 17))
                        found = nil;
                }
                [queue addObjectsFromArray:view.subviews];
            }
        }
    } @catch (__unused NSException *e) { found = nil; }
    if (!found)
        found = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    else {
        CGFloat small = MIN(MAX(found.pointSize, 13.5), 14.0);
        found = [UIFont systemFontOfSize:small weight:UIFontWeightSemibold];
    }
    if (!cachedFont || fabs(cachedFont.pointSize - found.pointSize) > 0.1)
        FBPDiag(@"fakeFollowers", @"creatorLineFont pt=%.1f", found.pointSize);
    cachedFont = found;
    cachedAt = now;
    return found;
}

static void FBPFakeFollowersShowOverlay(UIView *container,
                                        NSArray<UIView *> *rowViews,
                                        NSString *text,
                                        NSDictionary *attrs) {
    if (!container || !rowViews.count || !text.length) return;
    if (!gFBPFakeFollowersHiddenViews)
        gFBPFakeFollowersHiddenViews = [NSHashTable weakObjectsHashTable];
    for (UIView *fragment in rowViews) {
        if (!objc_getAssociatedObject(fragment,
                                      kFBPFakeFollowersHiddenAlpha)) {
            objc_setAssociatedObject(fragment,
                                     kFBPFakeFollowersHiddenAlpha,
                                     @(fragment.alpha),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(fragment, kFBPFakeFollowersHiddenText,
                                     FBPFakeFollowersFoAViewText(fragment),
                                     OBJC_ASSOCIATION_COPY_NONATOMIC);
            LEMSetCovered(fragment, YES);
        }
        if (fragment.alpha != 0) fragment.alpha = 0;
        fragment.transform = CGAffineTransformIdentity;
        [gFBPFakeFollowersHiddenViews addObject:fragment];
    }
    // Host stays the row container so the line scrolls with the
    // header; the frame below is full-window-width in host coords.
    UIView *host = container;
    host.clipsToBounds = NO;
    UILabel *label = gFBPFakeFollowersOverlayLabel;
    BOOL isNew = NO;
    if (!label || label.superview != host) {
        [label removeFromSuperview];
        label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.tag = 0x4C454D4F; // 'LEMO'
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 1;
        label.adjustsFontSizeToFitWidth = YES;
        // Font is scaled up below; the lower floor lets narrow
        // screens shrink back to ~the original minimum if needed.
        label.minimumScaleFactor = 0.50;
        label.backgroundColor = UIColor.clearColor;
        label.userInteractionEnabled = NO;
        [host addSubview:label];
        gFBPFakeFollowersOverlayLabel = label;
        isNew = YES;
    }
    UIFont *baseFont = attrs[NSFontAttributeName]
        ?: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    // Remember the unscaled font: re-apply passes it back in, so the
    // scale below never compounds across relayouts.
    objc_setAssociatedObject(label, kFBPFakeFollowersOverlayBaseFont,
                             baseFont, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    label.textColor = UIColor.labelColor;
    if (![label.text isEqualToString:text]) label.text = text;
    // Centre on the original row's centre, converted into host space.
    UIView *first = rowViews.firstObject;
    CGRect rowWindow = [first convertRect:first.bounds toView:nil];
    for (UIView *fragment in rowViews) {
        CGRect f = [fragment convertRect:fragment.bounds toView:nil];
        rowWindow = CGRectUnion(rowWindow, f);
    }
    CGRect rowInHost = [host convertRect:rowWindow fromView:nil];
    // Full window width minus margins, centred — NOT host width:
    // the flexbox row host is narrow and truncated the line.
    CGRect target = FBPFakeFollowersFullWidthFrame(
        host, CGRectGetMidY(rowInHost), 24);
    // Small but bold (user 2026-12-21 12:27): semibold 13.5-14pt.
    FBPFakeFollowersFitLabel(
        label, text, FBPFakeFollowersCreatorLineFont(host),
        target.size.width);
    if (fabs(label.frame.origin.x - target.origin.x) > 0.5 ||
        fabs(label.frame.origin.y - target.origin.y) > 0.5 ||
        fabs(label.frame.size.width - target.size.width) > 0.5 ||
        fabs(label.frame.size.height - target.size.height) > 0.5)
        label.frame = target;
    [host bringSubviewToFront:label];
    objc_setAssociatedObject(container, kFBPFakeFollowersOverlay, label,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(container, kFBPFakeFollowersRowFragments,
                             rowViews, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    FBPFakeFollowersSwizzleContainerLayout(container.class);
    if (isNew)
        FBPDiag(@"fakeFollowers",
                @"foa overlay=1 fragments=%lu host=%@ pt=%.1f w=%.0f text=%@",
                (unsigned long)rowViews.count,
                NSStringFromClass([host class]), label.font.pointSize,
                label.frame.size.width, text);
}

static void FBPFakeFollowersApplyShift(UIView *view) {
    NSNumber *shift = objc_getAssociatedObject(view, kFBPFakeFollowersShiftX);
    if (!shift) return;
    CGFloat widthDelta =
        [objc_getAssociatedObject(view, kFBPFakeFollowersWidthDelta) doubleValue];
    NSValue *last = objc_getAssociatedObject(view, kFBPFakeFollowersLastApplied);
    CGRect frame = view.frame;
    BOOL changed = NO;
    if (!last || fabs(frame.origin.x - last.CGRectValue.origin.x) > 0.5) {
        frame.origin.x += shift.doubleValue;
        changed = YES;
    }
    if (fabs(widthDelta) > 0.5 &&
        (!last || fabs(frame.size.width - last.CGRectValue.size.width) > 0.5)) {
        frame.size.width = MAX(1, frame.size.width + widthDelta);
        changed = YES;
    }
    if (changed) view.frame = frame;
    CGFloat scaleX =
        [objc_getAssociatedObject(view, kFBPFakeFollowersScaleX) doubleValue];
    view.transform = scaleX > 0 && fabs(scaleX - 1) > 0.001
        ? CGAffineTransformMakeScale(scaleX, 1)
        : CGAffineTransformIdentity;
    objc_setAssociatedObject(view, kFBPFakeFollowersLastApplied,
                             [NSValue valueWithCGRect:view.frame],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void FBPFakeFollowersSetShift(UIView *view, CGFloat shiftX,
                                     CGFloat widthDelta, CGFloat scaleX) {
    NSNumber *oldShift = objc_getAssociatedObject(view, kFBPFakeFollowersShiftX);
    NSNumber *oldWidth =
        objc_getAssociatedObject(view, kFBPFakeFollowersWidthDelta);
    NSNumber *oldScale =
        objc_getAssociatedObject(view, kFBPFakeFollowersScaleX);
    if (oldShift && fabs(oldShift.doubleValue - shiftX) <= 0.5 &&
        fabs(oldWidth.doubleValue - widthDelta) <= 0.5 &&
        fabs(oldScale.doubleValue - scaleX) <= 0.001) {
        FBPFakeFollowersApplyShift(view);
        return;
    }
    FBPFakeFollowersRestoreFrame(view);
    objc_setAssociatedObject(view, kFBPFakeFollowersShiftX, @(shiftX),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersWidthDelta, @(widthDelta),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersLastApplied, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, kFBPFakeFollowersScaleX, @(scaleX),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    FBPFakeFollowersApplyShift(view);
}

/// Re-apply (or, when the toggle is off, remove) the row shifts after
/// the container's own layout pass has reset fragment frames.
static void FBPFakeFollowersReapplyRow(UIView *container) {
    NSArray<UIView *> *fragments =
        objc_getAssociatedObject(container, kFBPFakeFollowersRowFragments);
    if (!fragments.count) return;
    if (!FBPEnabled(FBPKeyFakeFollowers)) {
        FBPFakeFollowersTeardownOverlay();
        for (UIView *fragment in fragments) FBPFakeFollowersClearShift(fragment);
        objc_setAssociatedObject(container, kFBPFakeFollowersRowFragments, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UILabel *overlay =
        objc_getAssociatedObject(container, kFBPFakeFollowersOverlay);
    if (overlay && overlay.superview && gFBPFakeFollowersOnFriends) {
        // The box now shows somebody else's line: give it back.
        for (UIView *fragment in fragments) {
            NSString *was = objc_getAssociatedObject(fragment, kFBPFakeFollowersHiddenText);
            NSString *is = FBPFakeFollowersFoAViewText(fragment);
            if (fragment.window && (was == is || [was isEqualToString:is])) continue;
            FBPFakeFollowersTeardownOverlay();
            objc_setAssociatedObject(container, kFBPFakeFollowersRowFragments, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
    }
    if (overlay && overlay.superview) {
        // Keep fragments hidden and the single line pinned to the
        // row centre after every flexbox relayout: no flicker.
        UIFont *baseFont = objc_getAssociatedObject(
            overlay, kFBPFakeFollowersOverlayBaseFont) ?: overlay.font;
        FBPFakeFollowersShowOverlay(container, fragments, overlay.text,
                                    @{ NSFontAttributeName: baseFont });
        return;
    }
    for (UIView *fragment in fragments) FBPFakeFollowersApplyShift(fragment);
}

/// Swizzle layoutSubviews on the row container's class so shifts are
/// re-applied right after flexbox assigns the original frames. Only
/// the container class is touched; when it inherits layoutSubviews an
/// override is added instead of replacing the superclass method
/// (which would swizzle every UIView).
static void FBPFakeFollowersSwizzleContainerLayout(Class cls) {
    if (!cls || cls == UIView.class) return;
    if (cls == objc_getClass("FoATextKitView")) return;
    static NSMutableSet<NSString *> *swizzled;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ swizzled = [NSMutableSet set]; });
    NSString *name = NSStringFromClass(cls);
    @synchronized (swizzled) {
        if ([swizzled containsObject:name]) return;
        [swizzled addObject:name];
    }
    SEL sel = @selector(layoutSubviews);
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    IMP origIMP = method_getImplementation(method);
    const char *types = method_getTypeEncoding(method);
    IMP newIMP = imp_implementationWithBlock(^(UIView *self) {
        ((void (*)(id, SEL))origIMP)(self, sel);
        @try {
            FBPFakeFollowersReapplyRow(self);
        } @catch (NSException *exception) {
        }
    });
    BOOL direct = NO;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == sel) { direct = YES; break; }
    }
    free(methods);
    if (direct) {
        method_setImplementation(method, newIMP);
    } else {
        class_addMethod(cls, sel, newIMP, types);
    }
}

/// The text storage a FoATextKitView draws from, class-checked at
/// every ivar step (see FBPFakeFollowersFoAViewText for why).
static NSTextStorage *FBPFakeFollowersFoAStorage(UIView *view) {
    @try {
        Class foaViewClass = objc_getClass("FoATextKitView");
        if (!foaViewClass || ![view isKindOfClass:foaViewClass]) return nil;
        Ivar ctxIvar = class_getInstanceVariable(foaViewClass, "_ctx");
        if (!ctxIvar) return nil;
        id ctx = object_getIvar(view, ctxIvar);
        Class foaCtxClass = objc_getClass("FoATextKitContext");
        if (!foaCtxClass || ![ctx isKindOfClass:foaCtxClass]) return nil;
        Ivar storageIvar =
            class_getInstanceVariable(foaCtxClass, "_textStorage");
        if (!storageIvar) return nil;
        id storage = object_getIvar(ctx, storageIvar);
        if (![storage isKindOfClass:NSTextStorage.class]) return nil;
        return (NSTextStorage *)storage;
    } @catch (NSException *exception) {
        return nil;
    }
}

static CGFloat FBPFakeFollowersTextWidth(NSString *text, NSDictionary *attrs) {
    if (!text.length) return 0;
    NSMutableDictionary *attributes =
        attrs ? [attrs mutableCopy] : [NSMutableDictionary dictionary];
    if (!attributes[NSFontAttributeName]) {
        attributes[NSFontAttributeName] =
            [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    }
    return ceil([text sizeWithAttributes:attributes].width);
}

/// Fragment path: the subtitle is separate FoATextKitView fragments
/// ("10", "người theo dõi", "·", "4", "đang theo dõi"). Find the
/// profile header container (first ancestor whose subtree shows the
/// stored name and a marker), identify both numbers by the marker
/// immediately to their right, replace each number in place with the
/// stored text verbatim, then lay the whole row out again: every
/// fragment right of a widened number shifts by that number's growth,
/// and the row is re-centred by half the total growth. Shifts are
/// stored per fragment and re-applied after every layout pass, so
/// flexbox resetting frames cannot bring the overlap back.
static void FBPFakeFollowersApplyToFragment(FoATextKitContext *ctx,
                                            UIView *view,
                                            NSTextStorage *storage) {
    NSString *name = FBPFakeFollowersTargetName();
    NSString *fakeFollowers =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowerCount, @"1 triệu");
    NSString *fakeFollowing =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowingCount, @"199");
    if ((!FBPFakeFollowersAutoEnabled() && !name) ||
        (!fakeFollowers.length && !fakeFollowing.length)) {
        FBPFakeFollowersClearShift(view);
        return;
    }

    BOOL autoGate = FBPFakeFollowersAutoEnabled() &&
                    FBPFakeFollowersGatePasses(view, name);
    NSArray<NSDictionary *> *fragments = nil;
    UIView *container = nil;
    NSArray<NSDictionary *> *fallbackFragments = nil;
    UIView *fallbackContainer = nil;
    UIView *ancestor = view;
    for (NSInteger level = 0; level < 10 && ancestor && !fragments; level++) {
        NSMutableArray<NSDictionary *> *found = [NSMutableArray array];
        NSMutableArray<UIView *> *queue =
            [NSMutableArray arrayWithObject:ancestor];
        NSInteger visited = 0;
        BOOL hasName = NO, hasMarker = NO;
        BOOL hasFollowersMarker = NO, hasFollowingMarker = NO;
        while (queue.count && visited < 600) {
            UIView *candidate = queue[0];
            [queue removeObjectAtIndex:0];
            visited++;
            NSString *text = FBPFakeFollowersFoAViewText(candidate);
            if (!text.length) text = FBPFakeFollowersViewDisplayText(candidate);
            if (text.length) {
                CGRect windowFrame =
                    [candidate convertRect:candidate.bounds toView:nil];
                [found addObject:@{ @"view": candidate, @"text": text,
                                    @"frame": [NSValue valueWithCGRect:windowFrame] }];
                if (name && FBPFakeFollowersNameRangeInString(text, name)) hasName = YES;
                NSString *lower = text.lowercaseString;
                if ([lower containsString:@"theo dõi"] ||
                    [lower containsString:@"follow"]) hasMarker = YES;
                if ([lower containsString:@"người theo dõi"] ||
                    [lower isEqualToString:@"followers"])
                    hasFollowersMarker = YES;
                if ([lower containsString:@"đang theo dõi"] ||
                    [lower isEqualToString:@"following"])
                    hasFollowingMarker = YES;
            }
            [queue addObjectsFromArray:candidate.subviews];
        }
        // Auto gate passes for every ancestor, so the first container
        // holding any marker can be just "number + người theo dõi"
        // (2 fragments, 2026-12-13 log) — shifting only those left
        // "· 0 đang theo dõi" in place and the widened fake text
        // overlapped it. Keep climbing until the container holds
        // BOTH markers (the whole row); remember the first partial
        // container as a fallback for one-marker profiles.
        if ((FBPFakeFollowersAutoEnabled() ? autoGate : hasName) && hasMarker) {
            if (hasFollowersMarker && hasFollowingMarker) {
                fragments = found;
                container = ancestor;
            } else if (!fallbackFragments) {
                fallbackFragments = found;
                fallbackContainer = ancestor;
            }
        }
        ancestor = ancestor.superview;
    }
    if (!fragments) {
        fragments = fallbackFragments;
        container = fallbackContainer;
    }
    static BOOL loggedFragment = NO;
    if (!loggedFragment) {
        loggedFragment = YES;
        FBPDiag(@"fakeFollowers", @"foa fragment=1 gate=%d",
                fragments ? 1 : 0);
    }
    if (!fragments) {
        // Gate failed: another profile, a reused view, or the marker
        // button has not mounted yet (the 5-10s delay). Never leave a
        // stale shift behind, but retry on the fast ladder.
        if (objc_getAssociatedObject(view, kFBPFakeFollowersHiddenAlpha))
            FBPFakeFollowersTeardownOverlay();
        FBPFakeFollowersClearShift(view);
        FBPFakeFollowersScheduleRetry(view);
        return;
    }

    // Row fragments: FoATextKitViews on the same row as `view`, left
    // to right. Container views with accessibility text are excluded
    // so nothing is shifted twice.
    Class foaViewClass = objc_getClass("FoATextKitView");
    CGRect viewFrame = [view convertRect:view.bounds toView:nil];
    NSMutableArray<NSDictionary *> *row = [NSMutableArray array];
    for (NSDictionary *fragment in fragments) {
        UIView *candidate = fragment[@"view"];
        if (foaViewClass && ![candidate isKindOfClass:foaViewClass]) continue;
        CGRect frame = [fragment[@"frame"] CGRectValue];
        if (fabs(CGRectGetMidY(frame) - CGRectGetMidY(viewFrame)) > 12)
            continue;
        BOOL duplicate = NO;
        for (NSDictionary *existing in row)
            if (existing[@"view"] == candidate) { duplicate = YES; break; }
        if (!duplicate) {
            // Store the pre-shift (flexbox) frame: identification and
            // layout must work from original geometry, not from a
            // previous pass's shifted/overlapping frames.
            // Only undo the stored shift when the current frame is
            // still our applied frame. Flexbox may already have
            // reset it to the original; subtracting again made the
            // row alternate between two layouts (2026-12-13 log).
            NSValue *lastApplied = objc_getAssociatedObject(
                candidate, kFBPFakeFollowersLastApplied);
            BOOL shiftInPlace = lastApplied &&
                fabs(candidate.frame.origin.x -
                     lastApplied.CGRectValue.origin.x) <= 0.5 &&
                fabs(candidate.frame.size.width -
                     lastApplied.CGRectValue.size.width) <= 0.5;
            CGFloat existingShift = shiftInPlace
                ? [objc_getAssociatedObject(candidate,
                                            kFBPFakeFollowersShiftX)
                      doubleValue]
                : 0;
            CGFloat existingWidthDelta = shiftInPlace
                ? [objc_getAssociatedObject(candidate,
                                            kFBPFakeFollowersWidthDelta)
                      doubleValue]
                : 0;
            CGRect original = CGRectMake(
                frame.origin.x - existingShift, frame.origin.y,
                MAX(1, frame.size.width - existingWidthDelta),
                frame.size.height);
            NSMutableDictionary *entry = [fragment mutableCopy];
            entry[@"frame"] = [NSValue valueWithCGRect:original];
            [row addObject:entry];
        }
    }
    [row sortUsingComparator:^NSComparisonResult(NSDictionary *a,
                                                 NSDictionary *b) {
        CGFloat ax = CGRectGetMinX([a[@"frame"] CGRectValue]);
        CGFloat bx = CGRectGetMinX([b[@"frame"] CGRectValue]);
        return ax < bx ? NSOrderedAscending
                       : (ax > bx ? NSOrderedDescending : NSOrderedSame);
    }];

    // One-sided row completion (iPhone 13 regular: only the
    // following half renders). The missing half is folded into the
    // surviving number fragment, so the row itself carries the full
    // line instead of depending on a fragment Facebook never made.
    NSString *followersPart =
        [fakeFollowers.lowercaseString containsString:@"theo dõi"]
            ? fakeFollowers
            : [fakeFollowers stringByAppendingString:@" người theo dõi"];
    NSString *followingPart =
        [fakeFollowing.lowercaseString containsString:@"theo dõi"]
            ? fakeFollowing
            : [fakeFollowing stringByAppendingString:@" đang theo dõi"];
    NSString *onlyFollowingFake =
        [NSString stringWithFormat:@"%@ · %@", followersPart, fakeFollowing];
    NSString *fullLineFake =
        [NSString stringWithFormat:@"%@ · %@", followersPart, followingPart];

    // Identify each number by the marker immediately to its right.
    NSMutableDictionary<NSValue *, NSDictionary *> *numbers =
        [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, UIView *> *markerViews =
        [NSMutableDictionary dictionary];
    for (NSDictionary *fragment in row) {
        NSString *lower = [fragment[@"text"] lowercaseString];
        BOOL isFollowing = [lower containsString:@"đang theo dõi"] ||
                           [lower isEqualToString:@"following"];
        BOOL isFollowers = !isFollowing &&
            ([lower containsString:@"người theo dõi"] ||
             [lower isEqualToString:@"followers"]);
        if (!isFollowers && !isFollowing) continue;
        CGRect markerFrame = [fragment[@"frame"] CGRectValue];
        NSDictionary *best = nil;
        CGFloat bestGap = CGFLOAT_MAX;
        for (NSDictionary *candidate in row) {
            if (candidate == fragment) continue;
            NSString *text = candidate[@"text"];
            // Any short digit-led fragment left of a marker is that
            // marker's count, whatever abbreviation Facebook used
            // ("3,8K" slipped past the pure-number check and the
            // fake half was appended after the real one).
            NSString *trimmedText = [text stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            BOOL digitLed = trimmedText.length && trimmedText.length <= 16 &&
                [[NSCharacterSet decimalDigitCharacterSet]
                    characterIsMember:[trimmedText characterAtIndex:0]] &&
                [trimmedText.lowercaseString rangeOfString:@"theo dõi"].location == NSNotFound;
            BOOL isNumber = FBPFakeFollowersStringIsPureNumber(text) ||
                digitLed ||
                [text isEqualToString:fakeFollowers] ||
                [text isEqualToString:fakeFollowing] ||
                [text isEqualToString:onlyFollowingFake] ||
                [text isEqualToString:fullLineFake];
            if (!isNumber) continue;
            CGRect frame = [candidate[@"frame"] CGRectValue];
            CGFloat gap = CGRectGetMinX(markerFrame) - CGRectGetMaxX(frame);
            if (gap < -2 || gap > 40 || gap >= bestGap) continue;
            bestGap = gap;
            best = candidate;
        }
        if (best) {
            markerViews[isFollowing ? @"following" : @"followers"] =
                fragment[@"view"];
            numbers[[NSValue valueWithNonretainedObject:best[@"view"]]] = @{
                @"role": isFollowing ? @"following" : @"followers",
                @"fake": isFollowing ? fakeFollowing : fakeFollowers,
            };
        }
    }
    if (!numbers.count) {
        FBPFakeFollowersClearShift(view);
        return;
    }
    // Overlay takeover (see FBPFakeFollowersShowOverlay): exactly one
    // tight centred line, whatever fragments Facebook rendered —
    // both halves, one half, abbreviated counts, any width.
    {
        NSMutableArray<UIView *> *overlayRow = [NSMutableArray array];
        for (NSDictionary *fragment in row)
            [overlayRow addObject:fragment[@"view"]];
        NSDictionary *overlayAttrs = storage.length
            ? [storage attributesAtIndex:0 effectiveRange:NULL] : @{};
        FBPFakeFollowersShowOverlay(container, overlayRow, fullLineFake,
                                    overlayAttrs);
        FBPFakeFollowersNoteApplied();
        return;
    }
    BOOL hasFollowersRole = markerViews[@"followers"] != nil;
    BOOL hasFollowingRole = markerViews[@"following"] != nil;
    // Dedupe guard: if BOTH marker texts are on the row, the line
    // is complete even when one count went unidentified — never
    // fold the missing half into the other number, that is exactly
    // how "3,8K người theo dõi· 1 triệu người theo dõi · 0 đang
    // theo dõi" happened. Completion is only for a row where the
    // other marker text itself is absent (iPhone 13 one-sided).
    BOOL rowHasFollowersText = NO, rowHasFollowingText = NO;
    for (NSDictionary *fragment in row) {
        NSString *lower = [fragment[@"text"] lowercaseString];
        if ([lower containsString:@"người theo dõi"] ||
            [lower isEqualToString:@"followers"])
            rowHasFollowersText = YES;
        if ([lower containsString:@"đang theo dõi"] ||
            [lower isEqualToString:@"following"])
            rowHasFollowingText = YES;
    }
    if (rowHasFollowersText && rowHasFollowingText &&
        hasFollowersRole != hasFollowingRole)
        FBPDiag(@"fakeFollowers",
                @"foa dedupe guard=1 followersRole=%d followingRole=%d",
                hasFollowersRole ? 1 : 0, hasFollowingRole ? 1 : 0);
    UIView *blankMarkerView = nil;
    if (fakeFollowers.length && fakeFollowing.length &&
        hasFollowersRole != hasFollowingRole &&
        !(rowHasFollowersText && rowHasFollowingText)) {
        for (NSValue *key in numbers.allKeys) {
            NSMutableDictionary *info = [numbers[key] mutableCopy];
            info[@"fake"] = hasFollowingRole ? onlyFollowingFake
                                             : fullLineFake;
            numbers[key] = info;
        }
        // Only-followers: the full line now lives in the number
        // fragment, so the surviving marker fragment is blanked to
        // avoid printing "người theo dõi" twice.
        if (hasFollowersRole) blankMarkerView = markerViews[@"followers"];
        FBPDiag(@"fakeFollowers",
                @"foa oneSided followers=%d following=%d completed=1",
                hasFollowersRole ? 1 : 0, hasFollowingRole ? 1 : 0);
    }

    // Replace each number verbatim and measure its growth against the
    // real text it replaced.
    NSMutableDictionary<NSValue *, NSNumber *> *deltas =
        [NSMutableDictionary dictionary];
    CGFloat totalDelta = 0;
    for (NSDictionary *fragment in row) {
        UIView *candidate = fragment[@"view"];
        NSDictionary *info =
            numbers[[NSValue valueWithNonretainedObject:candidate]];
        if (!info) continue;
        NSString *fake = info[@"fake"];
        CGFloat delta = 0;
        if (fake.length) {
            NSTextStorage *numberStorage =
                candidate == view ? storage
                                  : FBPFakeFollowersFoAStorage(candidate);
            NSString *current = numberStorage.string ?: fragment[@"text"];
            NSDictionary *attrs = numberStorage.length
                ? [numberStorage attributesAtIndex:0 effectiveRange:NULL]
                : @{};
            if (![current isEqualToString:fake]) {
                delta = FBPFakeFollowersTextWidth(fake, attrs) -
                        FBPFakeFollowersTextWidth(current, attrs);
                if (numberStorage) {
                    NSMutableAttributedString *rewritten =
                        [[NSMutableAttributedString alloc]
                            initWithString:fake attributes:attrs];
                    [numberStorage setAttributedString:rewritten];
                }
                objc_setAssociatedObject(candidate,
                                         kFBPFakeFollowersNumberDelta,
                                         @(delta),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } else {
                NSNumber *stored = objc_getAssociatedObject(
                    candidate, kFBPFakeFollowersNumberDelta);
                if (stored) {
                    delta = stored.doubleValue;
                } else {
                    CGFloat widthDelta = [objc_getAssociatedObject(
                        candidate, kFBPFakeFollowersWidthDelta) doubleValue];
                    delta = FBPFakeFollowersTextWidth(fake, attrs) -
                            (candidate.frame.size.width - widthDelta);
                }
            }
        }
        deltas[[NSValue valueWithNonretainedObject:candidate]] = @(delta);
        totalDelta += delta;
    }

    // Lay the whole row out again by measured rendered widths:
    // every fragment (numbers AND markers AND the dot) is placed
    // sequentially with a guaranteed minimum gap, then the row is
    // re-centred on its original centre and clamped to the window.
    // Shifting only fragments right of a widened number was not
    // enough when a marker fragment was missing from the row or the
    // measured growth understated the real glyph width — the fake
    // "69,96 triệu" ran into "· 0 đang theo dõi" (2026-12-13).
    NSMutableArray<UIView *> *rowViews = [NSMutableArray array];
    NSMutableArray<NSNumber *> *renderedWidths = [NSMutableArray array];
    NSMutableArray<NSValue *> *originalFrames = [NSMutableArray array];
    CGFloat rowMinX = CGFLOAT_MAX, rowMaxX = -CGFLOAT_MAX;
    for (NSDictionary *fragment in row) {
        UIView *candidate = fragment[@"view"];
        // fragment[@"frame"] is already the pre-shift original frame.
        CGRect original = [fragment[@"frame"] CGRectValue];
        [originalFrames addObject:[NSValue valueWithCGRect:original]];
        rowMinX = MIN(rowMinX, CGRectGetMinX(original));
        rowMaxX = MAX(rowMaxX, CGRectGetMaxX(original));

        NSDictionary *info =
            numbers[[NSValue valueWithNonretainedObject:candidate]];
        NSString *renderedText = fragment[@"text"];
        if (candidate == blankMarkerView) {
            renderedText = @"";
            NSTextStorage *markerStorage =
                FBPFakeFollowersFoAStorage(candidate);
            if (markerStorage.length) {
                NSDictionary *markerAttrs =
                    [markerStorage attributesAtIndex:0 effectiveRange:NULL];
                [markerStorage setAttributedString:
                    [[NSAttributedString alloc] initWithString:@""
                                                    attributes:markerAttrs]];
            }
        }
        if (info && [info[@"fake"] length]) renderedText = info[@"fake"];
        NSTextStorage *fragStorage = candidate == view
            ? storage : FBPFakeFollowersFoAStorage(candidate);
        NSDictionary *attrs = fragStorage.length
            ? [fragStorage attributesAtIndex:0 effectiveRange:NULL] : @{};
        // Glyph-tight: measure the trimmed text. Fragment strings
        // carry padding spaces and the flexbox frame is wider than
        // the glyphs, which read as wide gaps ("18      người theo
        // dõi") even at a 4pt nominal gap.
        NSString *trimmed = [renderedText stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        CGFloat measured = FBPFakeFollowersTextWidth(trimmed, attrs);
        // +4pt padding: measured width alone clipped the final
        // "i" of "theo dõi" (91/87pt fragments, 2026-12-13).
        CGFloat width = ceil(measured) + 4;
        [renderedWidths addObject:@(width)];
    }
    // Frame widths keep +4pt anti-clip padding, but the cursor
    // advances only measured+2 so padding overlaps the next
    // fragment: effective visual gap ~2pt, not 8pt (2026-12-13).
    CGFloat totalWidth = 0;
    for (NSUInteger i = 0; i < row.count; i++) {
        totalWidth += renderedWidths[i].doubleValue - 4;
        if (i + 1 < row.count) totalWidth += 2;
    }
    CGFloat windowWidth = view.window.bounds.size.width;
    // Narrow screens (iPhone 13 regular, 390pt): a long fake line
    // centred at natural width pushes one half off-screen. Scale
    // the whole row horizontally just enough to fit with 8pt
    // margins instead of letting either half disappear.
    CGFloat scaleX = 1;
    if (windowWidth > 0 && totalWidth > windowWidth - 16)
        scaleX = MAX(0.72, (windowWidth - 16) / totalWidth);
    CGFloat scaledTotal = totalWidth * scaleX;
    CGFloat cursor = (rowMinX + rowMaxX) / 2 - scaledTotal / 2;
    if (windowWidth > 0)
        cursor = MIN(MAX(cursor, 8), MAX(8, windowWidth - 8 - scaledTotal));
    NSMutableString *layoutLog = [NSMutableString string];
    for (NSUInteger i = 0; i < row.count; i++) {
        UIView *candidate = row[i][@"view"];
        CGRect original = [originalFrames[i] CGRectValue];
        CGFloat width = renderedWidths[i].doubleValue;
        // Transform scales around the centre, so compensate half
        // the shrink to land the visual left edge on the cursor.
        CGFloat shiftX = cursor - CGRectGetMinX(original) -
                         (width - width * scaleX) / 2;
        CGFloat widthDelta = width - original.size.width;
        FBPFakeFollowersSetShift(candidate, shiftX, widthDelta, scaleX);
        [rowViews addObject:candidate];
        [layoutLog appendFormat:@" [%lu x=%.0f w=%.0f->%.0f shift=%.0f]",
         (unsigned long)i, CGRectGetMinX(original), original.size.width,
         width, shiftX];
        cursor += (width - 4) * scaleX;
        if (i + 1 < row.count) cursor += 2 * scaleX; // visual gap
    }

    NSArray<UIView *> *previousRow =
        objc_getAssociatedObject(container, kFBPFakeFollowersRowFragments);
    for (UIView *previous in previousRow)
        if (![rowViews containsObject:previous])
            FBPFakeFollowersClearShift(previous);
    objc_setAssociatedObject(container, kFBPFakeFollowersRowFragments,
                             rowViews, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    FBPFakeFollowersSwizzleContainerLayout(container.class);

    FBPFakeFollowersNoteApplied();
    static NSString *lastLayoutLog = nil;
    NSString *layoutKey = [NSString stringWithFormat:@"%lu/%ld%@",
        (unsigned long)rowViews.count, (long)lround(totalDelta), layoutLog];
    if (![layoutKey isEqualToString:lastLayoutLog]) {
        lastLayoutLog = layoutKey;
        FBPDiag(@"fakeFollowers",
                @"foa rowLayout=7 gap=2 fragments=%lu totalDelta=%ld totalW=%.0f winW=%.0f scale=%.2f%@",
                (unsigned long)rowViews.count, (long)lround(totalDelta),
                totalWidth, windowWidth, scaleX, layoutLog);
    }
}

/// "người theo dõi" or its like drawn by a neighbour of this view.
static BOOL FBPFakeFollowersWordIsNear(UIView *view) {
    UIView *box = view.superview;
    for (NSInteger level = 0; level < 4 && box; level++, box = box.superview) {
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:box];
        for (NSUInteger at = 0; at < queue.count && at < 60; at++) {
            if (LEMTextIsFollowPiece(LEMFoAText(queue[at]).string)) return YES;
            [queue addObjectsFromArray:queue[at].subviews];
        }
    }
    return NO;
}

/// Rewrite the numbers inside a FoATextKitContext's text storage before
/// the layer draws. Idempotent: an already-fake string is a no-op, and
/// it runs on every call because layoutSubviews can rebuild the context
/// from FOALabel's still-real attributedText.
static void FBPFakeFollowersApplyToFoAContext(FoATextKitContext *ctx,
                                              UIView * _Nullable view) {
    if (!ctx) return;
    if (!FBPEnabled(FBPKeyFakeFollowers)) return;
    // Fail-safe: never read ivars off an object whose class has not
    // been verified, and never let an exception escape into Facebook's
    // layout/mount path — worst case the real numbers stay.
    Class foaCtxClass = objc_getClass("FoATextKitContext");
    if (!foaCtxClass || ![(id)ctx isKindOfClass:foaCtxClass]) return;
    Ivar storageIvar =
        class_getInstanceVariable(foaCtxClass, "_textStorage");
    if (!storageIvar) return;
    NSTextStorage *storage = nil;
    @try {
        id rawStorage = object_getIvar(ctx, storageIvar);
        if ([rawStorage isKindOfClass:NSTextStorage.class])
            storage = (NSTextStorage *)rawStorage;
    } @catch (NSException *exception) {
        return;
    }
    if (!storage) return;
    NSAttributedString *current = (NSAttributedString *)storage;
    NSString *plain = current.string;
    // A fragment whose storage already holds the fake text still
    // needs its row layout re-applied after flexbox resets frames;
    // returning early here was the overlap bug.
    NSString *fakeFollowersValue =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowerCount, @"1 triệu");
    NSString *fakeFollowingValue =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowingCount, @"199");
    NSString *followersPartValue =
        [fakeFollowersValue.lowercaseString containsString:@"theo dõi"]
            ? fakeFollowersValue
            : [fakeFollowersValue
                  stringByAppendingString:@" người theo dõi"];
    NSString *followingPartValue =
        [fakeFollowingValue.lowercaseString containsString:@"theo dõi"]
            ? fakeFollowingValue
            : [fakeFollowingValue
                  stringByAppendingString:@" đang theo dõi"];
    BOOL isFragment = FBPFakeFollowersStringIsPureNumber(plain) ||
        (fakeFollowersValue.length &&
         [plain isEqualToString:fakeFollowersValue]) ||
        (fakeFollowingValue.length &&
         [plain isEqualToString:fakeFollowingValue]) ||
        [plain isEqualToString:[NSString stringWithFormat:@"%@ · %@",
            followersPartValue, fakeFollowingValue]] ||
        [plain isEqualToString:[NSString stringWithFormat:@"%@ · %@",
            followersPartValue, followingPartValue]];
    // A view LEM hid that now says something else has been given to another line.
    if (view && objc_getAssociatedObject(view, kFBPFakeFollowersHiddenAlpha)) {
        NSString *was = objc_getAssociatedObject(view, kFBPFakeFollowersHiddenText);
        if (was && ![was isEqualToString:plain]) FBPFakeFollowersClearShift(view);
    }
    // Every like and comment count in the feed is a bare number as well. Only one with
    // the word beside it is worth the walk through the page that follows.
    if (isFragment && !FBPFakeFollowersWordIsNear(view)) return;
    if (isFragment || FBPFakeFollowersStringIsFollowersLine(plain))
        FBPFakeFollowersNoteFirstSeen();
    if (view && isFragment) {
        @try {
            FBPFakeFollowersApplyToFragment(ctx, view, storage);
        } @catch (NSException *exception) {
            static BOOL loggedFragmentException = NO;
            if (!loggedFragmentException) {
                loggedFragmentException = YES;
                FBPDiag(@"fakeFollowers", @"foa fragment exception=1");
            }
        }
        return;
    }
    if (!FBPFakeFollowersStringIsFollowersLine(plain)) {
        if (plain.length) {
            static BOOL loggedNotLine = NO;
            if (!loggedNotLine) {
                loggedNotLine = YES;
                FBPDiag(@"fakeFollowers", @"foa notLine=1 len=%lu",
                        (unsigned long)plain.length);
            }
        }
        return;
    }
    NSString *realFollowers = nil, *realFollowing = nil;
    FBPFakeFollowersRealCounts(plain, &realFollowers, &realFollowing);
    if (!realFollowers.length && !realFollowing.length) return;
    NSString *fakeFollowers =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowerCount, @"1 triệu");
    NSString *fakeFollowing =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowingCount, @"199");
    if (!fakeFollowers.length && !fakeFollowing.length) return;
    NSString *name = FBPFakeFollowersTargetName();
    if (!FBPFakeFollowersAutoEnabled() && !name) return;
    static BOOL loggedFoaCtx = NO;
    if (!loggedFoaCtx) {
        loggedFoaCtx = YES;
        FBPDiag(@"fakeFollowers", @"foa ctx=1");
    }
    if (!view || !FBPFakeFollowersGatePasses(view, name)) {
        static BOOL loggedFoaGateMiss = NO;
        if (!loggedFoaGateMiss) {
            loggedFoaGateMiss = YES;
            FBPDiag(@"fakeFollowers", @"foa nameGate=0 skipped=1");
        }
        if (view) FBPFakeFollowersScheduleRetry(view);
        return;
    }
    BOOL didRewrite = NO;
    NSAttributedString *rewritten =
        FBPFakeFollowersRewriteAttributedString(current, fakeFollowers,
                                                fakeFollowing, &didRewrite);
    if (!didRewrite) return;
    // The FoA storage forwards setAttributedString: to super, so this
    // replaces the drawn string in place, attributes intact.
    @try {
        [storage setAttributedString:rewritten];
    } @catch (NSException *exception) {
        return;
    }
    static BOOL loggedFoaRewrite = NO;
    if (!loggedFoaRewrite) {
        loggedFoaRewrite = YES;
        FBPDiag(@"fakeFollowers", @"foa nameGate=1 rewritten=1");
    }
    FBPFakeFollowersNoteApplied();
}


// --- The line on a profile without one -----------------------------------
//
// Most accounts show "526 người bạn" and no followers. A label used to be added under
// that line; it looked for the words "bạn bè" and so also found the heading of the
// friends section, where it drew the counts a second time (user, 2026-12-23 08:26).
// Now nothing is added: the line takes the place of the friends line, by the same road
// as over a real followers line, and only between the name and the profile's button.

/// "1 triệu người theo dõi · 199 đang theo dõi" from the stored values;
/// a value already carrying its marker is used verbatim.
static NSString *FBPFakeFollowersLineText(void) {
    NSString *followers =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowerCount, @"1 triệu");
    NSString *following =
        FBPFakeFollowersCountValue(FBPKeyFakeFollowingCount, @"199");
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (followers.length) {
        [parts addObject:[followers.lowercaseString containsString:@"theo dõi"]
            ? followers
            : [followers stringByAppendingString:@" người theo dõi"]];
    }
    if (following.length) {
        [parts addObject:[following.lowercaseString containsString:@"theo dõi"]
            ? following
            : [following stringByAppendingString:@" đang theo dõi"]];
    }
    return [parts componentsJoinedByString:@" · "];
}

static UIWindow *FBPFakeFollowersKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (window.isKeyWindow) return window;
    }
    return nil;
}

/// Looks at the page once it has settled. Never from inside layout.
static BOOL FBPFakeFollowersLookAtPage(void) {
    if (!FBPEnabled(FBPKeyFakeFollowers)) {
        FBPFakeFollowersTeardownOverlay();
        return YES;
    }
    LEMProfileHeader *header = LEMFindOwnProfileHeader();
    if (!header) {
        // Another page now: what was hidden on the profile must not stay hidden here.
        UILabel *line = gFBPFakeFollowersOverlayLabel;
        if (gFBPFakeFollowersOnFriends && !(line.window && FBPFakeFollowersCachedOwnMarkerValid(line)))
            FBPFakeFollowersTeardownOverlay();
        return NO;
    }
    FBPFakeFollowersNoteOwnMarker(header.markerView);

    if (header.followViews.count) {
        // Facebook's own line is there: only its numbers change.
        if (gFBPFakeFollowersOnFriends) FBPFakeFollowersTeardownOverlay();
        for (UIView *word in header.followViews) {
            // The numbers stand beside the word, or in it.
            NSMutableArray<UIView *> *near = [NSMutableArray arrayWithObject:word];
            if (word.superview) [near addObjectsFromArray:word.superview.subviews];
            if (word.superview.superview)
                for (UIView *box in word.superview.superview.subviews) {
                    [near addObject:box];
                    [near addObjectsFromArray:box.subviews];
                }
            Class foaViewClass = objc_getClass("FoATextKitView");
            Ivar ctxIvar = foaViewClass ? class_getInstanceVariable(foaViewClass, "_ctx") : NULL;
            if (!ctxIvar) return YES;
            for (UIView *view in near) {
                if (![view isKindOfClass:foaViewClass]) continue;
                NSString *text = FBPFakeFollowersFoAViewText(view);
                if (view != word && !FBPFakeFollowersStringIsPureNumber(text)) continue;
                FBPFakeFollowersApplyToFoAContext(
                    (FoATextKitContext *)object_getIvar(view, ctxIvar), view);
            }
        }
        return YES;
    }

    NSString *text = FBPFakeFollowersLineText();
    if (!text.length || !header.friendsViews.count) {
        static BOOL logged = NO;
        if (!logged && text.length) {
            logged = YES;
            FBPDiag(@"fakeFollowers", @"own profile without a line of counts=1");
        }
        return NO; // it may still be on its way
    }
    // The nearest box that holds the whole line, so that it scrolls with the page.
    UIView *box = header.friendsViews.firstObject.superview;
    for (NSInteger level = 0; level < 6 && box; level++, box = box.superview) {
        BOOL holds = YES;
        for (UIView *piece in header.friendsViews)
            if (![piece isDescendantOfView:box]) { holds = NO; break; }
        if (holds) break;
    }
    if (!box) return NO;
    NSAttributedString *drawn = LEMFoAText(header.friendsViews.firstObject);
    if (!gFBPFakeFollowersOnFriends && gFBPFakeFollowersOverlayLabel)
        FBPFakeFollowersTeardownOverlay();
    FBPFakeFollowersShowOverlay(box, header.friendsViews, text,
                                drawn.length ? [drawn attributesAtIndex:0 effectiveRange:NULL] : @{});
    gFBPFakeFollowersOnFriends = YES;
    FBPFakeFollowersNoteApplied();
    return YES;
}

/// Asks for looks at the page: at once, and again while it is still coming in.
/// Only for text that can stand at the head of a profile, so scrolling the feed asks
/// for nothing.
static void FBPFakeFollowersRequestLook(UIView *view) {
    if (!view.window) return;
    NSString *text = FBPFakeFollowersFoAViewText(view);
    if (!text.length || text.length > 120) return;
    if (!LEMTextIsOwnMarker(text) && !LEMTextIsFriendsPiece(text) &&
        !LEMTextIsFollowPiece(text) &&
        !objc_getAssociatedObject(view, kFBPFakeFollowersHiddenAlpha)) return;
    static NSUInteger asked = 0;
    static BOOL pending = NO;
    asked++;
    if (pending) return;
    pending = YES;
    NSUInteger mine = asked;
    static BOOL done = NO;
    static const double delays[] = { 0.03, 0.35, 1.1, 2.6 };
    for (int i = 0; i < 4; i++) {
        BOOL first = i == 0, last = i == 3;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (last) pending = NO;
            // Later looks only if the line was not there yet, or the page changed since.
            if (!first && done && asked == mine) return;
            @try { done = FBPFakeFollowersLookAtPage(); }
            @catch (NSException *exception) { done = YES; }
        });
    }
}

%group FBPFakeFollowers

%hook FoATextKitView

- (void)setFoAContext:(FoATextKitContext *)ctx {
    %orig;
    @try {
        if (!FBPEnabled(FBPKeyFakeFollowers)) {
            FBPFakeFollowersTeardownOverlay();
            FBPFakeFollowersClearShift((UIView *)self);
            return;
        }
        FBPFakeFollowersApplyToFoAContext(ctx, (UIView *)self);
        FBPFakeFollowersRequestLook((UIView *)self);
    } @catch (NSException *exception) {
    }
}

// Belt and braces: layoutSubviews can rebuild the context from
// FOALabel's still-real attributedText, so re-apply here.
- (void)layoutSubviews {
    %orig;
    @try {
        if (!FBPEnabled(FBPKeyFakeFollowers)) {
            FBPFakeFollowersTeardownOverlay();
            FBPFakeFollowersClearShift((UIView *)self);
            return;
        }
        Class foaViewClass = objc_getClass("FoATextKitView");
        if (!foaViewClass || ![self isKindOfClass:foaViewClass]) return;
        Ivar ctxIvar = class_getInstanceVariable(foaViewClass, "_ctx");
        if (!ctxIvar) return;
        FoATextKitContext *ctx =
            (FoATextKitContext *)object_getIvar(self, ctxIvar);
        FBPFakeFollowersApplyToFoAContext(ctx, (UIView *)self);
        FBPFakeFollowersApplyShift((UIView *)self);
    } @catch (NSException *exception) {
    }
}

// Fragments built off-screen fail the gate (no window/marker yet);
// re-apply the moment they land on screen so the fake line is there
// from the first frame, not seconds later (user 2026-12-21).
- (void)didMoveToWindow {
    %orig;
    @try {
        if (!self.window || !FBPEnabled(FBPKeyFakeFollowers)) return;
        Class foaViewClass = objc_getClass("FoATextKitView");
        if (!foaViewClass || ![self isKindOfClass:foaViewClass]) return;
        Ivar ctxIvar = class_getInstanceVariable(foaViewClass, "_ctx");
        FoATextKitContext *ctx = ctxIvar
            ? (FoATextKitContext *)object_getIvar(self, ctxIvar) : nil;
        if (ctx) FBPFakeFollowersApplyToFoAContext(ctx, (UIView *)self);
        FBPFakeFollowersRequestLook((UIView *)self);
    } @catch (NSException *exception) {
    }
}

%end

%end

void FBPInitFakeFollowersHooks(void) {
    // Lazy: only install once Facebook's FoA classes are loaded.
    // FBPInstallHooks repeats on every dyld image load; the guard sits
    // outside the latch so a missing class costs nothing and a later
    // image load retries.
    Class foaView = objc_getClass("FoATextKitView");
    if (!foaView) return;
    if (!class_getInstanceMethod(foaView, @selector(setFoAContext:))) return;
    FBP_ONCE(gFakeFollowers) {
        %init(FBPFakeFollowers);
        FBPDiag(@"fakeFollowers", @"hooks installed=1");
    }
}

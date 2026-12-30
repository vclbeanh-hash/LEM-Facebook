// See LEMOwnProfile.h.
//
// The session knows the account's number, not its name, so the name is taken from where
// Facebook writes it: the large text above the button only one's own profile has. One
// look per account and launch; after that the hooks below cost one comparison.

#import "LEMOwnProfile.h"
#import "LEMDecor.h"

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <os/lock.h>

@implementation LEMProfileHeader
@end

@interface FoATextKitView : UIView
@end
@interface FBUserSession : NSObject
- (NSString *)viewerFBID;
@end

#pragma mark - The account and its name

static __weak FBUserSession *gSession;
static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static NSString *gName;       // answer kept for LEMOwnName()
static BOOL gNameKnown;       // gName is up to date, nil included
static NSString *gSeenFor;    // the account whose profile was read in this run

static void lemForgetAnswer(void) {
    os_unfair_lock_lock(&gLock);
    gNameKnown = NO;
    gName = nil;
    os_unfair_lock_unlock(&gLock);
}

static NSString *lemAskAccount(void) {
    FBUserSession *session = gSession;
    id number = [session respondsToSelector:@selector(viewerFBID)] ? [session viewerFBID] : nil;
    return [number isKindOfClass:NSString.class] && [number length] ? number : @"0";
}

// Asking goes through the credentials store, so it is asked once a session.
static NSString *lemAccount(void) {
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT; // the feed asks from its own queues
    static NSString *number;
    static __weak FBUserSession *of;
    FBUserSession *now = gSession;
    os_unfair_lock_lock(&lock);
    NSString *known = number && now && of == now ? number : nil;
    os_unfair_lock_unlock(&lock);
    if (known) return known;
    known = lemAskAccount();
    os_unfair_lock_lock(&lock);
    number = known;
    of = [known isEqualToString:@"0"] ? nil : now;
    os_unfair_lock_unlock(&lock);
    return known;
}

id LEMUserSession(void) { return gSession; }
NSString *LEMAccountNumber(void) { return lemAccount(); }

static NSString *lemNameKey(void) { return [@"lemOwnName." stringByAppendingString:lemAccount()]; }

static NSString *lemTrim(NSString *text) {
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length ? text : nil;
}

NSString *LEMLearnedOwnName(void) { return lemTrim([FBPPrefs.shared stringForKey:lemNameKey()]); }

// Asked for every label the app fills in, so the answer is kept.
NSString *LEMOwnName(void) {
    os_unfair_lock_lock(&gLock);
    BOOL known = gNameKnown;
    NSString *name = gName;
    os_unfair_lock_unlock(&gLock);
    if (known) return name;
    name = lemTrim([FBPPrefs.shared stringForKey:FBPKeyLemOwnName]) ?: LEMLearnedOwnName();
    os_unfair_lock_lock(&gLock);
    gName = name;
    gNameKnown = YES;
    os_unfair_lock_unlock(&gLock);
    return name;
}

#pragma mark - Reading the screen

NSAttributedString *LEMFoAText(UIView *view) {
    static Class viewClass, contextClass;
    static Ivar context, storage;
    if (!storage) {
        viewClass = objc_getClass("FoATextKitView");
        contextClass = objc_getClass("FoATextKitContext");
        context = viewClass ? class_getInstanceVariable(viewClass, "_ctx") : NULL;
        storage = contextClass ? class_getInstanceVariable(contextClass, "_textStorage") : NULL;
        if (!context || !storage) { storage = NULL; return nil; }
    }
    // Every step is class-checked: an ivar read off another kind of view is garbage.
    if (![view isKindOfClass:viewClass]) return nil;
    id held = object_getIvar(view, context);
    if (![held isKindOfClass:contextClass]) return nil;
    id text = object_getIvar(held, storage);
    return [text isKindOfClass:NSAttributedString.class] ? text : nil;
}

static CGFloat lemPointSize(NSAttributedString *text, NSUInteger index, NSRange *run) {
    if (index >= text.length) return 0;
    NSDictionary *attributes = [text attributesAtIndex:index effectiveRange:run];
    id font = attributes[NSFontAttributeName] ?: attributes[(__bridge NSString *)kCTFontAttributeName];
    if ([font isKindOfClass:UIFont.class]) return ((UIFont *)font).pointSize;
    if (font && CFGetTypeID((__bridge CFTypeRef)font) == CTFontGetTypeID()) return CTFontGetSize((__bridge CTFontRef)font);
    return 0;
}

/// The words at the start that are written as large as the first one.
static NSString *lemLargeStart(NSAttributedString *text, CGFloat *size) {
    NSRange run = NSMakeRange(0, 0);
    CGFloat first = lemPointSize(text, 0, &run);
    if (size) *size = first;
    NSUInteger end = NSMaxRange(run);
    while (end < text.length) {
        CGFloat next = lemPointSize(text, end, &run);
        if (next > 0 && fabs(next - first) > 1) break;
        end = NSMaxRange(run);
    }
    return [text.string substringToIndex:MIN(end, text.length)];
}

/// What a view says. The accessibility label only of small views: asking a large one
/// makes it put its whole content into words.
static NSString *lemWords(UIView *view) {
    NSString *drawn = LEMFoAText(view).string;
    if (drawn.length) return drawn;
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    CGSize size = view.bounds.size;
    if (size.height < 10 || size.height > 64 || size.width < 10) return nil;
    return view.accessibilityLabel;
}

static const void *kCovered = &kCovered;

void LEMSetCovered(UIView *view, BOOL covered) {
    objc_setAssociatedObject(view, kCovered, covered ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIWindow *lemWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive ||
            ![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (window.isKeyWindow) return window;
    }
    return nil;
}

@interface LEMPiece : NSObject {
@public
    UIView *view;
    NSString *text;
    CGRect frame;
}
@end
@implementation LEMPiece
@end

static const CGFloat kNameSize = 20;            // the name is 24 pt, all else up there 17 or less
static const NSInteger kOverlayTag = 0x4C454D4F; // the counts LEM draws itself

LEMProfileHeader *LEMFindOwnProfileHeader(void) {
    UIWindow *window = lemWindow();
    if (!window) return nil;
    CGRect screen = window.bounds;
    NSMutableArray<LEMPiece *> *pieces = [NSMutableArray array];
    LEMPiece *marker = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
    for (NSUInteger at = 0; at < queue.count && at < 3000; at++) {
        UIView *view = queue[at];
        if (view.hidden || view.tag == kOverlayTag) continue;
        if (view.alpha < 0.05 && !objc_getAssociatedObject(view, kCovered)) continue;
        NSString *text = view == window ? nil : lemWords(view);
        if (text.length && text.length <= 120) {
            LEMPiece *piece = [LEMPiece new];
            piece->view = view;
            piece->text = text;
            piece->frame = [view convertRect:view.bounds toView:nil];
            // A page beside this one (tabs, a push in progress) does not count.
            if (CGRectGetMaxX(piece->frame) > 0 && CGRectGetMinX(piece->frame) < CGRectGetWidth(screen)) {
                [pieces addObject:piece];
                if (!marker && LEMTextIsOwnMarker(text)) marker = piece;
            }
        }
        [queue addObjectsFromArray:view.subviews];
    }
    if (!marker) return nil;

    CGFloat floorY = CGRectGetMinY(marker->frame);
    LEMPiece *name = nil;
    CGFloat nameSize = 0;
    NSString *words = nil;
    for (LEMPiece *piece in pieces) {
        CGFloat gap = floorY - CGRectGetMaxY(piece->frame);
        if (gap < -4 || gap > 320) continue;
        CGFloat size = 0;
        NSString *start = nil;
        NSAttributedString *drawn = LEMFoAText(piece->view);
        if (drawn.length) start = lemLargeStart(drawn, &size);
        else if ([piece->view isKindOfClass:UILabel.class]) {
            size = ((UILabel *)piece->view).font.pointSize;
            start = piece->text;
        }
        if (size < kNameSize || size < nameSize) continue;
        // Same size: the one nearer to the button.
        if (size == nameSize && name && CGRectGetMaxY(piece->frame) <= CGRectGetMaxY(name->frame)) continue;
        start = LEMCleanName(start);
        if (!start) continue;
        name = piece;
        nameSize = size;
        words = start;
    }
    if (!name) return nil;

    NSMutableArray<UIView *> *follow = [NSMutableArray array];
    LEMPiece *friends = nil;
    CGFloat ceilingY = CGRectGetMidY(name->frame);
    for (LEMPiece *piece in pieces) {
        CGFloat middle = CGRectGetMidY(piece->frame), height = CGRectGetHeight(piece->frame);
        if (piece == name || middle <= ceilingY || middle >= floorY || height < 8 || height > 48) continue;
        if (LEMTextIsFollowPiece(piece->text)) [follow addObject:piece->view];
        else if (LEMTextIsFriendsPiece(piece->text) &&
                 // The view that draws it, not a box around it.
                 (!friends || CGRectGetWidth(piece->frame) * height <=
                                  CGRectGetWidth(friends->frame) * CGRectGetHeight(friends->frame))) friends = piece;
    }
    // "Dashboard" stands on other pages too. Only with a line of counts under the name,
    // or with a button that says whose profile it is, is this a profile.
    NSString *button = marker->text.lowercaseString;
    if (!follow.count && !friends && ![button containsString:@"trang cá nhân"] && ![button containsString:@"profile"]) return nil;

    NSMutableArray<UIView *> *row = [NSMutableArray array];
    if (friends) {
        [row addObject:friends->view];
        for (LEMPiece *piece in pieces)
            if (piece->view != friends->view && LEMFoAText(piece->view) &&
                fabs(CGRectGetMidY(piece->frame) - CGRectGetMidY(friends->frame)) <= 8 &&
                ![piece->view isDescendantOfView:friends->view]) [row addObject:piece->view];
    }
    LEMProfileHeader *header = [LEMProfileHeader new];
    header.nameView = name->view;
    header.name = words;
    header.markerView = marker->view;
    header.followViews = follow;
    header.friendsViews = row;
    return header;
}

#pragma mark - Learning the name

static BOOL lemWanted(void) {
    if (!FBPEnabled(FBPKeyFakeVerifiedBadge) &&
        [([FBPPrefs.shared stringForKey:FBPKeyLemNameColorMode] ?: @"default") isEqualToString:@"default"]) return NO;
    return ![gSeenFor isEqualToString:lemAccount()];
}

static void lemLearn(NSInteger left) {
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    static const double delays[] = { 1.6, 0.6, 0.2 };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[MIN(MAX(left - 1, 0), 2)] * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        waiting = NO;
        if (!lemWanted()) return;
        LEMProfileHeader *header = LEMFindOwnProfileHeader();
        if (!header) {
            if (left > 1) lemLearn(left - 1);
            return;
        }
        gSeenFor = lemAccount();
        NSString *before = LEMLearnedOwnName();
        FBPTraceLine(@"own profile · name read, %lu letters, %@", (unsigned long)header.name.length,
                     !before ? @"new" : [before isEqualToString:header.name] ? @"same" : @"changed");
        if ([before isEqualToString:header.name]) return;
        [FBPPrefs.shared setString:header.name forKey:lemNameKey()];
        lemForgetAnswer();
        [FBPPrefs.shared commit]; // the badge listens to this and looks at the page again
    });
}

static void lemLook(UIView *view) {
    if (!view.window) return;
    BOOL learn = lemWanted(), dress = LEMDecorWanted();
    if (!learn && !dress) return;
    NSAttributedString *text = LEMFoAText(view);
    if (!text.length || text.length > 120) return;
    if (lemPointSize(text, 0, NULL) >= kNameSize || LEMTextIsOwnMarker(text.string) ||
        LEMTextIsFollowPiece(text.string) || LEMTextIsFriendsPiece(text.string)) {
        if (learn) lemLearn(3);
        if (dress) LEMDecorLook();
    }
}

%group LEMOwnProfileText

%hook FoATextKitView

- (void)setFoAContext:(id)context {
    %orig;
    lemLook(self);
}

- (void)didMoveToWindow {
    %orig;
    lemLook(self);
}

%end

%end // LEMOwnProfileText

%group LEMOwnProfileSession

%hook FBUserSession

- (id)initWithApiSessionStore:(id)store {
    id session = %orig;
    if (session) {
        gSession = session;
        lemForgetAnswer();
    }
    return session;
}

%end

%end // LEMOwnProfileSession

void FBPInitOwnProfile(void) {
    Class text = objc_getClass("FoATextKitView");
    if (text && class_getInstanceMethod(text, @selector(setFoAContext:))) {
        FBP_ONCE(gText) {
            %init(LEMOwnProfileText);
            [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification
                                                            object:nil queue:nil
                                                        usingBlock:^(NSNotification *note) { lemForgetAnswer(); }];
        }
    }
    Class session = objc_getClass("FBUserSession");
    if (session && class_getInstanceMethod(session, @selector(initWithApiSessionStore:))) {
        FBP_ONCE(gSessions) { %init(LEMOwnProfileSession); }
    }
}

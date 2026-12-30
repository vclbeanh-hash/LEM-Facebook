// Liquid glass behind the round buttons at the head of a page, and behind the box one
// writes a comment in. iOS 26 and later only: below it there is no glass to ask for, and
// an imitation reads as a grey smear.
//
// Facebook asks iOS not to put its own glass around those buttons, so nothing doubles.
// The glass goes behind the icons and moves nothing: icon, badge and touch area stay where
// Facebook puts them.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface FBCommentComposerView : UIView
- (UIView *)textView;
@end

static const void *kGlass = &kGlass;           // a view's glass
static const void *kSavedFill = &kSavedFill;   // the fill the glass stands in for
static const void *kIconLight = &kIconLight;   // answer kept on an image

static Class lemGlassClass(void) {
    static Class glass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ glass = NSClassFromString(@"UIGlassEffect"); });
    return glass;
}

/// The milky glass of the system, or the clear one, which shows what is behind it.
static UIVisualEffect *lemEffect(BOOL clear, UIColor *tint) {
    Class glass = lemGlassClass();
    SEL styled = NSSelectorFromString(@"effectWithStyle:"), setTint = NSSelectorFromString(@"setTintColor:");
    id effect = [glass respondsToSelector:styled]
        ? ((id (*)(id, SEL, NSInteger))objc_msgSend)(glass, styled, clear ? 1 : 0) : [[glass alloc] init];
    if (![effect isKindOfClass:UIVisualEffect.class]) return nil;
    if (tint && [effect respondsToSelector:setTint]) ((void (*)(id, SEL, id))objc_msgSend)(effect, setTint, tint);
    return effect;
}

static UIVisualEffectView *lemNewGlass(void) {
    UIVisualEffect *effect = lemEffect(NO, nil);
    if (!effect) return nil;
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    view.userInteractionEnabled = NO;
    view.isAccessibilityElement = NO;
    return view;
}

static void lemShapeGlass(UIVisualEffectView *glass, CGFloat radius) {
    if (fabs(glass.layer.cornerRadius - radius) < 0.25) return;
    glass.layer.cornerRadius = radius;
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    glass.clipsToBounds = YES;
}

#pragma mark - What a box is painted with

/// How round a box is. Since iOS 26 a view can be given its corners without its layer
/// hearing of it, and Facebook does that.
static CGFloat lemRadius(UIView *view) {
    CGFloat radius = view.layer.cornerRadius;
    SEL effective = NSSelectorFromString(@"effectiveRadiusForCorner:");
    if (radius < 1 && [view respondsToSelector:effective])
        radius = ((CGFloat (*)(id, SEL, NSUInteger))objc_msgSend)(view, effective, UIRectCornerTopLeft);
    return radius;
}

/// The colour a box is filled with: its own, or that of a plain layer as large as it.
static UIColor *lemPaintOf(UIView *view, CALayer **from) {
    if (from) *from = nil;
    UIColor *own = view.backgroundColor;
    if (own && CGColorGetAlpha([own resolvedColorWithTraitCollection:view.traitCollection].CGColor) > 0.02) return own;
    CGSize size = view.bounds.size;
    for (CALayer *layer in view.layer.sublayers) {
        if (layer.hidden || layer.opacity < 0.05 || [layer.delegate isKindOfClass:UIView.class]) continue;
        CGSize covers = layer.bounds.size;
        if ([layer isKindOfClass:CAShapeLayer.class] && covers.width < 1 && ((CAShapeLayer *)layer).path)
            covers = CGPathGetBoundingBox(((CAShapeLayer *)layer).path).size;
        if (fabs(covers.width - size.width) > 2 || fabs(covers.height - size.height) > 2) continue;
        CGColorRef color = [layer isKindOfClass:CAShapeLayer.class] ? ((CAShapeLayer *)layer).fillColor : layer.backgroundColor;
        if (!color || CGColorGetAlpha(color) <= 0.02) continue;
        if (from) *from = layer;
        return [UIColor colorWithCGColor:color];
    }
    return nil;
}

/// Takes the fill away and keeps it for later.
static void lemTakePaint(UIView *view) {
    CALayer *layer = nil;
    UIColor *paint = lemPaintOf(view, &layer);
    if (!paint) return;
    objc_setAssociatedObject(view, kSavedFill, layer ?: (id)paint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (layer) layer.hidden = YES;
    else view.backgroundColor = UIColor.clearColor;
}

static BOOL lemIsGrey(UIColor *paint, UIView *view, CGFloat *brightest) {
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![[paint resolvedColorWithTraitCollection:view.traitCollection] getRed:&red green:&green blue:&blue alpha:&alpha]) return NO;
    CGFloat most = MAX(red, MAX(green, blue));
    if (brightest) *brightest = most;
    return most - MIN(red, MIN(green, blue)) <= 0.16;
}

#pragma mark - Buttons at the head of a page

// Facebook draws the head of a page with one hosting view and changes its insides at
// will, so no class stands for "a button up there". What is drawn does: an icon, or a
// round fill with an icon or a word in it. Buttons that stand close share one piece of
// glass, a button by itself gets a round one.

static const NSInteger kPillTag = 0x4C454750;
static const void *kPills = &kPills;       // the glass a bar has now
static const void *kPillLight = &kPillLight;
static const void *kAlwaysDark = &kAlwaysDark; // a bar over video: its icons are white
static const void *kPressed = &kPressed;   // the control's glass, held weakly
static const CGFloat kPillHeight = 38, kNear = 58;

@interface LEMHeadItem : NSObject {
@public
    UIView *view;      // the icon, or the round fill around it
    CGRect frame;      // in the window
    BOOL filled, word; // it has a fill of its own; it holds a word
}
@end
@implementation LEMHeadItem
@end

static CGFloat lemLuminance(UIColor *color, UITraitCollection *traits, CGFloat fallback) {
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    if (![[color resolvedColorWithTraitCollection:traits] getRed:&red green:&green blue:&blue alpha:&alpha]) return fallback;
    return 0.299 * red + 0.587 * green + 0.114 * blue;
}

/// Is what the icon draws light? White on light glass cannot be read. On a dark page it
/// always is; on a light one it can be too, over a cover photo.
static BOOL lemIconIsLight(UIView *view) {
    BOOL dark = view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ||
                view.window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (dark || ![view isKindOfClass:UIImageView.class]) return dark;
    UIImage *image = ((UIImageView *)view).image;
    if (!image) return dark;
    if (image.renderingMode == UIImageRenderingModeAlwaysTemplate)
        return lemLuminance(view.tintColor, view.traitCollection, dark) > 0.6;
    NSNumber *known = objc_getAssociatedObject(image, kIconLight);
    if (known) return known.boolValue;
    enum { side = 16 };
    unsigned char pixels[side * side * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, 8, side * 4, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    double light = 0, cover = 0;
    if (context) {
        // Drawn, not read from its bitmap: Facebook tints a black one, and only drawing it
        // shows the colour it has on screen.
        UIGraphicsPushContext(context);
        [view.traitCollection performAsCurrentTraitCollection:^{ [image drawInRect:CGRectMake(0, 0, side, side)]; }];
        UIGraphicsPopContext();
        CGContextRelease(context);
        for (int at = 0; at < side * side * 4; at += 4) {
            light += 0.299 * pixels[at] + 0.587 * pixels[at + 1] + 0.114 * pixels[at + 2];
            cover += pixels[at + 3];
        }
    }
    if (cover <= 0) return dark;
    BOOL answer = light / cover > 0.6;
    objc_setAssociatedObject(image, kIconLight, @(answer), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return answer;
}

/// Something drawn at the size of an icon. Not text, not a wide logo, not a face.
static BOOL lemIsIcon(UIView *view) {
    CGSize size = view.bounds.size;
    CGFloat longer = MAX(size.width, size.height), shorter = MIN(size.width, size.height);
    if (longer < 17 || longer > 40 || shorter < 4 || size.width > size.height * 6) return NO;
    if ([view isKindOfClass:UILabel.class]) return NO;
    if ([view isKindOfClass:UIImageView.class]) {
        UIImage *image = ((UIImageView *)view).image;
        if (!image) return NO;
        BOOL face = shorter >= 24 && view.layer.cornerRadius >= shorter / 2 - 2 &&
                    image.renderingMode != UIImageRenderingModeAlwaysTemplate;
        return !face;
    }
    if (!view.layer.contents || view.subviews.count) return NO;
    NSString *name = NSStringFromClass(view.class);
    return [name rangeOfString:@"Text"].location == NSNotFound && [name rangeOfString:@"Label"].location == NSNotFound &&
           view.layer.cornerRadius < shorter / 2 - 2;
}

static NSHashTable<UIView *> *gBars;

static void lemCollect(UIView *view, UIView *skipped, CGFloat floorY, int depth, int *left, NSMutableArray<LEMHeadItem *> *into) {
    if (depth > 24 || --*left < 0 || view == skipped || view.hidden || view.alpha < 0.05 || view.tag == kPillTag) return;
    // Rows that scroll and fields to type in stay as they are; a bar in this one sees to
    // itself.
    if ([view isKindOfClass:UIScrollView.class] || [view isKindOfClass:UITextField.class] ||
        [view isKindOfClass:UISearchBar.class] || (depth && [gBars containsObject:view])) return;
    UIVisualEffect *effect = [view isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)view).effect : nil;
    if (effect && [effect isKindOfClass:lemGlassClass()]) return; // glass already
    CGRect frame = [view convertRect:view.bounds toView:nil];
    if (depth && CGRectGetMinY(frame) > floorY) return;

    CGFloat height = CGRectGetHeight(frame), width = CGRectGetWidth(frame);
    BOOL held = objc_getAssociatedObject(view, kSavedFill) != nil;
    CGFloat alpha = view.backgroundColor ? CGColorGetAlpha(view.backgroundColor.CGColor) : 0;
    if (depth && (held || effect || alpha > 0.05) && height >= 28 && height <= 48 && width >= 28 &&
        lemRadius(view) >= height / 2 - 3) {
        if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image) return; // a face
        if (width > 220) return; // the field one searches in
        // Blue says "press me": only greys give way to glass.
        CGFloat red = 0, green = 0, blue = 0, seen = 0;
        if (alpha > 0.05 && [[view.backgroundColor resolvedColorWithTraitCollection:view.traitCollection]
                                getRed:&red green:&green blue:&blue alpha:&seen] &&
            MAX(red, MAX(green, blue)) - MIN(red, MIN(green, blue)) > 0.16) return;
        LEMHeadItem *item = [LEMHeadItem new];
        item->view = view;
        item->frame = frame;
        item->filled = YES;
        item->word = width > 56;
        [into addObject:item];
        return;
    }
    if (depth && lemIsIcon(view)) {
        CGPoint middle = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        if (middle.y > floorY) return;
        for (LEMHeadItem *other in into) // a badge or a second layer of the same icon
            if (hypot(CGRectGetMidX(other->frame) - middle.x, CGRectGetMidY(other->frame) - middle.y) < 16) return;
        LEMHeadItem *item = [LEMHeadItem new];
        item->view = view;
        item->frame = frame;
        [into addObject:item];
        return;
    }
    for (UIView *child in view.subviews) lemCollect(child, skipped, floorY, depth + 1, left, into);
}

/// What a view shows other than a plain fill, kept while glass stands in for it.
@interface LEMDrawn : NSObject
@property (nonatomic, strong) id contents;
@property (nonatomic, copy) NSArray *colors;
@property (nonatomic, strong) NSNumber *alpha;
@end
@implementation LEMDrawn
@end

static const void *kSavedDrawn = &kSavedDrawn;

static void lemGiveBackFill(UIView *view) {
    LEMDrawn *drawn = objc_getAssociatedObject(view, kSavedDrawn);
    if (drawn) {
        if (drawn.contents && !view.layer.contents) view.layer.contents = drawn.contents;
        if (drawn.colors && [view.layer isKindOfClass:CAGradientLayer.class]) ((CAGradientLayer *)view.layer).colors = drawn.colors;
        if (drawn.alpha) view.alpha = drawn.alpha.doubleValue;
        objc_setAssociatedObject(view, kSavedDrawn, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    id fill = objc_getAssociatedObject(view, kSavedFill);
    if (!fill) return;
    if ([fill isKindOfClass:UIColor.class]) view.backgroundColor = fill;
    else if ([fill isKindOfClass:CALayer.class]) ((CALayer *)fill).hidden = NO;
    else if ([view isKindOfClass:UIVisualEffectView.class]) ((UIVisualEffectView *)view).effect = fill;
    objc_setAssociatedObject(view, kSavedFill, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/// The grey fills inside a box that would hide glass laid at its back: views nearly as wide
/// as it, or only those of its very size.
static void lemFindFills(UIView *box, UIView *view, BOOL sameSize, int depth, int *left, NSMutableArray<UIView *> *into) {
    CGSize whole = box.bounds.size;
    for (UIView *child in view.subviews) {
        if (--*left < 0) return;
        if (child.tag == kPillTag || [child isKindOfClass:UIVisualEffectView.class] || [child isKindOfClass:UILabel.class]) continue;
        CGSize size = child.bounds.size;
        if (size.width < whole.width * 0.9 || size.width > whole.width + 2) continue;
        BOOL covers = sameSize ? size.width >= whole.width - 2 && fabs(size.height - whole.height) <= 2
                               : size.height >= 8 && size.height <= whole.height + 2;
        if (sameSize && !covers) continue;
        if (covers && !([child isKindOfClass:UIImageView.class] && ((UIImageView *)child).image)) {
            UIColor *paint = lemPaintOf(child, NULL);
            if (paint && lemIsGrey(paint, child, NULL)) [into addObject:child];
        }
        if (depth < 9) lemFindFills(box, child, sameSize, depth + 1, left, into);
    }
}

static NSArray<UIView *> *lemFillsIn(UIView *box, BOOL sameSize) {
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    int left = 160;
    lemFindFills(box, box, sameSize, 0, &left, found);
    return found;
}

@interface LEMPill : UIVisualEffectView {
@public
    NSHashTable<UIView *> *fills; // the fills it stands in for
}
@end
@implementation LEMPill
@end

/// These too are gone while the glass is there, and come back with lemDropPill.
static void lemTakeFills(LEMPill *pill, NSArray<UIView *> *views) {
    if (!pill->fills) pill->fills = [NSHashTable weakObjectsHashTable];
    for (UIView *view in views) {
        lemTakePaint(view);
        [pill->fills addObject:view];
    }
}

static void lemDropPill(LEMPill *pill) {
    for (UIView *view in pill->fills.allObjects) lemGiveBackFill(view);
    [pill removeFromSuperview];
}

static LEMPill *lemNewPill(void) {
    UIVisualEffect *effect = lemEffect(YES, nil);
    if (!effect) return nil;
    LEMPill *pill = [[LEMPill alloc] initWithEffect:effect];
    pill->fills = [NSHashTable weakObjectsHashTable];
    pill.tag = kPillTag;
    pill.userInteractionEnabled = NO;
    pill.accessibilityElementsHidden = YES;
    Class corners = NSClassFromString(@"UICornerConfiguration");
    SEL capsule = NSSelectorFromString(@"capsuleConfiguration"), set = NSSelectorFromString(@"setCornerConfiguration:");
    if ([corners respondsToSelector:capsule] && [pill respondsToSelector:set])
        ((void (*)(id, SEL, id))objc_msgSend)(pill, set, ((id (*)(id, SEL))objc_msgSend)(corners, capsule));
    return pill;
}

/// Glass gives way when a button on it is pressed.
@interface LEMPress : NSObject
@end
@implementation LEMPress
+ (void)scale:(UIControl *)control to:(CGFloat)scale {
    UIView *pill = [objc_getAssociatedObject(control, kPressed) anyObject];
    if (!pill || UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:scale > 1 ? 0.16 : 0.38 delay:0
         usingSpringWithDamping:scale > 1 ? 0.8 : 0.5 initialSpringVelocity:0.6
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ pill.transform = scale > 1 ? CGAffineTransformMakeScale(scale, scale) : CGAffineTransformIdentity; }
                     completion:nil];
}
+ (void)down:(UIControl *)control { [self scale:control to:1.08]; }
+ (void)up:(UIControl *)control { [self scale:control to:1]; }
@end

static void lemTiePress(UIView *view, UIView *bar, LEMPill *pill) {
    for (UIView *at = view; at && at != bar; at = at.superview) {
        if (![at isKindOfClass:UIControl.class]) continue;
        UIControl *control = (UIControl *)at;
        NSHashTable *held = objc_getAssociatedObject(control, kPressed);
        if (!held) {
            held = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(control, kPressed, held, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [control addTarget:LEMPress.class action:@selector(down:)
              forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
            [control addTarget:LEMPress.class action:@selector(up:)
              forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel |
                               UIControlEventTouchDragExit];
        }
        if (held.anyObject != pill) { [held removeAllObjects]; [held addObject:pill]; }
        return;
    }
}

/// Clear glass for light or for dark icons. A little shade keeps white ones readable over
/// a bright picture; a fine edge shows the shape on a plain page, where there is nothing
/// to bend.
static void lemColourPill(LEMPill *pill, BOOL light) {
    NSNumber *before = objc_getAssociatedObject(pill, kPillLight);
    if (before && before.boolValue == light) return;
    objc_setAssociatedObject(pill, kPillLight, @(light), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    pill.overrideUserInterfaceStyle = light ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UIVisualEffect *effect = lemEffect(YES, light ? [UIColor colorWithWhite:0 alpha:0.18] : nil);
    if (effect) pill.effect = effect;
    pill.contentView.backgroundColor = [UIColor colorWithWhite:1 alpha:light ? 0.05 : 0.18];
    pill.layer.borderColor = [UIColor colorWithWhite:light ? 1 : 0 alpha:light ? 0.20 : 0.08].CGColor;
    pill.layer.borderWidth = 0.7;
}

static UIView *lemBranch(UIView *view, UIView *host) {
    while (view && view.superview != host) view = view.superview;
    return view;
}

/// The box all of these buttons are in, wide enough not to cut the glass.
static UIView *lemHost(NSArray<LEMHeadItem *> *group, UIView *bar, CGRect wanted) {
    UIView *host = group.firstObject->view.superview;
    for (LEMHeadItem *item in group)
        while (host && host != bar && ![item->view isDescendantOfView:host]) host = host.superview;
    UIView *best = host;
    for (UIView *at = host; at && at != bar; at = at.superview)
        if ((at.clipsToBounds || at.layer.mask) && !CGRectContainsRect(CGRectInset(at.bounds, -1, -1), [at convertRect:wanted fromView:nil]))
            best = at.superview;
    return best;
}

/// For the log: how many buttons a kind of bar had, and what stood in one that had none.
/// Kinds and sizes only, never what is written there.
static void lemTellBar(UIView *bar, UIView *skipped, NSUInteger buttons, NSUInteger pills) {
    static NSMutableSet<NSString *> *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSMutableSet set]; });
    if (seen.count > 14 || bar.hidden || bar.alpha < 0.05 || bar.bounds.size.height < 20) return;
    NSString *line = [NSString stringWithFormat:@"header glass · %@ · %lu buttons · %lu glass", NSStringFromClass(bar.class),
                      (unsigned long)buttons, (unsigned long)pills];
    if ([seen containsObject:line]) return;
    [seen addObject:line];
    FBPTraceLine(@"%@", line);
    if (buttons) return;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:bar];
    int told = 0;
    for (NSUInteger at = 0; at < queue.count && at < 400 && told < 16; at++) {
        UIView *view = queue[at];
        if (view == skipped || view.hidden || view.alpha < 0.05) continue;
        [queue addObjectsFromArray:view.subviews];
        CGRect frame = [view convertRect:view.bounds toView:nil];
        if (view == bar || frame.size.width < 14 || frame.size.width > 200 || frame.size.height < 8 || frame.size.height > 60) continue;
        told++;
        FBPTraceLine(@"  %@ (%.0f,%.0f,%.0f,%.0f) r=%.0f fill=%d drawn=%d", NSStringFromClass(view.class), frame.origin.x, frame.origin.y,
                     frame.size.width, frame.size.height, view.layer.cornerRadius, view.backgroundColor != nil, view.layer.contents != nil);
    }
}

static void lemDressBar(UIView *bar, UIView *skipped) {
    NSMutableArray<LEMPill *> *pills = objc_getAssociatedObject(bar, kPills);
    if (!bar.window) return;
    NSMutableArray<LEMHeadItem *> *items = [NSMutableArray array];
    BOOL wanted = FBPEnabled(FBPKeyLemGlassButtons);
    if (wanted) {
        int left = 700;
        lemCollect(bar, skipped, bar.window.safeAreaInsets.top + 58, 0, &left, items);
    }
    // The number on a button hangs over its corner. It is no button.
    for (LEMHeadItem *item in items.copy) {
        if (item->filled) continue;
        for (LEMHeadItem *other in items)
            if (other != item && fabs(CGRectGetMidX(item->frame) - CGRectGetMidX(other->frame)) < 30 &&
                fabs(CGRectGetMidY(item->frame) - CGRectGetMidY(other->frame)) > 6 &&
                CGRectGetMinY(item->frame) < CGRectGetMinY(other->frame)) { [items removeObject:item]; break; }
    }
    [items sortUsingComparator:^NSComparisonResult(LEMHeadItem *a, LEMHeadItem *b) {
        return [@(CGRectGetMidX(a->frame)) compare:@(CGRectGetMidX(b->frame))];
    }];

    NSMutableArray<NSMutableArray<LEMHeadItem *> *> *groups = [NSMutableArray array];
    for (LEMHeadItem *item in items) {
        LEMHeadItem *before = groups.lastObject.lastObject;
        BOOL near = before && !before->word && !item->word &&
                    CGRectGetMidX(item->frame) - CGRectGetMidX(before->frame) <= kNear &&
                    fabs(CGRectGetMidY(item->frame) - CGRectGetMidY(before->frame)) <= 8;
        if (near) [groups.lastObject addObject:item];
        else [groups addObject:[NSMutableArray arrayWithObject:item]];
    }

    NSUInteger used = 0;
    CGFloat across = CGRectGetWidth(bar.window.bounds);
    for (NSArray<LEMHeadItem *> *group in groups) {
        LEMHeadItem *first = group.firstObject, *last = group.lastObject;
        CGFloat middle = (CGRectGetMidX(first->frame) + CGRectGetMidX(last->frame)) / 2;
        // A lone mark beside a title in the middle is no button.
        if (group.count == 1 && !first->filled && middle > across * 0.24 && middle < across * 0.62) continue;
        CGRect wantedFrame;
        if (first->word) wantedFrame = CGRectInset(first->frame, -1, (CGRectGetHeight(first->frame) - kPillHeight) / 2);
        else {
            // Never past the edge of the screen: an icon close to it gets a little less.
            CGFloat half = MIN(group.count == 1 && !first->filled ? 18 : kPillHeight / 2, MAX(CGRectGetMidX(first->frame) - 3, 14));
            half = MIN(half, MAX(across - CGRectGetMidX(last->frame) - 3, 14));
            CGFloat height = group.count == 1 ? 2 * half : kPillHeight;
            wantedFrame = CGRectMake(CGRectGetMidX(first->frame) - half, CGRectGetMidY(first->frame) - height / 2,
                                     CGRectGetMidX(last->frame) - CGRectGetMidX(first->frame) + 2 * half, height);
        }
        UIView *host = lemHost(group, bar, wantedFrame);
        if (!host) continue;

        LEMPill *pill = used < pills.count ? pills[used] : nil;
        if (!pill) {
            pill = lemNewPill();
            if (!pill) return;
            if (!pills) {
                pills = [NSMutableArray array];
                objc_setAssociatedObject(bar, kPills, pills, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [pills addObject:pill];
        }
        used++;

        id fillNow = objc_getAssociatedObject(first->view, kSavedFill) ?: first->view.backgroundColor;
        lemColourPill(pill, objc_getAssociatedObject(bar, kAlwaysDark) != nil ||
                      (first->filled ? (![fillNow isKindOfClass:UIColor.class] || lemLuminance(fillNow, bar.traitCollection, 0) < 0.5)
                                     : lemIconIsLight(first->view)));

        for (UIView *view in pill->fills.allObjects) {
            BOOL still = NO;
            for (LEMHeadItem *item in group) if (item->view == view) still = YES;
            if (!still) { [pill->fills removeObject:view]; lemGiveBackFill(view); }
        }
        UIView *lowest = nil;
        for (LEMHeadItem *item in group) {
            if (item->filled) {
                UIColor *fill = item->view.backgroundColor;
                if (fill && CGColorGetAlpha(fill.CGColor) > 0.05) {
                    objc_setAssociatedObject(item->view, kSavedFill, fill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    item->view.backgroundColor = UIColor.clearColor;
                }
                if ([item->view isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)item->view).effect) {
                    objc_setAssociatedObject(item->view, kSavedFill, ((UIVisualEffectView *)item->view).effect, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    ((UIVisualEffectView *)item->view).effect = nil;
                }
                [pill->fills addObject:item->view];
            }
            UIView *branch = lemBranch(item->view, host);
            if (branch && (!lowest || [host.subviews indexOfObject:branch] < [host.subviews indexOfObject:lowest])) lowest = branch;
            lemTiePress(item->view, bar, pill);
        }
        if (!lowest) continue;
        if (pill.superview != host || [host.subviews indexOfObject:pill] > [host.subviews indexOfObject:lowest])
            [host insertSubview:pill belowSubview:lowest];
        CGRect frame = [host convertRect:wantedFrame fromView:nil];
        CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        if (fabs(pill.bounds.size.width - frame.size.width) > 0.4 || fabs(pill.bounds.size.height - frame.size.height) > 0.4)
            pill.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
        if (fabs(pill.center.x - center.x) > 0.4 || fabs(pill.center.y - center.y) > 0.4) pill.center = center;
        lemShapeGlass(pill, frame.size.height / 2);
    }
    while (pills.count > used) {
        lemDropPill(pills.lastObject);
        [pills removeLastObject];
    }

    if (wanted) lemTellBar(bar, skipped, items.count, used);
}

/// The page itself, which one kind of bar holds along with the head of it.
static UIView *lemPageOf(UIView *bar) {
    Class movable = objc_getClass("FBMovableNavigationBarView");
    if (!movable || ![bar isKindOfClass:movable] || ![bar respondsToSelector:@selector(contentView)]) return nil;
    id page = ((id (*)(id, SEL))objc_msgSend)(bar, @selector(contentView));
    return [page isKindOfClass:UIView.class] ? page : nil;
}

static void lemDressBars(void) {
    NSArray<UIView *> *bars = gBars.allObjects;
    for (UIView *bar in bars) if (bar.window) lemDressBar(bar, lemPageOf(bar));
}

/// Facebook fills the bar in after it was laid out, so it is looked at a few times.
static void lemBarChanged(UIView *bar) {
    static int left;
    static BOOL pending;
    if (!NSThread.isMainThread) return;
    if (bar) {
        if (!gBars) gBars = [NSHashTable weakObjectsHashTable];
        [gBars addObject:bar];
    }
    if (pending) { left = 3; return; }
    pending = YES;
    left = 3;
    static void (^step)(void);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        step = ^{
            lemDressBars();
            if (--left <= 0) { pending = NO; return; }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((left == 2 ? 0.15 : 0.45) * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), step);
        };
    });
    dispatch_async(dispatch_get_main_queue(), step);
}

%group LEMGlassBar

%hook FBNavigationBar

- (void)layoutSubviews {
    %orig;
    lemBarChanged((UIView *)self);
}

%end

%end // LEMGlassBar

%group LEMGlassFakeBar

%hook FBFakeNavigationBar

- (void)layoutSubviews {
    %orig;
    lemBarChanged((UIView *)self);
}

%end

%end // LEMGlassFakeBar

// The see-through head of a profile, over the cover photo.
%group LEMGlassEmbeddedBar

%hook FBFDSEmbeddedNavigationBar

- (void)layoutSubviews {
    %orig;
    lemBarChanged((UIView *)self);
}

- (void)didUpdateVisibilityState:(id)state {
    %orig;
    lemBarChanged((UIView *)self);
}

%end

%end // LEMGlassEmbeddedBar

%group LEMGlassExpandableBar

%hook FBUIExpandableNavigationBar

- (void)layoutSubviews {
    %orig;
    lemBarChanged((UIView *)self);
}

%end

%end // LEMGlassExpandableBar

%group LEMGlassMovableBar

%hook FBMovableNavigationBarView

- (void)layoutSubviews {
    %orig;
    lemBarChanged((UIView *)self);
}

%end

%end // LEMGlassMovableBar

%group LEMGlassBarModel

%hook FBNavigationBarDecorator

- (void)_updateNavigationBarComponentModelForViewController:(id)controller isRoot:(BOOL)root {
    %orig;
    lemBarChanged(nil);
}

- (void)_updateTransparentNavState:(id)state forViewController:(id)controller {
    %orig;
    lemBarChanged(nil);
}

%end

%end // LEMGlassBarModel

#pragma mark - Reels

// Play, and the two that skip a few seconds: dark discs in the middle of a paused reel.
// They are drawn by Facebook's own layout engine and carry no name, so they are known by
// their look: round, dark, half see-through, in the middle of the screen.
static __weak UIViewController *gPlayer;
static NSHashTable<UIView *> *gDiscs;
static NSTimer *gDiscWatch;

static void lemUndressDisc(UIView *disc) {
    LEMPill *pill = objc_getAssociatedObject(disc, kGlass);
    if (pill) lemDropPill(pill);
    objc_setAssociatedObject(disc, kGlass, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    lemGiveBackFill(disc);
}

static BOOL lemDressDisc(UIView *disc) {
    UIVisualEffectView *blur = [disc isKindOfClass:UIVisualEffectView.class] ? (UIVisualEffectView *)disc : nil;
    CGFloat side = CGRectGetWidth(disc.bounds);
    if (blur) {
        if ([blur.effect isKindOfClass:lemGlassClass()]) return YES;
        if (!blur.effect) return NO;
        UIVisualEffect *glass = lemEffect(YES, [UIColor colorWithWhite:0 alpha:0.18]);
        if (!glass) return NO;
        objc_setAssociatedObject(blur, kSavedFill, blur.effect, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        blur.effect = glass;
        [gDiscs addObject:disc];
        return YES;
    }
    LEMPill *pill = objc_getAssociatedObject(disc, kGlass);
    // The round view clips; the dark one is a square of the same size inside it.
    UIColor *paint = lemPaintOf(disc, NULL);
    NSArray<UIView *> *inner = lemFillsIn(disc, YES);
    if (!pill) {
        UIView *dark = paint ? disc : inner.firstObject;
        CGFloat brightest = 0;
        if (!dark || !lemIsGrey(lemPaintOf(dark, NULL), dark, &brightest) || brightest > 0.62) return NO;
    }
    if (paint) lemTakePaint(disc);
    if (!pill) {
        pill = lemNewPill();
        if (!pill) return NO;
        lemColourPill(pill, YES);
        objc_setAssociatedObject(disc, kGlass, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDiscs addObject:disc];
        FBPTraceFire("glass.reelPlay");
    }
    lemTakeFills(pill, inner);
    if (pill.superview != disc) [disc insertSubview:pill atIndex:0];
    else if (disc.subviews.firstObject != pill) [disc sendSubviewToBack:pill];
    if (!CGRectEqualToRect(pill.frame, disc.bounds)) pill.frame = disc.bounds;
    lemShapeGlass(pill, side / 2);
    return YES;
}

static void lemFindDiscs(void) {
    UIViewController *player = gPlayer;
    UIView *page = player.viewIfLoaded;
    UIWindow *window = page.window;
    if (!window) return;
    if (!gDiscs) gDiscs = [NSHashTable weakObjectsHashTable];
    if (!FBPEnabled(FBPKeyLemGlassReels)) {
        for (UIView *disc in gDiscs.allObjects) lemUndressDisc(disc);
        [gDiscs removeAllObjects];
        return;
    }
    CGSize screen = window.bounds.size;
    CGRect middle = CGRectMake(screen.width * 0.12, screen.height * 0.25, screen.width * 0.76, screen.height * 0.5);
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:page];
    static BOOL told;
    NSMutableArray<UIView *> *round = told ? nil : [NSMutableArray array];
    BOOL any = NO;
    for (NSUInteger at = 0; at < queue.count && at < 2400; at++) {
        UIView *view = queue[at];
        // Hidden ones too: they are dressed before they are shown.
        if (view.tag == kPillTag || [view isKindOfClass:UILabel.class]) continue;
        CGRect frame = [view convertRect:view.bounds toView:nil];
        if (!CGRectIsEmpty(frame) && !CGRectIntersectsRect(frame, middle)) continue;
        CGFloat side = frame.size.width;
        if (side >= 34 && side <= 78 && fabs(side - frame.size.height) < 2 &&
            CGRectContainsPoint(middle, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)))) {
            BOOL disc = (lemRadius(view) >= side / 2 - 3 || view.layer.mask != nil || objc_getAssociatedObject(view, kGlass) != nil) &&
                        !([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image) && lemDressDisc(view);
            if (disc) { any = YES; continue; }
            if (!view.hidden && view.alpha > 0.5) [round addObject:view];
        }
        [queue addObjectsFromArray:view.subviews];
    }
    // For the log, once: kinds and sizes of what stood there and was not known as a disc.
    if (any) told = YES;
    else if (round.count >= 3) {
        told = YES;
        FBPTraceLine(@"reel play buttons · none known as a disc, %lu square views:", (unsigned long)round.count);
        for (UIView *view in round) {
            if ([round indexOfObject:view] > 11) break;
            CGRect frame = [view convertRect:view.bounds toView:nil];
            FBPTraceLine(@"  %@ (%.0f,%.0f,%.0f) r=%.0f/%.0f mask=%d layers=%lu fill=%@ drawn=%d in %@", NSStringFromClass(view.class), frame.origin.x, frame.origin.y,
                         frame.size.width, view.layer.cornerRadius, lemRadius(view), view.layer.mask != nil, (unsigned long)view.layer.sublayers.count,
                         view.backgroundColor ?: @"-", view.layer.contents != nil,
                         NSStringFromClass(view.superview.class));
        }
    }
}

static void lemDiscsSoon(void) {
    static BOOL pending;
    if (pending || !gPlayer || !NSThread.isMainThread) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ pending = NO; lemFindDiscs(); });
}

/// They come in with a tap, which lays out nothing one could wait for; so while a reel is
/// on screen the middle of it is looked at four times a second.
static void lemWatchDiscs(UIViewController *player) {
    gPlayer = player;
    lemDiscsSoon();
    if (gDiscWatch) return;
    gDiscWatch = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        UIView *page = gPlayer.viewIfLoaded;
        if (!page.window) { [timer invalidate]; gDiscWatch = nil; return; }
        for (UIView *at = page; at; at = at.superview) if (at.hidden || at.alpha < 0.05) return; // another tab
        lemFindDiscs();
    }];
    gDiscWatch.tolerance = 0.05;
    [NSRunLoop.mainRunLoop addTimer:gDiscWatch forMode:NSRunLoopCommonModes];
}

%group LEMGlassDiscs

%hook FDSTouchStateAnnouncingControl

- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) lemDiscsSoon();
}

%end

%end // LEMGlassDiscs

// The head of a reel is a box of the player's own.
static void lemReelsChanged(UIViewController *player) {
    lemWatchDiscs(player);
    static Ivar header;
    if (!header) header = class_getInstanceVariable(objc_getClass("FBVideoHomeUnifiedPlayerViewController"), "_headerContainerView");
    id box = header ? object_getIvar(player, header) : nil;
    if (![box isKindOfClass:UIView.class]) return;
    objc_setAssociatedObject(box, kAlwaysDark, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    lemBarChanged(box);
}

%group LEMGlassReels

%hook FBVideoHomeUnifiedPlayerViewController

- (void)viewDidLayoutSubviews {
    %orig;
    lemReelsChanged((UIViewController *)self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    lemReelsChanged((UIViewController *)self);
}

%end

%end // LEMGlassReels

#pragma mark - The side menu

// The cards of the menu are plain rounded fills. Each gives its fill away and gets glass
// of the same shape inside it, so it moves, grows and is used again together with it.
static __weak UIView *gMenu;
static NSHashTable<UIView *> *gCards;

/// Glass takes its shape from here. A capsule is what it is without being told.
static void lemRoundCard(UIView *glass, CGFloat radius) {
    static const void *kRadius = &kRadius;
    if (fabs([objc_getAssociatedObject(glass, kRadius) doubleValue] - radius) < 0.25) return;
    Class corners = NSClassFromString(@"UICornerConfiguration"), amount = NSClassFromString(@"UICornerRadius");
    SEL fixed = NSSelectorFromString(@"fixedRadius:"), with = NSSelectorFromString(@"configurationWithRadius:"),
        set = NSSelectorFromString(@"setCornerConfiguration:");
    if ([amount respondsToSelector:fixed] && [corners respondsToSelector:with] && [glass respondsToSelector:set]) {
        id size = ((id (*)(id, SEL, CGFloat))objc_msgSend)(amount, fixed, radius);
        id shape = size ? ((id (*)(id, SEL, id))objc_msgSend)(corners, with, size) : nil;
        if (shape) ((void (*)(id, SEL, id))objc_msgSend)(glass, set, shape); // never nil: UIKit crashes on it
    }
    objc_setAssociatedObject(glass, kRadius, @(radius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    lemShapeGlass((UIVisualEffectView *)glass, radius);
}

static void lemUndressCard(UIView *card) {
    LEMPill *pill = objc_getAssociatedObject(card, kGlass);
    if (pill) lemDropPill(pill);
    objc_setAssociatedObject(card, kGlass, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    lemGiveBackFill(card);
}

static LEMPill *lemCardGlass(UIView *card) {
    LEMPill *pill = objc_getAssociatedObject(card, kGlass);
    if (pill) return pill;
    UIVisualEffect *effect = lemEffect(YES, nil);
    if (!effect) return nil;
    pill = [[LEMPill alloc] initWithEffect:effect];
    pill.tag = kPillTag;
    pill.userInteractionEnabled = NO;
    pill.accessibilityElementsHidden = YES;
    pill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    objc_setAssociatedObject(card, kGlass, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!gCards) gCards = [NSHashTable weakObjectsHashTable];
    [gCards addObject:card];
    FBPTraceFire("glass.menuCard");
    return pill;
}

static void lemLayCardGlass(LEMPill *pill, UIView *card, CGFloat radius) {
    CGSize size = card.bounds.size;
    lemColourPill(pill, card.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    if (pill.superview != card) [card insertSubview:pill atIndex:0];
    else if (card.subviews.firstObject != pill) [card sendSubviewToBack:pill];
    if (!CGRectEqualToRect(pill.frame, card.bounds)) pill.frame = card.bounds;
    lemRoundCard(pill, MIN(radius, MIN(size.width, size.height) / 2));
}

#pragma mark Wide buttons of the menu

// "See more" and "Log out" are Facebook's own buttons. How their background is made is not
// to be read from a view's colour, so it is told by what it looks like.

typedef struct { CGFloat red, green, blue, alpha; } LEMShade;

/// The colour a view shows at one of its points, drawn alone.
static LEMShade lemShadeAt(UIView *view, CGPoint point) {
    unsigned char pixel[4] = { 0, 0, 0, 0 };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    LEMShade shade = { 0, 0, 0, 0 };
    if (!context) return shade;
    CGContextTranslateCTM(context, -point.x, -point.y);
    [view.layer renderInContext:context];
    CGContextRelease(context);
    shade.alpha = pixel[3] / 255.0;
    if (pixel[3]) {
        shade.red = pixel[0] / 255.0 / shade.alpha;
        shade.green = pixel[1] / 255.0 / shade.alpha;
        shade.blue = pixel[2] / 255.0 / shade.alpha;
    }
    return shade;
}

static BOOL lemSameSize(UIView *one, CGSize size) {
    return fabs(one.bounds.size.width - size.width) <= 2 && fabs(one.bounds.size.height - size.height) <= 2;
}

/// Every view of the button's size, the button itself first.
static void lemSameSizeViews(UIView *view, CGSize size, int depth, NSMutableArray<UIView *> *into) {
    if (depth > 12 || into.count > 24) return;
    if (lemSameSize(view, size)) [into addObject:view];
    for (UIView *child in view.subviews)
        if (child.tag != kPillTag) lemSameSizeViews(child, size, depth + 1, into);
}

/// Takes away all a view of the button's size draws by itself. Never the button's words.
static void lemStrip(UIView *view, LEMPill *pill) {
    NSString *name = NSStringFromClass(view.class);
    if ([view isKindOfClass:UILabel.class] || [name containsString:@"Text"] || [name containsString:@"Label"]) return;
    if (!pill->fills) pill->fills = [NSHashTable weakObjectsHashTable];
    [pill->fills addObject:view];
    if (lemPaintOf(view, NULL)) lemTakePaint(view);

    LEMDrawn *drawn = objc_getAssociatedObject(view, kSavedDrawn) ?: [LEMDrawn new];
    BOOL took = NO;
    BOOL leaf = YES;
    for (UIView *child in view.subviews) if (child.tag != kPillTag) leaf = NO;
    if (!leaf && drawn.alpha) { // used again, with something on it
        view.alpha = drawn.alpha.doubleValue;
        drawn.alpha = nil;
    }
    if (leaf && ![view isKindOfClass:UIControl.class] && !view.gestureRecognizers.count && !objc_getAssociatedObject(view, kGlass)) {
        // Nothing stands on it, so it is there for its looks only.
        if (view.alpha > 0.01) {
            if (!drawn.alpha) drawn.alpha = @(view.alpha);
            view.alpha = 0;
            took = YES;
        }
    } else {
        if (view.layer.contents) { drawn.contents = view.layer.contents; view.layer.contents = nil; took = YES; }
        if ([view.layer isKindOfClass:CAGradientLayer.class] && ((CAGradientLayer *)view.layer).colors.count) {
            drawn.colors = ((CAGradientLayer *)view.layer).colors;
            ((CAGradientLayer *)view.layer).colors = nil;
            took = YES;
        }
    }
    if (took) objc_setAssociatedObject(view, kSavedDrawn, drawn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/// YES: this is a wide grey button, and it has its glass.
static BOOL lemDressButton(UIView *button, CGFloat radius) {
    CGSize size = button.bounds.size;
    if (size.height < 30 || size.height > 60) return NO;
    NSMutableArray<UIView *> *layers = [NSMutableArray array];
    lemSameSizeViews(button, size, 0, layers);

    // The view that shrinks under the finger, so that the glass shrinks with it.
    UIView *host = nil;
    BOOL known = NO;
    for (UIView *view in layers) {
        if (objc_getAssociatedObject(view, kGlass)) { host = view; break; }
        NSString *name = NSStringFromClass(view.class);
        if (!host && [name containsString:@"TouchStateScale"]) host = view;
        if ([name containsString:@"MaskedRoundedCorner"] || [name hasPrefix:@"FDSButton"]) known = YES;
    }
    if (!host) host = button;
    LEMPill *pill = objc_getAssociatedObject(host, kGlass);
    if (!pill) {
        // Filled near its edges on three sides, where no word stands, and with one grey.
        CGPoint points[3] = { { size.width / 2, 2.5 }, { 5, size.height / 2 }, { size.width - 5, size.height / 2 } };
        int filled = 0, coloured = 0;
        for (int at = 0; at < 3; at++) {
            LEMShade shade = lemShadeAt(button, points[at]);
            if (shade.alpha < 0.03) continue;
            filled++;
            // Faint fills come back from the bitmap a little off.
            CGFloat apart = MAX(shade.red, MAX(shade.green, shade.blue)) - MIN(shade.red, MIN(shade.green, shade.blue));
            if (apart * shade.alpha > 0.12) coloured++;
        }
        if (coloured) return NO;
        if (filled < 3 && !known) return NO;
        pill = lemCardGlass(host);
        if (!pill) return NO;
        FBPTraceLine(@"menu glass · button %.0f×%.0f in %@ · filled=%d known=%d", size.width, size.height, NSStringFromClass(host.class), filled, known);
        for (UIView *view in layers)
            FBPTraceLine(@"  %@ layer=%@ children=%lu fill=%@ drawn=%d r=%.0f alpha=%.2f", NSStringFromClass(view.class), NSStringFromClass(view.layer.class),
                         (unsigned long)view.subviews.count, lemPaintOf(view, NULL) ?: @"-", view.layer.contents != nil, lemRadius(view), view.alpha);
    }
    for (UIView *view in layers) lemStrip(view, pill);
    lemLayCardGlass(pill, host, radius);
    return YES;
}

/// YES: this is a card, and it has its glass.
static BOOL lemDressCard(UIView *card, CGFloat across) {
    LEMPill *pill = objc_getAssociatedObject(card, kGlass);
    CGSize size = card.bounds.size;
    CGFloat radius = lemRadius(card);
    // A card whose corners cannot be read is still as wide as the menu less its margins.
    BOOL wide = size.width >= across * 0.6 && size.width <= across - 14 && size.height >= 34;
    BOOL round = radius >= 5;
    if (!round && wide) {
        // Often a view of the same size around it or inside it is the round one.
        UIView *near = card;
        for (int up = 0; up < 3 && radius < 5; up++) {
            near = near.superview;
            if (!near || fabs(near.bounds.size.width - size.width) > 2 || fabs(near.bounds.size.height - size.height) > 2) break;
            radius = lemRadius(near);
        }
        near = card;
        for (int down = 0; down < 6 && radius < 5; down++) {
            UIView *next = nil;
            for (UIView *child in near.subviews)
                if (child.tag != kPillTag && fabs(child.bounds.size.width - size.width) <= 2 && fabs(child.bounds.size.height - size.height) <= 2) { next = child; break; }
            if (!next) break;
            near = next;
            radius = lemRadius(near);
        }
        if (radius < 5) radius = 9;
    }
    BOOL shape = size.width >= 26 && size.height >= 26 && size.height <= 320 && size.width <= across - 8 && radius >= 5;
    if (!shape || ([card isKindOfClass:UIImageView.class] && ((UIImageView *)card).image)) {
        if (pill) lemUndressCard(card); // used again for something else
        return NO;
    }
    UIColor *paint = lemPaintOf(card, NULL);
    if (paint && !lemIsGrey(paint, card, NULL)) { // it turned blue: that is meant to be seen
        if (pill) {
            objc_setAssociatedObject(card, kSavedFill, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            lemUndressCard(card);
        }
        return NO;
    }
    if (!pill && !paint && !(round && lemFillsIn(card, YES).count)) return wide && lemDressButton(card, radius);
    if (paint) lemTakePaint(card);
    pill = lemCardGlass(card);
    if (!pill) { lemGiveBackFill(card); return NO; }
    // What stands on the card is often painted once more, from edge to edge.
    if (wide) lemTakeFills(pill, lemFillsIn(card, NO));
    if (wide && size.height <= 44) {
        NSMutableArray<UIView *> *layers = [NSMutableArray array];
        lemSameSizeViews(card, size, 0, layers);
        for (UIView *view in layers) lemStrip(view, pill);
    }
    lemLayCardGlass(pill, card, radius);
    return YES;
}

static void lemDressMenuNow(void) {
    UIView *menu = gMenu;
    if (!menu.window) return;
    if (!FBPEnabled(FBPKeyLemGlassMenu)) {
        for (UIView *card in gCards.allObjects) lemUndressCard(card);
        [gCards removeAllObjects];
        return;
    }
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithArray:menu.subviews];
    for (NSUInteger at = 0; at < queue.count && at < 1500; at++) {
        UIView *view = queue[at];
        if (view.tag == kPillTag || view.hidden || [view isKindOfClass:UIScrollView.class]) continue;
        // What stands on a card keeps its look: glass on glass shows nothing.
        if (lemDressCard(view, CGRectGetWidth(menu.bounds))) continue;
        [queue addObjectsFromArray:view.subviews];
    }
    // For the log: wide boxes that still show a fill or a picture of their own.
    static int told;
    if (told >= 2 || queue.count < 40) return;
    told++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *list = gMenu;
        if (!list.window) return;
        CGFloat across = CGRectGetWidth(list.bounds);
        FBPTraceLine(@"menu glass · %lu cards · %.0f wide · what still has a fill:", (unsigned long)gCards.count, across);
        NSMutableArray<UIView *> *all = [NSMutableArray arrayWithArray:list.subviews];
        int lines = 0;
        for (NSUInteger at = 0; at < all.count && at < 2500 && lines < 40; at++) {
            UIView *view = all[at];
            if (view.tag == kPillTag) continue;
            CGSize size = view.bounds.size;
            BOOL glass = objc_getAssociatedObject(view, kGlass) != nil;
            if (size.width >= across * 0.6 && size.height >= 30 && size.height <= 320 && (glass || lemPaintOf(view, NULL) || view.layer.contents || size.height <= 60)) {
                CGRect frame = [view convertRect:view.bounds toView:nil];
                lines++;
                FBPTraceLine(@"  %@ (%.0f,%.0f,%.0f,%.0f) glass=%d r=%.0f mask=%d layers=%lu fill=%@ drawn=%d in %@", NSStringFromClass(view.class),
                             frame.origin.x, frame.origin.y, size.width, size.height, glass, lemRadius(view), view.layer.mask != nil,
                             (unsigned long)view.layer.sublayers.count, lemPaintOf(view, NULL) ?: @"-", view.layer.contents != nil,
                             NSStringFromClass(view.superview.class));
            }
            if (!glass) [all addObjectsFromArray:view.subviews];
        }
    });
}

/// Called by the menu's own hooks when it was laid out (FBPSidebarHooks.xm).
void LEMDressMenu(UIView *menu) {
    static BOOL pending;
    if (!lemGlassClass() || !NSThread.isMainThread) return;
    if (menu) gMenu = menu;
    if (pending) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ lemDressMenuNow(); });
    // Rows get their fill a moment after their place.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pending = NO;
        lemDressMenuNow();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ lemDressMenuNow(); });
}

#pragma mark - The search button beside the tab bar

// It stands in a capsule of its own, which the glass of the tab bar does not reach.
%group LEMGlassSearch

%hook FBFloatingSearchTab

- (void)layoutSubviews {
    %orig;
    static const void *kBorder = &kBorder;
    UIView *tab = (UIView *)self, *capsule = tab.superview;
    if (!capsule) return;
    UIVisualEffectView *glass = objc_getAssociatedObject(capsule, kGlass);
    if (!FBPEnabled(FBPKeyGlassTabBar)) {
        if (!glass) return;
        [glass removeFromSuperview];
        lemGiveBackFill(capsule);
        capsule.layer.borderWidth = [objc_getAssociatedObject(capsule, kBorder) doubleValue];
        objc_setAssociatedObject(capsule, kGlass, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CGFloat height = CGRectGetHeight(capsule.bounds);
    if (!glass) {
        // Only a box made for this button: as large as it, and round.
        if (height < 36 || height > 80 || fabs(height - CGRectGetHeight(tab.bounds)) > 24 ||
            capsule.layer.cornerRadius < height / 2 - 6) return;
        glass = lemNewGlass();
        if (!glass) return;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(capsule, kGlass, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(capsule, kBorder, @(capsule.layer.borderWidth), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [capsule insertSubview:glass atIndex:0];
        FBPTraceFire("glass.searchTab");
    }
    UIColor *fill = capsule.backgroundColor;
    if (fill && CGColorGetAlpha(fill.CGColor) > 0.02) {
        objc_setAssociatedObject(capsule, kSavedFill, fill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        capsule.backgroundColor = UIColor.clearColor;
    }
    if (capsule.layer.borderWidth != 0) capsule.layer.borderWidth = 0;
    if (!CGRectEqualToRect(glass.frame, capsule.bounds)) glass.frame = capsule.bounds;
    lemShapeGlass(glass, MIN(capsule.layer.cornerRadius, height / 2));
}

%end

%end // LEMGlassSearch

#pragma mark - The box for a comment

/// The rounded box around the text, between it and the composer. nil: not one we know.
static UIView *lemComposerBox(UIView *text, UIView *composer) {
    UIView *view = text;
    for (int level = 0; level < 8 && view && view != composer; level++, view = view.superview) {
        CGFloat height = CGRectGetHeight(view.bounds);
        if (height < 28 || height > 260 || CGRectGetWidth(view.bounds) < 120) continue;
        if (objc_getAssociatedObject(view, kGlass)) return view;
        CGFloat alpha = view.backgroundColor ? CGColorGetAlpha(view.backgroundColor.CGColor) : 0;
        if (view.layer.cornerRadius >= 10 && alpha > 0.02) return view;
    }
    return nil;
}

static void lemUndressBox(UIView *box) {
    UIView *glass = objc_getAssociatedObject(box, kGlass);
    if (!glass) return;
    [glass removeFromSuperview];
    UIColor *fill = objc_getAssociatedObject(box, kSavedFill);
    if (fill) box.backgroundColor = fill;
    objc_setAssociatedObject(box, kGlass, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(box, kSavedFill, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void lemDressComposer(FBCommentComposerView *composer) {
    static const void *kBox = &kBox;
    UIView *text = [composer respondsToSelector:@selector(textView)] ? [composer textView] : nil;
    UIView *box = [text isKindOfClass:UIView.class] && [text isDescendantOfView:composer] && composer.window
        ? lemComposerBox(text, composer) : nil;
    NSHashTable *held = objc_getAssociatedObject(composer, kBox);
    UIView *before = held.anyObject;
    BOOL wanted = FBPEnabled(FBPKeyLemGlassComposer);
    // The text moved to another box, the page is closing, or the switch is off.
    if (before && (before != box || !wanted)) {
        lemUndressBox(before);
        [held removeAllObjects];
    }
    if (!box || !wanted) return;

    UIVisualEffectView *glass = objc_getAssociatedObject(box, kGlass);
    if (!glass) {
        glass = lemNewGlass();
        if (!glass) return;
        objc_setAssociatedObject(box, kGlass, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [box insertSubview:glass atIndex:0];
        if (!held) {
            held = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(composer, kBox, held, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [held addObject:box];
        FBPTraceFire("glass.commentBox");
    }
    // Facebook paints the box again when the comment changes state.
    if (box.backgroundColor && CGColorGetAlpha(box.backgroundColor.CGColor) > 0.02) {
        objc_setAssociatedObject(box, kSavedFill, box.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        box.backgroundColor = UIColor.clearColor;
    }
    if (!CGRectEqualToRect(glass.frame, box.bounds)) glass.frame = box.bounds;
    lemShapeGlass(glass, MIN(box.layer.cornerRadius, CGRectGetHeight(box.bounds) / 2));
    if (box.subviews.firstObject != glass) [box sendSubviewToBack:glass];
}

%group LEMGlassComposer

%hook FBCommentComposerView

- (void)layoutSubviews {
    %orig;
    lemDressComposer(self);
}

- (void)didMoveToWindow {
    %orig;
    if (!self.window) lemDressComposer(self);
    else [self setNeedsLayout];
}

%end

%end // LEMGlassComposer

static BOOL lemIsView(const char *name) {
    return FBPClassIsKind(objc_getClass(name), "UIView");
}

void FBPInitGlassChrome(void) {
    if (!lemGlassClass()) return;
    if (lemIsView("FBNavigationBar")) { FBP_ONCE(gBar) { %init(LEMGlassBar); } }
    if (lemIsView("FBFakeNavigationBar")) { FBP_ONCE(gFake) { %init(LEMGlassFakeBar); } }
    if (lemIsView("FBFDSEmbeddedNavigationBar") &&
        class_getInstanceMethod(objc_getClass("FBFDSEmbeddedNavigationBar"), @selector(didUpdateVisibilityState:))) {
        FBP_ONCE(gEmbedded) { %init(LEMGlassEmbeddedBar); }
    }
    if (lemIsView("FBUIExpandableNavigationBar")) { FBP_ONCE(gExpandable) { %init(LEMGlassExpandableBar); } }
    if (lemIsView("FBMovableNavigationBarView")) {
        FBP_ONCE(gMovable) {
            %init(LEMGlassMovableBar);
            [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil
                                                             queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(NSNotification *note) { lemBarChanged(nil); LEMDressMenu(nil); }];
        }
    }
    Class decorator = objc_getClass("FBNavigationBarDecorator");
    if (decorator && class_getInstanceMethod(decorator, @selector(_updateNavigationBarComponentModelForViewController:isRoot:)) &&
        class_getInstanceMethod(decorator, @selector(_updateTransparentNavState:forViewController:))) {
        FBP_ONCE(gModel) { %init(LEMGlassBarModel); }
    }
    Class player = objc_getClass("FBVideoHomeUnifiedPlayerViewController");
    if (player && class_getInstanceVariable(player, "_headerContainerView") && FBPClassIsKind(player, "UIViewController")) {
        FBP_ONCE(gReels) { %init(LEMGlassReels); }
        if (lemIsView("FDSTouchStateAnnouncingControl")) { FBP_ONCE(gTouch) { %init(LEMGlassDiscs); } }
    }
    if (lemIsView("FBFloatingSearchTab")) { FBP_ONCE(gSearch) { %init(LEMGlassSearch); } }
    Class composer = objc_getClass("FBCommentComposerView");
    if (FBPClassIsKind(composer, "UIView") && class_getInstanceMethod(composer, @selector(textView))) {
        FBP_ONCE(gComposer) { %init(LEMGlassComposer); }
    }
}

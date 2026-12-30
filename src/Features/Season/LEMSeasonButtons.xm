// Buttons in the colours of the theme: Like, Comment and Share under a post, the chosen tab
// and the edge of the tab bar, and the row of buttons on a profile.
//
// Nothing of Facebook's is replaced and no touch is taken: a coloured pill goes in behind
// the icon and the words. The three under a post are found by the identifiers Facebook
// gives them, the ones on a profile by being filled with its blue.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "LEMSeason.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface CKComponentActionControlForwarder : NSObject
@end
@interface FBFloatingTabBar : UIView
@end

typedef NS_ENUM(NSInteger, LEMPillLook) {
    LEMPillQuiet, // dark glass with a coloured edge
    LEMPillFull,  // filled
    LEMPillChip,  // lightly filled: the chosen one in a row of words
    LEMPillEdge,  // the edge alone
};

#pragma mark - The pill

@interface LEMPillView : UIView
@property (nonatomic) LEMPillLook look;
@property (nonatomic) CGFloat radius; // 0: round ends
@property (nonatomic) BOOL flower;
- (void)dressFor:(NSString *)theme;
@end

@implementation LEMPillView {
    CAGradientLayer *_fill, *_gloss, *_edge;
    CAShapeLayer *_line;
    CALayer *_bloom;
    NSString *_worn;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.backgroundColor = UIColor.clearColor;
        _fill = [CAGradientLayer layer];
        _fill.startPoint = CGPointMake(0, 0);
        _fill.endPoint = CGPointMake(1, 1);
        _gloss = [CAGradientLayer layer];
        _gloss.colors = @[ (__bridge id)[UIColor colorWithWhite:1 alpha:0.26].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:0.03].CGColor ];
        _edge = [CAGradientLayer layer];
        _edge.startPoint = CGPointMake(0, 0);
        _edge.endPoint = CGPointMake(1, 1);
        _line = [CAShapeLayer layer];
        _line.fillColor = nil;
        _line.strokeColor = UIColor.blackColor.CGColor;
        _edge.mask = _line;
        _bloom = [CALayer layer];
        _bloom.contentsGravity = kCAGravityResizeAspect;
        _bloom.contentsScale = 3;
        for (CALayer *layer in @[ _fill, _gloss, _edge, _bloom ]) [self.layer addSublayer:layer];
    }
    return self;
}

- (void)dressFor:(NSString *)theme {
    NSString *wear = [NSString stringWithFormat:@"%@ %ld %d", theme, (long)self.look, self.flower];
    if ([wear isEqualToString:_worn]) return;
    _worn = wear;
    NSArray<UIColor *> *fill = LEMSeasonFill(theme), *edge = LEMSeasonEdge(theme);
    if (LEMThemeIsPlain(theme)) {
        // One quiet fill: no gloss, no edge, no flower.
        NSMutableArray *inner = [NSMutableArray array];
        UIColor *soft = [LEMPlainColor(theme, LEMPlainAccent) colorWithAlphaComponent:0.14];
        for (UIColor *color in fill) [inner addObject:(__bridge id)(self.look == LEMPillFull ? color : soft).CGColor];
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.layer.backgroundColor = nil;
        _fill.hidden = self.look == LEMPillEdge;
        _fill.colors = inner;
        _fill.startPoint = CGPointMake(0, 0.3);
        _fill.endPoint = CGPointMake(1, 0.7);
        _gloss.hidden = _edge.hidden = _bloom.hidden = YES;
        [CATransaction commit];
        [self setNeedsLayout];
        return;
    }
    _edge.hidden = NO;
    LEMPillLook look = self.look;
    CGFloat alpha = look == LEMPillFull ? 0.94 : look == LEMPillChip ? 0.62 : 0.30;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.backgroundColor = look == LEMPillQuiet ? [UIColor colorWithRed:0.05 green:0.05 blue:0.10 alpha:0.42].CGColor : nil;
    _fill.hidden = look == LEMPillEdge;
    NSMutableArray *inner = [NSMutableArray array];
    for (NSUInteger at = 0; at < fill.count; at++)
        [inner addObject:(__bridge id)[fill[at] colorWithAlphaComponent:look == LEMPillQuiet && at == fill.count - 1 ? 0.16 : alpha].CGColor];
    _fill.colors = inner;
    // Many colours stand side by side; two or three run from corner to corner.
    _fill.startPoint = fill.count > 4 ? CGPointMake(0, 0.4) : CGPointMake(0, 0);
    _fill.endPoint = fill.count > 4 ? CGPointMake(1, 0.6) : CGPointMake(1, 1);
    _gloss.hidden = look != LEMPillFull;
    NSMutableArray *line = [NSMutableArray array];
    for (UIColor *color in edge) [line addObject:(__bridge id)[color colorWithAlphaComponent:look == LEMPillFull ? 1 : 0.72].CGColor];
    _edge.colors = line;
    _bloom.hidden = !self.flower;
    _bloom.contents = self.flower ? (__bridge id)LEMSeasonArt([@"sym-" stringByAppendingString:theme]).CGImage : nil;
    [CATransaction commit];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (size.width < 2 || size.height < 2) return;
    CGFloat round = self.radius > 0 ? MIN(self.radius, size.height / 2) : size.height / 2;
    CGFloat wide = self.look == LEMPillFull ? 1.4 : 1.1;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.cornerRadius = round;
    _fill.frame = self.bounds;
    _fill.cornerRadius = round;
    _gloss.frame = CGRectMake(3, 2, MAX(size.width - 6, 0), size.height * 0.42);
    _gloss.cornerRadius = MAX(MIN(round - 2, size.height * 0.2), 0);
    _edge.frame = self.bounds;
    _line.frame = self.bounds;
    _line.lineWidth = wide;
    _line.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, wide / 2, wide / 2) cornerRadius:MAX(round - wide / 2, 0)].CGPath;
    CGFloat bloom = MIN(size.height * 0.52, 19);
    _bloom.frame = CGRectMake(-bloom * 0.22, -bloom * 0.30, bloom, bloom);
    [CATransaction commit];
}

@end

#pragma mark - Which and when

static const void *kButton = &kButton;       // NSString: the identifier of a button under a post
static const void *kComposer = &kComposer;   // the row "What's on your mind"
static const void *kPill = &kPill;           // the pill behind a view
static const void *kLiked = &kLiked;
static const void *kSavedRound = &kSavedRound;

static NSHashTable<UIView *> *gButtons, *gComposers, *gDressed, *gBars; // weak, main thread only
static __weak UIView *gProfile;
static BOOL gSoon;

static NSString *lemTheme(void) { return FBPEnabled(FBPKeyLemSeasonButtons) ? LEMSeasonTheme() : nil; }

static LEMPillView *lemPillOf(UIView *view) { return objc_getAssociatedObject(view, kPill); }

static void lemUndress(UIView *view) {
    [lemPillOf(view) removeFromSuperview];
    objc_setAssociatedObject(view, kPill, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSNumber *round = objc_getAssociatedObject(view, kSavedRound);
    if (round) {
        view.layer.cornerRadius = round.doubleValue;
        objc_setAssociatedObject(view, kSavedRound, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [gDressed removeObject:view];
}

static LEMPillView *lemDress(UIView *view, UIView *into, CGRect frame, LEMPillLook look, CGFloat radius, BOOL flower) {
    LEMPillView *pill = lemPillOf(view);
    if (!pill) {
        pill = [[LEMPillView alloc] initWithFrame:frame];
        pill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(view, kPill, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDressed addObject:view];
    }
    if (pill.look != look || pill.radius != radius || pill.flower != flower) {
        pill.look = look;
        pill.radius = radius;
        pill.flower = flower;
        [pill setNeedsLayout];
    }
    [pill dressFor:lemTheme()];
    if (into == view) {
        if (pill.superview != view) [view insertSubview:pill atIndex:0];
        else if (view.subviews.firstObject != pill) [view sendSubviewToBack:pill];
    } else if (pill.superview != into) [into insertSubview:pill belowSubview:view];
    if (fabs(pill.frame.origin.x - frame.origin.x) > 0.4 || fabs(pill.frame.origin.y - frame.origin.y) > 0.4 ||
        fabs(pill.frame.size.width - frame.size.width) > 0.4 || fabs(pill.frame.size.height - frame.size.height) > 0.4) pill.frame = frame;
    return pill;
}

/// The plain themes leave the row under a post and the composer as Facebook draws them.
static NSString *lemRich(void) { return LEMSeasonPlain() ? nil : lemTheme(); }

/// On the picture of the theme; not over films, photos and light pages.
static BOOL lemOnGround(UIView *view) {
    for (UIView *at = view; at; at = at.superview) if (LEMSeasonHasGround(at)) return YES;
    return NO;
}

#pragma mark - Under a post

static BOOL lemMeansLiked(NSString *label) {
    if (!label.length) return NO;
    NSString *low = label.lowercaseString;
    for (NSString *word in @[ @"unlike", @"remove like", @"remove reaction", @"bỏ thích", @"bỏ cảm xúc", @"gỡ", @"đã thích", @"đã chọn" ])
        if ([low containsString:word]) return YES;
    return NO;
}

/// Facebook writes the word in blue, red or yellow once it was tapped.
static BOOL lemHasColour(UIView *view) {
    if (![view respondsToSelector:@selector(attributedString)]) return NO;
    NSAttributedString *words = ((id (*)(id, SEL))objc_msgSend)(view, @selector(attributedString));
    if (![words isKindOfClass:NSAttributedString.class] || !words.length || [words attribute:@"LEMTextOriginal" atIndex:0 effectiveRange:NULL]) return NO;
    UIColor *color = [words attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
    CGFloat hue = 0, much = 0, bright = 0;
    return [color isKindOfClass:UIColor.class] && [[color resolvedColorWithTraitCollection:view.traitCollection] getHue:&hue saturation:&much brightness:&bright alpha:NULL] && much > 0.45 && bright > 0.5;
}

static BOOL lemIsLiked(UIView *view) {
    NSMutableArray<UIView *> *left = [NSMutableArray arrayWithObject:view];
    for (int seen = 0; left.count && seen < 24; seen++) {
        UIView *at = left.firstObject;
        [left removeObjectAtIndex:0];
        if ([at isKindOfClass:LEMPillView.class]) continue;
        if ((at.accessibilityTraits & UIAccessibilityTraitSelected) || lemMeansLiked(at.accessibilityLabel) || lemHasColour(at)) return YES;
        [left addObjectsFromArray:at.subviews];
    }
    return NO;
}

static BOOL lemIsLike(UIView *view) {
    NSString *name = objc_getAssociatedObject(view, kButton);
    return [name isEqualToString:@"cell-ufi-like-button"] || [name isEqualToString:@"cell-ufi-react-button"];
}

/// The identifier can stand on a wrapper and on what is in it: the outer one counts.
static BOOL lemIsInner(UIView *view) {
    UIView *at = view.superview;
    for (int up = 0; at && up < 5; up++, at = at.superview) if (objc_getAssociatedObject(at, kButton)) return YES;
    return NO;
}

static void lemDressPosts(void) {
    NSString *theme = lemRich();
    NSMutableArray<UIView *> *shown = [NSMutableArray array];
    NSMutableArray<NSValue *> *places = [NSMutableArray array];
    for (UIView *view in gButtons.allObjects) {
        if (!view.window) continue;
        CGSize size = view.bounds.size, screen = view.window.bounds.size;
        BOOL fits = size.width >= 20 && size.height >= 16 && size.height <= 64 && size.width <= screen.width * 0.6;
        if (!theme || !fits || lemIsInner(view) || !lemOnGround(view)) { if (lemPillOf(view)) lemUndress(view); continue; }
        [shown addObject:view];
        [places addObject:[NSValue valueWithCGRect:[view convertRect:view.bounds toView:nil]]];
    }
    for (NSUInteger one = 0; one < shown.count; one++) {
        UIView *view = shown[one];
        CGRect mine = places[one].CGRectValue;
        // As far as the middle of the gap to the next one, and no further.
        CGFloat left = 2 * (CGRectGetMinX(mine) - 5), right = 2 * (view.window.bounds.size.width - CGRectGetMaxX(mine) - 5);
        for (NSUInteger other = 0; other < shown.count; other++) {
            CGRect its = places[other].CGRectValue;
            if (other == one || fabs(CGRectGetMidY(its) - CGRectGetMidY(mine)) > 8) continue;
            if (CGRectGetMidX(its) < CGRectGetMidX(mine)) left = MIN(left, CGRectGetMinX(mine) - CGRectGetMaxX(its));
            else right = MIN(right, CGRectGetMinX(its) - CGRectGetMaxX(mine));
        }
        left = MIN(MAX(left / 2 - 3, -8), 13);
        right = MIN(MAX(right / 2 - 3, -8), 13);
        CGSize size = view.bounds.size;
        CGFloat high = MIN(34, size.height + 12), up = (high - size.height) / 2;
        CGRect frame = CGRectMake(-left, -up, size.width + left + right, high);
        BOOL like = lemIsLike(view), liked = like && lemIsLiked(view);
        objc_setAssociatedObject(view, kLiked, liked ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // One that draws its words itself would be covered by a pill in it.
        UIView *into = view.subviews.count > (lemPillOf(view).superview == view ? 1 : 0) || !view.superview ? view : view.superview;
        if (into != view) frame = [view convertRect:frame toView:into];
        lemDress(view, into, frame, liked ? LEMPillFull : LEMPillQuiet, 0, like);
        static BOOL told;
        if (!told) {
            told = YES;
            FBPTraceLine(@"season · buttons: %lu, %@ %@ in %@", (unsigned long)shown.count, objc_getAssociatedObject(view, kButton), NSStringFromCGRect(mine), NSStringFromClass(view.class));
        }
    }
}

#pragma mark - "What's on your mind"

/// One long pill around the face, the words and the photo, so that the row under the header
/// belongs together, with what the theme is about sitting at its right.
static void lemDressComposers(void) {
    NSString *theme = lemRich();
    for (UIView *view in gComposers.allObjects) {
        if (!view.window) continue;
        UIView *row = view;
        CGSize screen = view.window.bounds.size;
        while (row && row.bounds.size.width < screen.width * 0.95) row = row.superview;
        CGFloat high = row.bounds.size.height;
        if (!theme || !row || high < 46 || high > 96 || [row isKindOfClass:UIWindow.class] || !lemOnGround(row)) { if (lemPillOf(view)) lemUndress(view); continue; }
        LEMPillView *pill = lemPillOf(view);
        CGFloat tall = MIN(high - 6, 56);
        CGRect frame = CGRectMake(7, (high - tall) / 2, row.bounds.size.width - 14, tall);
        if (!pill) {
            pill = [[LEMPillView alloc] initWithFrame:frame];
            pill.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            objc_setAssociatedObject(view, kPill, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [gDressed addObject:view];
            UIImageView *hero = [UIImageView new];
            hero.contentMode = UIViewContentModeScaleAspectFit;
            hero.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
            hero.tag = 7;
            [pill addSubview:hero];
        }
        [pill dressFor:theme];
        UIImageView *hero = (UIImageView *)[pill viewWithTag:7];
        UIImage *art = LEMSeasonArt([@"hero-" stringByAppendingString:theme]) ?: LEMSeasonArt([@"sym-" stringByAppendingString:theme]);
        if (hero.image != art) hero.image = art;
        CGFloat side = art.size.height > 30 ? 40 : 26;
        // Left of the photo, which stands forty points from the edge of the screen.
        hero.frame = CGRectMake(frame.size.width - 58 - side, (tall - side) / 2, side, side);
        if (pill.superview != row) [row insertSubview:pill atIndex:0];
        else if (row.subviews.firstObject != pill) [row sendSubviewToBack:pill];
        if (!CGRectEqualToRect(pill.frame, frame)) pill.frame = frame;
        static BOOL told;
        if (!told) {
            told = YES;
            FBPTraceLine(@"season · mind: %@ %@ in %@ %@", NSStringFromClass(view.class), NSStringFromCGRect([view convertRect:view.bounds toView:nil]),
                         NSStringFromClass(row.class), NSStringFromCGRect([row convertRect:row.bounds toView:nil]));
        }
    }
}

BOOL LEMSeasonIsButton(UIView *view) { return objc_getAssociatedObject(view, kButton) || objc_getAssociatedObject(view, kComposer); }

void LEMSeasonButtonsSoon(void) {
    if (gSoon) return;
    gSoon = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gSoon = NO;
        lemDressPosts();
        lemDressComposers();
    });
}

/// A handful of flowers or stars out of the button that was tapped.
static void lemBurst(UIView *view) {
    if (!view.window || !FBPEnabled(FBPKeyLemSeasonFall) || UIAccessibilityIsReduceMotionEnabled() || NSProcessInfo.processInfo.lowPowerModeEnabled) return;
    UIImage *picture = LEMSeasonArt([@"sym-" stringByAppendingString:lemTheme() ?: @""]);
    if (!picture) return;
    CAEmitterLayer *burst = [CAEmitterLayer layer];
    burst.emitterShape = kCAEmitterLayerPoint;
    burst.emitterPosition = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:nil];
    burst.beginTime = CACurrentMediaTime();
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (__bridge id)picture.CGImage;
    cell.contentsScale = picture.scale;
    cell.birthRate = 90;
    cell.lifetime = 0.8f;
    cell.lifetimeRange = 0.25f;
    cell.velocity = 95;
    cell.velocityRange = 45;
    cell.emissionRange = 2 * M_PI;
    cell.yAcceleration = 90;
    cell.scale = 0.52;
    cell.scaleRange = 0.2;
    cell.scaleSpeed = -0.35;
    cell.spinRange = 5;
    cell.alphaSpeed = -1.1f;
    burst.emitterCells = @[ cell ];
    [view.window.layer addSublayer:burst];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.16 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ burst.birthRate = 0; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [burst removeFromSuperlayer]; });
}

static void lemTapped(UIView *sender) {
    if (!lemRich() || ![sender isKindOfClass:UIView.class]) return;
    for (UIView *view in gButtons.allObjects) {
        if (!view.window || !lemPillOf(view) || !lemIsLike(view) || !([view isDescendantOfView:sender] || [sender isDescendantOfView:view])) continue;
        BOOL before = objc_getAssociatedObject(view, kLiked) != nil;
        __weak UIView *held = view;
        for (NSNumber *wait in @[ @0.22, @0.7 ])
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                BOOL was = held && objc_getAssociatedObject(held, kLiked);
                lemDressPosts();
                if (held && !before && !was && objc_getAssociatedObject(held, kLiked)) lemBurst(held);
            });
        return;
    }
}

#pragma mark - A profile

typedef NS_ENUM(NSInteger, LEMPaint) { LEMPaintNone, LEMPaintBlue, LEMPaintWash, LEMPaintGrey };

static LEMPaint lemPaintOfColor(UIColor *color, UITraitCollection *traits) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    UIColor *shown = [color resolvedColorWithTraitCollection:traits] ?: color;
    if (!shown || ![shown getRed:&r green:&g blue:&b alpha:&a] || a < 0.04) return LEMPaintNone;
    if (LEMSeasonPlain()) {
        // Already in the colours of the theme (lemPlainOther, lemPlainTone).
        CGFloat x = 0, y = 0, z = 0;
        [LEMPlainColor(LEMSeasonTheme(), LEMPlainFill) getRed:&x green:&y blue:&z alpha:NULL];
        if (a > 0.9 && fabs(r - x) < 0.004 && fabs(g - y) < 0.004 && fabs(b - z) < 0.004) return LEMPaintBlue;
        if (LEMPlainOwns(r, g, b)) return LEMPaintGrey;
        // The pale blue under the chosen word on a light page.
        if (r > 0.75 && b > 0.93 && b - r > 0.05 && b - r < 0.25) return LEMPaintWash;
    }
    // One of Facebook's greys as the theme paints it (lemSeasonTone).
    CGFloat x = 0, y = 0, z = 0;
    [LEMSeasonBarColor() getRed:&x green:&y blue:&z alpha:NULL];
    if (fabs(r - (x * 0.83 + 0.17)) < 0.03 && fabs(g - (y * 0.83 + 0.17)) < 0.03 && fabs(b - (z * 0.83 + 0.17)) < 0.03) return LEMPaintGrey;
    BOOL blue = b > 0.7 && b - r > 0.45 && g > 0.25 && g < 0.75;
    if (blue) return a > 0.9 ? LEMPaintBlue : a < 0.6 ? LEMPaintWash : LEMPaintNone;
    // The dark blue Facebook puts under the chosen word on a dark page.
    if (b - r > 0.14 && b < 0.6 && b > 0.2 && g > r) return LEMPaintWash;
    return MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) < 0.16 ? LEMPaintGrey : LEMPaintNone;
}

/// The middle of a small picture that is drawn out to a button.
static UIColor *lemMiddleOf(UIImage *image) {
    static const void *kMiddle = &kMiddle;
    id known = objc_getAssociatedObject(image, kMiddle);
    if (known) return known == NSNull.null ? nil : known;
    UIColor *found = nil;
    CGImageRef picture = image.CGImage;
    size_t wide = picture ? CGImageGetWidth(picture) : 0, high = picture ? CGImageGetHeight(picture) : 0;
    if (wide && high && wide <= 400 && high <= 240) {
        uint8_t dot[4] = { 0, 0, 0, 0 };
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(dot, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (context) {
            CGContextDrawImage(context, CGRectMake(-(CGFloat)(wide / 2), -(CGFloat)(high / 2), wide, high), picture);
            CGContextRelease(context);
            if (dot[3] > 8) found = [UIColor colorWithRed:dot[0] / (CGFloat)dot[3] green:dot[1] / (CGFloat)dot[3] blue:dot[2] / (CGFloat)dot[3] alpha:dot[3] / 255.0];
        }
    }
    objc_setAssociatedObject(image, kMiddle, found ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return found;
}

static LEMPaint lemPaintOf(UIView *view, CALayer **from) {
    UITraitCollection *traits = view.traitCollection;
    if ([view isKindOfClass:UIImageView.class]) {
        UIImage *image = ((UIImageView *)view).image;
        UIEdgeInsets caps = image.capInsets;
        return image && (caps.left > 0 || caps.top > 0) ? lemPaintOfColor(lemMiddleOf(image), traits) : LEMPaintNone;
    }
    UIColor *own = view.backgroundColor ?: (view.layer.backgroundColor ? [UIColor colorWithCGColor:view.layer.backgroundColor] : nil);
    LEMPaint paint = own ? lemPaintOfColor(own, traits) : LEMPaintNone;
    if (paint != LEMPaintNone) return paint;
    for (CALayer *layer in view.layer.sublayers) {
        if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden) continue;
        CGColorRef color = [layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).fillColor ? ((CAShapeLayer *)layer).fillColor : layer.backgroundColor;
        if (!color) continue;
        paint = lemPaintOfColor([UIColor colorWithCGColor:color], traits);
        if (paint != LEMPaintNone) { *from = layer; return paint; }
    }
    return LEMPaintNone;
}

static void lemFindFilled(UIView *view, CGFloat floor, int depth, int *left, NSMutableArray<NSArray *> *into) {
    if (depth > 60 || *left <= 0 || view.hidden || view.alpha < 0.05 || [view isKindOfClass:LEMPillView.class]) return;
    (*left)--;
    if (objc_getAssociatedObject(view, kButton)) return; // under a post
    CGRect box = [view convertRect:view.bounds toView:nil];
    if (CGRectGetMinY(box) > floor || CGRectGetMaxY(box) < 0) return;
    if (box.size.height >= 28 && box.size.height <= 54 && box.size.width >= 28 && box.size.width < view.window.bounds.size.width * 0.96) {
        CALayer *from = nil;
        LEMPaint paint = lemPaintOf(view, &from);
        if (paint != LEMPaintNone) [into addObject:@[ view, @(paint), [NSValue valueWithCGRect:box], from ?: (id)NSNull.null ]];
    }
    for (UIView *sub in view.subviews) lemFindFilled(sub, floor, depth + 1, left, into);
}

static void lemWear(NSArray *found, LEMPillLook look, BOOL flower) {
    UIView *view = found[0];
    CALayer *from = [found[3] isKindOfClass:CALayer.class] ? found[3] : nil;
    CGFloat round = MAX(view.layer.cornerRadius, from.cornerRadius), high = view.bounds.size.height;
    BOOL image = [view isKindOfClass:UIImageView.class];
    if (image) round = MAX(round, ((UIImageView *)view).image.capInsets.left);
    if (!image && !from && round > 2 && round < high * 0.36 && look != LEMPillChip) {
        // Rounder, as the pills under a post; its own colour must not look out at the corners.
        if (!objc_getAssociatedObject(view, kSavedRound)) objc_setAssociatedObject(view, kSavedRound, @(view.layer.cornerRadius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        round = high * 0.36;
        view.layer.cornerRadius = round;
    }
    LEMPillView *pill = lemDress(view, view, view.bounds, look, MAX(MIN(round, high / 2), 6), flower);
    if (from && from.superlayer == view.layer) {
        // Its fill is a layer in the view: the pill goes over that one and under the words.
        NSUInteger there = [view.layer.sublayers indexOfObjectIdenticalTo:from], mine = [view.layer.sublayers indexOfObjectIdenticalTo:pill.layer];
        if (there != NSNotFound && mine != NSNotFound && mine < there) [view.layer insertSublayer:pill.layer above:from];
    }
}

static void lemDressProfile(void) {
    UIView *page = gProfile;
    if (!page.window || !lemTheme() || page.traitCollection.userInterfaceStyle != LEMSeasonStyle()) return;
    if ([NSRunLoop.mainRunLoop.currentMode isEqualToString:UITrackingRunLoopMode]) return;
    BOOL plain = LEMSeasonPlain(), ground = plain || lemOnGround(page);
    for (UIView *sub in page.subviews) ground = ground || LEMSeasonHasGround(sub);
    if (!ground) {
        // Laid a few views further in on some pages.
        UIView *deep = [page hitTest:CGPointMake(CGRectGetMidX(page.bounds), CGRectGetMidY(page.bounds)) withEvent:nil];
        if (!deep || !lemOnGround(deep)) return;
    }
    NSMutableArray<NSArray *> *found = [NSMutableArray array];
    int left = 1600;
    lemFindFilled(page, page.window.bounds.size.height, 0, &left, found);
    int dressed = 0;
    for (NSArray *one in found) {
        LEMPaint paint = (LEMPaint)[one[1] integerValue];
        CGRect box = [one[2] CGRectValue];
        if (paint == LEMPaintBlue && box.size.width >= 54) { lemWear(one, LEMPillFull, YES); dressed++; }
        else if (paint == LEMPaintWash && box.size.width >= 40 && box.size.width < page.window.bounds.size.width * 0.5) { lemWear(one, LEMPillChip, NO); dressed++; }
        else if (paint == LEMPaintGrey && !plain) {
            // Only what stands in one row with a blue one: "+ Create", the pencil, "Message".
            for (NSArray *other in found) {
                CGRect its = [other[2] CGRectValue];
                if ([other[1] integerValue] != LEMPaintBlue || its.size.width < 54 || fabs(CGRectGetMidY(its) - CGRectGetMidY(box)) > 4 ||
                    fabs(its.size.height - box.size.height) > 8 || [one[0] isDescendantOfView:other[0]] || [other[0] isDescendantOfView:one[0]]) continue;
                lemWear(one, LEMPillQuiet, NO);
                dressed++;
                break;
            }
        }
    }
    static BOOL told;
    if (!told && found.count) {
        told = YES;
        FBPTraceLine(@"season · profile: %lu filled, %d dressed, first %@ %@", (unsigned long)found.count, dressed, NSStringFromClass([found[0][0] class]), found[0][2]);
    }
}

#pragma mark - The tab bar

static const void *kMate = &kMate, *kBarEdge = &kBarEdge, *kSavedIcon = &kSavedIcon, *kSavedAccent = &kSavedAccent, *kLastSet = &kLastSet;

static id lemAsk(id thing, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    return [thing respondsToSelector:selector] ? ((id (*)(id, SEL))objc_msgSend)(thing, selector) : nil;
}

static void lemTell(id thing, NSString *name, id value) {
    SEL selector = NSSelectorFromString(name);
    if ([thing respondsToSelector:selector]) ((void (*)(id, SEL, id))objc_msgSend)(thing, selector, value);
}

/// What stands beside the bar and is as high as it: the round search button.
static UIView *lemMateOf(UIView *capsule) {
    CGRect mine = [capsule convertRect:capsule.bounds toView:nil];
    UIView *box = capsule.superview;
    for (int up = 0; box && up < 3; up++, box = box.superview) {
        for (UIView *side in box.subviews) {
            if (side.hidden || side.alpha < 0.05 || [capsule isDescendantOfView:side]) continue;
            UIView *at = side;
            for (int down = 0; at && down < 4; down++) {
                CGRect its = [at convertRect:at.bounds toView:nil];
                if (fabs(its.size.height - mine.size.height) < 8 && fabs(its.size.width - its.size.height) < 8 &&
                    fabs(CGRectGetMidY(its) - CGRectGetMidY(mine)) < 6 && !CGRectIntersectsRect(CGRectInset(its, 2, 2), mine) &&
                    ![at isKindOfClass:UIVisualEffectView.class] && ![at isKindOfClass:UIImageView.class]) return at; // nothing may be put right into glass
                at = at.subviews.count == 1 ? at.subviews.firstObject : nil;
            }
        }
    }
    return nil;
}

static void lemUndressBar(UIView *bar) {
    LEMPillView *mate = objc_getAssociatedObject(bar, kMate);
    [mate removeFromSuperview];
    objc_setAssociatedObject(bar, kMate, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (lemPillOf(bar)) lemUndress(bar);
    [(UIView *)objc_getAssociatedObject(bar, kBarEdge) removeFromSuperview];
    objc_setAssociatedObject(bar, kBarEdge, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id icon = objc_getAssociatedObject(bar, kSavedIcon);
    if (icon) {
        objc_setAssociatedObject(bar, kSavedIcon, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        lemTell(bar, @"setIconColor:", icon == NSNull.null ? nil : icon);
    }
    NSNumber *accent = objc_getAssociatedObject(bar, kSavedAccent);
    SEL set = NSSelectorFromString(@"setUseAccentSelectionColor:");
    if (accent) {
        objc_setAssociatedObject(bar, kSavedAccent, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([bar respondsToSelector:set]) ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, set, accent.boolValue);
    }
}

static void lemDressBar(UIView *bar) {
    [gBars addObject:bar];
    NSString *theme = lemTheme();
    if (!theme || !bar.window || bar.traitCollection.userInterfaceStyle != LEMSeasonStyle()) {
        if (objc_getAssociatedObject(bar, kBarEdge) || lemPillOf(bar) || objc_getAssociatedObject(bar, kSavedIcon)) lemUndressBar(bar);
        return;
    }
    // Icons in a pale shade of the theme. Written at most twice a second, should Facebook
    // write its own back while laying this out.
    UIColor *tint = LEMSeasonTint(theme), *now = lemAsk(bar, @"iconColor");
    NSNumber *last = objc_getAssociatedObject(bar, kLastSet);
    CFTimeInterval time = CACurrentMediaTime();
    if ([bar respondsToSelector:NSSelectorFromString(@"setIconColor:")] && ![now isEqual:tint] && time - last.doubleValue > 0.5) {
        objc_setAssociatedObject(bar, kLastSet, @(time), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BOOL ours = NO;
        for (NSString *one in LEMSeasons()) ours = ours || [now isEqual:LEMSeasonTint(one)];
        if (!ours) objc_setAssociatedObject(bar, kSavedIcon, now ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        lemTell(bar, @"setIconColor:", tint);
        SEL get = NSSelectorFromString(@"useAccentSelectionColor"), set = NSSelectorFromString(@"setUseAccentSelectionColor:");
        if ([bar respondsToSelector:get] && [bar respondsToSelector:set] && ((BOOL (*)(id, SEL))objc_msgSend)(bar, get)) {
            // Facebook's blue on a red pill cannot be read.
            objc_setAssociatedObject(bar, kSavedAccent, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, set, NO);
        }
    }
    // The pill behind the chosen tab, between Facebook's own and the icons.
    NSArray *items = lemAsk(bar, @"items");
    id chosen = lemAsk(bar, @"selectedItem");
    SEL where = NSSelectorFromString(@"viewOfTabBarItem:");
    UIView *item = chosen && [items isKindOfClass:NSArray.class] && items.count > 1 && [bar respondsToSelector:where] ? ((id (*)(id, SEL, id))objc_msgSend)(bar, where, chosen) : nil;
    if ([item isKindOfClass:UIView.class] && [item isDescendantOfView:bar] && item != bar && item.bounds.size.width > 20) {
        CGRect box = [item convertRect:item.bounds toView:bar];
        CGFloat high = MIN(MIN(box.size.height, bar.bounds.size.height) - 8, 42);
        CGRect frame = CGRectMake(box.origin.x + 1, CGRectGetMidY(box) - high / 2, box.size.width - 2, high);
        UIView *branch = item;
        while (branch.superview && branch.superview != bar) branch = branch.superview;
        LEMPillView *pill = lemPillOf(bar);
        BOOL fresh = !pill;
        if (fresh) {
            pill = [[LEMPillView alloc] initWithFrame:frame];
            objc_setAssociatedObject(bar, kPill, pill, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [gDressed addObject:bar];
        }
        pill.look = LEMSeasonPlain() ? LEMPillChip : LEMPillFull;
        [pill dressFor:theme];
        NSArray *subviews = bar.subviews;
        NSUInteger mine = [subviews indexOfObjectIdenticalTo:pill], its = [subviews indexOfObjectIdenticalTo:branch];
        if (high >= 20 && (mine == NSNotFound || mine > its)) [bar insertSubview:pill belowSubview:branch];
        if (!CGRectEqualToRect(pill.frame, frame)) {
            if (fresh) pill.frame = frame;
            else [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0
                                     options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                                  animations:^{ pill.frame = frame; [pill layoutIfNeeded]; } completion:nil];
        }
    }
    // Its edge, if it floats; one from side to side has none.
    UIView *capsule = bar.superview;
    LEMPillView *edge = objc_getAssociatedObject(bar, kBarEdge);
    if (!LEMSeasonPlain() && capsule && capsule.bounds.size.height >= 30 && capsule.bounds.size.height <= 90 && capsule.bounds.size.width < bar.window.bounds.size.width - 12) {
        if (!edge) {
            edge = [[LEMPillView alloc] initWithFrame:capsule.bounds];
            edge.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            edge.look = LEMPillEdge;
            objc_setAssociatedObject(bar, kBarEdge, edge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGFloat round = capsule.layer.cornerRadius;
        if (edge.radius != round) { edge.radius = round; [edge setNeedsLayout]; }
        [edge dressFor:theme];
        if (edge.superview != capsule) [capsule insertSubview:edge belowSubview:bar];
        if (!CGRectEqualToRect(edge.frame, capsule.bounds)) edge.frame = capsule.bounds;
        LEMPillView *mate = objc_getAssociatedObject(bar, kMate);
        UIView *side = mate.superview.window ? mate.superview : lemMateOf(capsule);
        if (side) {
            if (!mate) {
                mate = [[LEMPillView alloc] initWithFrame:side.bounds];
                mate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                mate.look = LEMPillEdge;
                objc_setAssociatedObject(bar, kMate, mate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [mate dressFor:theme];
            if (mate.superview != side) { mate.frame = side.bounds; [side addSubview:mate]; }
        }
    } else if (edge) [edge removeFromSuperview];
}

#pragma mark - On every tick, and after a change

void LEMSeasonButtonsTick(void) {
    static int count;
    if (!lemTheme()) {
        if (gDressed.count) LEMSeasonButtonsRepaint();
        return;
    }
    if (gButtons.count) lemDressPosts();
    if (gComposers.count) lemDressComposers();
    if (gProfile.window && count++ % 2 == 0) lemDressProfile();
}

void LEMSeasonButtonsRepaint(void) {
    for (UIView *bar in gBars.allObjects) lemUndressBar(bar);
    for (UIView *view in gDressed.allObjects) lemUndress(view);
    for (UIView *bar in gBars.allObjects) { lemDressBar(bar); [bar setNeedsLayout]; }
    if (!lemTheme()) return;
    LEMSeasonButtonsSoon();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ lemDressProfile(); });
}

%group LEMButtons

%hook UIView
- (void)setAccessibilityIdentifier:(NSString *)name {
    %orig;
    if (![name isKindOfClass:NSString.class] || !NSThread.isMainThread) return;
    BOOL button = [name hasPrefix:@"cell-ufi-"] && [name hasSuffix:@"-button"];
    BOOL composer = [name isEqualToString:@"feed-inline-composer-button"];
    if (composer || objc_getAssociatedObject(self, kComposer)) {
        objc_setAssociatedObject(self, kComposer, composer ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (composer) { [gComposers addObject:self]; LEMSeasonButtonsSoon(); return; }
        [gComposers removeObject:self];
        if (lemPillOf(self)) lemUndress(self);
    }
    NSString *before = objc_getAssociatedObject(self, kButton);
    if (!button && !before) return;
    objc_setAssociatedObject(self, kButton, button ? name : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (button) { [gButtons addObject:self]; LEMSeasonButtonsSoon(); }
    else { [gButtons removeObject:self]; if (lemPillOf(self)) lemUndress(self); }
}
%end

%hook UIViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    const char *name = class_getName(object_getClass(self));
    if (!strstr(name, "ProfileViewController") && !strstr(name, "TimelineViewController") && !strstr(name, "NotificationsViewController") && !strstr(name, "FriendRequests")) return;
    if (!self.isViewLoaded || self.view.bounds.size.height < self.view.window.bounds.size.height * 0.6) return;
    gProfile = self.view;
    if (!lemTheme()) return;
    for (NSNumber *wait in @[ @0.35, @1.1 ])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ lemDressProfile(); });
}
%end

%end // LEMButtons

%group LEMButtonsTap
%hook CKComponentActionControlForwarder
- (void)handleControlEventFromSender:(id)sender withEvent:(UIEvent *)event {
    %orig;
    lemTapped(sender);
}
%end
%end // LEMButtonsTap

%group LEMButtonsBar
%hook FBFloatingTabBar
- (void)layoutSubviews {
    %orig;
    lemDressBar((UIView *)self);
}
- (void)setSelectedItem:(id)item {
    %orig;
    lemDressBar((UIView *)self);
}
%end
%end // LEMButtonsBar

void FBPInitSeasonButtons(void) {
    FBP_ONCE(gStarted) {
        gButtons = [NSHashTable weakObjectsHashTable];
        gComposers = [NSHashTable weakObjectsHashTable];
        gDressed = [NSHashTable weakObjectsHashTable];
        gBars = [NSHashTable weakObjectsHashTable];
        %init(LEMButtons);
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) {
            // After whoever reads the theme again on the same news.
            dispatch_async(dispatch_get_main_queue(), ^{
                static NSString *last;
                NSString *theme = lemTheme() ?: @"";
                if ([theme isEqualToString:last]) return;
                last = theme;
                LEMSeasonButtonsRepaint();
            });
        }];
    }
    if (objc_getClass("CKComponentActionControlForwarder")) { FBP_ONCE(gTap) { %init(LEMButtonsTap); } }
    if (objc_getClass("FBFloatingTabBar")) { FBP_ONCE(gBar) { %init(LEMButtonsBar); } }
}

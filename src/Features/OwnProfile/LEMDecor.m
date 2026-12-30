// See LEMDecor.h.
//
// Nothing of Facebook's is moved or changed. One see-through view is laid over the
// picture, beside it in the tree so that it scrolls along and stays under what already
// stands over the picture (the note, the camera button). The title sits on the lower edge
// of the picture rather than on a line of its own: a line would push the page down, which
// Facebook undoes at every layout.
//
// Facebook uses its views again for other pages. So the view is let go the moment the
// name it was laid out for is gone, and twice a second that is looked at again.

#import "LEMDecor.h"
#import "LEMOwnProfile.h"
#import "LEMSeason.h"
#import "LEMShimmer.h"

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <math.h>

static const NSInteger kDecorTag = 0x4C454D4F; // skipped when the page is read

@interface LEMDecorView : UIView {
@public
    __weak UIView *photo, *nameView;
    NSString *name;
    UIImageView *frameView;
    UIView *plate;
    UILabel *title;
    NSString *style, *look;
    CGFloat radius;
}
@end
@implementation LEMDecorView
@end

static LEMDecorView *gDecor;
static NSTimer *gWatch;

static NSString *lemTitle(void) {
    NSString *title = [[FBPPrefs.shared stringForKey:FBPKeyLemTitle]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return title ?: @"";
}

BOOL LEMDecorWanted(void) { return ![LEMFrameStyle() isEqualToString:@"none"] || lemTitle().length > 0; }

static void lemRemoveDecor(void) {
    [gWatch invalidate];
    gWatch = nil;
    [gDecor removeFromSuperview];
    gDecor = nil;
}

#pragma mark - Is it still that page?

static BOOL lemShown(UIView *view) {
    if (!view.window) return NO;
    for (UIView *at = view; at; at = at.superview) if (at.hidden) return NO;
    return YES;
}

static BOOL lemStillThere(void) {
    LEMDecorView *decor = gDecor;
    UIView *photo = decor->photo, *nameView = decor->nameView;
    if (!photo || !nameView || photo.window != nameView.window || !lemShown(photo) || !lemShown(nameView)) return NO;
    NSString *drawn = LEMFoAText(nameView).string;
    if (!drawn && [nameView isKindOfClass:UILabel.class]) drawn = ((UILabel *)nameView).text;
    return drawn && [drawn rangeOfString:decor->name].location != NSNotFound;
}

#pragma mark - The picture

/// The round picture above the name, and how far its white edge reaches.
static UIView *lemFindPhoto(LEMProfileHeader *header, CGFloat *radius) {
    UIView *nameView = header.nameView;
    UIWindow *window = nameView.window;
    if (!window) return nil;
    CGRect name = [nameView convertRect:nameView.bounds toView:nil];
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
    for (NSUInteger at = 0; at < queue.count && at < 3000; at++) {
        UIView *view = queue[at];
        if (view.hidden || view.alpha < 0.05 || view.tag == kDecorTag) continue;
        [queue addObjectsFromArray:view.subviews];
        CGSize size = view.bounds.size;
        if (size.width < 90 || size.width > 230 || fabs(size.width - size.height) > 2) continue;
        CGRect frame = [view convertRect:view.bounds toView:nil];
        CGFloat gap = CGRectGetMinY(name) - CGRectGetMaxY(frame);
        if (gap < -14 || gap > 60) continue;
        if (CGRectGetMinX(frame) < -2 || CGRectGetMaxX(frame) > CGRectGetWidth(window.bounds) + 2) continue;
        [found addObject:view];
    }
    UIView *photo = nil;
    for (UIView *view in found)
        if (!photo || view.bounds.size.width < photo.bounds.size.width) photo = view;
    if (!photo) return nil;
    CGFloat across = photo.bounds.size.width;
    CGRect inner = [photo convertRect:photo.bounds toView:nil];
    for (UIView *view in found) {
        CGRect outer = [view convertRect:view.bounds toView:nil];
        if (fabs(CGRectGetMidX(outer) - CGRectGetMidX(inner)) > 2 || fabs(CGRectGetMidY(outer) - CGRectGetMidY(inner)) > 2) continue;
        if (outer.size.width <= inner.size.width + 20) across = MAX(across, outer.size.width);
    }
    *radius = across / 2;
    return photo;
}

/// Where the view can stand: beside the picture, but outside every box that would cut it.
static UIView *lemHostFor(UIView *photo, CGFloat reach, UIView **branch) {
    UIView *host = photo.superview, *child = photo;
    for (UIView *at = photo.superview; at && ![at isKindOfClass:UIWindow.class]; at = at.superview) {
        if ([at isKindOfClass:UIScrollView.class]) break; // that one cuts all of the page alike
        if (!at.clipsToBounds && !at.layer.mask) continue;
        CGPoint middle = [at convertPoint:CGPointMake(CGRectGetMidX(photo.bounds), CGRectGetMidY(photo.bounds)) fromView:photo];
        CGRect wanted = CGRectMake(middle.x - reach, middle.y - reach, 2 * reach, 2 * reach);
        if (CGRectContainsRect(at.bounds, wanted) || !at.superview) continue;
        host = at.superview;
        child = at;
    }
    *branch = child;
    return host;
}

#pragma mark - Drawing it

static void lemPlace(LEMDecorView *decor, UIView *photo) {
    CGPoint middle = [decor.superview convertPoint:CGPointMake(CGRectGetMidX(photo.bounds), CGRectGetMidY(photo.bounds))
                                          fromView:photo];
    if (fabs(decor.center.x - middle.x) > 0.3 || fabs(decor.center.y - middle.y) > 0.3) decor.center = middle;
}

/// What the plate and the words on it depend on, besides the words.
static NSString *lemLook(void) {
    NSString *plate = LEMPlateStyle();
    if ([plate isEqualToString:@"season"]) plate = LEMSeasonNow();
    return [NSString stringWithFormat:@"%@%@|%@|%@", plate, FBPEnabled(FBPKeyLemTitleShimmer) ? @" *" : @"",
                                      [FBPPrefs.shared stringForKey:FBPKeyLemTitleFont], LEMModeNow([FBPPrefs.shared stringForKey:FBPKeyLemTitleColor])];
}

static UIColor *lemInk(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

/// The colours of the words on a plate, in the order they flow.
static NSArray<UIColor *> *lemPlateInk(NSString *plate, BOOL *deep) {
    static const struct { const char *name; uint32_t ink[4]; BOOL deep; } all[] = {
        { "hoangkim", { 0xFFE28A, 0xFFF2B8, 0xFFD45C, 0xE0A02A }, NO },  { "cucquang", { 0x8FF5DA, 0x58B8FF, 0xA98BFF, 0xFF8AD8 }, NO },
        { "xuan", { 0xC2185B, 0xA31F7C, 0xE0457B, 0xD81B60 }, YES },     { "ha", { 0xFFFFFF, 0xFFF3A8, 0xD8FFFB, 0xFFFFFF }, NO },
        { "thu", { 0xFFF0C2, 0xFFD36B, 0xFFFFFF, 0xFFC04D }, NO },       { "dong", { 0x1C4FA8, 0x3F7DE0, 0x6A4FD0, 0x2A66C8 }, YES },
        { "tetdo", { 0xFFE28A, 0xFFFFFF, 0xFFC83D, 0xFFF3C0 }, NO },     { "tetxanh", { 0xFFE48A, 0xFFFFFF, 0xFFC4DC, 0xCFE4FF }, NO },
        { "tetdao", { 0xFFFFFF, 0xFFE3B0, 0xFFD3E2, 0xFFFFFF }, NO },    { "neon", { 0x8AF2FF, 0xFFB0FA, 0xB9AEFF, 0xFF8AF7 }, NO },
        { "sen", { 0xFFFFFF, 0xFFE0EC, 0xFFC4DC, 0xFFFFFF }, NO },       { "cauvong", { 0xFF8A98, 0xFFE36B, 0x7DF0AE, 0x8FCBFF }, NO },
        { "oaihuong", { 0xFFFFFF, 0xF3E6FF, 0xFFD9EE, 0xFFFFFF }, NO },  { "thienha", { 0xFFFFFF, 0xCFDCFF, 0xFFB8EA, 0xDAD0FF }, NO },
        { "keobong", { 0xFFFFFF, 0xFFE6F4, 0xE0EEFF, 0xFFFFFF }, NO },   { "hoanghon", { 0xFFFFFF, 0xFFE6A8, 0xFFD0C0, 0xFFFFFF }, NO },
        { "phale", { 0xFFFFFF, 0xF0D4FF, 0xBFE4FF, 0xFFD6F2 }, NO },     { "thienthan", { 0x8A5A12, 0xC98A1E, 0xA8701A, 0xE0A73A }, YES },
    };
    for (size_t at = 0; at < sizeof(all) / sizeof(all[0]); at++) {
        if (![plate isEqualToString:@(all[at].name)]) continue;
        *deep = all[at].deep;
        return @[ lemInk(all[at].ink[0]), lemInk(all[at].ink[1]), lemInk(all[at].ink[2]), lemInk(all[at].ink[3]) ];
    }
    return @[ UIColor.whiteColor ];
}

/// nil: the colours of the plate.
static NSString *lemTitleColor(void) {
    NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLemTitleColor];
    return mode && ![mode isEqualToString:@"custom"] && [LEMColorModes() containsObject:mode] ? LEMModeNow(mode) : nil;
}

static UIFont *lemTitleFont(CGFloat size, UIFontWeight weight) {
    return LEMFontNamed([FBPPrefs.shared stringForKey:FBPKeyLemTitleFont], size, weight) ?: [UIFont systemFontOfSize:size weight:weight];
}

static void lemShimmerTitle(UILabel *title, UIView *on, NSArray<UIColor *> *colors, BOOL deep, NSString *key) {
    if (!FBPEnabled(FBPKeyLemTitleShimmer)) return;
    UIImage *shape = LEMWordsShape(title, title.bounds.size);
    if (!shape) return;
    LEMShimmerView *shimmer = [[LEMShimmerView alloc] initWithFrame:title.frame];
    [shimmer showShape:shape colors:colors darkWords:deep key:key];
    [on addSubview:shimmer];
}

/// One of the drawn plates. Its picture is 208 x 72 with the plate, 136 x 28, around 104, 38;
/// between the two ends of 74, which keep their shape, it is drawn out to the words.
static BOOL lemDressPlate(LEMDecorView *decor, NSString *style, NSString *words, CGPoint middle, CGFloat radius) {
    const CGFloat k = 0.86;
    UIImage *art = LEMSeasonArt([@"plate-" stringByAppendingString:style]);
    if (!art.CGImage) return NO;
    BOOL deep = NO;
    NSArray<UIColor *> *ink = lemPlateInk(style, &deep);
    if (lemTitleColor()) ink = LEMFlowColors(lemTitleColor(), nil);
    UILabel *title = [UILabel new];
    title.text = words;
    title.font = lemTitleFont(13.5 * k, UIFontWeightHeavy);
    title.textAlignment = NSTextAlignmentCenter;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.6;
    title.textColor = ink.firstObject;
    if (!deep) { title.shadowColor = [UIColor colorWithWhite:0 alpha:0.55]; title.shadowOffset = CGSizeMake(0, 1); }
    CGFloat wide = ceil([title sizeThatFits:CGSizeMake(CGFLOAT_MAX, 28)].width) + 2;
    CGFloat body = MIN(MAX(wide + 44 * k, 92 * k), MAX(radius * 2.15, 120));
    // Every edge on a whole pixel: between them the ends and the middle left fine lines, and
    // the system's own stretching drew the right end too far out (1.1.17).
    CGFloat dots = MAX(UIScreen.mainScreen.scale, 1);
    CGFloat (^even)(CGFloat) = ^CGFloat(CGFloat value) { return round(value * dots) / dots; };
    body = even(body);
    CGFloat end = even(74 * k);
    CGSize whole = CGSizeMake(even(body + 72 * k), even(72 * k));
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, 0, whole.width, whole.height)];
    // Handed over as a plain picture: a view with a stretching one is taken for a grey card
    // of Facebook's and hidden (FBPApplyCardImage), as in 1.1.16.
    UIGraphicsImageRendererFormat *how = [UIGraphicsImageRendererFormat preferredFormat];
    how.opaque = NO;
    how.scale = dots;
    UIImage *drawn = [[[UIGraphicsImageRenderer alloc] initWithSize:whole format:how] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        size_t across = CGImageGetWidth(art.CGImage), down = CGImageGetHeight(art.CGImage);
        size_t side = (size_t)round(across * 74.0 / 208);
        const CGRect from[3] = { CGRectMake(0, 0, side, down), CGRectMake(side, 0, across - 2 * side, down), CGRectMake(across - side, 0, side, down) };
        const CGRect to[3] = { CGRectMake(0, 0, end, whole.height), CGRectMake(end, 0, whole.width - 2 * end, whole.height),
                               CGRectMake(whole.width - end, 0, end, whole.height) };
        for (int part = 0; part < 3; part++) {
            CGImageRef piece = CGImageCreateWithImageInRect(art.CGImage, from[part]);
            if (!piece) continue;
            [[UIImage imageWithCGImage:piece] drawInRect:to[part] blendMode:kCGBlendModeCopy alpha:1];
            CGImageRelease(piece);
        }
    }];
    UIImageView *board = [[UIImageView alloc] initWithImage:drawn];
    board.frame = plate.bounds;
    [plate addSubview:board];
    UIImage *top = [@[ @"hoangkim", @"thienthan" ] containsObject:style] ? LEMSeasonArt([@"top-" stringByAppendingString:style]) : nil;
    if (top) { // a crown, or a ring of light
        UIImageView *over = [[UIImageView alloc] initWithImage:top];
        BOOL crown = [style isEqualToString:@"hoangkim"];
        over.frame = CGRectMake(whole.width / 2 - 14 * k, (38 - 14 - (crown ? 5 : 6) - 14) * k, 28 * k, 24 * k);
        [plate addSubview:over];
    }
    title.frame = CGRectMake((whole.width - (body - 40 * k)) / 2, (38 - 14 + 0.6) * k, body - 40 * k, 28 * k);
    [plate addSubview:title];
    lemShimmerTitle(title, plate, ink, deep, [NSString stringWithFormat:@"%@|%@", words, style]);
    // Its middle a little above the lower edge of the picture; icicles need a little room.
    CGFloat lift = [style isEqualToString:@"dong"] ? 14 : 10;
    plate.layer.anchorPoint = CGPointMake(0.5, 38.0 / 72);
    plate.center = CGPointMake(middle.x, middle.y + radius - lift);
    [decor addSubview:plate];
    decor->plate = plate;
    decor->title = title;
    return YES;
}

/// The title of a plain theme: a small quiet label in its one colour.
static void lemDressLabel(LEMDecorView *decor, NSString *theme, NSString *words, CGPoint middle, CGFloat radius) {
    UIColor *accent = LEMPlainColor(theme, LEMPlainAccent), *ground = LEMPlainColor(theme, LEMPlainCard);
    CGFloat r = 0, g = 0, b = 0, x = 0, y = 0, z = 0;
    [ground getRed:&r green:&g blue:&b alpha:NULL];
    [accent getRed:&x green:&y blue:&z alpha:NULL];
    UILabel *title = [UILabel new];
    title.text = words;
    title.font = lemTitleFont(12.5, UIFontWeightSemibold);
    title.textAlignment = NSTextAlignmentCenter;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.7;
    title.textColor = lemTitleColor() ? LEMFlowColorAt(lemTitleColor(), nil, 0.2) : accent;
    CGFloat height = 24, wide = MIN(ceil([title sizeThatFits:CGSizeMake(CGFLOAT_MAX, height)].width) + 24, radius * 1.9);
    // Of a class of LEM's, or it would be taken for one of Facebook's greys and painted over.
    UIView *plate = [[LEMDecorView alloc] initWithFrame:CGRectMake(0, 0, wide, height)];
    // Solid, for half of it lies over the picture.
    plate.layer.backgroundColor = [UIColor colorWithRed:r + (x - r) * 0.09 green:g + (y - g) * 0.09 blue:b + (z - b) * 0.09 alpha:1].CGColor;
    plate.layer.cornerRadius = [LEMPlainThemes(2) containsObject:theme] ? 8 : height / 2;
    plate.layer.borderWidth = 1;
    plate.layer.borderColor = [accent colorWithAlphaComponent:0.38].CGColor;
    title.frame = CGRectMake(8, 0, wide - 16, height);
    [plate addSubview:title];
    lemShimmerTitle(title, plate, LEMFlowColors(lemTitleColor() ?: [@"theme." stringByAppendingString:theme], nil), LEMThemeIsLight(theme), words);
    plate.center = CGPointMake(middle.x, middle.y + radius - 5);
    [decor addSubview:plate];
    decor->plate = plate;
    decor->title = title;
}

static void lemDress(LEMDecorView *decor) {
    CGFloat radius = decor->radius;
    CGPoint middle = CGPointMake(CGRectGetMidX(decor.bounds), CGRectGetMidY(decor.bounds));
    UIImage *art = LEMFrameImage(decor->style, radius);
    if (art) {
        UIImageView *frame = [[UIImageView alloc] initWithImage:art];
        frame.center = middle;
        [decor addSubview:frame];
        decor->frameView = frame;
        if ([decor->style isEqualToString:@"rainbow"] && !UIAccessibilityIsReduceMotionEnabled()) {
            CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            turn.toValue = @(2 * M_PI);
            turn.duration = 9;
            turn.repeatCount = HUGE_VALF;
            turn.removedOnCompletion = NO;
            [frame.layer addAnimation:turn forKey:@"lem.turn"];
        }
    }
    NSString *words = lemTitle();
    if (!words.length) return;
    NSString *board = LEMPlateStyle();
    if ([board isEqualToString:@"season"]) board = LEMSeasonNow();
    if (LEMThemeIsPlain(board)) { lemDressLabel(decor, board, words, middle, radius); return; }
    if (![board isEqualToString:@"plain"] && lemDressPlate(decor, board, words, middle, radius)) return;
    BOOL tet = [decor->style isEqualToString:@"tet"];
    UILabel *title = [UILabel new];
    title.text = words;
    title.font = lemTitleFont(13, UIFontWeightBold);
    title.textAlignment = NSTextAlignmentCenter;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.7;
    title.textColor = tet ? [UIColor colorWithRed:0.16 green:0.10 blue:0.02 alpha:1] : UIColor.systemBackgroundColor;
    title.backgroundColor = tet ? [UIColor colorWithRed:1 green:0.84 blue:0.16 alpha:1] : UIColor.labelColor;
    CGFloat height = 22, wide = MIN(ceil([title sizeThatFits:CGSizeMake(CGFLOAT_MAX, height)].width) + 22, radius * 1.9);
    title.layer.cornerRadius = height / 2;
    title.clipsToBounds = YES;
    // A thin edge in the colour of the page parts it from the picture. Facebook's dark page
    // is a dark grey, not the black of the system.
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, 0, wide + 4, height + 4)];
    plate.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        if (traits.userInterfaceStyle != UIUserInterfaceStyleDark) return UIColor.whiteColor;
        if (LEMSeasonTheme()) return LEMSeasonBarColor();
        if (FBPEnabled(FBPKeyOLED)) return UIColor.blackColor;
        return [UIColor colorWithRed:0x25 / 255.0 green:0x27 / 255.0 blue:0x28 / 255.0 alpha:1];
    }];
    plate.layer.cornerRadius = height / 2 + 2;
    title.frame = CGRectMake(2, 2, wide, height);
    [plate addSubview:title];
    if (lemTitleColor()) title.textColor = LEMFlowColorAt(lemTitleColor(), nil, 0.4);
    lemShimmerTitle(title, plate, tet && !lemTitleColor() ? @[ lemInk(0x8A1F1F), lemInk(0xC23A12), lemInk(0x7A3B00) ] : LEMFlowColors(lemTitleColor() ?: @"aurora", nil), tet && !lemTitleColor(), words);
    plate.center = CGPointMake(middle.x, middle.y + radius - 8);
    [decor addSubview:plate];
    decor->plate = plate;
    decor->title = title;
}

UIView *LEMDecorPreview(CGFloat radius) {
    NSString *style = LEMFrameShown();
    CGFloat reach = ceil(radius * MAX(LEMFrameReach(style), 1.6));
    LEMDecorView *decor = [[LEMDecorView alloc] initWithFrame:CGRectMake(0, 0, 2 * reach, 2 * reach)];
    decor.userInteractionEnabled = NO;
    decor.accessibilityElementsHidden = YES;
    decor->style = style;
    decor->radius = radius;
    lemDress(decor);
    return decor;
}

static BOOL lemLookNow(void) {
    if (gDecor && (!LEMDecorWanted() || !lemStillThere())) lemRemoveDecor();
    if (!LEMDecorWanted()) return YES;
    LEMProfileHeader *header = LEMFindOwnProfileHeader();
    if (!header) return NO;
    CGFloat radius = 0;
    UIView *photo = lemFindPhoto(header, &radius);
    if (!photo) {
        static BOOL told;
        if (!told) { told = YES; FBPTraceLine(@"profile frame · no round picture above the name"); }
        return NO;
    }
    NSString *style = LEMFrameShown(), *look = lemLook();
    if (gDecor && gDecor->photo == photo && gDecor->nameView == header.nameView && fabs(gDecor->radius - radius) < 0.5 &&
        [gDecor->style isEqualToString:style] && [gDecor->look isEqualToString:look] && [gDecor->title.text ?: @"" isEqualToString:lemTitle()]) {
        lemPlace(gDecor, photo);
        return YES;
    }
    lemRemoveDecor();
    CGFloat reach = ceil(radius * LEMFrameReach(style));
    UIView *branch = nil, *host = lemHostFor(photo, reach, &branch);
    if (!host) return NO;
    LEMDecorView *decor = [[LEMDecorView alloc] initWithFrame:CGRectMake(0, 0, 2 * reach, 2 * reach)];
    decor.tag = kDecorTag;
    decor.userInteractionEnabled = NO;
    decor.accessibilityElementsHidden = YES;
    decor->photo = photo;
    decor->nameView = header.nameView;
    decor->name = header.name;
    decor->style = style;
    decor->look = look;
    decor->radius = radius;
    lemDress(decor);
    [host insertSubview:decor aboveSubview:branch];
    lemPlace(decor, photo);
    gDecor = decor;
    gWatch = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        if (!gDecor || !gDecor->photo || !gDecor->nameView || !LEMDecorWanted()) { lemRemoveDecor(); return; }
        // Scrolled off or under another page: it leaves and comes back with its own.
        if (!gDecor.window) return;
        if (!lemStillThere()) { lemRemoveDecor(); return; }
        lemPlace(gDecor, gDecor->photo);
    }];
    gWatch.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:gWatch forMode:NSRunLoopCommonModes]; // while scrolling too
    FBPTraceLine(@"profile frame · %@ · title %@ · radius %.0f · on %@", style, lemTitle().length ? @"yes" : @"no",
                 radius, NSStringFromClass(host.class));
    return YES;
}

#pragma mark - When to look

void LEMDecorLook(void) {
    if (!NSThread.isMainThread) return;
    static NSUInteger asked;
    static BOOL pending, done;
    // Another name on this page: let go before it is seen.
    if (gDecor) dispatch_async(dispatch_get_main_queue(), ^{ if (gDecor && !lemStillThere()) lemRemoveDecor(); });
    asked++;
    if (pending) return;
    pending = YES;
    done = NO;
    NSUInteger mine = asked;
    static const double delays[] = { 0.05, 0.4, 1.2, 2.6 };
    for (int at = 0; at < 4; at++) {
        BOOL first = at == 0, last = at == 3;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[at] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (last) pending = NO;
            // Again only if it was not all there yet, or was drawn anew since.
            if (!first && done && asked == mine) return;
            done = lemLookNow();
        });
    }
}

__attribute__((constructor)) static void lemListen(void) {
    @autoreleasepool {
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { LEMDecorLook(); }];
    }
}

// The word "facebook" at the head of the home page: other words, another colour, or both,
// on this phone only.
//
// It is an image, so it is changed as one. A new image goes into the same view, drawn from
// its left edge and free to be wider than the old one; nothing is laid out anew. Facebook
// sets its own image again now and then, so the view is looked at after each layout.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "LEMShimmer.h"
#import "LEMSeason.h"

#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

extern BOOL FBPIsWordmarkView(UIView *candidate); // FBPChromeHooks.xm

static const void *kTheirs = &kTheirs; // Facebook's image
static const void *kOurs = &kOurs;     // the one put in its place
static const void *kMode = &kMode;     // how Facebook placed its own
static const void *kMadeFor = &kMadeFor;

static NSHashTable<UIView *> *gBars;
static NSHashTable<UIImageView *> *gLogos;

static NSString *lemLogoText(void) {
    return [[FBPPrefs.shared stringForKey:FBPKeyLemLogoText]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

static NSString *lemLogoMode(void) {
    NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLemLogoColor];
    return mode && [LEMColorModes() containsObject:mode] ? LEMModeNow(mode) : @"default";
}

static BOOL lemLogoShimmers(void) { return FBPEnabled(FBPKeyLemLogoShimmer); }

static BOOL lemLogoWanted(void) { return lemLogoText().length || ![lemLogoMode() isEqualToString:@"default"] || lemLogoShimmers(); }

static UIColor *lemHexColor(NSString *hex, UIColor *fallback) {
    hex = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    unsigned int value = 0;
    if (hex.length != 6 || ![[NSScanner scannerWithString:hex] scanHexInt:&value]) return fallback;
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0 blue:(value & 255) / 255.0 alpha:1];
}

/// The colour at one point along the word, 0 to 1.
static UIColor *lemLogoColor(NSString *mode, CGFloat at, BOOL dark) {
    if ([mode isEqualToString:@"tet"])
        return [UIColor colorWithRed:(222 + 26 * at) / 255 green:(38 + 92 * at) / 255 blue:(44 - 28 * at) / 255 alpha:1];
    if ([mode isEqualToString:@"sea"])
        return [UIColor colorWithRed:(36 + 192 * at) / 255 green:(122 - 62 * at) / 255 blue:(250 - 74 * at) / 255 alpha:1];
    if ([mode hasPrefix:@"theme"] || [@[ @"gold", @"fire", @"ice", @"candy", @"neon" ] containsObject:mode]) return LEMFlowColorAt(mode, nil, at);
    if ([mode isEqualToString:@"aurora"])
        return [UIColor colorWithHue:0.45 + 0.44 * at saturation:dark ? 0.62 : 0.78 brightness:dark ? 1 : 0.86 alpha:1];
    if ([mode isEqualToString:@"rainbow"])
        return [UIColor colorWithHue:0.86 * at saturation:dark ? 0.72 : 0.85 brightness:dark ? 1 : 0.88 alpha:1];
    if ([mode isEqualToString:@"custom"])
        return lemHexColor([FBPPrefs.shared stringForKey:FBPKeyLemLogoCustomColor], UIColor.systemPinkColor);
    return dark ? UIColor.whiteColor : [UIColor colorWithRed:8 / 255.0 green:102 / 255.0 blue:1 alpha:1];
}

/// Facebook's own word in another colour.
static UIImage *lemTintedLogo(UIImage *logo, NSString *mode, BOOL dark) {
    CGRect box = { CGPointZero, logo.size };
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:logo.size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        [logo drawInRect:box];
        CGContextRef context = drawing.CGContext;
        CGContextSetBlendMode(context, kCGBlendModeSourceIn);
        // One fill with a gradient: strips would each wipe out what is beside them.
        NSMutableArray *colors = [NSMutableArray array];
        for (int stop = 0; stop <= 12; stop++) [colors addObject:(id)lemLogoColor(mode, stop / 12.0, dark).CGColor];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(box.size.width, 0),
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
    }];
}

static UIFont *lemLogoFont(CGFloat size) {
    return LEMFontNamed([FBPPrefs.shared stringForKey:FBPKeyLemLogoFont], size, UIFontWeightBold) ?: [UIFont systemFontOfSize:size weight:UIFontWeightBold];
}

static UIImage *lemWrittenLogo(NSString *text, NSString *mode, BOOL dark, CGFloat height, CGFloat widest) {
    NSMutableAttributedString *word = [[NSMutableAttributedString alloc] initWithString:text];
    NSUInteger length = MAX(text.length, (NSUInteger)1);
    // Letter by letter, so that an emoji keeps its own colours.
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *letter, NSRange range, NSRange around, BOOL *stop) {
        [word addAttribute:NSForegroundColorAttributeName value:lemLogoColor(mode, (range.location + 0.5) / length, dark) range:range];
    }];
    CGFloat size = height * 1.25;
    CGSize drawn = CGSizeZero;
    for (int attempt = 0; attempt < 3; attempt++) {
        [word addAttributes:@{ NSFontAttributeName : lemLogoFont(size), NSKernAttributeName : @(-size * 0.02) }
                      range:NSMakeRange(0, text.length)];
        drawn = [word size];
        if (drawn.width <= widest) break;
        size = MAX(size * widest / drawn.width * 0.99, 11);
    }
    // The tall letters stand in the middle, as they do in the logo; tails and marks have
    // room above and below.
    CGFloat canvas = ceil(height * 2.2);
    UIFont *font = lemLogoFont(size);
    CGFloat baseline = canvas / 2 + font.capHeight / 2;
    CGSize whole = CGSizeMake(ceil(MIN(drawn.width, widest)) + 2, canvas);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:whole];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        [word drawAtPoint:CGPointMake(0, baseline - font.ascender)];
    }];
}

/// Emoji keep their own colours: they are cut out of what the flowing colours cover.
static BOOL lemIsEmoji(NSString *letter) {
    if (!letter.length) return NO;
    unichar first = [letter characterAtIndex:0];
    if (CFStringIsSurrogateHighCharacter(first)) return first != 0xD835; // that one begins fancy letters
    return (first >= 0x2190 && first <= 0x2BFF) || [letter rangeOfString:@"\uFE0F"].location != NSNotFound;
}

static UIImage *lemShapeOf(UIImage *drawn, NSString *text) {
    __block BOOL any = NO;
    NSMutableArray<NSValue *> *holes = [NSMutableArray array];
    if (text.length) {
        // The letters stand as wide, one after another, as they do in the picture.
        UIFont *font = lemLogoFont(20);
        NSDictionary *look = @{ NSFontAttributeName : font, NSKernAttributeName : @(-0.4) };
        CGFloat whole = MAX([text sizeWithAttributes:look].width, 1), scale = (drawn.size.width - 2) / whole;
        [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                              usingBlock:^(NSString *letter, NSRange range, NSRange around, BOOL *stop) {
            if (!lemIsEmoji(letter)) return;
            any = YES;
            CGFloat from = [[text substringToIndex:range.location] sizeWithAttributes:look].width;
            CGFloat to = [[text substringToIndex:NSMaxRange(range)] sizeWithAttributes:look].width;
            [holes addObject:[NSValue valueWithCGRect:CGRectMake(from * scale, 0, (to - from) * scale, drawn.size.height)]];
        }];
    }
    if (!any) return drawn;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:drawn.size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [drawn drawAtPoint:CGPointZero];
        for (NSValue *hole in holes) CGContextClearRect(context.CGContext, hole.CGRectValue);
    }];
}

static LEMShimmerView *lemShimmerIn(UIImageView *logo) {
    for (UIView *sub in logo.subviews) if ([sub isKindOfClass:LEMShimmerView.class]) return (LEMShimmerView *)sub;
    return nil;
}

/// The flowing colours, right on top of the picture of the words.
static void lemShimmer(UIImageView *logo, UIImage *drawn, NSString *text, NSString *mode, BOOL dark, NSString *key) {
    LEMShimmerView *shimmer = lemShimmerIn(logo);
    if (!lemLogoShimmers() || !drawn) { [shimmer removeFromSuperview]; return; }
    CGSize box = logo.bounds.size, size = drawn.size;
    CGRect frame = CGRectMake(0, (box.height - size.height) / 2, size.width, size.height);
    if (!text.length) {
        // Facebook's own word, where the image view puts it.
        if (logo.contentMode == UIViewContentModeScaleAspectFit || logo.contentMode == UIViewContentModeScaleAspectFill) {
            CGFloat across = box.width / size.width, down = box.height / size.height;
            CGFloat scale = logo.contentMode == UIViewContentModeScaleAspectFit ? MIN(across, down) : MAX(across, down);
            size = CGSizeMake(size.width * scale, size.height * scale);
        } else if (logo.contentMode == UIViewContentModeScaleToFill) size = box;
        CGFloat left = logo.contentMode == UIViewContentModeLeft ? 0 : (box.width - size.width) / 2;
        frame = CGRectMake(left, (box.height - size.height) / 2, size.width, size.height);
    }
    if (!shimmer) { shimmer = [[LEMShimmerView alloc] initWithFrame:frame]; [logo addSubview:shimmer]; }
    if (!CGRectEqualToRect(shimmer.frame, frame)) shimmer.frame = frame;
    shimmer.stars = YES;
    if (text.length) shimmer.wordsPart = CGRectMake(0, 0.26, 1, 0.48); // it has room above and below
    if (logo.clipsToBounds) logo.clipsToBounds = NO; // stars stand a little outside the letters
    if (![shimmer.accessibilityIdentifier isEqualToString:key]) {
        UIColor *own = lemHexColor([FBPPrefs.shared stringForKey:FBPKeyLemLogoCustomColor], UIColor.systemPinkColor);
        [shimmer showShape:lemShapeOf(drawn, text) colors:LEMFlowColors(mode, own) darkWords:NO key:key];
        shimmer.accessibilityIdentifier = key;
    }
}

static void lemPaint(UIImageView *logo) {
    UIImage *ours = objc_getAssociatedObject(logo, kOurs), *theirs = objc_getAssociatedObject(logo, kTheirs);
    if (logo.image && logo.image != ours) {
        theirs = logo.image;
        objc_setAssociatedObject(logo, kTheirs, theirs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!lemLogoWanted()) {
        if (!ours) return;
        [lemShimmerIn(logo) removeFromSuperview];
        if (logo.image == ours) logo.image = theirs;
        logo.contentMode = (UIViewContentMode)[objc_getAssociatedObject(logo, kMode) integerValue];
        objc_setAssociatedObject(logo, kOurs, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(logo, kMadeFor, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return;
    }
    CGFloat height = CGRectGetHeight(logo.bounds);
    if (!theirs || height < 10 || height > 60 || !logo.window) return;
    BOOL dark = logo.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    NSString *text = lemLogoText(), *mode = lemLogoMode();
    // What stands to its right are two or three buttons.
    CGFloat from = [logo convertPoint:CGPointZero toView:nil].x;
    CGFloat widest = MAX(CGRectGetWidth(logo.window.bounds) - MAX(from, 0) - 142, 80);
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@|%@|%d|%.0f|%.0f|%p", [FBPPrefs.shared stringForKey:FBPKeyLemLogoFont], text, mode, [FBPPrefs.shared stringForKey:FBPKeyLemLogoCustomColor],
                     dark, height, text.length ? round(widest / 8) : 0, text.length ? NULL : theirs];
    if (!ours || ![key isEqualToString:objc_getAssociatedObject(logo, kMadeFor)]) {
        UIImage *made = text.length ? lemWrittenLogo(text, mode, dark, height, widest) : lemTintedLogo(theirs, mode, dark);
        made = [made imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        if (!made) return;
        if (!ours) objc_setAssociatedObject(logo, kMode, @(logo.contentMode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ours = made;
        objc_setAssociatedObject(logo, kOurs, ours, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(logo, kMadeFor, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
        FBPTraceFire("wordmark.painted");
    }
    if (logo.image != ours) logo.image = ours;
    UIViewContentMode placed = text.length ? UIViewContentModeLeft : (UIViewContentMode)[objc_getAssociatedObject(logo, kMode) integerValue];
    if (logo.contentMode != placed) logo.contentMode = placed;
    lemShimmer(logo, ours, text, mode, dark, key);
    if (!text.length) return;
    // Its own box and the ones made to its size must let it be wider.
    CGFloat needs = ours.size.width;
    int level = 0;
    for (UIView *box = logo; box && level < 5 && CGRectGetWidth(box.bounds) < needs + 1; box = box.superview, level++)
        if (box.clipsToBounds) box.clipsToBounds = NO;
}

static void lemFindLogos(UIView *view, UIView *skipped, int depth, int *left) {
    if (depth > 40 || --*left < 0 || view == skipped || view.hidden || [view isKindOfClass:UICollectionView.class]) return;
    if (depth && FBPIsWordmarkView(view)) {
        UIImageView *logo = [view isKindOfClass:UIImageView.class] ? (UIImageView *)view : nil;
        if (!logo) for (UIView *child in view.subviews) if ([child isKindOfClass:UIImageView.class]) { logo = (UIImageView *)child; break; }
        if (logo) { [gLogos addObject:logo]; return; }
    }
    for (UIView *child in view.subviews) lemFindLogos(child, skipped, depth + 1, left);
}

static void lemPaintAll(void) {
    if (!gLogos) gLogos = [NSHashTable weakObjectsHashTable];
    if (lemLogoWanted()) {
        Class movable = objc_getClass("FBMovableNavigationBarView");
        for (UIView *bar in gBars.allObjects) {
            if (!bar.window) continue;
            UIView *page = movable && [bar isKindOfClass:movable] && [bar respondsToSelector:@selector(contentView)]
                ? ((id (*)(id, SEL))objc_msgSend)(bar, @selector(contentView)) : nil;
            int left = 500;
            lemFindLogos(bar, page, 0, &left);
        }
        // Since iOS 26 the logo may stand in the window apart from any bar.
        static CFAbsoluteTime searched;
        BOOL shown = NO;
        for (UIImageView *logo in gLogos.allObjects) shown = shown || logo.window != nil;
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (!shown && now - searched > 1) {
            searched = now;
            for (UIView *bar in gBars.allObjects) {
                if (!bar.window) continue;
                int left = 1500;
                lemFindLogos(bar.window, nil, 0, &left);
                break;
            }
        }
    }
    for (UIImageView *logo in gLogos.allObjects) lemPaint(logo);
}

static void lemHeadChanged(UIView *bar) {
    static BOOL pending;
    if (!NSThread.isMainThread) return;
    if (bar) {
        if (!gBars) gBars = [NSHashTable weakObjectsHashTable];
        [gBars addObject:bar];
    }
    if (pending || (!lemLogoWanted() && !gLogos.count)) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ lemPaintAll(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pending = NO;
        lemPaintAll();
    });
}

%group LEMWordmarkBar

%hook FBNavigationBar

- (void)layoutSubviews {
    %orig;
    lemHeadChanged((UIView *)self);
}

%end

%end // LEMWordmarkBar

%group LEMWordmarkMovable

%hook FBMovableNavigationBarView

- (void)layoutSubviews {
    %orig;
    lemHeadChanged((UIView *)self);
}

%end

%end // LEMWordmarkMovable

void FBPInitWordmark(void) {
    if (FBPClassIsKind(objc_getClass("FBNavigationBar"), "UIView")) {
        FBP_ONCE(gBar) {
            %init(LEMWordmarkBar);
            [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil
                                                             queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(NSNotification *note) { lemHeadChanged(nil); }];
        }
    }
    if (FBPClassIsKind(objc_getClass("FBMovableNavigationBarView"), "UIView")) {
        FBP_ONCE(gMovable) { %init(LEMWordmarkMovable); }
    }
}

// One colour, or colours that change along the line, for all of Facebook's own words.
//
// Facebook draws text in three ways, and each hands its words over in one place: posts,
// comments and buttons go through FBRichTextLayer, the profile and newer pages through a
// FoATextKitContext, the rest through UILabel. Only plain words are coloured, the light
// ones on a dark page or the dark ones on a light page: links, warnings and one's own name
// keep their colours, and so does pure white, which stands on buttons, photos and films.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "LEMShimmer.h"
#import "LEMSeason.h"

#import <CoreText/CoreText.h>
#import <objc/runtime.h>

@interface FoATextKitContext : NSObject
@end
@interface FoATextKitView : UIView
@end
@interface FBRichTextLayer : CALayer
- (void)setAttributedString:(NSAttributedString *)string;
@end

static NSString *gMode;  // nil: off
static UIColor *gOwn;
static UIColor *gAccent; // with a plain theme on: for Facebook's blue words. nil: they stay blue
static BOOL gPainting;
static NSAttributedStringKey const kOriginal = @"LEMTextOriginal"; // UIColor: Facebook's
static const void *kLabelOriginal = &kLabelOriginal;

static BOOL lemReadPrefs(void) {
    NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLemTextColor];
    if (![LEMColorModes() containsObject:mode ?: @""]) mode = nil;
    mode = LEMModeNow(mode);
    unsigned int rgb = 0x8FDCFF;
    NSString *hex = [[FBPPrefs.shared stringForKey:FBPKeyLemTextCustomColor] stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (hex.length == 6) [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
    UIColor *own = [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
    BOOL other = !(mode == gMode || [mode isEqualToString:gMode]) || ([mode isEqualToString:@"custom"] && ![own isEqual:gOwn]);
    UIColor *accent = LEMPlainColor(LEMSeasonTheme(), LEMPlainAccent);
    other = other || !(accent == gAccent || [accent isEqual:gAccent]);
    gMode = mode;
    gOwn = own;
    gAccent = accent;
    return other;
}

static UITraitCollection *lemTraits(UITraitCollection *of) {
    if (of && of.userInterfaceStyle != UIUserInterfaceStyleUnspecified) return of;
    return UITraitCollection.currentTraitCollection;
}

/// How much of the new colour a plain word gets; 0: not a plain word.
static CGFloat lemPlain(UIColor *color, UITraitCollection *traits) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    UIColor *shown = [color resolvedColorWithTraitCollection:traits] ?: color;
    if (![shown getRed:&r green:&g blue:&b alpha:&a]) {
        if (![shown getWhite:&r alpha:&a]) return 0; // a pattern
        g = b = r;
    }
    if (a < 0.05 || MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) > 0.09) return 0;
    CGFloat light = 0.299 * r + 0.587 * g + 0.114 * b;
    if (traits.userInterfaceStyle == UIUserInterfaceStyleDark) return light < 0.42 || light > 0.985 ? 0 : a * (light > 0.8 ? 1 : 0.7);
    return light > 0.6 ? 0 : a * (light < 0.28 ? 1 : 0.7);
}

static BOOL lemOn(void) { return gMode || gAccent; }

/// A link, or another word Facebook writes in its blue.
static BOOL lemIsBlue(UIColor *color, UITraitCollection *traits) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    UIColor *shown = [color resolvedColorWithTraitCollection:traits] ?: color;
    return gAccent && [shown getRed:&r green:&g blue:&b alpha:&a] && a > 0.5 && b > 0.62 && b - r > 0.45 && b - g > 0.18 && g > 0.25;
}

/// Pale colours are lost on a white page.
static UIColor *lemInk(CGFloat at, CGFloat part, UITraitCollection *traits) {
    UIColor *color = [gMode isEqualToString:@"custom"] ? gOwn : LEMFlowColorAt(gMode, gOwn, at);
    if (traits.userInterfaceStyle != UIUserInterfaceStyleDark) {
        CGFloat h = 0, s = 0, v = 0;
        if ([color getHue:&h saturation:&s brightness:&v alpha:NULL]) color = [UIColor colorWithHue:h saturation:MIN(s * 1.5 + 0.1, 1) brightness:v * 0.68 alpha:1];
    }
    return [color colorWithAlphaComponent:part];
}

static void lemPut(NSMutableAttributedString *words, UIColor *color, NSRange range) {
    [words addAttribute:NSForegroundColorAttributeName value:color range:range];
    [words addAttribute:(NSString *)kCTForegroundColorAttributeName value:(__bridge id)color.CGColor range:range];
}

/// Changes the words in place. NO: nothing had to be changed.
static BOOL lemPaintWords(NSMutableAttributedString *words, UITraitCollection *traits) {
    NSUInteger length = words.length;
    if (!length) return NO;
    NSMutableArray<NSArray *> *runs = [NSMutableArray array];
    [words enumerateAttributesInRange:NSMakeRange(0, length) options:0 usingBlock:^(NSDictionary *look, NSRange range, BOOL *stop) {
        if (look[@"FBPNameColor"]) return; // one's own name has colours of its own
        UIColor *color = look[kOriginal];
        BOOL ours = color != nil;
        if (!color) color = look[NSForegroundColorAttributeName];
        if (!color) {
            id cg = look[(NSString *)kCTForegroundColorAttributeName];
            if (cg && CFGetTypeID((__bridge CFTypeRef)cg) == CGColorGetTypeID()) color = [UIColor colorWithCGColor:(__bridge CGColorRef)cg];
        }
        if (![color isKindOfClass:UIColor.class]) return;
        if (lemIsBlue(color, traits)) { [runs addObject:@[ [NSValue valueWithRange:range], color, @(2) ]]; return; }
        if (!gMode) { if (ours) [runs addObject:@[ [NSValue valueWithRange:range], color, @(-1) ]]; return; }
        CGFloat part = lemPlain(color, traits);
        if (part > 0) [runs addObject:@[ [NSValue valueWithRange:range], color, @(part) ]];
        else if (ours) [runs addObject:@[ [NSValue valueWithRange:range], color, @(-1) ]]; // a link, and the plain theme went
    }];
    if (!runs.count) return NO;
    BOOL one = [gMode isEqualToString:@"custom"];
    // The colours go once over a short line, and to and fro over a long text. Few steps:
    // every one is a run of its own for whoever lays the text out.
    NSUInteger step = MAX((NSUInteger)2, length / 28);
    for (NSArray *run in runs) {
        NSRange range = [run[0] rangeValue];
        CGFloat part = [run[2] doubleValue];
        if (part < 0) { lemPut(words, run[1], range); [words removeAttribute:kOriginal range:range]; continue; }
        [words addAttribute:kOriginal value:run[1] range:range];
        if (part > 1.5) { lemPut(words, gAccent, range); continue; }
        if (one) { lemPut(words, lemInk(0, part, traits), range); continue; }
        for (NSUInteger at = range.location; at < NSMaxRange(range);) {
            NSRange piece = [words.string rangeOfComposedCharacterSequencesForRange:NSMakeRange(at, MIN(step, NSMaxRange(range) - at))];
            piece = NSIntersectionRange(piece, range);
            if (!piece.length) break;
            CGFloat place = length <= 70 ? (at + piece.length / 2.0) / length : fabs(fmod(at / 60.0, 2) - 1);
            lemPut(words, lemInk(place, part, traits), piece);
            at = NSMaxRange(piece);
        }
    }
    return YES;
}

static NSAttributedString *lemPainted(NSAttributedString *words, UITraitCollection *traits) {
    if (!lemOn() || !words.length || ![words isKindOfClass:NSAttributedString.class]) return words;
    NSMutableAttributedString *copy = [words mutableCopy];
    return lemPaintWords(copy, traits) ? copy : words;
}

#pragma mark - Labels

/// LEM's own pages, alerts and what LEM lays over Facebook keep their looks.
static BOOL lemIsOurs(UIView *view) {
    if (view.tag == 0xFB01 || view.tag == 0xFB02 || view.tag == 0x4C454D4F) return YES;
    int up = 0;
    for (UIResponder *at = view; at && up < 60; at = at.nextResponder, up++) {
        const char *name = class_getName(object_getClass(at));
        if (!strncmp(name, "LEM", 3) || (!strncmp(name, "FBP", 3) && name[3] >= 'A' && name[3] <= 'Z') || !strncmp(name, "UIAlert", 7) || !strncmp(name, "_UIAlert", 8)) return YES;
        if ([at isKindOfClass:UIViewController.class]) break; // the page it is on is enough
    }
    return NO;
}

static void lemPaintLabel(UILabel *label) {
    UIColor *before = objc_getAssociatedObject(label, kLabelOriginal);
    if ((!lemOn() && !before) || gPainting || !label.window || lemIsOurs(label)) return;
    UIColor *now = before ?: label.textColor;
    if (!now) return;
    UITraitCollection *traits = lemTraits(label.traitCollection);
    gPainting = YES;
    NSAttributedString *words = label.attributedText;
    NSRange first = NSMakeRange(0, 0);
    if (words.length) [words attribute:NSForegroundColorAttributeName atIndex:0 longestEffectiveRange:&first inRange:NSMakeRange(0, words.length)];
    if (words.length && first.length < words.length) {
        NSMutableAttributedString *copy = [words mutableCopy];
        if (lemPaintWords(copy, traits)) label.attributedText = copy;
    } else {
        BOOL blue = lemIsBlue(now, traits);
        CGFloat part = gMode ? lemPlain(now, traits) : 0;
        if (blue) {
            objc_setAssociatedObject(label, kLabelOriginal, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            label.textColor = gAccent;
        } else if (part > 0) {
            objc_setAssociatedObject(label, kLabelOriginal, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            label.textColor = lemInk(0.36, part, traits);
        } else if (before) {
            objc_setAssociatedObject(label, kLabelOriginal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            label.textColor = before;
        }
    }
    gPainting = NO;
}

%group LEMTextLabels

%hook UILabel

- (void)setTextColor:(UIColor *)color {
    if (gPainting || (!lemOn() && !objc_getAssociatedObject(self, kLabelOriginal))) { %orig; return; }
    objc_setAssociatedObject(self, kLabelOriginal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (color && gAccent && self.window && lemIsBlue(color, lemTraits(self.traitCollection)) && !lemIsOurs(self)) {
        objc_setAssociatedObject(self, kLabelOriginal, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        %orig(gAccent);
        return;
    }
    CGFloat part = gMode && color && self.window && !lemIsOurs(self) ? lemPlain(color, lemTraits(self.traitCollection)) : 0;
    if (part <= 0) { %orig; return; }
    objc_setAssociatedObject(self, kLabelOriginal, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(lemInk(0.36, part, lemTraits(self.traitCollection)));
}

- (void)setAttributedText:(NSAttributedString *)words {
    %orig;
    if (gPainting || !lemOn() || !self.window) return;
    objc_setAssociatedObject(self, kLabelOriginal, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    lemPaintLabel(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && (lemOn() || objc_getAssociatedObject(self, kLabelOriginal))) lemPaintLabel(self);
}

%end

%end // LEMTextLabels

#pragma mark - Facebook's own text

%group LEMTextRich

%hook FBRichTextLayer
- (void)setAttributedString:(NSAttributedString *)words {
    if (!lemOn()) { %orig; return; }
    NSAttributedString *shown = words;
    id owner = [(CALayer *)self delegate];
    @try { shown = lemPainted(words, lemTraits([owner isKindOfClass:UIView.class] ? ((UIView *)owner).traitCollection : nil)); } @catch (__unused NSException *e) {}
    %orig(shown);
}
%end

%end // LEMTextRich

static NSTextStorage *lemStorage(id context) {
    static Ivar ivar;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ ivar = class_getInstanceVariable(objc_getClass("FoATextKitContext"), "_textStorage"); });
    if (!ivar || ![context isKindOfClass:objc_getClass("FoATextKitContext")]) return nil;
    id storage = object_getIvar(context, ivar);
    return [storage isKindOfClass:NSTextStorage.class] ? storage : nil;
}

static BOOL lemPaintContext(id context, UITraitCollection *traits) {
    NSTextStorage *storage = lemStorage(context);
    if (!storage.length) return NO;
    BOOL changed = NO;
    [storage beginEditing];
    @try { changed = lemPaintWords(storage, traits); } @catch (__unused NSException *e) {}
    [storage endEditing];
    return changed;
}

%group LEMTextFoA

%hook FoATextKitView
- (void)setFoAContext:(FoATextKitContext *)context {
    if (lemOn() && context) lemPaintContext(context, lemTraits(((UIView *)self).traitCollection));
    %orig;
}
%end

%end // LEMTextFoA

/// What is on the screen already, after the setting was changed.
static void lemRepaint(UIView *view, int depth) {
    if (depth > 200) return;
    if ([view isKindOfClass:UILabel.class]) lemPaintLabel((UILabel *)view);
    Class rich = objc_getClass("FBRichTextLayer"), foa = objc_getClass("FoATextKitView");
    if (rich && [view.layer isKindOfClass:rich] && [view respondsToSelector:@selector(attributedString)]) {
        id words = [view performSelector:@selector(attributedString)];
        if ([words isKindOfClass:NSAttributedString.class]) [(FBRichTextLayer *)view.layer setAttributedString:words];
    } else if (foa && [view isKindOfClass:foa]) {
        Ivar ivar = class_getInstanceVariable(foa, "_ctx");
        if (ivar && lemPaintContext(object_getIvar(view, ivar), lemTraits(view.traitCollection))) { [view setNeedsDisplay]; [view.layer setNeedsDisplay]; }
    }
    for (UIView *sub in [view.subviews copy]) lemRepaint(sub, depth + 1);
}

void FBPInitTextColor(void) {
    FBP_ONCE(gTextLabels) {
        lemReadPrefs();
        %init(LEMTextLabels);
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) {
            // After whoever reads the theme on the same news.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!lemReadPrefs()) return;
                for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                    if (![scene isKindOfClass:UIWindowScene.class]) continue;
                    for (UIWindow *window in ((UIWindowScene *)scene).windows) lemRepaint(window, 0);
                }
            });
        }];
    }
    // Facebook's frameworks come one after another, so this is asked again with each.
    Class rich = objc_getClass("FBRichTextLayer"), foa = objc_getClass("FoATextKitView");
    if (rich && class_getInstanceMethod(rich, @selector(setAttributedString:))) { FBP_ONCE(gTextRich) { %init(LEMTextRich); } }
    if (foa && objc_getClass("FoATextKitContext") && class_getInstanceMethod(foa, @selector(setFoAContext:))) { FBP_ONCE(gTextFoA) { %init(LEMTextFoA); } }
}

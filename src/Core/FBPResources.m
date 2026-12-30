// Resource-bundle location and the image, tint, and font helper implementations.

#import "FBPResources.h"
#import "LEMSeason.h"
#import "FBPPrefs.h"

#import <dlfcn.h>

#if __has_include(<rootless.h>)
#import <rootless.h>
#endif

static NSString *const kBundleName = @"FacebookPlus.bundle";

/// The bundle ships beside the dylib in every packaging layout, so asking the
/// loader where this code came from finds it whatever the jailbreak root is
/// called. A roothide root is named afresh on each jailbreak, so no path baked
/// in at build time can name it.
static NSString *FBPBundleBesideCode(void) {
    Dl_info info;
    if (!dladdr((const void *)&FBPBundleBesideCode, &info) || !info.dli_fname) return nil;
    NSString *image = @(info.dli_fname);
    if (image.length == 0) return nil;
    // <root>/Library/MobileSubstrate/DynamicLibraries/ or <root>/usr/lib/TweakInject/,
    // whichever name the loader went by: the bundle is looked for from there upwards.
    NSString *folder = image.stringByDeletingLastPathComponent;
    for (int level = 0; level < 6 && folder.length > 1; level++) {
        NSString *path = [[folder stringByAppendingPathComponent:@"Library/Application Support"]
                             stringByAppendingPathComponent:kBundleName];
        if ([NSFileManager.defaultManager fileExistsAtPath:path]) return path;
        folder = folder.stringByDeletingLastPathComponent;
    }
    return nil;
}

@implementation NSBundle (FBPlus)

+ (NSBundle *)fbp_resourceBundle {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];

        NSString *beside = FBPBundleBesideCode();
        if (beside) [candidates addObject:beside];

#if __has_include(<rootless.h>)
        // Rootless / roothide: the real path is prefixed at build time.
        [candidates addObject:ROOT_PATH_NS(@"/Library/Application Support/FacebookPlus.bundle")];
#endif
        [candidates addObject:@"/var/jb/Library/Application Support/FacebookPlus.bundle"];
        [candidates addObject:@"/Library/Application Support/FacebookPlus.bundle"];

        for (NSString *path in candidates) {
            if ([NSFileManager.defaultManager fileExistsAtPath:path]) {
                bundle = [NSBundle bundleWithPath:path];
                if (bundle) break;
            }
        }

        if (!bundle) {
            // Embedded-in-IPA layout: the bundle sits next to the executable.
            NSString *embedded = [NSBundle.mainBundle.bundlePath
                stringByAppendingPathComponent:kBundleName];
            bundle = [NSBundle bundleWithPath:embedded];
        }

        if (!bundle) {
            FBPLog(@"resource bundle not found — falling back to main bundle");
            bundle = NSBundle.mainBundle;
        }
    });
    return bundle;
}

@end

#include "FBPEmbeddedAssets.inc"

/// Icon PNGs embedded in the dylib (see tools/gen-embedded-resources.py).
/// Sideload injection extracts only the dylib, so the resource bundle can
/// be missing or stale; bundle images still win when present.
static UIImage *FBPEmbeddedImage(NSString *name) {
    static NSMutableDictionary<NSString *, UIImage *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });
    @synchronized(cache) {
        UIImage *image = cache[name];
        if (image) return image;
        NSString *base64 = FBPEmbeddedImageBase64()[name];
        if (!base64) return nil;
        NSData *data = [[NSData alloc] initWithBase64EncodedString:base64 options:0];
        image = [UIImage imageWithData:data scale:3.0];
        if (image) cache[name] = image;
        return image;
    }
}

NSDictionary<NSString *, NSData *> *FBPEmbeddedFontFiles(void) {
    static NSDictionary<NSString *, NSData *> *fonts;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableDictionary<NSString *, NSData *> *decoded = [NSMutableDictionary dictionary];
        [FBPEmbeddedFontBase64() enumerateKeysAndObjectsUsingBlock:
            ^(NSString *name, NSString *base64, BOOL *stop) {
                NSData *data = [[NSData alloc] initWithBase64EncodedString:base64 options:0];
                data = [data decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:NULL];
                if (data) decoded[name] = data;
            }];
        fonts = [decoded copy];
    });
    return fonts;
}

@implementation UIImage (FBPlus)

+ (UIImage *)fbp_originalImageNamed:(NSString *)name {
    UIImage *image = [UIImage imageNamed:name
                                inBundle:NSBundle.fbp_resourceBundle
           compatibleWithTraitCollection:nil];
    if (!image) image = FBPEmbeddedImage(name);
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

+ (UIImage *)fbp_imageNamed:(NSString *)name {
    UIImage *image = [UIImage imageNamed:name
                                inBundle:NSBundle.fbp_resourceBundle
           compatibleWithTraitCollection:nil];
    if (!image) image = FBPEmbeddedImage(name);
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

+ (UIImage *)fbp_symbolNamed:(NSString *)name size:(CGFloat)size {
    return [self fbp_symbolNamed:name size:size weight:UIImageSymbolWeightRegular];
}

+ (UIImage *)fbp_symbolNamed:(NSString *)name
                        size:(CGFloat)size
                      weight:(UIImageSymbolWeight)weight {
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:config];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@end

// The menu wears the theme that is on; without one it is pale blue on black, as ever.

UIColor *FBPTintColor(void) {
    static UIColor *tint;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tint = [UIColor colorWithRed:0.710 green:0.855 blue:0.988 alpha:1.0]; // #B5DAFC
    });
    NSString *theme = LEMSeasonTheme();
    if (LEMThemeIsPlain(theme) && !LEMThemeIsLight(theme)) return LEMSeasonTint(theme);
    return theme ? LEMThemeGlow(theme).firstObject : tint;
}

static UIColor *lemPageShade(CGFloat part, CGFloat light) {
    CGFloat r = 0, g = 0, b = 0;
    [LEMSeasonBarColor() getRed:&r green:&g blue:&b alpha:NULL];
    // Coloured enough not to be taken for one of Facebook's greys, which would be painted
    // over (kFBPBgMaxChroma in FBPOLEDHooks.xm).
    CGFloat most = MAX(r, MAX(g, b)) * part, least = MIN(r, MIN(g, b)) * part, more = MAX(0.062 / MAX(most - least, 0.001), 1);
    CGFloat (^shade)(CGFloat) = ^CGFloat(CGFloat value) { return MAX(most - (most - value * part) * more, 0) + light; };
    return [UIColor colorWithRed:shade(r) green:shade(g) blue:shade(b) alpha:1];
}

/// A plain theme has its own two; a light one is worn in its deep shade.
static UIColor *lemPlainPanel(BOOL card) {
    NSString *theme = LEMSeasonTheme();
    if (!LEMThemeIsPlain(theme)) return nil;
    if (!LEMThemeIsLight(theme)) return LEMPlainColor(theme, card ? LEMPlainCard : LEMPlainPage);
    CGFloat r = 0, g = 0, b = 0, part = card ? 1 : 0.62;
    [LEMSeasonBarColor() getRed:&r green:&g blue:&b alpha:NULL];
    return [UIColor colorWithRed:r * part green:g * part blue:b * part alpha:1];
}

UIColor *FBPPanelColor(void) { if (LEMSeasonPlain()) return lemPlainPanel(NO); return LEMSeasonTheme() ? lemPageShade(0.42, 0) : UIColor.blackColor; }

UIColor *FBPCardColor(void) {
    static UIColor *card;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        card = [UIColor colorWithRed:28.0/255.0 green:28.0/255.0 blue:30.0/255.0 alpha:1.0]; // #1C1C1E
    });
    if (LEMSeasonPlain()) return lemPlainPanel(YES);
    return LEMSeasonTheme() ? lemPageShade(0.55, 0.075) : card;
}

UIColor *FBPIconColor(void) { return UIColor.whiteColor; }

#pragma mark - Localization

// Loads <lang>.lproj/Localizable.strings from the resource bundle for the
// language picked inside the tweak (not the system language) and caches the two
// dictionaries currently in play: the chosen language and Base (the fallback).

static NSDictionary<NSString *, NSString *> *FBPStringsForLanguage(NSString *language) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });

    if (language.length == 0) language = @"Base";

    @synchronized(cache) {
        NSDictionary *strings = cache[language];
        if (strings) return strings;

        NSString *path = [NSBundle.fbp_resourceBundle pathForResource:@"Localizable"
                                                               ofType:@"strings"
                                                          inDirectory:nil
                                                      forLocalization:language];
        strings = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
        if (!strings) strings = @{};   // negative-cache so a missing file is not re-probed
        cache[language] = strings;
        return strings;
    }
}

/// The full vi + Base string tables, embedded in code (generated by
/// tools/gen-embedded-resources.py from Localizations/*.lproj). Sideload
/// injection extracts only the dylib from the .deb, so the resource
/// bundle on device can be missing or stale — Settings then showed raw
/// keys like "cat.appearance.title" everywhere. Bundle values still win
/// when present; this only fills gaps.
#include "FBPEmbeddedStrings.inc"

static NSDictionary<NSString *, NSString *> *FBPEmbeddedStrings(BOOL vietnamese) {
    static NSDictionary *vi;
    static NSDictionary *base;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        vi = FBPEmbeddedViStrings();
        base = FBPEmbeddedBaseStrings();
    });
    return vietnamese ? vi : base;
}

NSString *FBPUILanguage(void) {
    NSString *chosen = [FBPPrefs.shared stringForKey:FBPKeyLanguage];
    if (chosen) return chosen; // "" is English, picked by hand
    return [NSLocale.preferredLanguages.firstObject hasPrefix:@"vi"] ? @"vi" : @"";
}

NSString *FBPLocalizedString(NSString *key) {
    if (key.length == 0) return key;
    NSString *language = FBPUILanguage();

    NSString *value = FBPStringsForLanguage(language)[key];
    if (value) return value;

    value = FBPStringsForLanguage(@"Base")[key];
    if (value) return value;
    value = FBPEmbeddedStrings([language hasPrefix:@"vi"])[key];
    return value ?: (FBPEmbeddedStrings(NO)[key] ?: key);
}

UIFont *FBPFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    if (@available(iOS 13.0, *)) {
        UIFontDescriptor *rounded = [base.fontDescriptor
            fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
        if (rounded) return [UIFont fontWithDescriptor:rounded size:size];
    }
    return base;
}

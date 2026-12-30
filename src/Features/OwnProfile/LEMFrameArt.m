// The frames, drawn here from scratch: no picture of anyone else's is used.

#import "LEMDecor.h"
#import "FBPlus.h"
#import "FBPPrefs.h"
#import "LEMSeason.h"

NSArray<NSString *> *LEMFrameStyles(void) { return @[ @"none", @"season", @"tetdo", @"tetxanh", @"tetdao", @"sen", @"cauvong", @"oaihuong", @"thienha", @"keobong", @"hoanghon", @"cucquang", @"neon", @"hoangkim", @"xuan", @"ha", @"thu", @"dong", @"tet", @"rainbow", @"glass", @"firework" ]; }

NSString *LEMFrameStyle(void) {
    NSString *style = [FBPPrefs.shared stringForKey:FBPKeyLemFrame];
    return style && [LEMFrameStyles() containsObject:style] ? style : @"none";
}

NSString *LEMFrameShown(void) {
    NSString *style = LEMFrameStyle();
    return [style isEqualToString:@"season"] ? LEMSeasonNow() : style;
}

CGFloat LEMFrameReach(NSString *style) {
    if (LEMThemeIsPlain(style)) return [@[ @"nhungden", @"bachkim", @"ngoc" ] containsObject:style] ? 1.63 : [style isEqualToString:@"oainhat"] ? 1.55 : 1.4;
    if ([style isEqualToString:@"ha"]) return 1.6; // the palm
    if ([@[ @"tetdo", @"tetxanh", @"tetdao", @"sen", @"cauvong", @"oaihuong", @"thienha", @"keobong", @"hoanghon", @"hoangkim" ] containsObject:style]) return 1.5; // a goat, a flower, a crown
    return [LEMSeasons() containsObject:style] ? 1.34 : 1.27;
}

NSArray<NSString *> *LEMPlateStyles(void) {
    return @[ @"plain", @"season", @"tetdo", @"tetxanh", @"tetdao", @"sen", @"cauvong", @"oaihuong", @"thienha", @"keobong", @"hoanghon", @"neon", @"hoangkim", @"cucquang", @"xuan", @"ha", @"thu", @"dong", @"phale", @"thienthan" ];
}

NSString *LEMPlateStyle(void) {
    NSString *style = [FBPPrefs.shared stringForKey:FBPKeyLemPlate];
    return style && [LEMPlateStyles() containsObject:style] ? style : @"plain";
}

static UIColor *lemHex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0 alpha:1];
}

/// A blossom of five petals, 38 units across, at the origin of the context.
static void lemBlossom(CGContextRef context, UIColor *petals, UIColor *heart) {
    [petals setFill];
    for (int petal = 0; petal < 5; petal++) {
        CGContextSaveGState(context);
        CGContextRotateCTM(context, petal * 2 * M_PI / 5);
        CGContextMoveToPoint(context, 0, 0);
        CGContextAddCurveToPoint(context, -9, -6, -9, -17, 0, -19);
        CGContextAddCurveToPoint(context, 9, -17, 9, -6, 0, 0);
        CGContextFillPath(context);
        CGContextRestoreGState(context);
    }
    [heart setFill];
    CGContextFillEllipseInRect(context, CGRectMake(-4, -4, 8, 8));
    for (int dot = 0; dot < 7; dot++) {
        double angle = dot * 2 * M_PI / 7;
        CGContextFillEllipseInRect(context, CGRectMake(7.5 * sin(angle) - 1.2, -7.5 * cos(angle) - 1.2, 2.4, 2.4));
    }
}

static void lemDrawTet(CGContextRef context, CGFloat radius) {
    static const double sizes[] = { 1.15, 0.8, 1, 0.72 };
    const int count = 25;
    CGFloat unit = radius / 86;
    for (int at = 0; at < count; at++) {
        double angle = at * 2 * M_PI / count - M_PI_2;
        // Smaller at the foot, where the title and the name stand.
        double size = sizes[at % 4] * (sin(angle) > 0.6 ? 0.58 : 0.73) * unit;
        BOOL peach = at % 4 == 1 || at % 7 == 5;
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, radius * 0.985 * cos(angle), radius * 0.985 * sin(angle));
        CGContextRotateCTM(context, at * 33 * M_PI / 180);
        CGContextScaleCTM(context, size, size);
        lemBlossom(context, lemHex(peach ? 0xFFB7C0 : 0xFFD23F), lemHex(peach ? 0xB3213B : 0xC4541A));
        CGContextRestoreGState(context);
    }
}

static void lemDrawRainbow(CGContextRef context, CGFloat radius) {
    const int steps = 180;
    CGContextSetLineWidth(context, radius * 0.093);
    for (int at = 0; at < steps; at++) {
        double from = at * 2 * M_PI / steps;
        [[UIColor colorWithHue:at / (CGFloat)steps saturation:0.78 brightness:0.98 alpha:1] setStroke];
        CGContextAddArc(context, 0, 0, radius, from, from + 2 * M_PI / steps + 0.012, 0);
        CGContextStrokePath(context);
    }
}

static void lemArc(CGContextRef context, CGFloat radius, double from, double to, CGFloat width, UIColor *color) {
    [color setStroke];
    CGContextSetLineWidth(context, width);
    CGContextAddArc(context, 0, 0, radius, from, to, 0);
    CGContextStrokePath(context);
}

static void lemDrawGlass(CGContextRef context, CGFloat radius) {
    CGFloat wide = radius * 0.12;
    CGContextSetLineCap(context, kCGLineCapRound);
    lemArc(context, radius, 0, 2 * M_PI, wide, [UIColor colorWithRed:0.62 green:0.70 blue:0.82 alpha:0.38]);
    lemArc(context, radius + wide / 2, 0, 2 * M_PI, 1, [UIColor colorWithWhite:0.25 alpha:0.22]);
    lemArc(context, radius - wide / 2, 0, 2 * M_PI, 1, [UIColor colorWithWhite:1 alpha:0.75]);
    // Light from the upper left, and what is left of it on the other side.
    lemArc(context, radius + wide * 0.22, -M_PI * 0.80, -M_PI * 0.36, 2.4, [UIColor colorWithWhite:1 alpha:0.95]);
    lemArc(context, radius + wide * 0.22, M_PI * 0.16, M_PI * 0.52, 2, [UIColor colorWithWhite:1 alpha:0.75]);
}

static void lemDrawFirework(CGContextRef context, CGFloat radius) {
    const int count = 56;
    static const uint32_t colors[] = { 0xFFB81F, 0xFF6F8B, 0xF2542D };
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineWidth(context, radius * 0.034);
    for (int at = 0; at < count; at++) {
        double angle = at * 2 * M_PI / count;
        CGFloat from = radius * 1.05, to = radius * (at % 2 ? 1.20 : 1.12);
        [lemHex(colors[at % 3]) setStroke];
        CGContextMoveToPoint(context, from * cos(angle), from * sin(angle));
        CGContextAddLineToPoint(context, to * cos(angle), to * sin(angle));
        CGContextStrokePath(context);
    }
    lemArc(context, radius, 0, 2 * M_PI, radius * 0.045, lemHex(0xFFB81F));
}

UIImage *LEMFrameImage(NSString *style, CGFloat radius) {
    if (radius < 8 || radius > 300 || [style isEqualToString:@"none"]) return nil;
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 6; });
    NSString *key = [NSString stringWithFormat:@"%@ %.1f", style, radius];
    UIImage *image = [cache objectForKey:key];
    if (image) return image;
    if ([LEMSeasons() containsObject:style]) {
        // Drawn once around a picture of 58, on 200: its band goes over the edge of this one.
        UIImage *art = LEMSeasonArt([@"ring-" stringByAppendingString:style]);
        if (!art) return nil;
        CGFloat side = radius * 0.985 / 60.5 * 200;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
        image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) { [art drawInRect:CGRectMake(0, 0, side, side)]; }];
        if (image) [cache setObject:image forKey:key];
        return image;
    }
    CGFloat side = ceil(radius * 1.27) * 2;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        CGContextRef context = drawing.CGContext;
        CGContextTranslateCTM(context, side / 2, side / 2);
        if ([style isEqualToString:@"tet"]) lemDrawTet(context, radius);
        else if ([style isEqualToString:@"rainbow"]) lemDrawRainbow(context, radius);
        else if ([style isEqualToString:@"glass"]) lemDrawGlass(context, radius);
        else if ([style isEqualToString:@"firework"]) lemDrawFirework(context, radius);
    }];
    if (image) [cache setObject:image forKey:key];
    return image;
}

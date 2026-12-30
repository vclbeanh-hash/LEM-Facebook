// See LEMShimmer.h. Layers only, cut by a CALayer mask that holds a picture: the same way
// as in LEM Mess, where a label as the mask did not cut at all inside the system's glass.

#import "LEMShimmer.h"
#import "LEMSeason.h"
#import <QuartzCore/QuartzCore.h>

static UIColor *lemRGB(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

static UIColor *lemPaler(UIColor *color, CGFloat part) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return color;
    return [UIColor colorWithRed:r + (1 - r) * part green:g + (1 - g) * part blue:b + (1 - b) * part alpha:1];
}

NSArray<UIColor *> *LEMFlowColors(NSString *mode, UIColor *own) {
    if ([mode hasPrefix:@"theme"]) return LEMSeasonFlow([mode hasPrefix:@"theme."] ? [mode substringFromIndex:6] : nil);
    if ([mode isEqualToString:@"rainbow"])
        return @[ lemRGB(0xFF6B7C), lemRGB(0xFFA63D), lemRGB(0xFFE14A), lemRGB(0x4BE08A), lemRGB(0x55BEFF), lemRGB(0xB08BFF) ];
    if ([mode isEqualToString:@"tet"]) return @[ lemRGB(0xE8323A), lemRGB(0xFF8A2A), lemRGB(0xFFD23F), lemRGB(0xFF6A2A) ];
    if ([mode isEqualToString:@"sea"]) return @[ lemRGB(0x2B8CFF), lemRGB(0x7A7BFF), lemRGB(0xF050B4), lemRGB(0x9A6BFF) ];
    if ([mode isEqualToString:@"gold"]) return @[ lemRGB(0xFFF0B0), lemRGB(0xFFC83D), lemRGB(0xE8961E), lemRGB(0xFFDF7A) ];
    if ([mode isEqualToString:@"fire"]) return @[ lemRGB(0xFFE14A), lemRGB(0xFF8A1E), lemRGB(0xFF3B30), lemRGB(0xFF7A2A) ];
    if ([mode isEqualToString:@"ice"]) return @[ lemRGB(0xE6FAFF), lemRGB(0x8FDCFF), lemRGB(0x5AA8FF), lemRGB(0xB8EEFF) ];
    if ([mode isEqualToString:@"candy"]) return @[ lemRGB(0xFF8AC8), lemRGB(0xFFB9DE), lemRGB(0xC79BFF), lemRGB(0x8AD8FF) ];
    if ([mode isEqualToString:@"neon"]) return @[ lemRGB(0x28F0FF), lemRGB(0x7A5CFF), lemRGB(0xFF3DF0), lemRGB(0x3DFFA8) ];
    if ([mode isEqualToString:@"custom"] && own) return @[ own, lemPaler(own, 0.45) ];
    return @[ lemRGB(0x3FE0B4), lemRGB(0x4DAEFF), lemRGB(0xA98BFF), lemRGB(0xFF7ED2) ];
}

NSArray<NSString *> *LEMColorModes(void) {
    return @[ @"theme", @"aurora", @"rainbow", @"gold", @"fire", @"ice", @"candy", @"neon", @"tet", @"sea", @"custom" ];
}

UIColor *LEMFlowColorAt(NSString *mode, UIColor *own, CGFloat at) {
    NSArray<UIColor *> *colors = LEMFlowColors(mode, own);
    CGFloat place = MIN(MAX(at, 0), 0.9999) * (colors.count - 1), part = place - floor(place);
    CGFloat a[4] = { 0, 0, 0, 1 }, b[4] = { 0, 0, 0, 1 };
    [colors[(NSUInteger)place] getRed:&a[0] green:&a[1] blue:&a[2] alpha:&a[3]];
    [colors[MIN((NSUInteger)place + 1, colors.count - 1)] getRed:&b[0] green:&b[1] blue:&b[2] alpha:&b[3]];
    return [UIColor colorWithRed:a[0] + (b[0] - a[0]) * part green:a[1] + (b[1] - a[1]) * part blue:a[2] + (b[2] - a[2]) * part alpha:1];
}

UIImage *LEMWordsShape(UILabel *label, CGSize size) {
    if (size.width < 1 || size.height < 1 || !label.text.length) return nil;
    UILabel *twin = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
    NSMutableAttributedString *words = [label.attributedText mutableCopy];
    [words removeAttribute:@"CTForegroundColor" range:NSMakeRange(0, words.length)];
    twin.numberOfLines = label.numberOfLines;
    twin.lineBreakMode = label.lineBreakMode;
    twin.textAlignment = label.textAlignment;
    twin.adjustsFontSizeToFitWidth = label.adjustsFontSizeToFitWidth;
    twin.minimumScaleFactor = label.minimumScaleFactor;
    // Drawn once in black and once in white: what differs are letters. Emoji look the same
    // both times, so they are left out of the shape and keep their own colours.
    CGFloat scale = UIScreen.mainScreen.scale;
    size_t wide = (size_t)ceil(size.width * scale), high = (size_t)ceil(size.height * scale), row = wide * 4;
    if (!wide || !high || wide > 4000 || high > 1000) return nil;
    NSMutableData *dark = [NSMutableData dataWithLength:row * high], *pale = [NSMutableData dataWithLength:row * high];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    UIImage *shape = nil;
    for (int turn = 0; turn < 2; turn++) {
        CGContextRef context = CGBitmapContextCreate(turn ? pale.mutableBytes : dark.mutableBytes, wide, high, 8, row, space,
                                                     (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (!context) { CGColorSpaceRelease(space); return nil; }
        CGContextTranslateCTM(context, 0, high);
        CGContextScaleCTM(context, scale, -scale);
        [words addAttribute:NSForegroundColorAttributeName value:turn ? UIColor.whiteColor : UIColor.blackColor range:NSMakeRange(0, words.length)];
        twin.attributedText = words;
        twin.lineBreakMode = label.lineBreakMode;
        twin.textAlignment = label.textAlignment;
        UIGraphicsPushContext(context);
        [twin drawTextInRect:twin.bounds];
        UIGraphicsPopContext();
        if (turn) {
            const uint8_t *black = dark.bytes;
            uint8_t *white = pale.mutableBytes;
            for (size_t at = 0; at < row * high; at += 4) {
                int letter = white[at + 1] - black[at + 1];
                white[at] = white[at + 1] = white[at + 2] = 0;
                white[at + 3] = (uint8_t)MAX(letter, 0);
            }
            CGImageRef made = CGBitmapContextCreateImage(context);
            if (made) { shape = [UIImage imageWithCGImage:made scale:scale orientation:UIImageOrientationUp]; CGImageRelease(made); }
        }
        CGContextRelease(context);
    }
    CGColorSpaceRelease(space);
    return shape;
}

static const CGFloat kRun = 230;          // points until the colours begin again
static const CFTimeInterval kFlow = 4.6;  // seconds for as much

@implementation LEMShimmerView {
    CALayer *_paint, *_cut;
    CAGradientLayer *_flow, *_glint;
    NSMutableArray<CAShapeLayer *> *_lights;
    NSString *_shown;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        _paint = [CALayer layer];
        _paint.masksToBounds = YES;
        _cut = [CALayer layer];
        _paint.mask = _cut;
        _flow = [CAGradientLayer layer];
        _glint = [CAGradientLayer layer];
        _flow.startPoint = CGPointMake(0, 0.5); _flow.endPoint = CGPointMake(1, 0.5);
        _glint.startPoint = CGPointMake(0, 0.35); _glint.endPoint = CGPointMake(1, 0.65);
        [_paint addSublayer:_flow];
        [_paint addSublayer:_glint];
        [self.layer addSublayer:_paint];
        // Standing still or not is asked for again when the phone starts or stops saving.
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lemPowerChanged)
                                                   name:NSProcessInfoPowerStateDidChangeNotification object:nil];
    }
    return self;
}

- (void)lemPowerChanged { dispatch_async(dispatch_get_main_queue(), ^{ [self lemMove]; }); }

- (void)showShape:(UIImage *)shape colors:(NSArray<UIColor *> *)colors darkWords:(BOOL)darkWords key:(NSString *)key {
    CGSize size = self.bounds.size;
    NSString *what = [NSString stringWithFormat:@"%@|%.1fx%.1f|%d", key, size.width, size.height, darkWords];
    if ([what isEqualToString:_shown] || !shape.CGImage || !colors.count) return;
    _shown = what;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _paint.frame = _cut.frame = self.bounds;
    _cut.contentsScale = shape.scale;
    _cut.contents = (__bridge id)shape.CGImage;
    NSInteger times = (NSInteger)ceil(size.width / kRun) + 1;
    NSMutableArray *stops = [NSMutableArray array];
    for (NSInteger time = 0; time < times; time++) for (UIColor *color in colors) [stops addObject:(__bridge id)color.CGColor];
    [stops addObject:(__bridge id)colors.firstObject.CGColor];
    _flow.colors = stops;
    _flow.frame = CGRectMake(-kRun, 0, kRun * times, size.height);
    CGFloat band = MAX(26, size.width * 0.24);
    UIColor *light = darkWords ? lemRGB(0xFFAA6E) : UIColor.whiteColor;
    _glint.colors = @[ (__bridge id)[light colorWithAlphaComponent:0].CGColor, (__bridge id)[light colorWithAlphaComponent:0.88].CGColor,
                       (__bridge id)[light colorWithAlphaComponent:0].CGColor ];
    _glint.frame = CGRectMake(-band, 0, band, size.height);
    [self lemPlaceStars:colors];
    [CATransaction commit];
    [self lemMove];
}

- (void)lemPlaceStars:(NSArray<UIColor *> *)colors {
    for (CAShapeLayer *star in _lights) [star removeFromSuperlayer];
    _lights = nil;
    if (!self.stars) return;
    _lights = [NSMutableArray array];
    CGSize size = self.bounds.size;
    CGRect part = CGRectIsEmpty(self.wordsPart) ? CGRectMake(0, 0, 1, 1) : self.wordsPart;
    // Across and down as parts of the words, and how large. The last three rise off the top.
    static const CGFloat at[8][3] = { { 0.02, 0.10, 5.0 }, { 0.34, 0.92, 3.6 }, { 0.66, 0.06, 4.2 }, { 1.0, 0.16, 5.6 }, { 0.84, 0.94, 3.8 },
                                      { 0.20, 0.0, 4.6 }, { 0.50, 0.0, 5.4 }, { 0.80, 0.0, 4.4 } };
    for (int each = 0; each < 8; each++) {
        CGFloat r = at[each][2], k = r * 0.15;
        UIBezierPath *path = [UIBezierPath bezierPath];
        [path moveToPoint:CGPointMake(0, -r)];
        [path addQuadCurveToPoint:CGPointMake(r, 0) controlPoint:CGPointMake(k, -k)];
        [path addQuadCurveToPoint:CGPointMake(0, r) controlPoint:CGPointMake(k, k)];
        [path addQuadCurveToPoint:CGPointMake(-r, 0) controlPoint:CGPointMake(-k, k)];
        [path addQuadCurveToPoint:CGPointMake(0, -r) controlPoint:CGPointMake(-k, -k)];
        CAShapeLayer *star = [CAShapeLayer layer];
        star.path = path.CGPath;
        star.fillColor = lemPaler(colors[(NSUInteger)each % colors.count], 0.8).CGColor;
        star.shadowColor = colors[(NSUInteger)each % colors.count].CGColor;
        star.shadowPath = path.CGPath;
        star.shadowOpacity = 0.9;
        star.shadowRadius = 3;
        star.shadowOffset = CGSizeZero;
        star.position = CGPointMake((part.origin.x + at[each][0] * part.size.width) * size.width, (part.origin.y + at[each][1] * part.size.height) * size.height);
        star.opacity = 0;
        [self.layer addSublayer:star];
        [_lights addObject:star];
    }
}

- (void)lemMove {
    [_flow removeAllAnimations];
    [_glint removeAllAnimations];
    for (CAShapeLayer *star in _lights) [star removeAllAnimations];
    NSProcessInfo *phone = NSProcessInfo.processInfo;
    if (!_shown || UIAccessibilityIsReduceMotionEnabled() || phone.lowPowerModeEnabled) return;
    CABasicAnimation *flow = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    flow.fromValue = @0;
    flow.toValue = @(kRun);
    [_flow addAnimation:[self lemForever:flow every:kFlow] forKey:@"lem"];
    CGFloat way = self.bounds.size.width + _glint.bounds.size.width * 2;
    CAKeyframeAnimation *glint = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    glint.values = @[ @0, @(way), @(way) ];
    glint.keyTimes = @[ @0, @0.34, @1 ];
    [_glint addAnimation:[self lemForever:glint every:3.4] forKey:@"lem"];
    static const CFTimeInterval late[8] = { 0, 1.7, 0.9, 2.4, 1.3, 0.3, 1.9, 1.1 };
    [_lights enumerateObjectsUsingBlock:^(CAShapeLayer *star, NSUInteger index, BOOL *stop) {
        CAKeyframeAnimation *shine = [CAKeyframeAnimation animationWithKeyPath:@"opacity"], *grow = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
        CAKeyframeAnimation *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
        shine.values = @[ @0, @1, @0, @0 ];
        grow.values = @[ @0.2, @1, @0.2, @0.2 ];
        turn.values = @[ @0, @0.4, @0.8, @0.8 ];
        for (CAKeyframeAnimation *one in @[ shine, grow, turn ]) one.keyTimes = @[ @0, @0.2, @0.44, @1 ];
        NSMutableArray<CAAnimation *> *moves = [NSMutableArray arrayWithObjects:shine, grow, turn, nil];
        if (index >= 5) {
            // Off the top of the words, up and a little to the side, as over the word in LEM Mess.
            shine.values = @[ @0, @1, @0.9, @0, @0 ];
            grow.values = @[ @0.3, @1, @0.8, @0.3, @0.3 ];
            shine.keyTimes = grow.keyTimes = @[ @0, @0.16, @0.45, @0.72, @1 ];
            turn.values = @[ @0, @0.9, @1.8, @1.8 ];
            turn.keyTimes = @[ @0, @0.36, @0.72, @1 ];
            CAKeyframeAnimation *rise = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.y"], *sway = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
            rise.values = @[ @3, @-15, @-15 ];
            rise.keyTimes = @[ @0, @0.72, @1 ];
            CGFloat side = index % 2 ? 5 : -5;
            sway.values = @[ @0, @(side), @(-side * 0.6), @(-side * 0.6) ];
            sway.keyTimes = turn.keyTimes;
            [moves addObjectsFromArray:@[ rise, sway ]];
        }
        CAAnimationGroup *all = [CAAnimationGroup animation];
        for (CAAnimation *one in moves) one.duration = 2.9;
        all.animations = moves;
        [self lemForever:all every:2.9];
        all.timeOffset = fmod(CACurrentMediaTime() + late[index % 8], 2.9);
        [star addAnimation:all forKey:@"lem"];
    }];
}

- (CAAnimation *)lemForever:(CAAnimation *)animation every:(CFTimeInterval)seconds {
    animation.duration = seconds;
    animation.repeatCount = HUGE_VALF;
    animation.removedOnCompletion = NO; // goes on after the app was away
    animation.timeOffset = fmod(CACurrentMediaTime(), seconds);
    animation.preferredFrameRateRange = CAFrameRateRangeMake(20, 40, 30); // slow colours need no 120
    return animation;
}

@end

// See LEMMenu.h.

#import "LEMMenu.h"
#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "LEMDecor.h"
#import "LEMOwnProfile.h"
#import "LEMSeason.h"
#import "LEMShimmer.h"

#import <objc/runtime.h>

#pragma mark - Colours

static UIColor *lemHex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

UIColor *LEMMenuCard(void) {
    return LEMSeasonTheme() ? [UIColor colorWithWhite:1 alpha:0.085] : FBPCardColor();
}

NSArray *LEMMenuTile(NSString *icon) {
    static const uint32_t pairs[][2] = {
        { 0xFF7FB4, 0xB02A68 }, { 0xFF9A4A, 0xE0483A }, { 0xA77BFF, 0x5A35D0 }, { 0x4FB4FF, 0x2F5FE0 },
        { 0x45CC92, 0x1C7F5E }, { 0xFFC83D, 0xDD7F22 }, { 0x56D6E0, 0x1C7FA8 }, { 0xF07A8E, 0xB0304A },
    };
    NSUInteger sum = 7;
    for (NSUInteger at = 0; at < icon.length; at++) sum = sum * 31 + [icon characterAtIndex:at];
    const uint32_t *pair = pairs[sum % 8];
    return @[ (__bridge id)lemHex(pair[0]).CGColor, (__bridge id)lemHex(pair[1]).CGColor ];
}

UIView *LEMMenuGround(void) {
    UIView *ground = [UIView new];
    ground.backgroundColor = FBPPanelColor();
    NSString *theme = LEMSeasonTheme();
    UIImage *small = theme ? LEMSeasonThumb([@"bg-" stringByAppendingString:theme], 26) : nil;
    if (!small) return ground;
    // So few dots that drawing them large washes the picture out by itself: no blur to keep up.
    UIImageView *picture = [[UIImageView alloc] initWithImage:small];
    picture.contentMode = UIViewContentModeScaleAspectFill;
    picture.layer.magnificationFilter = kCAFilterTrilinear;
    picture.clipsToBounds = YES;
    picture.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [ground addSubview:picture];
    UIView *dark = [UIView new];
    dark.backgroundColor = [FBPPanelColor() colorWithAlphaComponent:0.74];
    dark.autoresizingMask = picture.autoresizingMask;
    [ground addSubview:dark];
    return ground;
}

void LEMMenuDressBar(UINavigationController *navigation) {
    UINavigationBar *bar = navigation.navigationBar;
    if (!bar) return;
    NSDictionary *words = @{ NSForegroundColorAttributeName : UIColor.whiteColor, NSFontAttributeName : FBPFont(19, UIFontWeightSemibold) };
    UINavigationBarAppearance *still = [UINavigationBarAppearance new], *over = [UINavigationBarAppearance new];
    [still configureWithTransparentBackground];
    [over configureWithOpaqueBackground];
    over.backgroundColor = [FBPPanelColor() colorWithAlphaComponent:LEMSeasonTheme() ? 0.96 : 1];
    over.shadowColor = UIColor.clearColor;
    still.titleTextAttributes = over.titleTextAttributes = words;
    bar.standardAppearance = over;
    bar.compactAppearance = over;
    bar.scrollEdgeAppearance = still;
    bar.tintColor = FBPTintColor();
}

static UIView *lemGradient(UIView *view, NSArray *colors, CGPoint from, CGPoint to, CGFloat round) {
    CAGradientLayer *layer = objc_getAssociatedObject(view, @selector(startPoint));
    if (!layer) {
        layer = [CAGradientLayer layer];
        objc_setAssociatedObject(view, @selector(startPoint), layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [view.layer insertSublayer:layer atIndex:0];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.frame = view.bounds;
    layer.colors = colors;
    layer.startPoint = from;
    layer.endPoint = to;
    layer.cornerRadius = round;
    [CATransaction commit];
    return view;
}

static NSArray *lemThemeFill(CGFloat alpha) {
    NSMutableArray *all = [NSMutableArray array];
    NSArray<UIColor *> *fill = LEMSeasonTheme() ? LEMSeasonFill(LEMSeasonTheme()) : @[ lemHex(0x4FB4FF), lemHex(0x2F5FE0) ];
    for (UIColor *color in fill) [all addObject:(__bridge id)[color colorWithAlphaComponent:alpha].CGColor];
    return all;
}

static UILabel *lemLabel(CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.font = FBPFont(size, weight);
    label.textColor = color;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    return label;
}

#pragma mark - Choosing

/// What goes with a plain theme: one colour for each word, and nothing that glitters. The
/// words keep Facebook's colour where that is the plainest. nil: no plain theme.
static NSDictionary<NSString *, id> *lemPlainLook(NSString *theme) {
    if (!LEMThemeIsPlain(theme)) return nil;
    BOOL soft = [LEMPlainThemes(1) containsObject:theme], precious = [LEMPlainThemes(2) containsObject:theme];
    CGFloat r = 0, g = 0, b = 0;
    [LEMPlainColor(theme, LEMPlainText) getRed:&r green:&g blue:&b alpha:NULL];
    NSString *ink = [NSString stringWithFormat:@"#%02X%02X%02X", (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)];
    NSString *font = soft ? @"Quicksand" : precious ? @"Noto Serif Display" : @"";
    return @{ FBPKeyLemFrame : @"season", FBPKeyLemPlate : @"season", FBPKeyLemTitleColor : @"plate", FBPKeyLemTitleShimmer : @NO, FBPKeyLemTitleFont : @"",
              FBPKeyLemNameColorMode : font.length ? @"custom" : @"default", FBPKeyLemNameCustomColor : ink, FBPKeyLemNameShimmer : @NO, FBPKeyLemNameFont : font,
              FBPKeyLemLogoColor : @"theme", FBPKeyLemLogoShimmer : @NO, FBPKeyLemLogoFont : font, FBPKeyLemTextColor : @"default" };
}

static id lemStored(NSString *key, id like) {
    FBPPrefs *prefs = FBPPrefs.shared;
    return [like isKindOfClass:NSString.class] ? (id)([prefs stringForKey:key] ?: @"") : (id)@([prefs boolForKey:key]);
}

static void lemStore(NSString *key, id value) {
    if ([value isKindOfClass:NSString.class]) [FBPPrefs.shared setString:value forKey:key];
    else if ([value isKindOfClass:NSNumber.class]) [FBPPrefs.shared setBool:[value boolValue] forKey:key];
}

/// Into a plain theme and out of it. What was worn before is kept and comes back with the
/// first theme that is none; what was changed by hand in between stays as it was made.
static void lemMovePlain(NSString *from, NSString *to) {
    FBPPrefs *prefs = FBPPrefs.shared;
    NSDictionary *old = lemPlainLook(from), *now = lemPlainLook(to);
    NSString *written = [prefs stringForKey:FBPKeyLemLookBefore];
    NSDictionary *kept = written.length ? [NSJSONSerialization JSONObjectWithData:[written dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] : nil;
    if (![kept isKindOfClass:NSDictionary.class]) kept = nil;
    if (now) {
        if (!kept) {
            NSMutableDictionary *before = [NSMutableDictionary dictionary];
            for (NSString *key in now) before[key] = lemStored(key, now[key]);
            NSData *data = [NSJSONSerialization dataWithJSONObject:before options:0 error:NULL];
            if (data) [prefs setString:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] forKey:FBPKeyLemLookBefore];
        }
        for (NSString *key in now) if (!old || !kept || [lemStored(key, now[key]) isEqual:old[key]]) lemStore(key, now[key]);
        return;
    }
    if (!old || !kept) return;
    for (NSString *key in old) if (kept[key] && [lemStored(key, old[key]) isEqual:old[key]]) lemStore(key, kept[key]);
    [prefs setString:@"" forKey:FBPKeyLemLookBefore];
}

void LEMMenuPickTheme(NSString *choice) {
    FBPPrefs *prefs = FBPPrefs.shared;
    lemMovePlain([prefs stringForKey:FBPKeyLemSeason], choice);
    [prefs setString:choice forKey:FBPKeyLemSeason];
    if (![choice isEqualToString:@"off"] && !LEMThemeIsPlain(choice)) {
        // The frame and the plate go along, unless something else than the first ones was picked.
        if ([LEMFrameStyle() isEqualToString:@"tet"]) [prefs setString:@"season" forKey:FBPKeyLemFrame];
        if ([LEMPlateStyle() isEqualToString:@"plain"]) [prefs setString:@"season" forKey:FBPKeyLemPlate];
    }
    [prefs commit];
}

void LEMMenuMatchAll(void) {
    FBPPrefs *prefs = FBPPrefs.shared;
    NSDictionary *plain = lemPlainLook([prefs stringForKey:FBPKeyLemSeason]);
    if (plain) {
        for (NSString *key in plain) lemStore(key, plain[key]);
        [prefs commit];
        [FBPToastManager.shared showMessage:FBPL(@"row.lemseasonall.done") success:YES];
        return;
    }
    [prefs setString:@"season" forKey:FBPKeyLemFrame];
    [prefs setString:@"season" forKey:FBPKeyLemPlate];
    [prefs setString:@"plate" forKey:FBPKeyLemTitleColor];
    [prefs setString:@"theme" forKey:FBPKeyLemNameColorMode];
    [prefs setString:@"theme" forKey:FBPKeyLemLogoColor];
    [prefs commit];
    [FBPToastManager.shared showMessage:FBPL(@"row.lemseasonall.done") success:YES];
}

static NSString *lemChosen(void) {
    NSString *now = [FBPPrefs.shared stringForKey:FBPKeyLemSeason];
    return [now isEqualToString:@"auto"] || [LEMSeasons() containsObject:now ?: @""] ? now : @"off";
}

#pragma mark - One theme as a picture

@interface LEMThemeTile : UIControl
@property (nonatomic, copy) NSString *theme;
@property (nonatomic) BOOL frames; // with the frame of the picture on it
- (void)show:(NSString *)theme chosen:(BOOL)chosen;
@end

@implementation LEMThemeTile {
    UIImageView *_picture, *_frame, *_tick, *_sign;
    UILabel *_name;
}

- (instancetype)initWithFrame:(CGRect)rect {
    if ((self = [super initWithFrame:rect])) {
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.clipsToBounds = YES;
        _picture.layer.cornerRadius = 18;
        _picture.layer.cornerCurve = kCACornerCurveContinuous;
        _picture.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
        _frame = [UIImageView new];
        _frame.contentMode = UIViewContentModeScaleAspectFit;
        _sign = [UIImageView new];
        _sign.contentMode = UIViewContentModeCenter;
        _sign.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
        _tick = [[UIImageView alloc] initWithImage:[UIImage fbp_symbolNamed:@"checkmark.circle.fill" size:20 weight:UIImageSymbolWeightBold]];
        _tick.tintColor = UIColor.whiteColor;
        _name = lemLabel(12, UIFontWeightSemibold, [UIColor colorWithWhite:1 alpha:0.9]);
        _name.textAlignment = NSTextAlignmentCenter;
        for (UIView *view in @[ _picture, _sign, _frame, _tick, _name ]) { view.userInteractionEnabled = NO; [self addSubview:view]; }
    }
    return self;
}

- (void)show:(NSString *)theme chosen:(BOOL)chosen {
    self.theme = theme;
    self.accessibilityLabel = _name.text = FBPL([@"row.lemseason." stringByAppendingString:theme]);
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
    _tick.hidden = !chosen;
    _picture.layer.borderWidth = chosen ? 2.5 : 1;
    _picture.layer.borderColor = (chosen ? FBPTintColor() : [UIColor colorWithWhite:1 alpha:0.16]).CGColor;
    BOOL plain = ![LEMSeasons() containsObject:theme];
    _sign.image = plain ? [UIImage fbp_symbolNamed:[theme isEqualToString:@"auto"] ? @"arrow.triangle.2.circlepath" : @"nosign" size:26] : nil;
    _picture.image = nil;
    _frame.image = nil;
    if (plain) return;
    __weak typeof(self) weakSelf = self;
    BOOL frames = self.frames && !LEMThemeIsPlain(theme); // those have it in the picture
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *picture = LEMSeasonThumb(LEMThemePicture(theme), 520);
        UIImage *frame = frames ? LEMSeasonThumb([@"ring-" stringByAppendingString:theme], 260) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            LEMThemeTile *tile = weakSelf;
            if (![tile.theme isEqualToString:theme]) return;
            tile->_picture.image = picture;
            tile->_frame.image = frame;
        });
    });
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat wide = self.bounds.size.width, high = self.bounds.size.height - 24;
    _picture.frame = _sign.frame = CGRectMake(0, 0, wide, high);
    CGFloat side = wide * 0.80;
    _frame.frame = CGRectMake((wide - side) / 2, (high - side) / 2, side, side);
    _tick.frame = CGRectMake(wide - 28, 6, 22, 22);
    _name.frame = CGRectMake(-3, high + 6, wide + 6, 16);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.6 : 1;
}

@end

#pragma mark - The first page

static const CGFloat kEdge = 20, kHero = 104, kStrip = 148, kSwitch = 60;

@implementation LEMMenuHome {
    UIView *_hero, *_shade;
    UIImageView *_picture, *_mark;
    UILabel *_title, *_version, *_themes, *_quick, *_list;
    LEMShimmerView *_shimmer;
    UIButton *_all;
    UIScrollView *_strip;
    NSMutableArray<LEMThemeTile *> *_tiles;
    NSMutableArray<UIView *> *_cards;
    NSMutableArray<UISwitch *> *_switches;
    NSString *_worn;
}

- (instancetype)initWithVersion:(NSString *)version target:(id)target makeSwitch:(UISwitch * (^)(NSString *))makeSwitch {
    if ((self = [super initWithFrame:CGRectZero])) {
        _hero = [UIView new];
        _hero.clipsToBounds = YES;
        _hero.layer.cornerRadius = 26;
        _hero.layer.cornerCurve = kCACornerCurveContinuous;
        _hero.layer.borderWidth = 1;
        [self addSubview:_hero];
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        [_hero addSubview:_picture];
        _shade = [UIView new];
        [_hero addSubview:_shade];
        _mark = [UIImageView new];
        _mark.contentMode = UIViewContentModeScaleAspectFit;
        [_hero addSubview:_mark];
        _title = lemLabel(20, UIFontWeightHeavy, UIColor.whiteColor);
        _title.text = @"LEM Mod";
        [_hero addSubview:_title];
        _shimmer = [LEMShimmerView new];
        _shimmer.stars = YES;
        [_hero addSubview:_shimmer];
        _version = lemLabel(13, UIFontWeightMedium, [UIColor colorWithWhite:1 alpha:0.85]);
        _version.text = version;
        [_hero addSubview:_version];

        _themes = lemLabel(15, UIFontWeightBold, UIColor.whiteColor);
        _themes.text = FBPL(@"menu.themes");
        _quick = lemLabel(15, UIFontWeightBold, UIColor.whiteColor);
        _quick.text = FBPL(@"menu.quick");
        _list = lemLabel(15, UIFontWeightBold, UIColor.whiteColor);
        _list.text = FBPL(@"menu.all");
        for (UILabel *label in @[ _themes, _quick, _list ]) [self addSubview:label];
        _all = [UIButton buttonWithType:UIButtonTypeSystem];
        [_all setTitle:FBPL(@"menu.seeall") forState:UIControlStateNormal];
        _all.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
        _all.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
        [_all addTarget:self action:@selector(allTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_all];

        _strip = [UIScrollView new];
        _strip.showsHorizontalScrollIndicator = NO;
        _strip.clipsToBounds = NO;
        _strip.contentInset = UIEdgeInsetsMake(0, kEdge, 0, kEdge);
        [self addSubview:_strip];
        _tiles = [NSMutableArray array];
        for (NSUInteger at = 0; at < LEMSeasons().count + 1; at++) {
            LEMThemeTile *tile = [LEMThemeTile new];
            [tile addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_strip addSubview:tile];
            [_tiles addObject:tile];
        }

        _cards = [NSMutableArray array];
        _switches = [NSMutableArray array];
        NSArray *quick = @[ @[ FBPKeyLemSeasonButtons, @"hand.thumbsup.fill", @"row.lemseasonbuttons.title" ], @[ FBPKeyLemSeasonFall, @"sparkles", @"row.lemseasonfall.title" ],
                            @[ FBPKeyNoAds, @"nosign", @"menu.noads" ], @[ FBPKeyAnonymousStories, @"eye.slash.fill", @"menu.anon" ] ];
        for (NSArray *one in quick) {
            UIView *card = [UIView new];
            UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage fbp_symbolNamed:one[1] size:18]];
            icon.tintColor = UIColor.whiteColor;
            icon.contentMode = UIViewContentModeCenter;
            icon.tag = 1;
            UILabel *name = lemLabel(13, UIFontWeightSemibold, UIColor.whiteColor);
            name.text = FBPL(one[2]);
            name.numberOfLines = 2;
            name.tag = 2;
            UISwitch *toggle = makeSwitch(one[0]);
            toggle.transform = CGAffineTransformMakeScale(0.78, 0.78);
            toggle.tag = 3;
            toggle.accessibilityLabel = name.text;
            [toggle addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
            for (UIView *view in @[ icon, name, toggle ]) [card addSubview:view];
            objc_setAssociatedObject(toggle, @selector(refresh), one[0], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [self addSubview:card];
            [_cards addObject:card];
            [_switches addObject:toggle];
        }
        [self refresh];
    }
    return self;
}

- (void)allTapped { if (self.onAllThemes) self.onAllThemes(); }

- (void)tileTapped:(LEMThemeTile *)tile {
    [[UISelectionFeedbackGenerator new] selectionChanged];
    LEMMenuPickTheme(tile.theme);
}

- (void)refresh {
    NSString *theme = LEMSeasonNow(), *chosen = lemChosen();
    _picture.image = LEMSeasonThumb([@"bg-" stringByAppendingString:theme], 1000);
    _hero.backgroundColor = LEMSeasonBarColor(); // a plain one has no picture
    _mark.image = LEMThemeIsPlain(theme) ? LEMSeasonArt([@"ring-" stringByAppendingString:theme]) : LEMSeasonArt([@"hero-" stringByAppendingString:theme]) ?: LEMSeasonArt([@"sym-" stringByAppendingString:theme]);
    _hero.layer.borderColor = [LEMSeasonEdge(theme)[1] colorWithAlphaComponent:0.65].CGColor;
    [_all setTitleColor:FBPTintColor() forState:UIControlStateNormal];
    // The one that is on first, so that it is seen at once; the order stays while one looks.
    if (!_worn) {
        NSMutableArray *order = [LEMSeasons() mutableCopy];
        if ([order containsObject:chosen]) { [order removeObject:chosen]; [order insertObject:chosen atIndex:0]; }
        [order addObject:@"off"];
        for (NSUInteger at = 0; at < _tiles.count; at++) _tiles[at].theme = order[at];
    }
    NSString *wear = [NSString stringWithFormat:@"%@ %@", chosen, theme];
    if (![wear isEqualToString:_worn]) for (LEMThemeTile *tile in _tiles) [tile show:tile.theme chosen:[tile.theme isEqualToString:chosen]];
    _worn = wear;
    for (UISwitch *toggle in _switches) {
        BOOL on = FBPEnabled(objc_getAssociatedObject(toggle, @selector(refresh)));
        if (toggle.on != on) [toggle setOn:on animated:self.window != nil];
        toggle.onTintColor = FBPTintColor();
    }
    [self setNeedsLayout];
}

- (CGFloat)heightFor:(CGFloat)width { return 6 + kHero + 20 + 20 + 10 + kStrip + 16 + 20 + 10 + kSwitch * 2 + 10 + 20 + 20 + 8; }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat wide = self.bounds.size.width, inner = wide - 2 * kEdge, y = 6;
    if (inner < 100) return;
    _hero.frame = CGRectMake(kEdge, y, inner, kHero);
    // A band of the picture where there is something to see.
    CGFloat tall = _picture.image ? inner * _picture.image.size.height / MAX(_picture.image.size.width, 1) : kHero;
    _picture.frame = CGRectMake(0, -(tall - kHero) * 0.60, inner, tall);
    _shade.frame = _hero.bounds;
    UIColor *deep = LEMSeasonBarColor();
    lemGradient(_shade, @[ (__bridge id)[deep colorWithAlphaComponent:0.90].CGColor, (__bridge id)[deep colorWithAlphaComponent:0.45].CGColor ], CGPointMake(0, 0.5), CGPointMake(1, 0.5), 0);
    CGFloat side = _mark.image.size.height > 30 ? 58 : 34;
    _mark.frame = CGRectMake(14 + (58 - side) / 2, (kHero - side) / 2, side, side);
    _title.frame = CGRectMake(84, kHero / 2 - 27, inner - 84 - 14, 28);
    _version.frame = CGRectMake(84, kHero / 2 + 5, inner - 84 - 14, 18);
    _shimmer.frame = _title.frame;
    UIImage *shape = LEMWordsShape(_title, _title.bounds.size);
    if (shape) {
        _shimmer.wordsPart = CGRectMake(0, 0.1, 1, 0.8);
        [_shimmer showShape:shape colors:LEMThemeGlow(LEMSeasonNow()) darkWords:NO key:[NSString stringWithFormat:@"%@ %.0f", LEMSeasonNow(), inner]];
    }
    y += kHero + 20;
    _themes.frame = CGRectMake(kEdge + 4, y, inner / 2, 20);
    _all.frame = CGRectMake(wide - kEdge - 144, y - 6, 140, 32);
    y += 30;
    _strip.frame = CGRectMake(0, y, wide, kStrip);
    CGFloat x = 0;
    for (LEMThemeTile *tile in _tiles) { tile.frame = CGRectMake(x, 0, 86, kStrip); x += 96; }
    _strip.contentSize = CGSizeMake(MAX(x - 10, 1), kStrip);
    if (_strip.contentOffset.x == 0) _strip.contentOffset = CGPointMake(-kEdge, 0);
    y += kStrip + 16;
    _quick.frame = CGRectMake(kEdge + 4, y, inner, 20);
    y += 30;
    CGFloat half = (inner - 10) / 2;
    for (NSUInteger at = 0; at < _cards.count; at++) {
        UIView *card = _cards[at];
        BOOL on = _switches[at].on;
        card.frame = CGRectMake(kEdge + (at % 2) * (half + 10), y + (at / 2) * (kSwitch + 10), half, kSwitch);
        card.layer.cornerRadius = 18;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderWidth = 1;
        card.layer.borderColor = (on ? [FBPTintColor() colorWithAlphaComponent:0.45] : [UIColor colorWithWhite:1 alpha:0.10]).CGColor;
        card.backgroundColor = LEMMenuCard();
        lemGradient(card, on ? lemThemeFill(0.34) : @[ (__bridge id)UIColor.clearColor.CGColor, (__bridge id)UIColor.clearColor.CGColor ], CGPointMake(0, 0), CGPointMake(1, 1), 18);
        [card viewWithTag:1].frame = CGRectMake(8, 0, 28, kSwitch);
        UISwitch *toggle = _switches[at];
        CGSize size = toggle.bounds.size;
        toggle.center = CGPointMake(half - 10 - size.width * 0.39, kSwitch / 2);
        [card viewWithTag:2].frame = CGRectMake(40, 4, MAX(half - 40 - 14 - size.width * 0.78, 20), kSwitch - 8);
    }
    y += kSwitch * 2 + 10 + 20;
    _list.frame = CGRectMake(kEdge + 4, y, inner, 20);
}

@end

#pragma mark - All the themes

@interface LEMThemeCell : UICollectionViewCell
@property (nonatomic, strong) LEMThemeTile *tile;
@end
@implementation LEMThemeCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _tile = [[LEMThemeTile alloc] initWithFrame:self.contentView.bounds];
        _tile.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _tile.frames = YES;
        _tile.userInteractionEnabled = NO; // the cell is tapped
        [self.contentView addSubview:_tile];
    }
    return self;
}
@end

@interface LEMThemeController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@end

@implementation LEMThemeController {
    UICollectionView *_grid;
    UIScrollView *_kinds;
    UIButton *_match;
    UIView *_ground;
    NSArray<NSString *> *_shown;
    NSInteger _kind;
    id _watch;
}

/// The chips in their order: all, simple, soft, precious, then the ones with pictures.
static const NSInteger kLEMKinds[8] = { 0, 5, 6, 7, 1, 2, 3, 4 };

static NSArray<NSString *> *lemKind(NSInteger kind) {
    switch (kind) {
        case 5: case 6: case 7: return LEMPlainThemes(kind - 5);
        case 1: return @[ @"tetdo", @"tetxanh", @"tetdao" ];
        case 2: return @[ @"sen", @"cauvong", @"oaihuong", @"keobong", @"tetdao", @"xuan" ];
        case 3: return @[ @"thienha", @"cucquang", @"neon", @"hoangkim", @"hoanghon" ];
        case 4: return @[ @"auto", @"xuan", @"ha", @"thu", @"dong" ];
        default: return [LEMSeasons() arrayByAddingObjectsFromArray:@[ @"auto", @"off" ]];
    }
}

- (void)dealloc { if (_watch) [NSNotificationCenter.defaultCenter removeObserver:_watch]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"menu.choosetheme");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _shown = lemKind(0);
    UICollectionViewFlowLayout *flow = [UICollectionViewFlowLayout new];
    flow.minimumInteritemSpacing = 12;
    flow.minimumLineSpacing = 14;
    flow.sectionInset = UIEdgeInsetsMake(62, 18, 100, 18);
    _grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:flow];
    _grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _grid.backgroundColor = UIColor.clearColor;
    _grid.alwaysBounceVertical = YES;
    _grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    _grid.dataSource = self;
    _grid.delegate = self;
    [_grid registerClass:LEMThemeCell.class forCellWithReuseIdentifier:@"theme"];
    [self.view addSubview:_grid];

    _kinds = [UIScrollView new];
    _kinds.showsHorizontalScrollIndicator = NO;
    _kinds.contentInset = UIEdgeInsetsMake(0, 18, 0, 18);
    [_grid addSubview:_kinds];
    for (NSInteger place = 0; place < 8; place++) {
        NSInteger at = kLEMKinds[place];
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
        chip.tag = 100 + at;
        chip.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
        [chip setTitle:FBPLocalizedString([NSString stringWithFormat:@"menu.kind%ld", (long)at]) forState:UIControlStateNormal];
        [chip addTarget:self action:@selector(kindTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_kinds addSubview:chip];
    }

    _match = [UIButton buttonWithType:UIButtonTypeCustom];
    _match.titleLabel.font = FBPFont(16, UIFontWeightBold);
    [_match setTitle:FBPL(@"menu.match") forState:UIControlStateNormal];
    [_match addTarget:self action:@selector(matchTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_match];

    __weak typeof(self) weakSelf = self;
    _watch = [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                         usingBlock:^(NSNotification *note) {
        // After whoever reads the theme on the same news.
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf dress]; });
    }];
    [self dress];
}

- (void)dress {
    UIView *ground = LEMMenuGround();
    ground.frame = self.view.bounds;
    ground.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    for (UIView *sub in ground.subviews) sub.frame = ground.bounds;
    [self.view insertSubview:ground atIndex:0];
    [_ground removeFromSuperview];
    _ground = ground;
    LEMMenuDressBar(self.navigationController);
    _match.hidden = [lemChosen() isEqualToString:@"off"];
    [_grid reloadData];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat wide = self.view.bounds.size.width, x = 0;
    _kinds.frame = CGRectMake(0, 8, wide, 40);
    for (NSInteger place = 0; place < 8; place++) {
        NSInteger at = kLEMKinds[place];
        UIButton *chip = (UIButton *)[_kinds viewWithTag:100 + at];
        CGFloat need = ceil([chip.titleLabel sizeThatFits:CGSizeMake(300, 40)].width) + 28;
        chip.frame = CGRectMake(x, 2, need, 36);
        BOOL on = at == _kind;
        chip.layer.cornerRadius = 18;
        chip.backgroundColor = LEMMenuCard();
        lemGradient(chip, on ? lemThemeFill(0.95) : @[ (__bridge id)UIColor.clearColor.CGColor, (__bridge id)UIColor.clearColor.CGColor ], CGPointMake(0, 0.3), CGPointMake(1, 0.7), 18);
        [chip bringSubviewToFront:chip.titleLabel];
        x += need + 8;
    }
    _kinds.contentSize = CGSizeMake(MAX(x - 8, 1), 40);
    if (_kinds.contentOffset.x == 0) _kinds.contentOffset = CGPointMake(-18, 0);
    CGFloat foot = self.view.safeAreaInsets.bottom;
    _match.frame = CGRectMake(20, self.view.bounds.size.height - foot - 62, wide - 40, 52);
    _match.layer.cornerRadius = 26;
    lemGradient(_match, lemThemeFill(1), CGPointMake(0, 0.3), CGPointMake(1, 0.7), 26);
    [_match bringSubviewToFront:_match.titleLabel];
}

- (void)kindTapped:(UIButton *)chip {
    _kind = chip.tag - 100;
    _shown = lemKind(_kind);
    [_grid reloadData];
    [self.view setNeedsLayout];
}

- (void)matchTapped { LEMMenuMatchAll(); }

- (NSInteger)collectionView:(UICollectionView *)grid numberOfItemsInSection:(NSInteger)section { return (NSInteger)_shown.count; }

- (CGSize)collectionView:(UICollectionView *)grid layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    NSInteger across = grid.bounds.size.width > 600 ? 5 : 3;
    CGFloat wide = floor((grid.bounds.size.width - 36 - 12 * (across - 1)) / across);
    return CGSizeMake(wide, floor(wide * 1.45) + 24);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)grid cellForItemAtIndexPath:(NSIndexPath *)path {
    LEMThemeCell *cell = [grid dequeueReusableCellWithReuseIdentifier:@"theme" forIndexPath:path];
    NSString *theme = _shown[(NSUInteger)path.item];
    [cell.tile show:theme chosen:[theme isEqualToString:lemChosen()]];
    return cell;
}

- (void)collectionView:(UICollectionView *)grid didSelectItemAtIndexPath:(NSIndexPath *)path {
    [grid deselectItemAtIndexPath:path animated:NO];
    [[UISelectionFeedbackGenerator new] selectionChanged];
    LEMMenuPickTheme(_shown[(NSUInteger)path.item]);
}

@end

#pragma mark - The preview

@implementation LEMProfilePreview {
    UIView *_card, *_shade, *_face, *_decor;
    UIImageView *_picture, *_person, *_seal;
    UILabel *_name, *_note;
    LEMShimmerView *_shimmer;
    UIScrollView *_chips;
}

static const CGFloat kPreview = 236;

+ (CGFloat)height { return 6 + kPreview + 24 + 8 + 40 + 8; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _card = [UIView new];
        _card.clipsToBounds = YES;
        _card.layer.cornerRadius = 26;
        _card.layer.cornerCurve = kCACornerCurveContinuous;
        _card.layer.borderWidth = 1;
        [self addSubview:_card];
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _shade = [UIView new];
        _face = [UIView new];
        _person = [[UIImageView alloc] initWithImage:[UIImage fbp_symbolNamed:@"person.fill" size:46]];
        _person.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
        _person.contentMode = UIViewContentModeCenter;
        [_face addSubview:_person];
        _name = lemLabel(25, UIFontWeightBold, UIColor.whiteColor);
        _name.textAlignment = NSTextAlignmentCenter;
        _shimmer = [LEMShimmerView new];
        _shimmer.stars = YES;
        _seal = [[UIImageView alloc] initWithImage:[UIImage fbp_symbolNamed:@"checkmark.seal.fill" size:18]];
        _seal.tintColor = lemHex(0x2D88FF);
        _seal.contentMode = UIViewContentModeCenter;
        for (UIView *view in @[ _picture, _shade, _face, _name, _shimmer, _seal ]) [_card addSubview:view];
        _note = lemLabel(12, UIFontWeightRegular, [UIColor colorWithWhite:1 alpha:0.55]);
        _note.textAlignment = NSTextAlignmentCenter;
        _note.text = FBPL(@"menu.previewnote");
        [self addSubview:_note];
        _chips = [UIScrollView new];
        _chips.showsHorizontalScrollIndicator = NO;
        _chips.contentInset = UIEdgeInsetsMake(0, kEdge, 0, kEdge);
        [self addSubview:_chips];
        // The sections of FBPLemSections, by their place there.
        for (NSArray *one in @[ @[ @1, @"menu.themes" ], @[ @4, @"menu.part.look" ], @[ @3, @"menu.part.profile" ], @[ @5, @"menu.part.logo" ], @[ @2, @"menu.part.words" ], @[ @6, @"menu.part.glass" ] ]) {
            UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
            chip.tag = 100 + [one[0] integerValue];
            chip.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
            [chip setTitle:FBPL(one[1]) forState:UIControlStateNormal];
            chip.layer.cornerRadius = 18;
            [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_chips addSubview:chip];
        }
        [self refresh];
    }
    return self;
}

- (void)chipTapped:(UIButton *)chip { if (self.onSection) self.onSection(chip.tag - 100); }

- (void)refresh {
    FBPPrefs *prefs = FBPPrefs.shared;
    NSString *theme = LEMSeasonNow(), *name = LEMOwnName();
    _picture.image = LEMSeasonThumb([@"bg-" stringByAppendingString:theme], 1000);
    // A plain theme shows its own page, the light ones with dark words.
    BOOL plain = LEMThemeIsPlain(theme);
    _card.backgroundColor = plain ? LEMPlainColor(theme, LEMPlainCard) : nil;
    _name.textColor = plain ? LEMPlainColor(theme, LEMPlainText) : UIColor.whiteColor;
    _shade.hidden = plain;
    _card.layer.borderColor = [LEMSeasonEdge(theme)[1] colorWithAlphaComponent:0.5].CGColor;
    _name.text = name.length ? name : FBPL(@"menu.yourname");
    _name.font = LEMFontNamed([prefs stringForKey:FBPKeyLemNameFont], 25, UIFontWeightBold) ?: FBPFont(25, UIFontWeightBold);
    _seal.hidden = !FBPEnabled(FBPKeyFakeVerifiedBadge);
    [_decor removeFromSuperview];
    _decor = LEMDecorPreview(52);
    [_card insertSubview:_decor aboveSubview:_face];
    for (UIView *view in _chips.subviews) if ([view isKindOfClass:UIButton.class]) view.backgroundColor = LEMMenuCard();
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat wide = self.bounds.size.width, inner = wide - 2 * kEdge;
    if (inner < 100) return;
    _card.frame = CGRectMake(kEdge, 6, inner, kPreview);
    CGFloat tall = _picture.image ? inner * _picture.image.size.height / MAX(_picture.image.size.width, 1) : kPreview;
    _picture.frame = CGRectMake(0, -(tall - kPreview) * 0.55, inner, tall);
    _shade.frame = _card.bounds;
    _shade.backgroundColor = [LEMSeasonBarColor() colorWithAlphaComponent:0.46];
    _face.bounds = CGRectMake(0, 0, 104, 104);
    _face.center = CGPointMake(inner / 2, 92);
    _face.layer.cornerRadius = 52;
    lemGradient(_face, LEMMenuTile(@"face"), CGPointMake(0, 0), CGPointMake(1, 1), 52);
    _person.frame = _face.bounds;
    _decor.center = _face.center;
    CGFloat words = MIN(ceil([_name sizeThatFits:CGSizeMake(CGFLOAT_MAX, 40)].width) + 4, inner - 70);
    _name.frame = CGRectMake((inner - words) / 2, 180, words, 36);
    _seal.frame = CGRectMake(CGRectGetMaxX(_name.frame) + 3, 186, 24, 24);
    FBPPrefs *prefs = FBPPrefs.shared;
    NSString *mode = [prefs stringForKey:FBPKeyLemNameColorMode] ?: @"default";
    BOOL plain = ![LEMColorModes() containsObject:mode], flows = FBPEnabled(FBPKeyLemNameShimmer);
    if (plain && flows) mode = @"aurora";
    UIImage *shape = !plain || flows ? LEMWordsShape(_name, _name.bounds.size) : nil;
    _shimmer.hidden = !shape;
    if (shape) {
        unsigned int rgb = 0xFF5C8A;
        NSString *hex = [[prefs stringForKey:FBPKeyLemNameCustomColor] stringByReplacingOccurrencesOfString:@"#" withString:@""];
        if (hex.length == 6) [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
        _shimmer.frame = _name.frame;
        _shimmer.wordsPart = CGRectMake(0, 0.1, 1, 0.8);
        [_shimmer showShape:shape colors:LEMFlowColors(LEMModeNow(mode), lemHex(rgb)) darkWords:NO
                        key:[NSString stringWithFormat:@"%@|%@|%@|%u|%.0f", _name.text, _name.font.fontName, LEMModeNow(mode), rgb, words]];
    }
    CGFloat y = 6 + kPreview + 6, x = 0;
    _note.frame = CGRectMake(kEdge, y, inner, 16);
    _chips.frame = CGRectMake(0, y + 26, wide, 40);
    for (UIView *view in _chips.subviews) {
        if (![view isKindOfClass:UIButton.class]) continue;
        CGFloat need = ceil([((UIButton *)view).titleLabel sizeThatFits:CGSizeMake(300, 40)].width) + 28;
        view.frame = CGRectMake(x, 2, need, 36);
        x += need + 8;
    }
    _chips.contentSize = CGSizeMake(MAX(x - 8, 1), 40);
    if (_chips.contentOffset.x == 0) _chips.contentOffset = CGPointMake(-kEdge, 0);
}

@end

#pragma mark - Who made it

NSString *const LEMMotto = @"Súc vật thượng đẳng";

@implementation LEMContactCell {
    UIView *_card;
    UILabel *_words;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.backgroundView = [UIView new];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = [UIView new];
        _card.layer.cornerRadius = 20;
        _card.layer.cornerCurve = kCACornerCurveContinuous;
        _card.layer.borderWidth = 1;
        _card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
        [self.contentView addSubview:_card];
        _words = lemLabel(17, UIFontWeightHeavy, UIColor.whiteColor);
        _words.text = LEMMotto;
        _words.textAlignment = NSTextAlignmentCenter;
        _words.adjustsFontSizeToFitWidth = YES;
        [_card addSubview:_words];
        NSLayoutConstraint *high = [self.contentView.heightAnchor constraintEqualToConstant:62];
        high.priority = UILayoutPriorityDefaultHigh;
        high.active = YES;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _card.backgroundColor = LEMMenuCard();
    _card.frame = self.contentView.bounds;
    _words.frame = CGRectInset(_card.bounds, 14, 0);
}

@end

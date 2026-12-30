// Settings UI.
//
// A top-level menu of categories (each a row with a monochrome glyph, a title
// and a short summary) plus two info cards (app versions, developer / links).
// Tapping a category pushes a page holding only that category's switches: the
// iOS Settings pattern, short per screen rather than one long mixed list.
//
// The whole panel uses a fixed dark palette (FBPPanelColor / FBPCardColor),
// pinned regardless of the host app's OLED / dark / light setting.

#import "LEMShimmer.h"
#import "FBPSettingsController.h"
#import "LEMOwnProfile.h"
#import "LEMDecor.h"
#import "FBPNotifyDiagnostics.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPAlert.h"
#import "FBPSheet.h"
#import "FBPToast.h"
#import "LEMSeason.h"
#import "LEM130.h"
#import "LEMMenu.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "FBPAppIconController.h"
#import "FBPDownloadManagerController.h"
#import "FBPDownloadStore.h"
#import "FBPFontController.h"
#import "LEMAnalysisController.h"
#import "LEMWords.h"
#import "LEMWordsController.h"
#import "FBPLanguageController.h"
#import "FBPWelcomeController.h"
#import "FBPSearchBar.h"
#import "FBPCacheCleaner.h"
#import "FBPTrace.h"

#import <objc/runtime.h>
#import <Security/Security.h>
#import <Photos/Photos.h>

// The tweak's version is injected from the control file at build time
// (-DFBP_VERSION in the Makefile), so it is never hardcoded here.
#ifndef FBP_VERSION
#define FBP_VERSION @"?"
#endif

#pragma mark - Row / section model keys

static NSString *const kRowType    = @"type";
static NSString *const kRowKey     = @"key";     // pref key, action id, or link URL
static NSString *const kRowTitle   = @"title";
static NSString *const kRowDesc    = @"desc";
static NSString *const kRowIcon    = @"icon";
static NSString *const kRowValue   = @"value";   // trailing value text (info / action)
static NSString *const kRowLink    = @"link";    // tappable URL (info rows)
static NSString *const kRowDanger  = @"danger";
static NSString *const kRowCategory = @"category"; // detail sections for a menu row
static NSString *const kRowIconTint = @"iconTint";  // overrides the shared icon colour
static NSString *const kRowGlyph    = @"glyph";     // replaces the push chevron
static NSString *const kRowConfirm  = @"confirmOnEnable"; // {title,message,confirm} alert shown before a switch turns on
// Set on a row whose own switch is off upstream: it is drawn in a muted colour
// and stops responding to touch entirely, rather than offering a choice that
// changes nothing. See FBPPlusModeRow and FBPRowGatesOtherRows.
static NSString *const kRowDisabled = @"disabled";
static NSString *const kRowOwner    = @"owner";    // category a search result came from

// Defined with the row builders below, used by the switch handler above them.
static BOOL FBPRowGatesOtherRows(NSString *key);

// Associated-object key for a switch's confirm-on-enable payload. Its address is
// the key; the stored value is the kRowConfirm dictionary.
static const void *kFBPSwitchConfirmKey = &kFBPSwitchConfirmKey;
static const void *kFBPSliderValueLabelKey = &kFBPSliderValueLabelKey;

static NSString *const kTypeSwitch   = @"switch";
static NSString *const kTypeAction   = @"action";
static NSString *const kTypeInfo     = @"info";
static NSString *const kTypeCategory = @"catnav";
static NSString *const kTypeButton   = @"button";  // title with a trailing pill button
static NSString *const kTypeContact  = @"contact"; // LEMContactCell
static NSString *const kTypeSlider   = @"slider";  // title + percentage badge + inline UISlider

static NSString *const kSecRows   = @"rows";
static NSString *const kSecFooter = @"footer";

static NSString *const kActionClearCache  = @"clearCache";
static NSString *const kActionLemLiveVideo = @"lemLiveVideo";
static NSString *const kActionLemOwnName = @"lemOwnName";
static NSString *const kActionLemAnalysis = @"lemAnalysis";
static NSString *const kActionLemWords = @"lemWords";
static NSString *const kActionLemFrame = @"lemFrame";
static NSString *const kActionLemTitle = @"lemTitle";
static NSString *const kActionLemPlate = @"lemPlate";
static NSString *const kActionLemAllFont = @"lemAllFont";
static NSString *const kActionLemTextColor = @"lemTextColor";
static NSString *const kActionLemTextCustomColor = @"lemTextCustomColor";
static NSString *const kActionLemLogoFont = @"lemLogoFont";
static NSString *const kActionLemNameFont = @"lemNameFont";
static NSString *const kActionLemTitleFont = @"lemTitleFont";
static NSString *const kActionLemTitleColor = @"lemTitleColor";
static NSString *const kActionLemSeason = @"lemSeason";
static NSString *const kActionLemSeasonAll = @"lemSeasonAll";
static NSString *const kActionLemLogoText = @"lemLogoText";
static NSString *const kActionLemLogoColor = @"lemLogoColor";
static NSString *const kActionLemLogoCustomColor = @"lemLogoCustomColor";
static NSString *const kActionFakeFollowerCount = @"fakeFollowerCount";
static NSString *const kActionFakeFollowingCount = @"fakeFollowingCount";
static NSString *const kActionFakeVerifiedLift = @"fakeVerifiedLift";
static NSString *const kActionFakeVerifiedSize = @"fakeVerifiedSize";
static NSString *const kActionFakeVerifiedColor = @"fakeVerifiedColor";
static NSString *const kActionFakeVerifiedCustomColor = @"fakeVerifiedCustomColor";
static NSString *const kActionFakeVerifiedTickColor = @"fakeVerifiedTickColor";
static NSString *const kActionFakeVerifiedIcon = @"fakeVerifiedIcon";
static NSString *const kActionLemNameColorMode = @"lemNameColorMode";
static NSString *const kActionLemNameCustomColor = @"lemNameCustomColor";
static NSString *const kActionCacheSchedule = @"cacheSchedule";
static NSString *const kActionAppIcon     = @"appIcon";
static NSString *const kActionFonts       = @"fonts";
static NSString *const kActionWelcome     = @"welcome";
static NSString *const kActionReset       = @"reset";
static NSString *const kActionSuspend     = @"suspend";
static NSString *const kActionLanguage    = @"language";
static NSString *const kActionLicence = @"lemLicence";
static NSString *const kActionDownloads   = @"downloads";
static NSString *const kActionLogExport  = @"logExport";
static NSString *const kActionNotifyExport = @"notifyExport";
#if FBP_DIAG
static NSString *const kActionNotifyTest   = @"notifyTest";
#endif
static NSString *const kActionLogClear   = @"logClear";
static NSString *const kActionPlusMode   = @"plusMode";

static NSString *const kCellIdentifier = @"fbp.settings.row";

// The row follows contentView's own layout margins, the guide system cells lay
// out against, so it tracks whatever inset UIKit draws the card with. This is
// the hard floor for when those margins come back at zero.
static const CGFloat kContentFloor = 12.0;

#pragma mark - Icon loading

/// Monochrome bundled glyph by default; a few assets are solid brand / app logos
/// and are rendered in their own colours instead of flattened to white.
static UIImage *FBPSettingsIcon(NSString *name) {
    static NSSet *original;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ original = [NSSet setWithArray:@[@"facebook", @"logo"]]; });

    if ([original containsObject:name]) {
        return [UIImage fbp_originalImageNamed:name];
    }
    UIImage *img = [UIImage fbp_imageNamed:name];
    if (!img) img = [UIImage fbp_symbolNamed:name size:20 weight:UIImageSymbolWeightRegular];
    return img;
}

#pragma mark - Cell

@interface FBPSettingsCell : UITableViewCell
@property (nonatomic, strong) UIView *iconTile;
@property (nonatomic, strong) CAGradientLayer *tileFill;
@property (nonatomic, copy) NSArray<NSLayoutConstraint *> *iconSides;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UIStackView *labelStack;
@property (nonatomic, strong) UIView *accessoryContainer;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) NSLayoutConstraint *iconCenterYConstraint;
@property (nonatomic, strong) NSLayoutConstraint *iconTopSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelCenterYConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelTopSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelBottomRegularConstraint;
@property (nonatomic, strong) NSLayoutConstraint *accessoryCenterYRegularConstraint;
@property (nonatomic, strong) NSLayoutConstraint *accessoryCenterYSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sliderTopConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sliderBottomConstraint;
- (void)setSliderMode:(BOOL)sliderMode;
@end

@implementation FBPSettingsCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = FBPCardColor();
        self.clipsToBounds = YES;
        self.contentView.clipsToBounds = NO;

        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
        self.selectedBackgroundView = selected;

        // The slot keeps the glyph aligned and the label indent consistent. A white
        // glyph gets a coloured tile in it, a logo stands there by itself.
        _iconTile = [[UIView alloc] init];
        _iconTile.backgroundColor = UIColor.clearColor;
        _iconTile.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_iconTile];
        _tileFill = [CAGradientLayer layer];
        _tileFill.frame = CGRectMake(-1.5, -1.5, 32, 32);
        _tileFill.cornerRadius = 10;
        _tileFill.cornerCurve = kCACornerCurveContinuous;
        _tileFill.startPoint = CGPointMake(0, 0);
        _tileFill.endPoint = CGPointMake(1, 1);
        [_iconTile.layer addSublayer:_tileFill];

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = FBPIconColor();
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconTile addSubview:_iconView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = FBPFont(16, UIFontWeightRegular);
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.numberOfLines = 0;
        _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _titleLabel.allowsDefaultTighteningForTruncation = YES;
        [_titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];
        [_titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                       forAxis:UILayoutConstraintAxisHorizontal];

        _descLabel = [[UILabel alloc] init];
        _descLabel.font = FBPFont(12, UIFontWeightRegular);
        _descLabel.textColor = UIColor.secondaryLabelColor;
        _descLabel.numberOfLines = 0;
        _descLabel.lineBreakMode = NSLineBreakByWordWrapping;
        [_descLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                    forAxis:UILayoutConstraintAxisHorizontal];
        [_descLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                      forAxis:UILayoutConstraintAxisHorizontal];

        _labelStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _descLabel]];
        _labelStack.axis = UILayoutConstraintAxisVertical;
        // Fill, not Leading: a vertical stack aligned to its leading edge gives
        // each label its intrinsic width, which for a one-line-wide string is
        // the whole string and no wrap at all. Filling hands both labels the
        // stack's width, which is the width they must wrap inside. They still
        // read left-aligned, since that is a label's natural alignment.
        _labelStack.alignment = UIStackViewAlignmentFill;
        _labelStack.spacing = 1.5;
        _labelStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_labelStack];

        _accessoryContainer = [[UIView alloc] init];
        _accessoryContainer.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_accessoryContainer];

        _slider = [[UISlider alloc] init];
        _slider.translatesAutoresizingMaskIntoConstraints = NO;
        _slider.hidden = YES;
        [self.contentView addSubview:_slider];

        [_labelStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];
        [_accessoryContainer setContentHuggingPriority:UILayoutPriorityRequired
                                               forAxis:UILayoutConstraintAxisHorizontal];
        [_accessoryContainer setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                             forAxis:UILayoutConstraintAxisHorizontal];

        _iconCenterYConstraint = [_iconTile.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _iconTopSliderConstraint = [_iconTile.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12];

        _labelCenterYConstraint = [_labelStack.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _labelCenterYConstraint.priority = UILayoutPriorityDefaultHigh;
        _labelTopSliderConstraint = [_labelStack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:11];
        _labelBottomRegularConstraint = [self.contentView.bottomAnchor constraintGreaterThanOrEqualToAnchor:_labelStack.bottomAnchor constant:9];

        _accessoryCenterYRegularConstraint = [_accessoryContainer.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _accessoryCenterYSliderConstraint = [_accessoryContainer.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor];

        _sliderTopConstraint = [_slider.topAnchor constraintEqualToAnchor:_labelStack.bottomAnchor constant:8];
        _sliderBottomConstraint = [self.contentView.bottomAnchor constraintEqualToAnchor:_slider.bottomAnchor constant:12];
        _sliderBottomConstraint.priority = UILayoutPriorityDefaultHigh;

        NSLayoutConstraint *cvWidth = [self.contentView.widthAnchor constraintEqualToAnchor:self.widthAnchor];
        cvWidth.priority = UILayoutPriorityDefaultHigh;

        // Equal distances on both sides, from the same guide, so the icon and the
        // switch are always the same distance from the border as each other.
        // Breakable, so the floor below wins if the margins are ever zero.
        UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
        NSLayoutConstraint *iconLeadingToMargin =
            [_iconTile.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor];
        NSLayoutConstraint *accessoryTrailingToMargin =
            [_accessoryContainer.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor];
        iconLeadingToMargin.priority = UILayoutPriorityDefaultHigh;
        accessoryTrailingToMargin.priority = UILayoutPriorityDefaultHigh;

        _iconSides = @[ [_iconView.widthAnchor constraintEqualToConstant:22], [_iconView.heightAnchor constraintEqualToConstant:22] ];
        [NSLayoutConstraint activateConstraints:_iconSides];
        [NSLayoutConstraint activateConstraints:@[
            cvWidth,

            iconLeadingToMargin,
            [_iconTile.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor
                                                                constant:kContentFloor],
            _iconCenterYConstraint,
            [_iconTile.widthAnchor constraintEqualToConstant:29],
            [_iconTile.heightAnchor constraintEqualToConstant:29],

            [_iconView.centerXAnchor constraintEqualToAnchor:_iconTile.centerXAnchor],
            [_iconView.centerYAnchor constraintEqualToAnchor:_iconTile.centerYAnchor],

            [_labelStack.leadingAnchor constraintEqualToAnchor:_iconTile.trailingAnchor constant:12],
            _labelCenterYConstraint,
            [_labelStack.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor
                                                               constant:9],
            _labelBottomRegularConstraint,
            // Equal, not at-most. This is the constraint that decides where a
            // description wraps, and so how tall the row is. At-most left the
            // width undetermined, and the wrap had to be fed in by hand as
            // preferredMaxLayoutWidth from -layoutSubviews, after the table had
            // already asked how tall the cell wanted to be. Determined here,
            // the engine knows it while it measures.
            [_labelStack.trailingAnchor constraintEqualToAnchor:_accessoryContainer.leadingAnchor
                                                      constant:-10],

            accessoryTrailingToMargin,
            [_accessoryContainer.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor
                                                                        constant:-kContentFloor],
            _accessoryCenterYRegularConstraint,
            [_slider.leadingAnchor constraintEqualToAnchor:_labelStack.leadingAnchor],
            [_slider.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:52],
        ]];
    }
    return self;
}

- (void)setSliderMode:(BOOL)sliderMode {
    self.slider.hidden = !sliderMode;
    if (sliderMode) {
        self.iconCenterYConstraint.active = NO;
        self.labelCenterYConstraint.active = NO;
        self.labelBottomRegularConstraint.active = NO;
        self.accessoryCenterYRegularConstraint.active = NO;

        self.iconTopSliderConstraint.active = YES;
        self.labelTopSliderConstraint.active = YES;
        self.accessoryCenterYSliderConstraint.active = YES;
        self.sliderTopConstraint.active = YES;
        self.sliderBottomConstraint.active = YES;
    } else {
        self.iconTopSliderConstraint.active = NO;
        self.labelTopSliderConstraint.active = NO;
        self.accessoryCenterYSliderConstraint.active = NO;
        self.sliderTopConstraint.active = NO;
        self.sliderBottomConstraint.active = NO;

        self.iconCenterYConstraint.active = YES;
        self.labelCenterYConstraint.active = YES;
        self.labelBottomRegularConstraint.active = YES;
        self.accessoryCenterYRegularConstraint.active = YES;
    }
}

- (void)layoutSubviews {
    // No preferredMaxLayoutWidth here any more. It used to be worked out from
    // accessoryContainer.frame, and that frame was wrong exactly when it
    // mattered: zero on a cell being laid out for the first time, and on a
    // reused one the width of the *previous* row's accessory, which
    // prepareForReuse empties but cannot resize. A switch stood in at 51, the
    // width it had before iOS 26 widened it.
    //
    // So a long description was measured against one width and laid out
    // against another. It re-wrapped, the row came out a line short, and the
    // text under the title shifted. It showed on the first row of General,
    // "Keep Other Apps' Audio", which carries the longest description on the
    // page, and it moved again on every reloadData, a settings reset included,
    // because which recycled cell a row was handed decided which width it had
    // been measured by.
    //
    // The stack's trailing constraint says the width now, before the table
    // asks for a height, and the labels fill it.
    [super layoutSubviews];

#if FBP_DIAG
    // The card is the cell's own background, so both gaps are measured against
    // the cell. The accessory's own subview is reported too: a switch can draw
    // itself wider than the box it was given.
    static NSInteger reported = 0;
    if (reported < 4 && self.window && self.bounds.size.width > 1) {
        reported++;
        CGRect icon = [self convertRect:self.iconTile.bounds fromView:self.iconTile];
        CGRect acc = [self convertRect:self.accessoryContainer.bounds
                              fromView:self.accessoryContainer];
        UIView *inner = self.accessoryContainer.subviews.firstObject;
        CGRect innerRect = inner ? [self convertRect:inner.bounds fromView:inner] : CGRectZero;
        UIEdgeInsets m = self.contentView.layoutMargins;
        UIEdgeInsets cm = self.layoutMargins;
        FBPDiag(@"settings",
                @"w=%.1f cv=%@ cvMargins=(%.1f,%.1f) cellMargins=(%.1f,%.1f) "
                @"icon=%@ acc=%@ inner=%@(%@) gapL=%.1f gapR=%.1f gapRInner=%.1f",
                self.bounds.size.width,
                NSStringFromCGRect(self.contentView.frame),
                m.left, m.right, cm.left, cm.right,
                NSStringFromCGRect(icon), NSStringFromCGRect(acc),
                NSStringFromCGRect(innerRect),
                inner ? NSStringFromClass(inner.class) : @"none",
                CGRectGetMinX(icon),
                self.bounds.size.width - CGRectGetMaxX(acc),
                inner ? self.bounds.size.width - CGRectGetMaxX(innerRect) : -1.0);
    }
#endif
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self setSliderMode:NO];
    [self.slider removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    objc_setAssociatedObject(self.slider, @selector(tag), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self.slider, kFBPSliderValueLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *subview in self.accessoryContainer.subviews) [subview removeFromSuperview];
    for (NSLayoutConstraint *c in self.accessoryContainer.constraints.copy) {
        [self.accessoryContainer removeConstraint:c];
    }
    self.titleLabel.text = nil;
    self.titleLabel.textColor = UIColor.labelColor;
    self.descLabel.text = nil;
    self.descLabel.hidden = YES;
    self.iconView.image = nil;
    self.iconView.tintColor = FBPIconColor();
    self.selectionStyle = UITableViewCellSelectionStyleNone;
}

@end

#pragma mark - Base table controller

@interface FBPTableController : UITableViewController
- (void)lemDressPage;
- (void)lemSettingsMoved;
- (void)lemFitHead:(CGFloat)high;
@end

// A footer that wraps. UIKit's own label sits three points under the card it
// explains, close enough to read as part of it, so this is the same text in a
// view of our own with room above it.
//
// The width matters more than it looks: an inset-grouped table insets its
// footer view again, beyond the table's own bounds, so a height worked out
// from the table width comes up short and the last line is cut off mid-word.
// The label is told its width here, where it is first known, and the table
// sizes the view from that.
static const CGFloat kFBPFooterInsetX = 32.0;
static const CGFloat kFBPFooterInsetTop = 16.0;
static const CGFloat kFBPFooterInsetBottom = 8.0;

@interface FBPFooterView : UIView
@property (nonatomic, strong) UILabel *label;
@end

@implementation FBPFooterView
- (void)layoutSubviews {
    self.label.preferredMaxLayoutWidth =
        CGRectGetWidth(self.bounds) - (kFBPFooterInsetX * 2);
    [super layoutSubviews];
}
@end

@implementation FBPTableController {
    id _lemWatch;
    NSString *_lemWorn;
}

- (void)dealloc { if (_lemWatch) [NSNotificationCenter.defaultCenter removeObserver:_lemWatch]; }

- (void)lemDressPage {
    _lemWorn = LEMSeasonTheme() ?: @"";
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.backgroundView = LEMMenuGround();
    LEMMenuDressBar(self.navigationController);
}

- (void)lemSettingsMoved {
    if ([_lemWorn isEqualToString:LEMSeasonTheme() ?: @""]) return;
    [self lemDressPage];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    LEMMenuDressBar(self.navigationController); // pages of the menu have bars of their own
}

/// A head over the table, as high as it wants to be at this width.
- (void)lemFitHead:(CGFloat)high {
    UIView *head = self.tableView.tableHeaderView;
    CGRect frame = CGRectMake(0, 0, self.tableView.bounds.size.width, high);
    if (!head || CGSizeEqualToSize(head.frame.size, frame.size)) return;
    head.frame = frame;
    self.tableView.tableHeaderView = head;
}

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // Pin a fixed dark appearance so the host app's theme can never shift it.
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

    // Turn off self-sizing for headers and footers. Left on, UIKit sizes a
    // footer from its own constraints before the container has a width, so the
    // label measures as one long line and the text is cut off; zero here makes
    // it ask the delegate instead, which measures the string against the real
    // table width.
    self.tableView.estimatedSectionHeaderHeight = 0;
    self.tableView.estimatedSectionFooterHeight = 44;

    // In a UITableViewController self.view *is* the table, so the panel colour has
    // to live on the table itself, and a view behind it keeps the surface solid through
    // overscroll. Both follow the theme, also while the page is open.
    [self lemDressPage];
    __weak typeof(self) weakSelf = self;
    _lemWatch = [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                            usingBlock:^(NSNotification *note) {
        // After whoever reads the theme on the same news.
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf lemSettingsMoved]; });
    }];
    self.tableView.separatorInset = UIEdgeInsetsZero;      // full-width hairlines
    self.tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.08];
    if (@available(iOS 15.0, *)) self.tableView.sectionHeaderTopPadding = 0;
    [self.tableView registerClass:FBPSettingsCell.class forCellReuseIdentifier:kCellIdentifier];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;

}

#pragma mark Spacing (even gaps between cards)

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    // Twelve points left two cards reading as one card with a seam. The first
    // section keeps a small inset because the navigation bar is already the
    // space above it.
    return section == 0 ? 4 : 22;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return [[UIView alloc] init];
}
- (NSString *)fbp_footerTextInSection:(NSInteger)section tableView:(UITableView *)tableView {
    if (![self respondsToSelector:@selector(tableView:titleForFooterInSection:)]) return nil;
    return [(id<UITableViewDataSource>)self tableView:tableView
                              titleForFooterInSection:section];
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    NSString *footer = [self fbp_footerTextInSection:section tableView:tableView];
    return footer.length ? UITableViewAutomaticDimension : CGFLOAT_MIN;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    NSString *text = [self fbp_footerTextInSection:section tableView:tableView];
    if (!text.length) return nil;

    FBPFooterView *container = [[FBPFooterView alloc] init];
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.numberOfLines = 0;
    label.font = FBPFont(13, UIFontWeightRegular);
    label.textColor = UIColor.secondaryLabelColor;
    label.text = text;
    // Tell the label its width before the table measures the view. Left to
    // layoutSubviews alone this arrives after the height is already fixed, and
    // the label is then squeezed a line short. The table's own layout margins
    // are the inset-grouped section inset, so this is the width the label will
    // actually get rather than a guess at it.
    label.preferredMaxLayoutWidth = CGRectGetWidth(tableView.bounds)
                                  - tableView.layoutMargins.left
                                  - tableView.layoutMargins.right
                                  - (kFBPFooterInsetX * 2);
    container.label = label;
    [container addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.topAnchor constraintEqualToAnchor:container.topAnchor
                                        constant:kFBPFooterInsetTop],
        [label.bottomAnchor constraintEqualToAnchor:container.bottomAnchor
                                           constant:-kFBPFooterInsetBottom],
        [label.leadingAnchor constraintEqualToAnchor:container.leadingAnchor
                                            constant:kFBPFooterInsetX],
        [label.trailingAnchor constraintEqualToAnchor:container.trailingAnchor
                                             constant:-kFBPFooterInsetX],
    ]];
    return container;
}

#pragma mark Cell configuration (shared)

static CGFloat FBPTitleFontSize(NSString *text, CGFloat availableWidth) {
    CGFloat screenW = UIScreen.mainScreen.bounds.size.width;
    CGFloat baseSize = 16.0;
    if (screenW <= 320.0) {
        baseSize = 14.5;
    } else if (screenW <= 375.0) {
        baseSize = 15.5;
    }
    if (!text.length || availableWidth <= 0) return baseSize;

    UIFont *font = FBPFont(baseSize, UIFontWeightRegular);
    CGSize size = [text sizeWithAttributes:@{ NSFontAttributeName : font }];
    if (size.width <= availableWidth) {
        return baseSize;
    }

    // Attempt to scale down to fit on a single line
    CGFloat minSingleLineSize = screenW <= 320.0 ? 12.0 : 13.0;
    CGFloat scale = availableWidth / size.width;
    CGFloat target = baseSize * scale;
    if (target >= minSingleLineSize) {
        return floor(target * 2.0) / 2.0;
    }

    // If it cannot fit on 1 line even at minSingleLineSize, allow wrapping with a comfortable font size
    return screenW <= 320.0 ? 13.5 : 14.5;
}

- (void)configureCell:(FBPSettingsCell *)cell withRow:(NSDictionary *)row {
    BOOL disabled = [row[kRowDisabled] boolValue];

    CGFloat screenW = UIScreen.mainScreen.bounds.size.width;
    if (screenW <= 0) screenW = 375.0;
    // Estimated text width: screen width minus card insets (16*2), content insets (16*2), icon (29), spacing (12+10), accessory (51)
    CGFloat estimatedTextWidth = screenW - 32.0 - 134.0;
    if (estimatedTextWidth <= 0) estimatedTextWidth = 150.0;

    NSString *title = row[kRowTitle];
    cell.titleLabel.text = title;
    CGFloat titleSize = FBPTitleFontSize(title, estimatedTextWidth);
    cell.titleLabel.font = FBPFont(titleSize, UIFontWeightRegular);
    cell.titleLabel.textColor = disabled      ? UIColor.tertiaryLabelColor
                              : [row[kRowDanger] boolValue] ? UIColor.systemRedColor
                                                            : UIColor.labelColor;
    NSString *desc = row[kRowDesc];
    cell.descLabel.text = desc;
    cell.descLabel.hidden = (desc.length == 0);
    CGFloat descSize = screenW <= 320.0 ? 11.0 : (screenW <= 375.0 ? 11.5 : 12.0);
    cell.descLabel.font = FBPFont(descSize, UIFontWeightRegular);

    UIImage *icon = FBPSettingsIcon(row[kRowIcon]);
    cell.iconView.image = icon;
    // A status glyph carries its own colour: on this page the green or red is
    // the answer, so it must not take the shared icon tint.
    UIColor *iconTint = row[kRowIconTint];
    if (iconTint) {
        UIImage *status = [UIImage fbp_symbolNamed:row[kRowIcon]
                                              size:23
                                            weight:UIImageSymbolWeightSemibold];
        if (status) cell.iconView.image = status;
    }
    cell.iconView.tintColor = iconTint ?: FBPIconColor();
    cell.backgroundColor = LEMMenuCard();
    BOOL tile = !iconTint && icon.renderingMode != UIImageRenderingModeAlwaysOriginal;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    cell.tileFill.hidden = !tile;
    cell.tileFill.colors = tile ? LEMMenuTile(row[kRowIcon]) : nil;
    cell.tileFill.opacity = disabled ? 0.35 : 1;
    [CATransaction commit];
    for (NSLayoutConstraint *side in cell.iconSides) side.constant = tile ? 18 : iconTint ? 23 : 26;

    NSString *type = row[kRowType];
    [cell setSliderMode:[type isEqualToString:kTypeSlider]];

    if ([type isEqualToString:kTypeSwitch]) {
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.onTintColor = FBPTintColor();
        toggle.on = FBPEnabled(row[kRowKey]);
        [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        objc_setAssociatedObject(toggle, @selector(tag), row[kRowKey],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (row[kRowConfirm]) {
            objc_setAssociatedObject(toggle, kFBPSwitchConfirmKey, row[kRowConfirm],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [toggle addTarget:self action:@selector(fbpToggleSwitch:)
         forControlEvents:UIControlEventValueChanged];
        [self setAccessory:toggle inCell:cell];

    } else if ([type isEqualToString:kTypeSlider]) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISlider *slider = cell.slider;
        slider.minimumValue = 0.2f;
        slider.maximumValue = 0.82f;
        slider.minimumTrackTintColor = FBPTintColor();
        slider.value = (float)[FBPPrefs.shared doubleForKey:row[kRowKey]];
        UILabel *shown = [[UILabel alloc] init];
        shown.font = FBPFont(15, UIFontWeightRegular);
        shown.textColor = UIColor.secondaryLabelColor;
        shown.text = @"100%";
        [self setAccessory:shown inCell:cell];
        objc_setAssociatedObject(slider, kFBPSliderValueLabelKey, shown, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(slider, @selector(tag), row[kRowKey], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [slider removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
        [slider addTarget:self action:@selector(fbpSliderMoves:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(fbpSliderStops:)
         forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self fbpSliderMoves:slider];

    } else if ([type isEqualToString:kTypeInfo]) {
        NSString *link = row[kRowLink];
        UILabel *value = [[UILabel alloc] init];
        value.text = row[kRowValue];
        value.font = FBPFont(15, link.length ? UIFontWeightMedium : UIFontWeightRegular);
        value.textColor = link.length ? FBPTintColor() : UIColor.labelColor;
        value.textAlignment = NSTextAlignmentRight;
        [self setAccessory:value inCell:cell];
        cell.selectionStyle = link.length ? UITableViewCellSelectionStyleDefault
                                          : UITableViewCellSelectionStyleNone;

    } else if ([type isEqualToString:kTypeButton]) {
        // A trailing pill: "Request" to ask for Photos access, or a green
        // "Granted" once it is on. The button is the only control — the row
        // itself does not select. Status is read live, so a reloadData (after a
        // grant, or on the next -viewWillAppear) flips the pill with no stored
        // state.
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        BOOL granted = [self fbpPhotosAddAccessGranted];

        UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
        [pill setTitle:(granted ? FBPL(@"download.permission.granted")
                                 : FBPL(@"download.permission.request"))
              forState:UIControlStateNormal];
        [pill setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        pill.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
        pill.backgroundColor = granted ? UIColor.systemGreenColor : FBPTintColor();
        pill.layer.cornerRadius = 15.0;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        pill.contentEdgeInsets = UIEdgeInsetsMake(6, 16, 6, 16);
        [pill addTarget:self action:@selector(fbpPhotoPermissionTapped:)
       forControlEvents:UIControlEventTouchUpInside];
        [self setAccessory:pill inCell:cell];

    } else {   // action / category — value and/or chevron
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        NSMutableArray<UIView *> *pieces = [NSMutableArray array];
        NSString *value = row[kRowValue];
        if (value.length) {
            UILabel *valueLabel = [[UILabel alloc] init];
            valueLabel.font = FBPFont(15, UIFontWeightRegular);
            valueLabel.textColor = UIColor.secondaryLabelColor;
            valueLabel.text = value;
            [pieces addObject:valueLabel];
        }
        // The unlock-method row opens an action sheet, so it gets the up/down
        // menu glyph rather than the push chevron the other rows use.
        BOOL isPicker = [row[kRowKey] isEqualToString:kActionPlusMode] ||
                        [row[kRowKey] isEqualToString:kActionCacheSchedule];
        BOOL showChevron = [type isEqualToString:kTypeCategory] ||
                           row[kRowCategory] != nil ||
                           isPicker ||
                           [row[kRowKey] isEqualToString:kActionAppIcon] ||
                           [row[kRowKey] isEqualToString:kActionFonts] ||
                           [row[kRowKey] isEqualToString:kActionLemAnalysis] ||
                           [row[kRowKey] isEqualToString:kActionLemSeason] ||
                           [row[kRowKey] isEqualToString:kActionLemWords] ||
                           [row[kRowKey] isEqualToString:kActionLanguage] ||
                           [row[kRowKey] isEqualToString:kActionDownloads] ||
                           [row[kRowKey] isEqualToString:kActionWelcome];
        NSString *glyph = row[kRowGlyph];
        if (showChevron || glyph.length) {
            NSString *symbol = glyph.length ? glyph
                             : (isPicker ? @"chevron.up.chevron.down" : @"chevron.right");
            UIImageView *chevron = [[UIImageView alloc] initWithImage:
                [UIImage fbp_symbolNamed:symbol
                                    size:(glyph.length ? 18 : 13)
                                  weight:UIImageSymbolWeightSemibold]];
            // The info glyph is an invitation rather than a hint of depth, so
            // it takes the tint colour the rest of the panel uses for actions.
            chevron.tintColor = glyph.length ? FBPTintColor() : UIColor.tertiaryLabelColor;
            [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [chevron setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [pieces addObject:chevron];
        }
        if (pieces.count) {
            UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:pieces];
            stack.axis = UILayoutConstraintAxisHorizontal;
            stack.alignment = UIStackViewAlignmentCenter;
            stack.spacing = 7;
            [stack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [stack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [self setAccessory:stack inCell:cell];
        }
    }

    // Frozen, and it has to *look* frozen. Applied last so it covers whatever
    // the branches above put in the cell — the value label, the chevron, the
    // icon — rather than being undone by them. userInteractionEnabled is what
    // actually stops the touch; the colours are what stop the user reaching for
    // it in the first place. Cells are reused, so the enabled case resets every
    // one of these explicitly.
    cell.contentView.alpha = disabled ? 0.4 : 1.0;
    cell.userInteractionEnabled = !disabled;
    if (disabled) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.iconView.tintColor = UIColor.tertiaryLabelColor;
    }
}

- (void)setAccessory:(UIView *)view inCell:(FBPSettingsCell *)cell {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.accessoryContainer addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:cell.accessoryContainer.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:cell.accessoryContainer.trailingAnchor],
        [view.centerYAnchor constraintEqualToAnchor:cell.accessoryContainer.centerYAnchor],
        [view.topAnchor constraintGreaterThanOrEqualToAnchor:cell.accessoryContainer.topAnchor],
        [view.bottomAnchor constraintLessThanOrEqualToAnchor:cell.accessoryContainer.bottomAnchor],
    ]];
    // The switch sizes the container, never a constant: iOS 26 made UISwitch
    // wider than the 51x31 it had been for years, so a fixed width is a
    // conflicting required constraint and the solver picks which one loses.
    if ([view isKindOfClass:UISwitch.class]) {
        [NSLayoutConstraint activateConstraints:@[
            [view.topAnchor constraintEqualToAnchor:cell.accessoryContainer.topAnchor],
            [view.bottomAnchor constraintEqualToAnchor:cell.accessoryContainer.bottomAnchor],
        ]];
    }
}

- (void)fbpSliderMoves:(UISlider *)slider {
    UILabel *shown = objc_getAssociatedObject(slider, kFBPSliderValueLabelKey);
    shown.text = [NSString stringWithFormat:@"%.0f%%", slider.value * 100];
}

- (void)fbpSliderStops:(UISlider *)slider {
    NSString *key = objc_getAssociatedObject(slider, @selector(tag));
    if (!key) return;
    [self fbpSliderMoves:slider];
    [FBPPrefs.shared setDouble:round(slider.value * 100) / 100 forKey:key];
    [FBPPrefs.shared commit];
}

- (void)fbpToggleSwitch:(UISwitch *)sender {
    NSString *key = objc_getAssociatedObject(sender, @selector(tag));
    if (!key) return;

    NSDictionary *confirm = objc_getAssociatedObject(sender, kFBPSwitchConfirmKey);
    if (sender.isOn && confirm) {
        // Ask before turning this on. Snap the switch back to off first, so a
        // cancel (or a dismiss) leaves both the UI and the stored preference
        // exactly as they were; only the confirm action commits.
        [sender setOn:NO animated:NO];
        [FBPAlert showWithTitle:confirm[@"title"]
                        message:confirm[@"message"]
                    cancelTitle:FBPL(@"common.cancel")
                   confirmTitle:confirm[@"confirm"]
                    destructive:YES
                      onConfirm:^{
            [sender setOn:YES animated:YES];
            [FBPPrefs.shared setBool:YES forKey:key];
            [FBPPrefs.shared commit];
            if (FBPRowGatesOtherRows(key)) [self.tableView reloadData];
        }
                       onCancel:nil];
        return;
    }

    [FBPPrefs.shared setBool:sender.isOn forKey:key];
    [FBPPrefs.shared commit];

    // Rows this switch gates have to redraw now, not on the next time the page
    // is opened: turning Facebook Plus off has to grey the unlock-method row
    // while the user is looking at it.
    if (FBPRowGatesOtherRows(key)) [self.tableView reloadData];
}

#pragma mark Photos permission

/// Add-only is all a download save needs; a full-access grant covers it too.
- (BOOL)fbpPhotosAddAccessGranted {
    if (@available(iOS 14.0, *)) {
        PHAuthorizationStatus status =
            [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
        return (status == PHAuthorizationStatusAuthorized ||
                status == PHAuthorizationStatusLimited);
    }
    return YES;
}

- (void)fbpPhotoPermissionTapped:(UIButton *)sender {
    if (@available(iOS 14.0, *)) {
        PHAuthorizationStatus status =
            [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];

        // Never asked yet: let iOS show its "Add Photos Only" prompt in place,
        // then reload so the pill flips to "Granted".
        if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
                                                       handler:^(__unused PHAuthorizationStatus granted) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self.tableView reloadData]; });
            }];
            return;
        }

        // Already granted: nothing to ask. The pill already reads "Granted".
        if (status == PHAuthorizationStatusAuthorized ||
            status == PHAuthorizationStatusLimited) {
            return;
        }
    }

    // Denied or restricted: iOS will not prompt again, so Settings is the only
    // way back on. -viewWillAppear reloads on return, flipping the pill if it
    // was changed there.
    NSURL *settings = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if (settings && [UIApplication.sharedApplication canOpenURL:settings]) {
        [UIApplication.sharedApplication openURL:settings options:@{} completionHandler:nil];
    }
}

@end

#pragma mark - Row builders (shared helpers)

static NSDictionary *FBPSwitchRow(NSString *key, NSString *title, NSString *desc, NSString *icon) {
    NSMutableDictionary *row = [@{ kRowType : kTypeSwitch, kRowKey : key,
                                   kRowTitle : title, kRowIcon : icon } mutableCopy];
    if (desc.length) row[kRowDesc] = desc;
    return row;
}
// A switch that asks for confirmation the moment it is turned on. `alertTitle` /
// `alertMessage` / `confirmButton` are the alert's text; cancelling leaves the
// switch off and writes nothing (see fbpToggleSwitch:).
static NSDictionary *FBPSwitchRowConfirm(NSString *key, NSString *title, NSString *desc,
                                         NSString *icon, NSString *alertTitle,
                                         NSString *alertMessage, NSString *confirmButton) {
    NSMutableDictionary *row = [FBPSwitchRow(key, title, desc, icon) mutableCopy];
    row[kRowConfirm] = @{ @"title"   : alertTitle   ?: @"",
                          @"message" : alertMessage ?: @"",
                          @"confirm" : confirmButton ?: @"" };
    return row;
}
static NSDictionary *FBPActionRow(NSString *action, NSString *title, NSString *desc,
                                  NSString *icon, BOOL danger) {
    NSMutableDictionary *row = [@{ kRowType : kTypeAction, kRowKey : action,
                                   kRowTitle : title, kRowIcon : icon } mutableCopy];
    if (desc.length) row[kRowDesc] = desc;
    if (danger) row[kRowDanger] = @YES;
    return row;
}
static NSDictionary *FBPInfoRow(NSString *title, NSString *value, NSString *icon, NSString *link) {
    NSMutableDictionary *row = [@{ kRowType : kTypeInfo, kRowTitle : title,
                                   kRowValue : value, kRowIcon : icon } mutableCopy];
    if (link.length) row[kRowLink] = link;
    return row;
}
static NSDictionary *FBPSection(NSString *footer, NSArray *rows) {
    NSMutableDictionary *s = [@{ kSecRows : rows } mutableCopy];
    if (footer.length) s[kSecFooter] = footer;
    return s;
}

/// A check's own sub-checks as rows, or nil when it has none. Used for the
/// entitlement list, where the page is the breakdown rather than a repeat.
static NSArray *FBPNotifyCheckRows(FBPNotifyCheck *check) {
    if (!check.children.count) return nil;
    NSMutableArray *rows = [NSMutableArray array];
    for (FBPNotifyCheck *child in check.children) {
        NSString *icon = @"questionmark.circle.fill";
        UIColor *tint = UIColor.systemGrayColor;
        if (child.state == FBPNotifyStatePass) {
            icon = @"checkmark.seal.fill";
            tint = UIColor.systemGreenColor;
        } else if (child.state == FBPNotifyStateFail) {
            icon = @"xmark.seal.fill";
            tint = UIColor.systemRedColor;
        }
        NSMutableDictionary *row =
            [FBPInfoRow(child.title, child.value, icon, nil) mutableCopy];
        row[kRowIconTint] = tint;
        // The entitlement's own key, so the page names what it actually read.
        row[kRowDesc] = child.detail;
        [rows addObject:row];
    }
    return rows;
}

/// The notification diagnostics, one row per check. A tick or a cross for the
/// icon, so the row that is wrong is the one the eye lands on; a check that
/// could not be answered says so rather than showing either.
static NSArray *FBPNotifyDiagnosticSections(void) {
    NSArray<FBPNotifyCheck *> *checks = [FBPNotifyDiagnostics checks];
    NSMutableArray *rows = [NSMutableArray array];
    for (FBPNotifyCheck *check in checks) {
        NSString *icon = @"questionmark.circle.fill";
        UIColor *tint = UIColor.systemGrayColor;
        if (check.state == FBPNotifyStatePass) {
            icon = @"checkmark.seal.fill";
            tint = UIColor.systemGreenColor;
        } else if (check.state == FBPNotifyStateFail) {
            icon = @"xmark.seal.fill";
            tint = UIColor.systemRedColor;
        }
        // The same status, repeated at the top of its own page so the
        // explanation below it has something to be about.
        NSMutableDictionary *statusRow =
            [FBPInfoRow(check.title, check.value, icon, nil) mutableCopy];
        statusRow[kRowIconTint] = tint;

        // The value goes on the second line rather than in the accessory: a
        // group identifier is far too long to sit beside the title, and the
        // trailing space belongs to the info glyph.
        [rows addObject:@{
            kRowType : kTypeCategory,
            kRowTitle : check.title,
            kRowDesc : check.value,
            kRowIcon : icon,
            kRowIconTint : tint,
            kRowGlyph : @"info.circle.fill",
            kRowCategory : @[ FBPSection(check.detail,
                                         FBPNotifyCheckRows(check) ?: @[ statusRow ]) ],
        }];
    }
    // The card ends where the checks end. One footer carries the page, under
    // the export row, rather than a line of prose between every card.
    NSString *footer = [NSString stringWithFormat:@"%@\n\n%@",
                                 [FBPNotifyDiagnostics summaryOf:checks],
                                 FBPL(@"footer.notifyexport")];
    NSMutableArray *actions = [NSMutableArray arrayWithObject:
        FBPActionRow(kActionNotifyExport, FBPL(@"row.notifyexport.title"),
                     FBPL(@"row.notifyexport.desc"), @"square.and.arrow.up", NO)];
#if FBP_DIAG
    // Deliberately not localized: a diagnostic build is ours, and a string
    // nobody outside this room reads does not belong in seventeen catalogs.
    [actions addObject:FBPActionRow(kActionNotifyTest, @"Send Test Notification",
                                    @"Posts one through the app's own notification centre.",
                                    @"bell.badge.fill", NO)];
#endif
    return @[
        FBPSection(nil, rows),
        FBPSection(footer, actions),
    ];
}

/// The "Request Permission" row: a title with a trailing pill that asks for (or
/// reports) add-only Photos access, so a save that Photos refused can be put
/// right from the Downloads page itself.
static NSDictionary *FBPPhotoPermissionRow(void) {
    return @{ kRowType : kTypeButton,
              kRowTitle : FBPL(@"download.permission.title"),
              kRowIcon : @"photo.badge.plus" };
}

/// The download manager row, with the number of running downloads as its
/// trailing value.
///
/// Built by its own function rather than inline because the count is read at
/// build time and the category list is rebuilt in -viewWillAppear, so walking
/// back into Settings from anywhere shows a current number.
static NSDictionary *FBPDownloadManagerRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionDownloads, FBPL(@"download.manager.title"),
                      FBPL(@"download.manager.rowDesc"), @"arrow.down.circle", NO) mutableCopy];

    NSUInteger active = FBPDownloadStore.shared.activeCount;
    if (active > 0) {
        row[kRowValue] = [NSString stringWithFormat:FBPL(@"download.manager.activeCount"),
                                                    (long)active];
    }
    return row;
}

// The "Choose video" row for livestream-from-video: its trailing value is the
// name of the video now chosen, or a prompt when none is set.
static NSDictionary *FBPLemLiveVideoRow(void) {
    NSMutableDictionary *row = [FBPActionRow(kActionLemLiveVideo, FBPL(@"row.lemlivevideopick.title"),
                                             FBPL(@"row.lemlivevideopick.desc"), @"film.fill", NO) mutableCopy];
    NSString *path = [FBPPrefs.shared stringForKey:FBPKeyLemLiveVideoPath];
    row[kRowValue] = path.length ? path.lastPathComponent : FBPL(@"row.lemlivevideopick.none");
    return row;
}

// The Facebook Plus unlock-method picker. Shows the current mode as its trailing
// value; tapping it opens an action sheet (see plusModeTapped).
static NSDictionary *FBPPlusModeRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionPlusMode, FBPL(@"row.plusmode.title"),
                      nil, @"crown.fill", NO) mutableCopy];
    BOOL trial = [[FBPPrefs.shared stringForKey:FBPKeyMetaPlusMode] isEqualToString:@"trial"];
    row[kRowValue] = trial ? FBPL(@"row.plusmode.trial") : FBPL(@"row.plusmode.direct");
    // The method only means something while Facebook Plus is on: with the
    // toggle off, every gate in FBPPlusHooks.xm declines whichever mode is
    // stored. Offering the picker there invites a change that does nothing, so
    // it is frozen instead — muted, and not tappable.
    if (!FBPEnabled(FBPKeyMetaPlus)) row[kRowDisabled] = @YES;
    return row;
}

// The automatic-sweep schedule. Shows the chosen setting as its trailing value;
// tapping it opens an action sheet (see presentCacheSchedulePicker).
static NSDictionary *FBPCacheScheduleRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionCacheSchedule, FBPL(@"row.cacheschedule.title"),
                      FBPL(@"row.cacheschedule.desc"), @"clock.arrow.circlepath", NO) mutableCopy];

    NSString *choice = [FBPPrefs.shared stringForKey:FBPKeyCacheSchedule];
    if ([choice isEqualToString:@"12"]) {
        row[kRowValue] = FBPL(@"row.cacheschedule.12h");
    } else if ([choice isEqualToString:@"24"]) {
        row[kRowValue] = FBPL(@"row.cacheschedule.24h");
    } else {
        row[kRowValue] = FBPL(@"row.cacheschedule.off");
    }
    // With the launch switch on, every launch already sweeps and the schedule
    // never gets a turn. Offering it there invites a change that does nothing,
    // so it is frozen instead — muted, and not tappable.
    if (FBPEnabled(FBPKeyAutoClearCache)) row[kRowDisabled] = @YES;
    return row;
}

// One count row: the stored text as its value, kept verbatim, so "1 triệu", "10.234"
// and "10K" all work.
static NSDictionary *FBPFakeFollowersTextRow(NSString *action, NSString *key,
                                             NSString *title, NSString *icon) {
    NSMutableDictionary *row = [FBPActionRow(action, title, nil, icon, NO) mutableCopy];
    NSString *value = [[FBPPrefs.shared stringForKey:key]
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    row[kRowValue] = value.length ? value : FBPL(@"row.fakefollowers.notset");
    return row;
}

// The badge's symbol.
static NSDictionary *FBPVerifiedBadgeTextRow(NSString *action, NSString *key,
                                             NSString *title, NSString *desc,
                                             NSString *icon) {
    NSMutableDictionary *row =
        [FBPActionRow(action, title, desc, icon, NO) mutableCopy];
    NSString *value = [[FBPPrefs.shared stringForKey:key]
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    row[kRowValue] = value.length ? value : FBPL(@"row.fakeverified.notset");
    return row;
}

// Whose name the badge goes beside. It is read from the person's own profile; typing one
// is only for a phone where that did not work.
static NSDictionary *FBPLemOwnNameRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionLemOwnName, FBPL(@"row.lemownname.title"), FBPL(@"row.lemownname.desc"),
                      @"person.text.rectangle.fill", NO) mutableCopy];
    row[kRowValue] = LEMOwnName() ?: FBPL(@"row.lemownname.waiting");
    return row;
}

// One LEM mod numeric row (badge lift / size offset), stored as double.
static NSDictionary *FBPVerifiedBadgeNumberRow(NSString *action, NSString *key,
                                               NSString *title, NSString *desc,
                                               NSString *icon) {
    NSMutableDictionary *row =
        [FBPActionRow(action, title, desc, icon, NO) mutableCopy];
    double value = [FBPPrefs.shared doubleForKey:key];
    row[kRowValue] = [NSString stringWithFormat:@"%g", value];
    if (!FBPEnabled(FBPKeyFakeVerifiedBadge)) row[kRowDisabled] = @YES;
    return row;
}

// Badge colour picker row: trailing value is the stored colour name.
static NSDictionary *FBPVerifiedBadgeColorRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionFakeVerifiedColor, FBPL(@"row.fakeverifiedcolor.title"),
                      FBPL(@"row.fakeverifiedcolor.desc"), @"paintpalette.fill", NO) mutableCopy];
    NSString *color = [FBPPrefs.shared stringForKey:FBPKeyFakeVerifiedColor];
    if (![color isEqualToString:@"blue"] && ![color isEqualToString:@"gold"] &&
        ![color isEqualToString:@"pink"] && ![color isEqualToString:@"custom"] &&
        ![color isEqualToString:@"rainbow"]) {
        color = @"blue";
    }
    row[kRowValue] = FBPL([@"row.fakeverifiedcolor." stringByAppendingString:color]);
    if (!FBPEnabled(FBPKeyFakeVerifiedBadge)) row[kRowDisabled] = @YES;
    return row;
}

// One LEM mod custom-colour row (badge / tick / name): trailing value
// is the stored "#RRGGBB" hex; tapping opens the colour chooser
// (presets, the iOS colour picker, or a typed hex). Frozen while the
// feature it colours is off or not in custom mode.
static NSDictionary *FBPLemCustomColorRow(NSString *action, NSString *key,
                                          NSString *title, NSString *desc,
                                          BOOL frozen) {
    NSMutableDictionary *row =
        [FBPActionRow(action, title, desc, @"paintpalette.fill", NO) mutableCopy];
    NSString *hex = [[FBPPrefs.shared stringForKey:key]
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    row[kRowValue] = hex.length ? hex : FBPL(@"row.fakeverified.notset");
    if (frozen) row[kRowDisabled] = @YES;
    return row;
}

// Own-name colour mode row: Mặc định / Cầu vồng / Tùy chỉnh. Not
// frozen by the badge toggle — the name colour stands on its own.
static NSDictionary *FBPLemNameColorModeRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionLemNameColorMode, FBPL(@"row.lemnamecolor.title"),
                      FBPL(@"row.lemnamecolor.desc"), @"textformat", NO) mutableCopy];
    NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLemNameColorMode];
    if (!mode || ![LEMColorModes() containsObject:mode]) {
        mode = @"default";
    }
    row[kRowValue] = FBPL([@"row.lemnamecolor." stringByAppendingString:mode]);
    return row;
}


// The LEM mod page: what one turns on, then how it looks, then the rare things. A row
// that would do nothing is left out rather than shown grey.
static NSDictionary *FBPLemWordsRow(void) {
    NSMutableDictionary *row = [FBPActionRow(kActionLemWords, FBPL(@"row.lemwords.title"), FBPL(@"row.lemwords.desc"),
                                             @"text.badge.xmark", NO) mutableCopy];
    NSUInteger count = LEMWordsFromText([FBPPrefs.shared stringForKey:FBPKeyLemHiddenWords]).count;
    row[kRowValue] = count ? [NSString stringWithFormat:@"%lu", (unsigned long)count] : FBPL(@"row.lemwords.none");
    return row;
}

static NSDictionary *lemFontRow(NSString *action, NSString *key, NSString *title) {
    NSMutableDictionary *row = [FBPActionRow(action, title, nil, @"textformat", NO) mutableCopy];
    NSString *family = [FBPPrefs.shared stringForKey:key];
    row[kRowValue] = family.length ? family : FBPL(@"fonts.default");
    return row;
}

static NSArray<NSDictionary *> *FBPLemSections(void) {
    BOOL badge = FBPEnabled(FBPKeyFakeVerifiedBadge);
    BOOL counts = FBPEnabled(FBPKeyFakeFollowers);
    BOOL advanced = FBPEnabled(FBPKeyLemBadgeAdvanced);
    NSString *(^stored)(NSString *) = ^(NSString *key) { return [FBPPrefs.shared stringForKey:key] ?: @""; };

    NSMutableArray *profile = [NSMutableArray array];
    [profile addObject:FBPSwitchRow(FBPKeyFakeVerifiedBadge, FBPL(@"row.fakeverified.title"), FBPL(@"row.fakeverified.desc"), @"checkmark.seal.fill")];
    [profile addObject:FBPSwitchRow(FBPKeyFakeFollowers, FBPL(@"row.fakefollowers.title"), FBPL(@"row.fakefollowers.desc"), @"person.2.fill")];
    if (counts) {
        [profile addObject:FBPFakeFollowersTextRow(kActionFakeFollowerCount, FBPKeyFakeFollowerCount,
                                                   FBPL(@"row.fakefollowercount.title"), @"person.crop.circle.badge.plus")];
        [profile addObject:FBPFakeFollowersTextRow(kActionFakeFollowingCount, FBPKeyFakeFollowingCount,
                                                   FBPL(@"row.fakefollowingcount.title"), @"person.crop.circle.badge.checkmark")];
    }

    NSMutableArray *look = [NSMutableArray array];
    if (badge) {
        [look addObject:FBPVerifiedBadgeColorRow()];
        if ([stored(FBPKeyFakeVerifiedColor) isEqualToString:@"custom"])
            [look addObject:FBPLemCustomColorRow(kActionFakeVerifiedCustomColor, FBPKeyFakeVerifiedCustomColor,
                                                 FBPL(@"row.fakeverifiedcustomcolor.title"), nil, NO)];
    }
    NSMutableDictionary *frame = [FBPActionRow(kActionLemFrame, FBPL(@"row.lemframe.title"), FBPL(@"row.lemframe.desc"),
                                               @"person.crop.circle.dashed", NO) mutableCopy];
    frame[kRowValue] = FBPL([@"row.lemframe." stringByAppendingString:LEMFrameStyle()]);
    [look addObject:frame];
    [look addObject:FBPFakeFollowersTextRow(kActionLemTitle, FBPKeyLemTitle, FBPL(@"row.lemtitle.title"), @"rosette")];
    if ([stored(FBPKeyLemTitle) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) {
        NSMutableDictionary *plate = [FBPActionRow(kActionLemPlate, FBPL(@"row.lemplate.title"), FBPL(@"row.lemplate.desc"), @"seal.fill", NO) mutableCopy];
        plate[kRowValue] = FBPL([@"row.lemplate." stringByAppendingString:LEMPlateStyle()]);
        [look addObject:plate];
        [look addObject:lemFontRow(kActionLemTitleFont, FBPKeyLemTitleFont, FBPL(@"row.lemtitlefont.title"))];
        NSMutableDictionary *ink = [FBPActionRow(kActionLemTitleColor, FBPL(@"row.lemtitlecolor.title"), nil, @"paintbrush.fill", NO) mutableCopy];
        NSString *inkMode = stored(FBPKeyLemTitleColor);
        BOOL own = ![inkMode isEqualToString:@"custom"] && [LEMColorModes() containsObject:inkMode];
        ink[kRowValue] = own ? FBPL([@"row.lemnamecolor." stringByAppendingString:inkMode]) : FBPL(@"row.lemtitlecolor.plate");
        [look addObject:ink];
        [look addObject:FBPSwitchRow(FBPKeyLemTitleShimmer, FBPL(@"row.lemtitleshimmer.title"), nil, @"sparkles")];
    }
    [look addObject:FBPLemNameColorModeRow()];
    if ([stored(FBPKeyLemNameColorMode) isEqualToString:@"custom"])
        [look addObject:FBPLemCustomColorRow(kActionLemNameCustomColor, FBPKeyLemNameCustomColor,
                                             FBPL(@"row.lemnamecustomcolor.title"), nil, NO)];
    [look addObject:lemFontRow(kActionLemNameFont, FBPKeyLemNameFont, FBPL(@"row.lemnamefont.title"))];
    [look addObject:FBPSwitchRow(FBPKeyLemNameShimmer, FBPL(@"row.lemnameshimmer.title"), FBPL(@"row.lemnameshimmer.desc"), @"sparkles")];

    NSMutableArray *logo = [NSMutableArray array];
    [logo addObject:FBPFakeFollowersTextRow(kActionLemLogoText, FBPKeyLemLogoText, FBPL(@"row.lemlogotext.title"), @"character.cursor.ibeam")];
    NSString *logoMode = stored(FBPKeyLemLogoColor);
    if (![LEMColorModes() containsObject:logoMode]) logoMode = @"default";
    NSMutableDictionary *logoColor = [FBPActionRow(kActionLemLogoColor, FBPL(@"row.lemlogocolor.title"), nil, @"paintbrush.fill", NO) mutableCopy];
    logoColor[kRowValue] = FBPL([@"row.lemnamecolor." stringByAppendingString:logoMode]);
    [logo addObject:logoColor];
    if ([logoMode isEqualToString:@"custom"])
        [logo addObject:FBPLemCustomColorRow(kActionLemLogoCustomColor, FBPKeyLemLogoCustomColor, FBPL(@"row.lemlogocustom.title"), nil, NO)];
    if (stored(FBPKeyLemLogoText).length) [logo addObject:lemFontRow(kActionLemLogoFont, FBPKeyLemLogoFont, FBPL(@"row.lemlogofont.title"))];
    [logo addObject:FBPSwitchRow(FBPKeyLemLogoShimmer, FBPL(@"row.lemlogoshimmer.title"), FBPL(@"row.lemlogoshimmer.desc"), @"sparkles")];

    NSString *textMode = stored(FBPKeyLemTextColor);
    if (![LEMColorModes() containsObject:textMode]) textMode = @"default";
    NSMutableDictionary *textColor = [FBPActionRow(kActionLemTextColor, FBPL(@"row.lemtextcolor.title"), nil, @"paintpalette.fill", NO) mutableCopy];
    textColor[kRowValue] = FBPL([@"row.lemnamecolor." stringByAppendingString:textMode]);
    NSMutableArray *text = [NSMutableArray arrayWithObjects:lemFontRow(kActionLemAllFont, FBPKeyFont, FBPL(@"row.lemallfont.title")), textColor, nil];
    if ([textMode isEqualToString:@"custom"])
        [text addObject:FBPLemCustomColorRow(kActionLemTextCustomColor, FBPKeyLemTextCustomColor, FBPL(@"row.lemtextcustom.title"), nil, NO)];

    NSString *seasonMode = stored(FBPKeyLemSeason);
    if (![seasonMode isEqualToString:@"auto"] && ![LEMSeasons() containsObject:seasonMode]) seasonMode = @"off";
    NSMutableDictionary *seasonRow = [FBPActionRow(kActionLemSeason, FBPL(@"row.lemseason.title"), FBPL(@"row.lemseason.desc"), @"leaf.fill", NO) mutableCopy];
    seasonRow[kRowValue] = FBPL([@"row.lemseason." stringByAppendingString:seasonMode]);
    NSMutableArray *season = [NSMutableArray arrayWithObject:seasonRow];
    [season addObject:FBPActionRow(@"lemPhotoPick", @"Chọn ảnh nền cá nhân", @"Chọn từ thư viện. Giữ màu và hiệu ứng của theme. Nếu chưa chọn theme, tự bật theo mùa.", @"photo.on.rectangle", NO)];
    if ([FBPPrefs.shared stringForKey:@"lemPhotoID"].length) {
        [season addObject:FBPSwitchRow(@"lemPhotoOn", @"Dùng ảnh cá nhân", @"Tắt để trở về nền của theme.", @"photo")];
        [season addObject:FBPActionRow(@"lemPhotoClear", @"Xóa ảnh nền đã lưu", @"Chỉ xóa bản sao trong LEM.", @"trash", YES)];
    }
    [season addObject:FBPSwitchRow(@"lemTouch", @"Hiệu ứng chạm", @"Vòng sáng theo màu theme. Tôn trọng Giảm chuyển động.", @"hand.tap.fill")];
    [season addObject:FBPSwitchRow(@"lemShake", @"Lắc máy che nội dung", @"Lắc để che Facebook. Chạm để hiện lại. Âm thanh vẫn phát.", @"eye.slash.fill")];
    [season addObject:FBPSwitchRow(@"lemAutoReels", @"Tự chuyển Reels", @"Chuyển sang thước phim kế tiếp khi xem hết.", @"arrow.down.circle.fill")];
    [season addObject:FBPSwitchRow(@"lemQuick", @"LEM Quick Menu", @"Kéo nút nổi đến mép màn hình. Chạm để mở phím tắt.", @"sparkles")];
    if (![seasonMode isEqualToString:@"off"]) {
        BOOL pictured = !LEMThemeIsPlain(seasonMode);
        if (pictured || [FBPPrefs.shared stringForKey:@"lemPhotoID"].length) [season addObject:@{ kRowType : kTypeSlider, kRowKey : FBPKeyLemSeasonClear, kRowTitle : FBPL(@"row.lemseasonshade.title"),
                             kRowDesc : FBPL(@"row.lemseasonshade.desc"), kRowIcon : @"circle.lefthalf.filled" }];
        [season addObject:FBPActionRow(kActionLemSeasonAll, FBPL(@"row.lemseasonall.title"), FBPL(@"row.lemseasonall.desc"), @"wand.and.stars", NO)];
        [season addObject:FBPSwitchRow(FBPKeyLemSeasonButtons, FBPL(@"row.lemseasonbuttons.title"), FBPL(@"row.lemseasonbuttons.desc"), @"hand.thumbsup.fill")];
        if (pictured) [season addObject:FBPSwitchRow(FBPKeyLemSeasonFall, FBPL(@"row.lemseasonfall.title"), FBPL(@"row.lemseasonfall.desc"), @"wind")];
    }

    NSMutableArray *rare = [NSMutableArray array];
    [rare addObject:FBPSwitchRow(FBPKeyLemBadgeAdvanced, FBPL(@"row.lembadgeadvanced.title"), FBPL(@"row.lembadgeadvanced.desc"), @"slider.horizontal.3")];
    if (advanced) {
        [rare addObject:FBPLemOwnNameRow()];
        if (badge) {
            [rare addObject:FBPVerifiedBadgeNumberRow(kActionFakeVerifiedSize, FBPKeyFakeVerifiedSizeOffset,
                                                      FBPL(@"row.fakeverifiedsize.title"), FBPL(@"row.fakeverifiedsize.desc"),
                                                      @"arrow.up.left.and.arrow.down.right.circle.fill")];
            [rare addObject:FBPVerifiedBadgeNumberRow(kActionFakeVerifiedLift, FBPKeyFakeVerifiedLift,
                                                      FBPL(@"row.fakeverifiedlift.title"), FBPL(@"row.fakeverifiedlift.desc"),
                                                      @"arrow.up.circle.fill")];
            [rare addObject:FBPLemCustomColorRow(kActionFakeVerifiedTickColor, FBPKeyFakeVerifiedTickColor,
                                                 FBPL(@"row.fakeverifiedtickcolor.title"), FBPL(@"row.fakeverifiedtickcolor.desc"), NO)];
            [rare addObject:FBPVerifiedBadgeTextRow(kActionFakeVerifiedIcon, FBPKeyFakeVerifiedIcon,
                                                    FBPL(@"row.fakeverifiedicon.title"), FBPL(@"row.fakeverifiedicon.desc"),
                                                    @"star.circle.fill")];
        }
    }

    return @[
        FBPSection(nil, @[
            FBPActionRow(kActionLemAnalysis, FBPL(@"row.analysis.title"), FBPL(@"row.analysis.desc"), @"person.2.circle.fill", NO),
        ]),
        FBPSection(FBPL(@"footer.lemseason"), season),
        FBPSection(FBPL(@"footer.lemtext"), text),
        FBPSection(FBPL(LEMOwnName() ? @"footer.lemprofile" : @"footer.lemprofile.first"), profile),
        FBPSection(nil, look),
        FBPSection(FBPL(@"footer.lemlogo"), logo),
        FBPSection(FBPL(@"footer.lemglass"), @[
            FBPSwitchRow(FBPKeyLemGlassButtons, FBPL(@"row.lemglassbuttons.title"), FBPL(@"row.lemglassbuttons.desc"), @"circle.circle"),
            FBPSwitchRow(FBPKeyLemGlassReels, FBPL(@"row.lemglassreels.title"), FBPL(@"row.lemglassreels.desc"), @"play.rectangle.fill"),
            FBPSwitchRow(FBPKeyLemGlassMenu, FBPL(@"row.lemglassmenu.title"), FBPL(@"row.lemglassmenu.desc"), @"sidebar.left"),
            FBPSwitchRow(FBPKeyLemGlassComposer, FBPL(@"row.lemglasscomposer.title"), FBPL(@"row.lemglasscomposer.desc"), @"text.bubble.fill"),
        ]),
        FBPSection(FBPL(@"footer.lemextras"), @[
            FBPLemWordsRow(),
            FBPSwitchRow(FBPKeyLemKeepSpeed, FBPL(@"row.lemspeed.title"), FBPL(@"row.lemspeed.desc"), @"speedometer"),
            FBPSwitchRow(FBPKeyLemPhotoHD, FBPL(@"row.lemphotohd.title"), FBPL(@"row.lemphotohd.desc"), @"photo.fill"),
            FBPSwitchRow(FBPKeyLemVideoHD, FBPL(@"row.lemvideohd.title"), FBPL(@"row.lemvideohd.desc"), @"video.fill"),
            FBPSwitchRow(FBPKeyLemHideTyping, FBPL(@"row.lemtyping.title"), FBPL(@"row.lemtyping.desc"), @"ellipsis.bubble.fill"),
        ]),
        FBPSection(FBPL(@"footer.lemlive"), @[
            FBPSwitchRow(FBPKeyLemLiveVideo, FBPL(@"row.lemlivevideo.title"), FBPL(@"row.lemlivevideo.desc"), @"dot.radiowaves.left.and.right"),
            FBPLemLiveVideoRow(),
        ]),
        FBPSection(FBPL(@"footer.hideosnotice"), @[
            FBPSwitchRow(FBPKeyHideAppNotice, FBPL(@"row.hideappnotice.title"), FBPL(@"row.hideappnotice.desc"), @"arrow.down.app.fill"),
            FBPSwitchRow(FBPKeyHideOSNotice, FBPL(@"row.hideosnotice.title"), FBPL(@"row.hideosnotice.desc"), @"iphone.slash"),
        ]),
        FBPSection(nil, rare),
    ];
}

/// YES when turning this switch changes whether *other* rows are usable, so the
/// table has to be redrawn rather than just the switch moved.
static BOOL FBPRowGatesOtherRows(NSString *key) {
    return [key isEqualToString:FBPKeyMetaPlus] ||
           [key isEqualToString:FBPKeyAutoClearCache] ||
           [key isEqualToString:FBPKeyFakeFollowers] ||
           [key isEqualToString:FBPKeyFakeVerifiedBadge] ||
           [key isEqualToString:FBPKeyLemBadgeAdvanced];
}

#pragma mark - Category definitions

/// The categories as written: each has a title, summary, menu glyph, and the
/// grouped sections shown on its own page. Read through FBPCategories(), which
/// decides the order they are shown in.
static NSArray<NSDictionary *> *FBPCategoryCatalog(void) {
    return @[
        @{ kRowTitle : FBPL(@"cat.ads.title"), kRowDesc : FBPL(@"cat.ads.summary"),
           kRowIcon : @"ads", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoAds, FBPL(@"row.noads.title"), FBPL(@"row.noads.desc"), @"ads"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoRecs, FBPL(@"row.norecs.title"), FBPL(@"row.norecs.desc"), @"magic"),
                FBPSwitchRow(FBPKeyNoThreads, FBPL(@"row.nothreads.title"), FBPL(@"row.nothreads.desc"), @"at"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoPYMK, FBPL(@"row.nopymk.title"), nil, @"people"),
                FBPSwitchRow(FBPKeyNoGroupSuggestions, FBPL(@"row.nogroups.title"), nil, @"group"),
                FBPSwitchRow(FBPKeyNoSuggestedPages, FBPL(@"row.nosuggestedpages.title"), nil, @"group"),
                FBPSwitchRow(FBPKeyNoSurveys, FBPL(@"row.nosurveys.title"), FBPL(@"row.nosurveys.desc"), @"magic"),
                FBPSwitchRow(FBPKeyNoAILabels, FBPL(@"row.noailabels.title"), FBPL(@"row.noailabels.desc"), @"magic"),
                FBPSwitchRow(FBPKeyKeepFeedPosition, FBPL(@"row.keepfeedposition.title"), FBPL(@"row.keepfeedposition.desc"), @"eye"),
                FBPSwitchRow(FBPKeyNoAutoRefresh, FBPL(@"row.noautorefresh.title"), FBPL(@"row.noautorefresh.desc"), @"eye"),
                FBPSwitchRow(FBPKeyNoSeenPosts, FBPL(@"row.noseenposts.title"), FBPL(@"row.noseenposts.desc"), @"eye"),
                FBPSwitchRow(FBPKeyNoTelemetry, FBPL(@"row.notelemetry.title"), FBPL(@"row.notelemetry.desc"), @"eye"),
                FBPSwitchRow(FBPKeyNoWatchHistory, FBPL(@"row.nowatchhistory.title"), FBPL(@"row.nowatchhistory.desc"), @"reels"),
                FBPSwitchRow(FBPKeyNoCommentProductBanner, FBPL(@"row.nocommentbanner.title"), FBPL(@"row.nocommentbanner.desc"), @"ads"),
                FBPSwitchRow(FBPKeyNoCommentEmojiBar, FBPL(@"row.nocommentemojibar.title"), FBPL(@"row.nocommentemojibar.desc"), @"ads"),
                FBPSwitchRow(FBPKeyAllComments, FBPL(@"row.allcomments.title"), FBPL(@"row.allcomments.desc"), @"eye"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.reels.title"), kRowDesc : FBPL(@"cat.reels.summary"),
           kRowIcon : @"reels", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoReels, FBPL(@"row.noreels.title"), nil, @"reels"),
                FBPSwitchRow(FBPKeyNoReelsRecommended, FBPL(@"row.noreelsrecommended.title"), FBPL(@"row.noreelsrecommended.desc"), @"reels"),
                FBPSwitchRow(FBPKeyNoReelsSearchBar, FBPL(@"row.noreelssearchbar.title"), FBPL(@"row.noreelssearchbar.desc"), @"reels"),
                FBPSwitchRow(FBPKeyNoReelsCards, FBPL(@"row.noreelscards.title"), FBPL(@"row.noreelscards.desc"), @"reels"),
                FBPSwitchRow(FBPKeyNoReelsFollow, FBPL(@"row.noreelsfollow.title"), FBPL(@"row.noreelsfollow.desc"), @"reels"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyReelsPiPEnabled, FBPL(@"row.reelspip.title"), FBPL(@"row.reelspip.desc"), @"pip.enter"),
                FBPSwitchRow(FBPKeyReelsCinema, FBPL(@"row.reelscinema.title"), FBPL(@"row.reelscinema.desc"), @"reels"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.confirm.title"), kRowDesc : FBPL(@"cat.confirm.summary"),
           kRowIcon : @"alert", kRowCategory : @[
            FBPSection(FBPL(@"footer.confirm"), @[
                FBPSwitchRow(FBPKeyFeedLike, FBPL(@"row.feedlike.title"), FBPL(@"row.feedlike.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmComment, FBPL(@"row.confirmcomment.title"), FBPL(@"row.confirmcomment.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmShare, FBPL(@"row.confirmshare.title"), FBPL(@"row.confirmshare.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmPost, FBPL(@"row.confirmpost.title"), FBPL(@"row.confirmpost.desc"), @"alert"),
                FBPSwitchRow(FBPKeyConfirmFriend, FBPL(@"row.confirmfriend.title"), FBPL(@"row.confirmfriend.desc"), @"people"),
                FBPSwitchRow(FBPKeyConfirmFollow, FBPL(@"row.confirmfollow.title"), FBPL(@"row.confirmfollow.desc"), @"group"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.stories.title"), kRowDesc : FBPL(@"cat.stories.summary"),
           kRowIcon : @"incognito", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoMainStories, FBPL(@"row.nomainstories.title"), FBPL(@"row.nomainstories.desc"), @"incognito"),
                FBPSwitchRow(FBPKeyNoStories, FBPL(@"row.nostories.title"), FBPL(@"row.nostories.desc"), @"incognito"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAnonymousStories, FBPL(@"row.anonstories.title"), FBPL(@"row.anonstories.desc"), @"incognito"),
                FBPSwitchRow(FBPKeyNoAutoNext, FBPL(@"row.noautonext.title"), nil, @"reels"),
                FBPSwitchRow(FBPKeyNoStoryPYMK, FBPL(@"row.nostorypymk.title"), FBPL(@"row.nostorypymk.desc"), @"people"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.downloads.title"), kRowDesc : FBPL(@"cat.downloads.summary"),
           kRowIcon : @"download", kRowCategory : @[
            // The manager sits at the top of the category, above the switches
            // that decide whether downloads happen at all: it is the one row
            // here the user comes back to repeatedly rather than sets once.
            FBPSection(nil, @[
                FBPDownloadManagerRow(),
                FBPPhotoPermissionRow(),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyReelsDownloaderEnabled, FBPL(@"row.downloadreels.title"), FBPL(@"row.downloadreels.desc"), @"download"),
                FBPSwitchRow(FBPKeyStoryDownloaderEnabled, FBPL(@"row.downloadstories.title"), FBPL(@"row.downloadstories.desc"), @"download"),
                FBPSwitchRow(FBPKeyDownloadQualityPicker, FBPL(@"row.downloadquality.title"), FBPL(@"row.downloadquality.desc"), @"arrow.down.circle"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.appearance.title"), kRowDesc : FBPL(@"cat.appearance.summary"),
           kRowIcon : @"magic", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyOLED, FBPL(@"row.oled.title"), FBPL(@"row.oled.desc"), @"moon.fill"),
                FBPSwitchRow(FBPKeyOLEDDividers, FBPL(@"row.oleddividers.title"), FBPL(@"row.oleddividers.desc"), @"rectangle.split.1x2"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyGlassTabBar, FBPL(@"row.glasstabbar.title"), FBPL(@"row.glasstabbar.desc"), @"circle.hexagongrid"),
                FBPSwitchRow(FBPKeyDisableHDR, FBPL(@"row.disablehdr.title"), FBPL(@"row.disablehdr.desc"), @"sun.max"),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionAppIcon, FBPL(@"row.appicon.title"), FBPL(@"row.appicon.desc"), @"app.badge.fill", NO),
                FBPActionRow(kActionFonts, FBPL(@"row.fonts.title"), FBPL(@"row.fonts.desc"), @"textformat", NO),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.sidebar.title"), kRowDesc : FBPL(@"cat.sidebar.summary"),
           kRowIcon : @"line.3.horizontal", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyHideSidebarUpgrades, FBPL(@"row.hidesidebarupgrades.title"), nil, @"line.3.horizontal"),
                FBPSwitchRow(FBPKeyHideSidebarAlsoFromMeta, FBPL(@"row.hidesidebaralsometa.title"), nil, @"line.3.horizontal"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.plus.title"), kRowDesc : FBPL(@"cat.plus.summary"),
           kRowIcon : @"crown.fill", kRowCategory : @[
            FBPSection(FBPL(@"footer.metaplus"), @[
                FBPSwitchRowConfirm(FBPKeyMetaPlus, FBPL(@"row.metaplus.title"),
                                    nil, @"crown.fill",
                                    FBPL(@"alert.metaplus.title"),
                                    FBPL(@"alert.metaplus.message"),
                                    FBPL(@"alert.metaplus.confirm")),
            ]),
            FBPSection(FBPL(@"footer.plusmode"), @[
                FBPPlusModeRow(),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.lemmod.title"), kRowDesc : FBPL(@"cat.lemmod.summary"),
           kRowIcon : @"checkmark.seal.fill", kRowCategory : FBPLemSections() },
        @{ kRowTitle : FBPL(@"cat.general.title"), kRowDesc : FBPL(@"cat.general.summary"),
           kRowIcon : @"setting", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAudioFocus, FBPL(@"row.audiofocus.title"), FBPL(@"row.audiofocus.desc"), @"speaker.wave.2.fill"),
                FBPSwitchRow(FBPKeyLinksInSafari, FBPL(@"row.linksinsafari.title"), FBPL(@"row.linksinsafari.desc"), @"safari.fill"),
                FBPActionRow(kActionLanguage, FBPL(@"row.language.title"), nil, @"globe", NO),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAutoClearCache, FBPL(@"row.autoclear.title"), nil, @"arrow.triangle.2.circlepath"),
                FBPCacheScheduleRow(),
                FBPActionRow(kActionClearCache, FBPL(@"row.clearcache.title"), nil, @"trash.fill", NO),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionLicence, FBPL(@"menu.licence"), FBPL(@"menu.licence.desc"), @"doc.text", NO),
                FBPActionRow(kActionWelcome, FBPL(@"row.welcome.title"), nil, @"hand.wave.fill", NO),
                FBPActionRow(kActionReset, FBPL(@"row.reset.title"), nil, @"arrow.counterclockwise", YES),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.notify.title"), kRowDesc : FBPL(@"cat.notify.summary"),
           kRowIcon : @"bell.badge.fill",
           kRowCategory : [@[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNotifFlatList, FBPL(@"row.notifunfold.title"),
                             FBPL(@"row.notifunfold.desc"), @"list.bullet"),
                FBPSwitchRow(FBPKeyNotifNewestFirst, FBPL(@"row.notifnewest.title"),
                             FBPL(@"row.notifnewest.desc"), @"arrow.up.arrow.down"),
            ]),
           ] arrayByAddingObjectsFromArray:FBPNotifyDiagnosticSections()] },
        @{ kRowTitle : FBPL(@"cat.logs.title"), kRowDesc : FBPL(@"cat.logs.summary"),
           kRowIcon : @"ladybug.fill", kRowCategory : @[
            FBPSection(nil, @[
                FBPInfoRow(FBPL(@"logs.recordedlines"),
                           [NSString stringWithFormat:@"%lu", (unsigned long)FBPLogLineCount()],
                           @"doc.text", nil),
                FBPSwitchRow(FBPKeyLogsKeep, FBPL(@"row.logskeep.title"),
                             FBPL(@"row.logskeep.desc"), @"tray.and.arrow.down.fill"),
#if FBP_DIAG
                FBPSwitchRow(FBPKeyOLEDGreyDiag, FBPL(@"row.oledgreydiag.title"),
                             FBPL(@"row.oledgreydiag.desc"), @"ladybug.fill"),
                FBPSwitchRow(FBPKeyLogFeedUnits, FBPL(@"row.logfeedunits.title"),
                             FBPL(@"row.logfeedunits.desc"), @"ladybug.fill"),
                FBPSwitchRow(FBPKeyLogKeychain, FBPL(@"row.logkeychain.title"),
                             FBPL(@"row.logkeychain.desc"), @"ladybug.fill"),
#endif
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionLogExport, FBPL(@"row.logexport.title"),
                             FBPL(@"row.logexport.desc"), @"square.and.arrow.up", NO),
                FBPActionRow(kActionLogClear, FBPL(@"row.logclear.title"),
                             FBPL(@"row.logclear.desc"), @"trash.fill", NO),
            ]),
        ]},
    ];
}

/// The categories in the order the menu shows them: alphabetical by the title
/// the user is actually reading, rather than the order they happen to be
/// written in above.
///
/// Ordered here and not by reordering the catalog, because the catalog is
/// written in the order the features were built. The order below is the one
/// the page should read in: what the app shows you, then what it asks and
/// tells you, then what you keep, then how it looks, and the housekeeping
/// last. Alphabetical put Appearance above Ads and Logs in the middle, which
/// is an order nobody chose.
///
/// Keyed on the glyph rather than the title, because titles are translated and
/// a fixed order must not depend on the language. A category missing from the
/// list below sorts to the end rather than disappearing.
///
/// Nothing depends on the position: a pushed page is matched back to its
/// category by glyph (see -reloadCurrentCategory), never by index.
static NSArray<NSDictionary *> *FBPCategories(void) {
    static NSArray<NSString *> *order;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        order = @[
            @"checkmark.seal.fill",  // LEM mod
            @"ads",                  // what the feed shows you
            @"reels",
            @"incognito",            // stories
            @"alert",                // what it asks before acting
            @"bell.badge.fill",      // what it tells you
            @"download",             // what you keep
            @"magic",                // how it looks
            @"line.3.horizontal",    // sidebar
            @"crown.fill",           // the subscription preview
            @"setting",              // general
            @"ladybug.fill",         // diagnostics, last
        ];
    });

    return [FBPCategoryCatalog() sortedArrayUsingComparator:
        ^NSComparisonResult(NSDictionary *first, NSDictionary *second) {
        NSUInteger left = [order indexOfObject:first[kRowIcon]];
        NSUInteger right = [order indexOfObject:second[kRowIcon]];
        if (left == right) return NSOrderedSame;
        return left < right ? NSOrderedAscending : NSOrderedDescending;
    }];
}

#pragma mark - The licence

/// GPL-3.0 asks a program with a menu to say in it whose it is, that there is no warranty,
/// and that it may be passed on (section 5d). Without links, away from the main page.
static void LEMShowLicence(UINavigationController *nav) {
    UIViewController *page = [UIViewController new];
    page.title = FBPL(@"menu.licence");
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    page.view.backgroundColor = FBPPanelColor();
    UITextView *words = [[UITextView alloc] initWithFrame:page.view.bounds];
    words.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    words.editable = NO;
    words.alwaysBounceVertical = YES;
    words.backgroundColor = UIColor.clearColor;
    words.textColor = [UIColor colorWithWhite:1 alpha:0.82];
    words.font = FBPFont(15, UIFontWeightRegular);
    words.textContainerInset = UIEdgeInsetsMake(14, 14, 30, 14);
    words.text = FBPL(@"menu.licence.text");
    [page.view addSubview:words];
    [nav pushViewController:page animated:YES];
}

#pragma mark - Category detail page

@interface FBPSettingsDetailController : FBPTableController <UIColorPickerViewControllerDelegate>
- (instancetype)initWithCategory:(NSDictionary *)category;
@end

@implementation FBPSettingsDetailController {
    NSDictionary *_category;
    NSArray<NSDictionary *> *_sections;
    NSString *_lemColorKey; // pref key the iOS colour picker is editing
    LEMProfilePreview *_preview; // on the page of LEM mod
}

- (instancetype)initWithCategory:(NSDictionary *)category {
    if ((self = [super init])) {
        _category = category;
        _sections = category[kRowCategory];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _category[kRowTitle];
    if (![_category[kRowIcon] isEqualToString:@"checkmark.seal.fill"]) return;
    _preview = [[LEMProfilePreview alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, LEMProfilePreview.height)];
    __weak typeof(self) weakSelf = self;
    _preview.onSection = ^(NSInteger section) {
        UITableView *table = weakSelf.tableView;
        if (section < table.numberOfSections && [table numberOfRowsInSection:section])
            [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:section] atScrollPosition:UITableViewScrollPositionTop animated:YES];
    };
    self.tableView.tableHeaderView = _preview;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_preview) [self lemFitHead:LEMProfilePreview.height];
}

- (void)lemSettingsMoved {
    [super lemSettingsMoved];
    [_preview refresh];
}

- (NSArray<NSDictionary *> *)rowsInSection:(NSInteger)section {
    return _sections[section][kSecRows];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self rowsInSection:section].count;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return _sections[section][kSecFooter];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    [self configureCell:cell withRow:[self rowsInSection:indexPath.section][indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = [self rowsInSection:indexPath.section][indexPath.row];
    if (row[kRowCategory]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:row] animated:YES];
        return;
    }
    if (![row[kRowType] isEqualToString:kTypeAction]) return;
    // A frozen row already refuses the touch through userInteractionEnabled;
    // this is the guard for anything that reaches the delegate another way,
    // such as a keyboard or accessibility activation.
    if ([row[kRowDisabled] boolValue]) return;
    NSString *action = row[kRowKey];

    if ([action isEqualToString:kActionClearCache]) {
        [self clearCache];
    } else if ([action isEqualToString:kActionLemLiveVideo]) {
        [self presentLemLiveVideoPicker];
    } else if ([action isEqualToString:kActionAppIcon]) {
        [self.navigationController pushViewController:[[FBPAppIconController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionFonts]) {
        [self.navigationController pushViewController:[[FBPFontController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLemWords]) {
        [self.navigationController pushViewController:[[LEMWordsController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLemAnalysis]) {
        [self.navigationController pushViewController:[[LEMAnalysisController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLanguage]) {
        [self.navigationController pushViewController:[[FBPLanguageController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionDownloads]) {
        [self.navigationController
            pushViewController:[[FBPDownloadManagerController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLicence]) {
        LEMShowLicence(self.navigationController);
    } else if ([action isEqualToString:kActionWelcome]) {
        [self dismissViewControllerAnimated:YES completion:^{ [FBPWelcomeController present]; }];
    } else if ([action isEqualToString:kActionReset]) {
        [self confirmReset];
    } else if ([action isEqualToString:kActionLogExport]) {
        [self exportLogs];
    } else if ([action isEqualToString:kActionNotifyExport]) {
        [self exportNotificationReport];
#if FBP_DIAG
    } else if ([action isEqualToString:kActionNotifyTest]) {
        [FBPNotifyDiagnostics sendTestNotification:^(NSString *message, BOOL ok) {
            [FBPToastManager.shared showMessage:message success:ok];
        }];
#endif
    } else if ([action isEqualToString:kActionLogClear]) {
        FBPLogClear();
        // Rebuild the page so the "Recorded Lines" row drops to 0 at once, instead
        // of showing the pre-clear count until the user leaves and comes back.
        [self reloadCurrentCategory];
        [FBPToastManager.shared showMessage:FBPL(@"toast.logCleared") success:YES];
    } else if ([action isEqualToString:kActionPlusMode]) {
        [self presentPlusModePicker];
    } else if ([action isEqualToString:kActionCacheSchedule]) {
        [self presentCacheSchedulePicker];
    } else if ([action isEqualToString:kActionLemOwnName]) {
        [self presentFakeFollowersTextPromptForKey:FBPKeyLemOwnName
                                             title:FBPL(@"row.lemownname.title")
                                           message:FBPL(@"alert.lemownname.message")];
    } else if ([action isEqualToString:kActionFakeFollowerCount]) {
        [self presentFakeFollowersTextPromptForKey:FBPKeyFakeFollowerCount
                                             title:FBPL(@"row.fakefollowercount.title")
                                           message:FBPL(@"alert.fakefollowercount.message")];
    } else if ([action isEqualToString:kActionFakeFollowingCount]) {
        [self presentFakeFollowersTextPromptForKey:FBPKeyFakeFollowingCount
                                             title:FBPL(@"row.fakefollowingcount.title")
                                           message:FBPL(@"alert.fakefollowingcount.message")];
    } else if ([action isEqualToString:kActionFakeVerifiedIcon]) {
        [self presentFakeFollowersTextPromptForKey:FBPKeyFakeVerifiedIcon
                                             title:FBPL(@"row.fakeverifiedicon.title")
                                           message:FBPL(@"alert.fakeverifiedicon.message")];
    } else if ([action isEqualToString:kActionFakeVerifiedLift]) {
        [self presentVerifiedBadgeNumberPromptForKey:FBPKeyFakeVerifiedLift
                                               title:FBPL(@"row.fakeverifiedlift.title")
                                             message:FBPL(@"alert.fakeverifiedlift.message")];
    } else if ([action isEqualToString:kActionFakeVerifiedSize]) {
        [self presentVerifiedBadgeNumberPromptForKey:FBPKeyFakeVerifiedSizeOffset
                                               title:FBPL(@"row.fakeverifiedsize.title")
                                             message:FBPL(@"alert.fakeverifiedsize.message")];
    } else if ([action isEqualToString:kActionFakeVerifiedColor]) {
        [self presentVerifiedBadgeColorPicker];
    } else if ([action isEqualToString:kActionFakeVerifiedCustomColor]) {
        [self presentLemCustomColorChooserForKey:FBPKeyFakeVerifiedCustomColor
                                           title:FBPL(@"row.fakeverifiedcustomcolor.title")];
    } else if ([action isEqualToString:kActionFakeVerifiedTickColor]) {
        [self presentLemCustomColorChooserForKey:FBPKeyFakeVerifiedTickColor
                                           title:FBPL(@"row.fakeverifiedtickcolor.title")];
    } else if ([action isEqualToString:kActionLemFrame]) {
        [self presentLemFramePicker];
    } else if ([action isEqualToString:kActionLemLogoFont]) {
        [self presentLemFontsFor:FBPKeyLemLogoFont title:FBPL(@"row.lemlogofont.title")];
    } else if ([action isEqualToString:kActionLemNameFont]) {
        [self presentLemFontsFor:FBPKeyLemNameFont title:FBPL(@"row.lemnamefont.title")];
    } else if ([action isEqualToString:kActionLemTitleFont]) {
        [self presentLemFontsFor:FBPKeyLemTitleFont title:FBPL(@"row.lemtitlefont.title")];
    } else if ([action isEqualToString:kActionLemTitleColor]) {
        [self presentLemTitleColorPicker];
    } else if ([action isEqualToString:kActionLemAllFont]) {
        [self presentLemFontsFor:FBPKeyFont title:FBPL(@"row.lemallfont.title")];
    } else if ([action isEqualToString:kActionLemTextColor]) {
        [self presentLemColorModePickerForKey:FBPKeyLemTextColor title:FBPL(@"row.lemtextcolor.title") message:nil];
    } else if ([action isEqualToString:kActionLemTextCustomColor]) {
        [self presentLemCustomColorChooserForKey:FBPKeyLemTextCustomColor title:FBPL(@"row.lemtextcustom.title")];
    } else if ([action isEqualToString:kActionLemPlate]) {
        [self presentLemPlatePicker];
    } else if ([action isEqualToString:@"lemPhotoPick"]) {
        LEMPickWallpaper(self);
    } else if ([action isEqualToString:@"lemPhotoClear"]) {
        LEMClearWallpaper();
        [self reloadCurrentCategory];
    } else if ([action isEqualToString:kActionLemSeasonAll]) {
        LEMMenuMatchAll();
        [self reloadCurrentCategory];
    } else if ([action isEqualToString:kActionLemSeason]) {
        [self.navigationController pushViewController:[LEMThemeController new] animated:YES];
    } else if ([action isEqualToString:kActionLemTitle]) {
        [self presentFakeFollowersTextPromptForKey:FBPKeyLemTitle
                                             title:FBPL(@"row.lemtitle.title")
                                           message:FBPL(@"alert.lemtitle.message")];
    } else if ([action isEqualToString:kActionLemLogoText]) {
        [self presentFakeFollowersTextPromptForKey:FBPKeyLemLogoText
                                             title:FBPL(@"row.lemlogotext.title")
                                           message:FBPL(@"alert.lemlogotext.message")];
    } else if ([action isEqualToString:kActionLemLogoColor]) {
        [self presentLemColorModePickerForKey:FBPKeyLemLogoColor title:FBPL(@"row.lemlogocolor.title") message:nil];
    } else if ([action isEqualToString:kActionLemLogoCustomColor]) {
        [self presentLemCustomColorChooserForKey:FBPKeyLemLogoCustomColor title:FBPL(@"row.lemlogocustom.title")];
    } else if ([action isEqualToString:kActionLemNameColorMode]) {
        [self presentLemColorModePickerForKey:FBPKeyLemNameColorMode title:FBPL(@"row.lemnamecolor.title") message:FBPL(@"row.lemnamecolor.desc")];
    } else if ([action isEqualToString:kActionLemNameCustomColor]) {
        [self presentLemCustomColorChooserForKey:FBPKeyLemNameCustomColor
                                           title:FBPL(@"row.lemnamecustomcolor.title")];
    }
}

// Prompt to type one fake-followers text value. Saved verbatim — no
// reformatting. An empty save clears it (real number / no name gate).
- (void)presentFakeFollowersTextPromptForKey:(NSString *)key
                                       title:(NSString *)title
                                     message:(NSString *)message {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title
                         message:message
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = [key isEqualToString:FBPKeyLemOwnName] ? (LEMLearnedOwnName() ?: title) : title;
        textField.text = [FBPPrefs.shared stringForKey:key];
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.keyboardType = UIKeyboardTypeDefault;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.save")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *value = alert.textFields.firstObject.text ?: @"";
        value = [value stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        [FBPPrefs.shared setString:value forKey:key];
        [FBPPrefs.shared commit];
        [weakSelf reloadCurrentCategory];
    }]];
    alert.view.tintColor = UIColor.systemBlueColor;
    alert.popoverPresentationController.sourceView = self.view;
    alert.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds),
                   CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:alert animated:YES completion:nil];
}

// Numeric prompt for badge lift / size offset, stored as double.
- (void)presentVerifiedBadgeNumberPromptForKey:(NSString *)key
                                         title:(NSString *)title
                                       message:(NSString *)message {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title
                         message:message
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = title;
        textField.text = [NSString stringWithFormat:@"%g",
                          [FBPPrefs.shared doubleForKey:key]];
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.save")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *value = alert.textFields.firstObject.text ?: @"";
        [FBPPrefs.shared setDouble:value.doubleValue forKey:key];
        [FBPPrefs.shared commit];
        [weakSelf reloadCurrentCategory];
    }]];
    alert.view.tintColor = UIColor.systemBlueColor;
    alert.popoverPresentationController.sourceView = self.view;
    alert.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds),
                   CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:alert animated:YES completion:nil];
}

// Colour picker for the LEM mod badge: blue / gold / pink / rainbow.
- (void)presentVerifiedBadgeColorPicker {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:FBPL(@"row.fakeverifiedcolor.title")
                         message:FBPL(@"row.fakeverifiedcolor.desc")
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);
    __weak typeof(self) weakSelf = self;
    void (^choose)(NSString *) = ^(NSString *color) {
        [FBPPrefs.shared setString:color forKey:FBPKeyFakeVerifiedColor];
        [FBPPrefs.shared commit];
        [weakSelf reloadCurrentCategory];
    };
    for (NSString *color in @[@"blue", @"gold", @"pink", @"rainbow", @"custom"]) {
        [sheet addAction:[UIAlertAction
            actionWithTitle:FBPL([@"row.fakeverifiedcolor." stringByAppendingString:color])
                      style:UIAlertActionStyleDefault
                    handler:^(UIAlertAction *a) { choose(color); }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds),
                   CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// The frame around one's own picture.
- (void)presentLemFramePicker {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:FBPL(@"row.lemframe.title")
                                                                   message:FBPL(@"row.lemframe.desc")
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);
    __weak typeof(self) weakSelf = self;
    for (NSString *style in LEMFrameStyles()) {
        [sheet addAction:[UIAlertAction actionWithTitle:FBPL([@"row.lemframe." stringByAppendingString:style])
                                                  style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [FBPPrefs.shared setString:style forKey:FBPKeyLemFrame];
            [FBPPrefs.shared commit];
            [weakSelf reloadCurrentCategory];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

/// One of a few names, each with its own words under `prefix`.
- (void)presentLemChoices:(NSArray<NSString *> *)choices prefix:(NSString *)prefix then:(void (^)(NSString *))then {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:FBPL([prefix stringByAppendingString:@"title"])
                                                                   message:FBPL([prefix stringByAppendingString:@"desc"])
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);
    __weak typeof(self) weakSelf = self;
    for (NSString *choice in choices) {
        [sheet addAction:[UIAlertAction actionWithTitle:FBPL([prefix stringByAppendingString:choice]) style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) {
            then(choice);
            [FBPPrefs.shared commit];
            [weakSelf reloadCurrentCategory];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

/// One of the fonts of the Fonts page, those brought in from Files included.
- (void)presentLemFontsFor:(NSString *)key title:(NSString *)title {
    [self.navigationController pushViewController:[[FBPFontController alloc] initForKey:key title:title] animated:YES];
}

- (void)presentLemTitleColorPicker {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:FBPL(@"row.lemtitlecolor.title") message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (NSString *mode in [@[ @"plate" ] arrayByAddingObjectsFromArray:LEMColorModes()]) {
        if ([mode isEqualToString:@"custom"]) continue;
        NSString *name = [mode isEqualToString:@"plate"] ? FBPL(@"row.lemtitlecolor.plate") : FBPL([@"row.lemnamecolor." stringByAppendingString:mode]);
        [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [FBPPrefs.shared setString:mode forKey:FBPKeyLemTitleColor];
            [FBPPrefs.shared commit];
            [weakSelf reloadCurrentCategory];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentLemPlatePicker {
    [self presentLemChoices:LEMPlateStyles() prefix:@"row.lemplate." then:^(NSString *choice) {
        [FBPPrefs.shared setString:choice forKey:FBPKeyLemPlate];
    }];
}

// Own-name colour mode picker: Mặc định / Cầu vồng / Tùy chỉnh.
- (void)presentLemColorModePickerForKey:(NSString *)key title:(NSString *)title message:(NSString *)message {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:title
                         message:message
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);
    __weak typeof(self) weakSelf = self;
    void (^choose)(NSString *) = ^(NSString *mode) {
        [FBPPrefs.shared setString:mode forKey:key];
        [FBPPrefs.shared commit];
        [weakSelf reloadCurrentCategory];
    };
    for (NSString *mode in [@[ @"default" ] arrayByAddingObjectsFromArray:LEMColorModes()]) {
        [sheet addAction:[UIAlertAction
            actionWithTitle:FBPL([@"row.lemnamecolor." stringByAppendingString:mode])
                      style:UIAlertActionStyleDefault
                    handler:^(UIAlertAction *a) { choose(mode); }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}


// Normalises typed hex ("#RGB", "RRGGBB", "#RRGGBBAA") to "#RRGGBB",
// or nil when it is not a colour at all.
static NSString *FBPNormalizedHexColor(NSString *input) {
    NSString *s = [input stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s hasPrefix:@"#"]) s = [s substringFromIndex:1];
    if (s.length == 3) {
        NSMutableString *expanded = [NSMutableString stringWithCapacity:6];
        for (NSUInteger i = 0; i < 3; i++) {
            unichar c = [s characterAtIndex:i];
            [expanded appendFormat:@"%C%C", c, c];
        }
        s = expanded;
    }
    if (s.length == 8) s = [s substringToIndex:6];
    if (s.length != 6) return nil;
    unsigned int value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:s];
    if (![scanner scanHexInt:&value] || !scanner.isAtEnd) return nil;
    return [NSString stringWithFormat:@"#%06X", value];
}

static UIColor *FBPColorFromStoredHex(NSString *hex) {
    NSString *normalized = FBPNormalizedHexColor(hex ?: @"");
    if (!normalized) return UIColor.whiteColor;
    unsigned int value = 0;
    [[NSScanner scannerWithString:[normalized substringFromIndex:1]] scanHexInt:&value];
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                           green:((value >> 8) & 0xFF) / 255.0
                            blue:(value & 0xFF) / 255.0 alpha:1.0];
}

// Custom-colour chooser for one LEM mod hex pref: a preset palette,
// the native iOS colour picker, or a typed hex code.
- (void)presentLemCustomColorChooserForKey:(NSString *)key title:(NSString *)title {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:title
                         message:FBPL(@"row.lemcolor.desc")
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);
    __weak typeof(self) weakSelf = self;
    void (^choose)(NSString *) = ^(NSString *hex) {
        [FBPPrefs.shared setString:hex forKey:key];
        [FBPPrefs.shared commit];
        [weakSelf reloadCurrentCategory];
    };
    NSArray<NSString *> *presets = @[
        @"🔴 #FF3B30", @"🟠 #FF9500", @"🟡 #FFCC00", @"🟢 #34C759",
        @"🩵 #00C7BE", @"🔵 #007AFF", @"🟣 #AF52DE", @"🩷 #FF5C8A",
        @"🤎 #A2845E", @"⚪ #FFFFFF", @"⚫ #000000", @"🩶 #8E8E93",
    ];
    for (NSString *preset in presets) {
        NSString *hex = [preset componentsSeparatedByString:@" "].lastObject;
        [sheet addAction:[UIAlertAction actionWithTitle:preset
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *a) { choose(hex); }]];
    }
    [sheet addAction:[UIAlertAction
        actionWithTitle:FBPL(@"row.lemcolor.picker")
                  style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *a) {
        _lemColorKey = key;
        UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
        picker.delegate = self;
        picker.supportsAlpha = NO;
        picker.selectedColor =
            FBPColorFromStoredHex([FBPPrefs.shared stringForKey:key]);
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction
        actionWithTitle:FBPL(@"row.lemcolor.hex")
                  style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *a) {
        [weakSelf presentLemHexPromptForKey:key title:title];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// Typed-hex prompt for one LEM mod colour pref.
- (void)presentLemHexPromptForKey:(NSString *)key title:(NSString *)title {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title
                         message:FBPL(@"alert.lemcolor.message")
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"#FF5C8A";
        textField.text = [FBPPrefs.shared stringForKey:key];
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.keyboardType = UIKeyboardTypeASCIICapable;
        textField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.save")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *hex = FBPNormalizedHexColor(alert.textFields.firstObject.text ?: @"");
        if (!hex) {
            [FBPToastManager.shared showMessage:FBPL(@"toast.lemcolor.invalid") success:NO];
            return;
        }
        [FBPPrefs.shared setString:hex forKey:key];
        [FBPPrefs.shared commit];
        [weakSelf reloadCurrentCategory];
    }]];
    alert.view.tintColor = UIColor.systemBlueColor;
    alert.popoverPresentationController.sourceView = self.view;
    alert.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:alert animated:YES completion:nil];
}

// The native colour picker reports continuously while dragging;
// save once, when it closes, so the hooks are not spammed with a
// settings-change scan per intermediate colour.
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    if (!_lemColorKey) return;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    UIColor *color = viewController.selectedColor;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([color getWhite:&w alpha:&a]) { r = g = b = w; }
    }
    NSString *hex = [NSString stringWithFormat:@"#%02X%02X%02X",
                     (unsigned int)lround(MAX(0.0, MIN(1.0, r)) * 255.0),
                     (unsigned int)lround(MAX(0.0, MIN(1.0, g)) * 255.0),
                     (unsigned int)lround(MAX(0.0, MIN(1.0, b)) * 255.0)];
    [FBPPrefs.shared setString:hex forKey:_lemColorKey];
    [FBPPrefs.shared commit];
    _lemColorKey = nil;
    [self reloadCurrentCategory];
}


// Action sheet to pick how often the caches are swept automatically.
- (void)presentCacheSchedulePicker {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:FBPL(@"row.cacheschedule.title")
                         message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);

    void (^choose)(NSString *) = ^(NSString *value) {
        [FBPPrefs.shared setString:value forKey:FBPKeyCacheSchedule];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
    };
    NSArray<NSArray<NSString *> *> *choices = @[
        @[ @"24",  FBPL(@"row.cacheschedule.24h") ],
        @[ @"12",  FBPL(@"row.cacheschedule.12h") ],
        @[ @"off", FBPL(@"row.cacheschedule.off") ],
    ];
    for (NSArray<NSString *> *choice in choices) {
        NSString *value = choice.firstObject;
        [sheet addAction:[UIAlertAction actionWithTitle:choice.lastObject
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *a) { choose(value); }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;

    // iPad: anchor the popover to the centre of the screen so it does not crash
    // for want of a source view.
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// Action sheet to pick the Facebook Plus unlock method. "Direct" forces the
// reveal gate outright; "Trial" makes the app believe an active trial is running.
- (void)presentPlusModePicker {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:FBPL(@"row.plusmode.title")
                         message:FBPL(@"row.plusmode.desc")
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);

    void (^choose)(NSString *) = ^(NSString *mode) {
        [FBPPrefs.shared setString:mode forKey:FBPKeyMetaPlusMode];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
    };
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"row.plusmode.direct")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { choose(@"direct"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"row.plusmode.trial")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { choose(@"trial"); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = UIColor.systemBlueColor;

    // iPad: anchor the popover to the centre of the screen so it does not crash
    // for want of a source view.
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// Re-reads the live category (FBPCategories rebuilds each call, so dynamic row
// values like the recorded-line count are recomputed) and reloads the table.
- (void)presentLemLiveVideoPicker {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeMovie ] asCopy:YES];
    picker.delegate = (id<UIDocumentPickerDelegate>)self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *src = urls.firstObject;
    if (!src) return;
    // Keep a copy in our own folder so it stays readable after the picker closes.
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
                        stringByAppendingPathComponent:@"LEMLive"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *dest = [dir stringByAppendingPathComponent:[@"live." stringByAppendingString:(src.pathExtension.length ? src.pathExtension : @"mp4")]];
    [NSFileManager.defaultManager removeItemAtPath:dest error:nil];
    BOOL scoped = [src startAccessingSecurityScopedResource];
    NSError *error = nil;
    BOOL ok = [NSFileManager.defaultManager copyItemAtURL:src toURL:[NSURL fileURLWithPath:dest] error:&error];
    if (scoped) [src stopAccessingSecurityScopedResource];
    if (ok) {
        [FBPPrefs.shared setString:dest forKey:FBPKeyLemLiveVideoPath];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
        [FBPToastManager.shared showMessage:FBPL(@"toast.liveVideoSet") success:YES];
    } else {
        [FBPToastManager.shared showMessage:FBPL(@"toast.liveVideoFailed") success:NO];
    }
}

- (void)reloadCurrentCategory {
    NSString *icon = _category[kRowIcon];
    for (NSDictionary *category in FBPCategories()) {
        if ([category[kRowIcon] isEqualToString:icon]) {
            _category = category;
            _sections = category[kRowCategory];
            break;
        }
    }
    [self.tableView reloadData];
}

// Re-localize when returning from a pushed page (e.g. the language picker).
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *icon = _category[kRowIcon];
    for (NSDictionary *category in FBPCategories()) {
        if ([category[kRowIcon] isEqualToString:icon]) {
            _category = category;
            _sections = category[kRowCategory];
            break;
        }
    }
    self.title = _category[kRowTitle];
    [_preview refresh];
    [self.tableView reloadData];
}

#pragma mark Actions

// Write the in-memory diagnostic log to a text file and hand it to the share
// sheet, so a bug report can carry it.
- (void)exportLogs {
    if (FBPLogLineCount() == 0) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.logEmpty") success:NO];
        return;
    }
    NSURL *file = FBPLogWriteExportFile();
    if (!file) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.logEmpty") success:NO];
        return;
    }
    UIActivityViewController *share =
        [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:share animated:YES completion:nil];
}

// The same checks the page shows, as a file: a bug report is easier to read
// than a screenshot, and the JSON keeps the entitlement strings exact.
- (void)exportNotificationReport {
    NSURL *file = [FBPNotifyDiagnostics writeReportFile];
    if (!file) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.notifyExportFailed") success:NO];
        return;
    }
    UIActivityViewController *share =
        [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)confirmReset {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:FBPL(@"reset.title")
                                            message:FBPL(@"reset.message")
                                     preferredStyle:UIAlertControllerStyleAlert];
    FBPCenterAlertText(alert);
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"reset.confirm")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        [FBPPrefs.shared resetToDefaults];
        [self.tableView reloadData];
        [FBPToastManager.shared showMessage:FBPL(@"toast.settingsReset") success:YES];
    }]];
    alert.view.tintColor = FBPTintColor();
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearCache {
    [FBPCacheCleaner clearAllCachesWithCompletion:^(unsigned long long bytesFreed) {
        NSString *msg = bytesFreed > 0
            ? [NSString stringWithFormat:@"%@ (%@)", FBPL(@"toast.cacheCleared"), [FBPCacheCleaner formattedByteSize:bytesFreed]]
            : FBPL(@"toast.cacheCleared");
        [FBPToastManager.shared showMessage:msg success:YES];
    }];
}

@end

#pragma mark - Top-level menu

@interface FBPSettingsMenuController : FBPTableController
@end

@implementation FBPSettingsMenuController {
    NSArray<NSDictionary *> *_categories;
    NSArray<NSArray<NSDictionary *> *> *_sections;  // menu sections of rows
    NSArray<NSString *> *_heads;                    // the names of the first of them
    NSString *_query;                               // live search text, empty when idle
    FBPSearchBar *_search;                          // floats over the list, not inside it
    LEMMenuHome *_home;                             // name, themes and switches over the list
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.backButtonTitle = @"";
    [self.tableView registerClass:LEMContactCell.class forCellReuseIdentifier:kTypeContact];
    NSString *facebook = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    __weak typeof(self) weakSelf = self;
    _home = [[LEMMenuHome alloc] initWithVersion:[NSString stringWithFormat:FBPL(@"menu.version"), FBP_VERSION, facebook] target:self
                                      makeSwitch:^UISwitch *(NSString *key) {
        UISwitch *toggle = [UISwitch new];
        toggle.on = FBPEnabled(key);
        objc_setAssociatedObject(toggle, @selector(tag), key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [toggle addTarget:weakSelf action:@selector(fbpToggleSwitch:) forControlEvents:UIControlEventValueChanged];
        return toggle;
    }];
    _home.onAllThemes = ^{ [weakSelf.navigationController pushViewController:[LEMThemeController new] animated:YES]; };
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"]
                                         style:UIBarButtonItemStylePlain
                                        target:self action:@selector(dismissSettings)];
    self.navigationItem.leftBarButtonItem.tintColor = FBPTintColor();

    UIEdgeInsets insets = self.tableView.contentInset;
    insets.bottom += FBPSearchBar.reservedHeight;
    self.tableView.contentInset = insets;
    self.tableView.verticalScrollIndicatorInsets = insets;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    [self rebuild];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self lemFitHead:[_home heightFor:self.tableView.bounds.size.width]];
}

- (void)lemSettingsMoved {
    [super lemSettingsMoved];
    self.navigationItem.leftBarButtonItem.tintColor = FBPTintColor();
    [_home refresh];
}

/// The bar belongs to the navigation view, not to this screen: a table
/// controller's own view is the table, where a pinned subview is content and
/// scrolls away with it. Installed once the navigation stack exists.
- (void)installSearchBar {
    if (_search) return;
    UIView *host = self.navigationController.view ?: self.view;
    __weak __typeof(self) weakSelf = self;
    _search = [FBPSearchBar barInView:host placeholder:FBPL(@"search.placeholder")];
    _search.onChange = ^(NSString *query) { [weakSelf searchFor:query]; };
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _search.hidden = YES;
}

- (void)dealloc {
    [_search removeFromSuperview];
}

- (void)searchFor:(NSString *)query {
    if ([query isEqualToString:_query ?: @""]) return;
    _query = query;
    [self rebuild];
    [self.tableView reloadData];
    if (self.tableView.numberOfSections) {
        [self.tableView scrollRectToVisible:CGRectMake(0, 0, 1, 1) animated:NO];
    }
}

/// Every row of every category whose title or description carries the query,
/// each tagged with the page it came from so a tap can land there.
- (void)rebuildSearchResults {
    NSStringCompareOptions options = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    NSMutableArray *results = [NSMutableArray array];

    for (NSDictionary *category in FBPCategories()) {
        NSString *name = category[kRowTitle];
        if (name.length &&
            [name rangeOfString:_query options:options].location != NSNotFound) {
            [results addObject:@{
                kRowType : kTypeCategory,
                kRowTitle : name,
                kRowDesc : category[kRowDesc] ?: @"",
                kRowIcon : category[kRowIcon] ?: @"gear",
                kRowCategory : category[kRowCategory],
            }];
        }
        for (NSDictionary *section in category[kRowCategory]) {
            for (NSDictionary *row in section[kSecRows]) {
                NSString *title = row[kRowTitle];
                NSString *desc = row[kRowDesc];
                BOOL hit = (title.length &&
                            [title rangeOfString:_query options:options].location != NSNotFound) ||
                           (desc.length &&
                            [desc rangeOfString:_query options:options].location != NSNotFound);
                if (!hit) continue;
                NSMutableDictionary *result = [row mutableCopy];
                result[kRowOwner] = category;
                [results addObject:result];
            }
        }
    }

    _sections = results.count
                    ? @[ results ]
                    : @[ @[ FBPInfoRow(FBPL(@"search.empty"), @"", @"magnifyingglass", nil) ] ];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self installSearchBar];
    _search.hidden = NO;
    [self rebuild];
    [self.tableView reloadData];
}

- (void)rebuild {
    UIView *head = _query.length ? nil : _home;
    if (self.tableView.tableHeaderView != head) {
        self.tableView.tableHeaderView = head;
        if (head) head.frame = CGRectZero; // measured again by lemFitHead
        [self.view setNeedsLayout];
    }
    if (_query.length) {
        _heads = nil;
        [self rebuildSearchResults];
        return;
    }
    _categories = FBPCategories();

    // In groups, told apart by the glyph (titles are translated). What is in none of them
    // goes to the last, so that nothing is ever left out.
    NSArray<NSArray *> *groups = @[
        @[ @"", @[ @"checkmark.seal.fill" ] ],
        @[ FBPL(@"menu.group.content"), @[ @"ads", @"reels", @"incognito", @"download", @"alert", @"bell.badge.fill" ] ],
        @[ FBPL(@"menu.group.look"), @[ @"magic", @"line.3.horizontal", @"crown.fill" ] ],
        @[ FBPL(@"menu.group.system"), @[ @"setting", @"ladybug.fill" ] ],
    ];
    NSMutableArray<NSMutableArray *> *categoryRows = [NSMutableArray array];
    for (NSUInteger at = 0; at < groups.count; at++) [categoryRows addObject:[NSMutableArray array]];
    for (NSDictionary *category in _categories) {
        NSUInteger where = [groups indexOfObjectPassingTest:^BOOL(NSArray *group, NSUInteger at, BOOL *stop) { return [group[1] containsObject:category[kRowIcon]]; }];
        [categoryRows[where == NSNotFound ? groups.count - 1 : where] addObject:@{
            kRowType : kTypeCategory,
            kRowTitle : category[kRowTitle],
            kRowDesc : category[kRowDesc],
            kRowIcon : category[kRowIcon],
            kRowCategory : category[kRowCategory],
        }];
    }
    NSMutableArray<NSArray *> *cards = [NSMutableArray array];
    NSMutableArray<NSString *> *heads = [NSMutableArray array];
    for (NSUInteger at = 0; at < groups.count; at++) {
        if (!categoryRows[at].count) continue;
        [cards addObject:categoryRows[at]];
        [heads addObject:groups[at][0]];
    }

    // Both versions are auto-detected, never hardcoded: Facebook's from the host
    // app's Info.plist (its full FBAppVersion, falling back to the short version),
    // ours from the control file (via the FBP_VERSION macro).
    NSString *fbVersion =
        [NSBundle.mainBundle objectForInfoDictionaryKey:@"FBAppVersion"]
        ?: [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
        ?: FBPL(@"common.unknown");
    NSString *plusVersion = FBP_VERSION;

    // The system names itself: iOS, iPadOS, visionOS, tvOS. Taking the name
    // from the device rather than writing one in means the row is right on
    // every platform the app runs on, and the value stays just the number
    // instead of repeating the name beside it.
    NSString *osName = UIDevice.currentDevice.systemName ?: FBPL(@"common.unknown");
    NSString *osTitle = [NSString stringWithFormat:FBPL(@"info.osVersion"), osName];
    NSString *osVersion = UIDevice.currentDevice.systemVersion ?: @"";

    _heads = heads;
    _sections = [cards arrayByAddingObjectsFromArray:@[
        // Whose it is, then the versions and device a bug report needs.
        @[ @{ kRowType : kTypeContact, kRowTitle : @"" } ],
        @[
            FBPInfoRow(FBPL(@"info.fbPlusVersion"), plusVersion, @"logo", nil),
            FBPInfoRow(FBPL(@"info.fbVersion"), fbVersion, @"facebook", nil),
            FBPInfoRow(osTitle, osVersion, @"gear", nil),
            FBPInfoRow(FBPL(@"info.deviceName"), FBPDeviceDisplayName(), @"iphone", nil),
        ],
        // Several options only take effect on a fresh launch, so this sits right
        // under the info cards as the one-tap way to force-close the app.
        @[
            FBPActionRow(kActionSuspend, FBPL(@"row.suspend.title"), FBPL(@"row.suspend.desc"),
                         @"power", NO),
        ],
    ]];
}

/// The names of the groups; the cards after them have none.
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section < (NSInteger)_heads.count && _heads[(NSUInteger)section].length) return 40;
    return [super tableView:tableView heightForHeaderInSection:section];
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *head = [super tableView:tableView viewForHeaderInSection:section];
    if (section >= (NSInteger)_heads.count || !_heads[(NSUInteger)section].length) return head;
    UILabel *label = [UILabel new];
    label.text = _heads[(NSUInteger)section];
    label.font = FBPFont(15, UIFontWeightBold);
    label.textColor = UIColor.whiteColor;
    label.accessibilityTraits = UIAccessibilityTraitHeader;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [head addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:head.leadingAnchor constant:4],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:head.trailingAnchor],
        [label.bottomAnchor constraintEqualToAnchor:head.bottomAnchor constant:-8],
    ]];
    return head;
}

- (void)dismissSettings {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_sections[section].count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([_sections[indexPath.section][indexPath.row][kRowType] isEqualToString:kTypeContact])
        return [tableView dequeueReusableCellWithIdentifier:kTypeContact forIndexPath:indexPath];
    FBPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    [self configureCell:cell withRow:_sections[indexPath.section][indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = _sections[indexPath.section][indexPath.row];

    if ([row[kRowType] isEqualToString:kTypeCategory]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:row] animated:YES];
        return;
    }
    // A result that is not a switch is reached on its own page, where the rest
    // of its section gives it context.
    NSDictionary *owner = row[kRowOwner];
    if (owner && ![row[kRowType] isEqualToString:kTypeSwitch]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:owner] animated:YES];
        return;
    }
    if ([row[kRowKey] isEqualToString:kActionSuspend]) {
        [self suspendApp];
        return;
    }
    NSString *link = row[kRowLink];
    if (link.length) {
        NSURL *url = [NSURL URLWithString:link];
        if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

/// Force-closes Facebook: suspends it to the background (so it animates away
/// like a normal home-button exit rather than vanishing), then terminates the
/// process. Reopening the app from the home screen gives a clean, fresh launch
/// that applies any options which only take effect at startup.
- (void)suspendApp {
    UIApplication *app = UIApplication.sharedApplication;
    if ([app respondsToSelector:@selector(suspend)]) {
        [app performSelector:@selector(suspend)];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ exit(0); });
}

@end

#pragma mark - Public entry

@implementation FBPSettingsController

+ (void)presentFromViewController:(UIViewController *)viewController {
    UIViewController *host = viewController ?: [FBPSheetPresenter topViewController];
    while (host.presentedViewController) host = host.presentedViewController;
    if (!host) return;

    FBPSettingsMenuController *menu = [[FBPSettingsMenuController alloc] init];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:menu];
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    // Paint the container black up front so the panel slides in already-dark —
    // otherwise the cards appear a frame before the background fills in.
    navigation.view.backgroundColor = FBPPanelColor();
    [host presentViewController:navigation animated:YES completion:nil];
}

@end

// See LEMAnalysisController.h.

#import "LEMAnalysisController.h"

#import "FBPAlert.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import "FBPlus.h"
#import "LEMOwnProfile.h"
#import "LEMPeople.h"
#import "LEMPeopleScan.h"

#import <objc/message.h>

static const NSTimeInterval kRest = 15 * 60;   // between two readings, unless insisted on

typedef NS_ENUM(NSInteger, LEMGroup) {
    LEMGroupNotBack, LEMGroupFans, LEMGroupMutual, LEMGroupFormer, LEMGroups,
};

static NSString *lemGroupText(LEMGroup group, NSString *part) {
    NSString *name = @[ @"notback", @"fans", @"mutual", @"former" ][group];
    return FBPL(([NSString stringWithFormat:@"analysis.%@.%@", name, part]));
}

static NSString *lemWhen(NSDate *date, BOOL time) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:FBPUILanguage() ?: @"en"];
    format.dateStyle = NSDateFormatterMediumStyle;
    format.timeStyle = time ? NSDateFormatterShortStyle : NSDateFormatterNoStyle;
    return [format stringFromDate:date];
}

static void lemDressBar(UIViewController *page) {
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    page.view.tintColor = FBPTintColor();
    UINavigationBar *bar = page.navigationController.navigationBar;
    UINavigationBarAppearance *look = [[UINavigationBarAppearance alloc] init];
    [look configureWithOpaqueBackground];
    look.backgroundColor = FBPPanelColor();
    look.shadowColor = UIColor.clearColor;
    look.titleTextAttributes = @{ NSForegroundColorAttributeName : FBPIconColor(),
                                  NSFontAttributeName : FBPFont(17, UIFontWeightSemibold) };
    bar.standardAppearance = look;
    bar.scrollEdgeAppearance = look;
    bar.compactAppearance = look;
    bar.tintColor = FBPTintColor();
}

#pragma mark - Small round pictures

static void lemPicture(NSString *address, void (^ready)(UIImage *)) {
    static NSCache<NSString *, UIImage *> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kept = [NSCache new]; kept.countLimit = 400; });
    UIImage *known = address ? [kept objectForKey:address] : nil;
    NSURL *url = address ? [NSURL URLWithString:address] : nil;
    if (known || ![url.scheme isEqualToString:@"https"]) { ready(known); return; }
    ready(nil);
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        if (!image) return; // links to pictures run out after a while; the initial stays
        [kept setObject:image forKey:address];
        dispatch_async(dispatch_get_main_queue(), ^{ ready(image); });
    }] resume];
}

@interface FBPLEMPersonCell : UITableViewCell
- (void)showPerson:(LEMPerson *)person detail:(NSString *)detail;
@end

@implementation FBPLEMPersonCell {
    UILabel *_name, *_detail, *_initial;
    UIImageView *_picture;
    NSString *_number;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) {
        self.backgroundColor = FBPCardColor();
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

        _initial = [UILabel new];
        _initial.font = FBPFont(18, UIFontWeightSemibold);
        _initial.textAlignment = NSTextAlignmentCenter;
        _initial.textColor = FBPTintColor();
        _initial.backgroundColor = [FBPTintColor() colorWithAlphaComponent:0.16];
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        for (UIView *round in @[ _initial, _picture ]) {
            round.layer.cornerRadius = 22;
            round.clipsToBounds = YES;
            round.translatesAutoresizingMaskIntoConstraints = NO;
            [self.contentView addSubview:round];
            [NSLayoutConstraint activateConstraints:@[
                [round.widthAnchor constraintEqualToConstant:44],
                [round.heightAnchor constraintEqualToConstant:44],
                [round.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
                [round.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            ]];
        }
        _name = [UILabel new];
        _name.font = FBPFont(16, UIFontWeightSemibold);
        _name.textColor = UIColor.labelColor;
        _detail = [UILabel new];
        _detail.font = FBPFont(13, UIFontWeightRegular);
        _detail.textColor = UIColor.secondaryLabelColor;
        UIStackView *words = [[UIStackView alloc] initWithArrangedSubviews:@[ _name, _detail ]];
        words.axis = UILayoutConstraintAxisVertical;
        words.spacing = 2;
        words.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:words];
        [NSLayoutConstraint activateConstraints:@[
            [words.leadingAnchor constraintEqualToAnchor:_picture.trailingAnchor constant:12],
            [words.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [words.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        ]];
    }
    return self;
}

- (void)showPerson:(LEMPerson *)person detail:(NSString *)detail {
    _number = person.number;
    _name.text = person.name;
    _detail.text = detail;
    _detail.hidden = !detail.length;
    NSRange first = person.name.length ? [person.name rangeOfComposedCharacterSequenceAtIndex:0] : NSMakeRange(0, 0);
    _initial.text = [person.name substringWithRange:first].uppercaseString;
    NSString *number = person.number;
    __weak typeof(self) weakSelf = self;
    lemPicture(person.picture, ^(UIImage *image) {
        typeof(self) strong = weakSelf;
        if (strong && [strong->_number isEqualToString:number]) strong->_picture.image = image;
    });
}

@end

#pragma mark - The people of one group

@interface LEMPeopleListController : UITableViewController <UISearchResultsUpdating>
- (instancetype)initWithBook:(LEMPeopleBook *)book group:(LEMGroup)group;
@end

@implementation LEMPeopleListController {
    LEMPeopleBook *_book;
    LEMGroup _group;
    NSArray<LEMPerson *> *_everyone, *_shown;
    NSSet<NSString *> *_friends;
    UISearchController *_search;
}

- (instancetype)initWithBook:(LEMPeopleBook *)book group:(LEMGroup)group {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _book = book;
        _group = group;
        _friends = [NSSet setWithArray:[book listOfKind:LEMPeopleFriends].numbers ?: @[]];
        [self gather];
    }
    return self;
}

- (void)gather {
    switch (_group) {
        case LEMGroupNotBack: _everyone = [_book notFollowingBack]; break;
        case LEMGroupFans:    _everyone = [_book fans]; break;
        case LEMGroupMutual:  _everyone = [_book mutuals]; break;
        default:              _everyone = [_book formerFriends]; break;
    }
    _shown = _everyone;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = lemGroupText(_group, @"title");
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = 64;
    [self.tableView registerClass:FBPLEMPersonCell.class forCellReuseIdentifier:@"person"];

    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.searchResultsUpdater = self;
    _search.obscuresBackgroundDuringPresentation = NO;
    _search.hidesNavigationBarDuringPresentation = NO;
    _search.searchBar.placeholder = FBPL(@"analysis.search");
    // Facebook Pages follow nobody back, so they can be looked at apart from people.
    NSUInteger pages = [_everyone indexesOfObjectsPassingTest:^BOOL(LEMPerson *person, NSUInteger i, BOOL *stop) {
        return person.page;
    }].count;
    if (pages && pages < _everyone.count)
        _search.searchBar.scopeButtonTitles = @[ FBPL(@"analysis.all"), FBPL(@"analysis.people"), FBPL(@"analysis.pages") ];
    self.navigationItem.searchController = _search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    if (_group == LEMGroupFormer && _everyone.count)
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithTitle:FBPL(@"analysis.clear") style:UIBarButtonItemStylePlain
                                            target:self action:@selector(clearTapped)];
    lemDressBar(self);
}

- (void)updateSearchResultsForSearchController:(UISearchController *)controller {
    NSString *words = controller.searchBar.text;
    NSInteger scope = controller.searchBar.scopeButtonTitles.count ? controller.searchBar.selectedScopeButtonIndex : 0;
    const NSStringCompareOptions loosely = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    _shown = [_everyone filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LEMPerson *person, NSDictionary *b) {
        if (scope && person.page != (scope == 2)) return NO;
        return !words.length || [person.name rangeOfString:words options:loosely].location != NSNotFound;
    }]];
    [self.tableView reloadData];
}

- (void)clearTapped {
    [FBPAlert showWithTitle:FBPL(@"analysis.clear.title") message:FBPL(@"analysis.clear.message")
                cancelTitle:FBPL(@"common.cancel") confirmTitle:FBPL(@"analysis.clear") destructive:YES
                  onConfirm:^{
        [self->_book forgetFormerFriends];
        [self->_book save];
        [self.navigationController popViewControllerAnimated:YES];
    } onCancel:nil];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_shown.count; }

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (!_shown.count) return FBPL(@"analysis.none");
    if (_group == LEMGroupMutual && _book.friendsLeftOff) return FBPL(@"analysis.friendsoff");
    return lemGroupText(_group, @"note");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    FBPLEMPersonCell *cell = [table dequeueReusableCellWithIdentifier:@"person" forIndexPath:path];
    LEMPerson *person = _shown[(NSUInteger)path.row];
    NSString *detail = nil;
    if (person.missedOn) detail = [NSString stringWithFormat:FBPL(@"analysis.missedon"), lemWhen(person.missedOn, NO)];
    else if (person.page) detail = FBPL(@"analysis.page");
    else if ([_friends containsObject:person.number]) detail = FBPL(@"analysis.friend");
    [cell showPerson:person detail:detail];
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    LEMPerson *person = _shown[(NSUInteger)path.row];
    NSCharacterSet *others = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    if ([person.number rangeOfCharacterFromSet:others].location != NSNotFound) return;
    NSURL *url = [NSURL URLWithString:[@"fb://profile?id=" stringByAppendingString:person.number]];
    UIViewController *root = self.navigationController.presentingViewController;
    dispatch_block_t open = ^{
        // To this app itself: another Facebook on the phone may own fb:// links.
        UIApplication *app = UIApplication.sharedApplication;
        id<UIApplicationDelegate> delegate = app.delegate;
        if ([delegate respondsToSelector:@selector(application:openURL:options:)])
            [delegate application:app openURL:url options:@{}];
    };
    _search.active = NO;
    if (root) [root dismissViewControllerAnimated:YES completion:open];
    else open();
}

@end

#pragma mark - The four groups

@interface FBPLEMGroupCell : UITableViewCell
- (void)showGroup:(LEMGroup)group count:(NSInteger)count known:(BOOL)known;
@end

@implementation FBPLEMGroupCell {
    UIView *_tile;
    UIImageView *_icon;
    UILabel *_title, *_detail, *_count;
    NSLayoutConstraint *_countEnd;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) {
        self.backgroundColor = FBPCardColor();
        _tile = [UIView new];
        _tile.layer.cornerRadius = 11;
        _tile.layer.cornerCurve = kCACornerCurveContinuous;
        _icon = [UIImageView new];
        _icon.contentMode = UIViewContentModeCenter;
        _title = [UILabel new];
        _title.font = FBPFont(16, UIFontWeightSemibold);
        _title.textColor = UIColor.labelColor;
        _title.numberOfLines = 0;
        _detail = [UILabel new];
        _detail.font = FBPFont(13, UIFontWeightRegular);
        _detail.textColor = UIColor.secondaryLabelColor;
        _detail.numberOfLines = 0;
        _count = [UILabel new];
        _count.font = FBPFont(22, UIFontWeightBold);
        _count.textColor = UIColor.labelColor;
        [_count setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_count setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *words = [[UIStackView alloc] initWithArrangedSubviews:@[ _title, _detail ]];
        words.axis = UILayoutConstraintAxisVertical;
        words.spacing = 3;
        for (UIView *view in @[ _tile, _icon, words, _count ]) {
            view.translatesAutoresizingMaskIntoConstraints = NO;
            [self.contentView addSubview:view];
        }
        UIView *content = self.contentView;
        _countEnd = [_count.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-6];
        [NSLayoutConstraint activateConstraints:@[
            [_tile.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
            [_tile.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
            [_tile.widthAnchor constraintEqualToConstant:42],
            [_tile.heightAnchor constraintEqualToConstant:42],
            [_icon.centerXAnchor constraintEqualToAnchor:_tile.centerXAnchor],
            [_icon.centerYAnchor constraintEqualToAnchor:_tile.centerYAnchor],
            [words.leadingAnchor constraintEqualToAnchor:_tile.trailingAnchor constant:12],
            [words.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
            [words.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
            [_count.leadingAnchor constraintEqualToAnchor:words.trailingAnchor constant:10],
            _countEnd,
            [_count.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        ]];
    }
    return self;
}

- (void)showGroup:(LEMGroup)group count:(NSInteger)count known:(BOOL)known {
    UIColor *color = @[ UIColor.systemRedColor, UIColor.systemPinkColor, UIColor.systemGreenColor,
                        UIColor.systemOrangeColor ][(NSUInteger)group];
    NSString *symbol = @[ @"person.crop.circle.badge.xmark", @"heart.fill", @"arrow.left.arrow.right",
                          @"person.fill.questionmark" ][(NSUInteger)group];
    _tile.backgroundColor = [color colorWithAlphaComponent:0.2];
    _icon.image = [UIImage fbp_symbolNamed:symbol size:19 weight:UIImageSymbolWeightSemibold];
    _icon.tintColor = color;
    _title.text = lemGroupText(group, @"title");
    _detail.text = lemGroupText(group, @"desc");
    _count.text = known ? [NSString stringWithFormat:@"%ld", (long)count] : @"–";
    BOOL opens = known && count > 0;
    _countEnd.constant = opens ? -6 : -36; // the numbers stay in one column without the arrow
    self.accessoryType = opens ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    self.selectionStyle = opens ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
}

@end

@implementation LEMAnalysisController {
    LEMPeopleBook *_book;
    NSArray<NSNumber *> *_counts;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.analysis.title");
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 78;
    [self.tableView registerClass:FBPLEMGroupCell.class forCellReuseIdentifier:@"group"];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"button"];
    _book = [LEMPeopleBook bookForAccount:LEMAccountNumber()];
    lemDressBar(self);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)refresh {
    _counts = @[ @([_book notFollowingBack].count), @([_book fans].count), @([_book mutuals].count),
                 @([_book formerFriends].count) ];
    [self.tableView reloadData];
}

- (BOOL)knows:(LEMGroup)group {
    return group == LEMGroupFormer ? [_book listOfKind:LEMPeopleFriends].complete : _book.hasResults;
}

- (NSString *)totals {
    NSMutableArray *parts = [NSMutableArray array];
    NSArray *names = @[ @"analysis.kind.friends", @"analysis.kind.followers", @"analysis.kind.following" ];
    for (NSInteger kind = 0; kind < LEMPeopleKinds; kind++) {
        LEMPeopleList *list = [_book listOfKind:(LEMPeopleKind)kind];
        if (list) [parts addObject:[NSString stringWithFormat:@"%@ %lu%@", FBPL(names[(NSUInteger)kind]),
                                    (unsigned long)list.numbers.count, list.complete ? @"" : @"+"]];
    }
    return [parts componentsJoinedByString:@" • "];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _book.lastDate ? 3 : 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? LEMGroups : 1;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 0 && _book.lastDate ? [self totals] : nil;
}

- (void)tableView:(UITableView *)table willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if (![view isKindOfClass:UITableViewHeaderFooterView.class]) return;
    UILabel *label = ((UITableViewHeaderFooterView *)view).textLabel;
    label.font = FBPFont(14, UIFontWeightSemibold);
    label.text = [self tableView:table titleForHeaderInSection:section];
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == 1) return FBPL(@"analysis.footer");
    if (section == 2) return nil;
    if (!_book.lastDate) return FBPL(@"analysis.first");
    NSString *when = [NSString stringWithFormat:FBPL(@"analysis.last"), lemWhen(_book.lastDate, YES)];
    if (_book.hasResults && !_book.followComplete)
        when = [when stringByAppendingFormat:@"\n%@", FBPL(@"analysis.incomplete")];
    return when;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) {
        FBPLEMGroupCell *cell = [table dequeueReusableCellWithIdentifier:@"group" forIndexPath:path];
        [cell showGroup:(LEMGroup)path.row count:_counts[(NSUInteger)path.row].integerValue
                  known:[self knows:(LEMGroup)path.row]];
        return cell;
    }
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"button" forIndexPath:path];
    BOOL start = path.section == 1;
    cell.backgroundColor = start ? FBPTintColor() : FBPCardColor();
    cell.textLabel.text = FBPL(start ? (_book.lastDate ? @"analysis.again" : @"analysis.start") : @"analysis.erase");
    cell.textLabel.font = FBPFont(17, UIFontWeightSemibold);
    cell.textLabel.textColor = start ? UIColor.blackColor : UIColor.systemRedColor;
    cell.textLabel.textAlignment = NSTextAlignmentCenter;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        LEMGroup group = (LEMGroup)path.row;
        if (![self knows:group] || !_counts[(NSUInteger)group].integerValue) return;
        [self.navigationController pushViewController:[[LEMPeopleListController alloc] initWithBook:_book group:group]
                                             animated:YES];
    } else if (path.section == 1) {
        [self startTapped];
    } else {
        [FBPAlert showWithTitle:FBPL(@"analysis.erase") message:FBPL(@"analysis.erase.message")
                    cancelTitle:FBPL(@"common.cancel") confirmTitle:FBPL(@"analysis.erase") destructive:YES
                      onConfirm:^{
            [self->_book erase];
            [self refresh];
        } onCancel:nil];
    }
}

- (void)startTapped {
    NSTimeInterval since = _book.lastDate ? -_book.lastDate.timeIntervalSinceNow : kRest;
    if (since < 0 || since >= kRest) { [self scan]; return; }
    NSString *message = [NSString stringWithFormat:FBPL(@"analysis.soon.message"), (long)MAX(1, since / 60)];
    [FBPAlert showWithTitle:FBPL(@"analysis.soon.title") message:message
                cancelTitle:FBPL(@"common.cancel") confirmTitle:FBPL(@"analysis.again") destructive:NO
                  onConfirm:^{ [self scan]; } onCancel:nil];
}

- (void)scan {
    __weak typeof(self) weakSelf = self;
    LEMPeopleScanController *scan = [[LEMPeopleScanController alloc] initWithBook:_book done:^(BOOL changed, NSString *problem) {
        [weakSelf refresh];
        if (problem) {
            [FBPAlert showWithTitle:FBPL(changed ? @"analysis.done.partly" : @"analysis.done.failed") message:problem
                        cancelTitle:nil confirmTitle:FBPL(@"common.ok") destructive:NO onConfirm:nil onCancel:nil];
        } else {
            [FBPToastManager.shared showMessage:FBPL(@"analysis.done") success:YES];
        }
    }];
    [self presentViewController:scan animated:YES completion:nil];
}

@end

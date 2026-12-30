// See LEMPeopleScan.h.
//
// FBProfileFriendListViewController shows any of the three lists; a helper object says
// which. The helper hands the app its list (a PNPandoPaginableList, an NSArray that knows
// whether another page follows), and every row is made from one person by a cell class
// that is told the helper as well. Both are watched, and only while this screen's own
// helper is the one asking.

#import "LEMPeopleScan.h"

#import "FBPlus.h"
#import "FBPResources.h"
#import "FBPTrace.h"
#import "LEMOwnProfile.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>

@interface FBProfileFriendListSelfAllHelper : NSObject
- (instancetype)initWithHasConnectionList:(BOOL)has;
@end
@interface FBProfileConnectionListFollowersHelper : NSObject
- (instancetype)initWithIsViewingSelfProfile:(BOOL)own;
@end
@interface FBProfileConnectionListFollowingHelper : NSObject
- (instancetype)initWithIsViewingSelfProfile:(BOOL)own;
@end
@interface FBProfileFriendListCellComponent : NSObject
@end
@interface FBProfileConnectionListCellComponent : NSObject
@end
@interface FBProfileFriendListViewController : UIViewController
- (instancetype)initWithSession:(id)session targetID:(NSString *)target helper:(id)helper
  profileEngagementEventsLogger:(id)logger;
@end
@interface FBProfileEngagementEventsLogger : NSObject
- (instancetype)initWithProfileSessionID:(NSString *)number session:(id)session;
@end

@interface NSObject (LEMFacebookList)
- (id)helper;
- (id)node;
- (id)name;
- (id)graphQLID;
- (id)profilePicture;
- (id)uri;
- (BOOL)isInstanceOfConcreteGraphQLType:(NSString *)type;
- (NSInteger)friendCountFromQuery:(id)query;
- (BOOL)hasNextPage;
- (BOOL)isLoadingNext;
- (BOOL)paginationLoadHadError;
- (id)graphQLService;
- (id)loadNextPageWithService:(id)service pageSize:(NSUInteger)size loadUUID:(id)number callbackQueue:(id)queue;
- (void)fb_setFallbackIntentHandlingAncestorVC:(UIViewController *)controller;
@end

#pragma mark - What the app's list has shown

// Rows are made on the app's own queues, so all of this is behind the lock.
static os_unfair_lock gLock = OS_UNFAIR_LOCK_INIT;
static __unsafe_unretained id gHelper;   // compared, never called
static NSMutableDictionary<NSString *, LEMPerson *> *gPeople;
static NSMutableArray<NSString *> *gOrder;
static id gList;
static NSInteger gTotal;
static BOOL gAnswered;

static void lemWatch(id helper) {
    os_unfair_lock_lock(&gLock);
    gHelper = helper;
    gPeople = helper ? [NSMutableDictionary dictionary] : nil;
    gOrder = helper ? [NSMutableArray array] : nil;
    gList = nil;
    gTotal = 0;
    gAnswered = NO;
    os_unfair_lock_unlock(&gLock);
}

static BOOL lemWatched(id helper) {
    if (!helper) return NO;
    os_unfair_lock_lock(&gLock);
    BOOL same = helper == gHelper;
    os_unfair_lock_unlock(&gLock);
    return same;
}

static NSString *lemText(id value) {
    if ([value isKindOfClass:NSURL.class]) value = ((NSURL *)value).absoluteString;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

/// Asks only for what the app's own row asks for.
static LEMPerson *lemPerson(id actor) {
    if (![actor respondsToSelector:@selector(graphQLID)] || ![actor respondsToSelector:@selector(name)]) return nil;
    NSString *number = lemText([actor graphQLID]);
    NSString *name = lemText([actor name]);
    if (!number || !name) return nil;
    LEMPerson *person = [LEMPerson new];
    person.number = number;
    person.name = name;
    if ([actor respondsToSelector:@selector(profilePicture)]) {
        id picture = [actor profilePicture];
        if ([picture respondsToSelector:@selector(uri)]) person.picture = lemText([picture uri]);
    }
    if ([actor respondsToSelector:@selector(isInstanceOfConcreteGraphQLType:)])
        person.page = [actor isInstanceOfConcreteGraphQLType:@"Page"];
    return person;
}

static void lemSeen(id helper, id actor) {
    if (!lemWatched(helper)) return;
    LEMPerson *person = lemPerson(actor);
    if (!person) return;
    os_unfair_lock_lock(&gLock);
    if (helper == gHelper) {
        if (!gPeople[person.number]) [gOrder addObject:person.number];
        gPeople[person.number] = person;
    }
    os_unfair_lock_unlock(&gLock);
}

static void lemListed(id helper, id query, id list) {
    if (!query || !lemWatched(helper)) return;
    NSInteger total = [helper respondsToSelector:@selector(friendCountFromQuery:)] ? [helper friendCountFromQuery:query] : 0;
    os_unfair_lock_lock(&gLock);
    if (helper == gHelper) {
        gAnswered = YES;
        gList = [list isKindOfClass:NSArray.class] ? list : nil;
        if (total > 0) gTotal = total;
    }
    os_unfair_lock_unlock(&gLock);
}

%group LEMFriendRows

%hook FBProfileFriendListSelfAllHelper
- (id)userResultsFromQuery:(id)query {
    id list = %orig;
    lemListed(self, query, list);
    return list;
}
%end

%hook FBProfileFriendListCellComponent
+ (id)newWithInitialPerson:(id)person context:(id)context {
    if (gHelper && [context respondsToSelector:@selector(helper)]) lemSeen([context helper], person);
    return %orig;
}
%end

%end // LEMFriendRows

%group LEMFollowRows

%hook FBProfileConnectionListFollowersHelper
- (id)userResultsFromQuery:(id)query {
    id list = %orig;
    lemListed(self, query, list);
    return list;
}
%end

%hook FBProfileConnectionListFollowingHelper
- (id)userResultsFromQuery:(id)query {
    id list = %orig;
    lemListed(self, query, list);
    return list;
}
%end

%hook FBProfileConnectionListCellComponent
// The last two are C++ actions, which arrive as addresses and are passed on untouched.
+ (id)newWithUserActor:(id)actor context:(id)context helper:(id)helper actions:(id)actions
    primaryButtonTapAction:(void *)primary overflowButtonTapAction:(void *)overflow {
    if (gHelper) lemSeen(helper, actor);
    return %orig;
}
%end

%end // LEMFollowRows

static BOOL lemHas(const char *name, SEL selector, BOOL ofClass) {
    Class owner = objc_getClass(name);
    if (owner && ofClass) owner = object_getClass(owner);
    return owner && class_getInstanceMethod(owner, selector) != NULL;
}

static BOOL gFriendRows, gFollowRows;

/// Installed when a reading starts, not at launch: nobody else needs these.
static BOOL lemPrepare(void) {
    if (!objc_getClass("FBProfileFriendListViewController")) {
        // The app keeps its less used screens in a framework of its own and loads it late.
        NSString *path = [NSBundle.mainBundle.privateFrameworksPath
                             stringByAppendingPathComponent:@"FBRarelyUsedFramework.framework"];
        NSError *error = nil;
        if (![[NSBundle bundleWithPath:path] loadAndReturnError:&error])
            FBPTraceLine(@"analysis · framework did not load · %@", error.localizedDescription);
    }
    if (!lemHas("FBProfileFriendListViewController",
                @selector(initWithSession:targetID:helper:profileEngagementEventsLogger:), NO) ||
        !lemHas("FBProfileEngagementEventsLogger", @selector(initWithProfileSessionID:session:), NO)) return NO;

    if (!gFriendRows && lemHas("FBProfileFriendListSelfAllHelper", @selector(userResultsFromQuery:), NO) &&
        lemHas("FBProfileFriendListSelfAllHelper", @selector(initWithHasConnectionList:), NO) &&
        lemHas("FBProfileFriendListCellComponent", @selector(newWithInitialPerson:context:), YES)) {
        gFriendRows = YES;
        %init(LEMFriendRows);
    }
    if (!gFollowRows && lemHas("FBProfileConnectionListFollowersHelper", @selector(userResultsFromQuery:), NO) &&
        lemHas("FBProfileConnectionListFollowingHelper", @selector(userResultsFromQuery:), NO) &&
        lemHas("FBProfileConnectionListFollowersHelper", @selector(initWithIsViewingSelfProfile:), NO) &&
        lemHas("FBProfileConnectionListFollowingHelper", @selector(initWithIsViewingSelfProfile:), NO) &&
        lemHas("FBProfileConnectionListCellComponent",
               @selector(newWithUserActor:context:helper:actions:primaryButtonTapAction:overflowButtonTapAction:), YES)) {
        gFollowRows = YES;
        %init(LEMFollowRows);
    }
    return gFriendRows && gFollowRows;
}

#pragma mark - The screen

@interface LEMPeopleScanController ()
- (void)begin;
@end

@implementation LEMPeopleScanController {
    LEMPeopleBook *_book;
    void (^_done)(BOOL, NSString *);
    BOOL _changed, _started, _closing, _wasIdleOff;
    NSInteger _kind;
    NSMutableArray<NSString *> *_problems;

    id _helper;
    UIViewController *_page;
    NSTimer *_timer;
    LEMScanState _state;

    UIView *_shade;
    UILabel *_step, *_count;
    UIProgressView *_bar;
}

- (instancetype)initWithBook:(LEMPeopleBook *)book done:(void (^)(BOOL, NSString *))done {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _book = book;
        _done = [done copy];
        _problems = [NSMutableArray array];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = FBPPanelColor();

    _shade = [[UIView alloc] initWithFrame:self.view.bounds];
    _shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    [self.view addSubview:_shade];

    UIView *card = [UIView new];
    card.backgroundColor = FBPCardColor();
    card.layer.cornerRadius = 24;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [_shade addSubview:card];

    _step = [self labelOfSize:17 weight:UIFontWeightSemibold color:UIColor.labelColor];
    _count = [self labelOfSize:15 weight:UIFontWeightRegular color:UIColor.secondaryLabelColor];
    UILabel *hint = [self labelOfSize:13 weight:UIFontWeightRegular color:UIColor.secondaryLabelColor];
    hint.text = FBPL(@"analysis.scan.hint");
    _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _bar.progressTintColor = FBPTintColor();

    UIButton *stop = [UIButton buttonWithType:UIButtonTypeSystem];
    [stop setTitle:FBPL(@"analysis.scan.stop") forState:UIControlStateNormal];
    [stop setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    stop.titleLabel.font = FBPFont(17, UIFontWeightSemibold);
    [stop addTarget:self action:@selector(stopTapped) forControlEvents:UIControlEventTouchUpInside];
    [stop.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[ _step, _bar, _count, hint, stop ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:_shade.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:_shade.centerYAnchor],
        [card.widthAnchor constraintLessThanOrEqualToConstant:360],
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:_shade.leadingAnchor constant:28],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:22],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
    ]];
    NSLayoutConstraint *wide = [card.widthAnchor constraintEqualToConstant:360];
    wide.priority = UILayoutPriorityDefaultHigh;
    wide.active = YES;
}

- (UILabel *)labelOfSize:(CGFloat)size weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.font = FBPFont(size, weight);
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    return label;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    _wasIdleOff = UIApplication.sharedApplication.idleTimerDisabled;
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    [self begin];
}

- (void)dealloc { [_timer invalidate]; }

#pragma mark One list after the other

- (NSString *)nameOfKind:(NSInteger)kind {
    return FBPL(kind == LEMPeopleFriends ? @"analysis.kind.friends"
              : kind == LEMPeopleFollowers ? @"analysis.kind.followers" : @"analysis.kind.following");
}

- (void)begin {
    if (!LEMUserSession() || [LEMAccountNumber() isEqualToString:@"0"]) {
        [self closeWithProblem:FBPL(@"analysis.problem.session")];
        return;
    }
    if (!lemPrepare()) {
        FBPTraceLine(@"analysis · this Facebook has no list this can read");
        [self closeWithProblem:FBPL(@"analysis.problem.version")];
        return;
    }
    _kind = LEMPeopleFriends;
    [self openList];
}

- (void)openList {
    id session = LEMUserSession();
    NSString *account = LEMAccountNumber();
    if (_kind == LEMPeopleFriends)
        _helper = [[objc_getClass("FBProfileFriendListSelfAllHelper") alloc] initWithHasConnectionList:NO];
    else if (_kind == LEMPeopleFollowers)
        _helper = [[objc_getClass("FBProfileConnectionListFollowersHelper") alloc] initWithIsViewingSelfProfile:YES];
    else
        _helper = [[objc_getClass("FBProfileConnectionListFollowingHelper") alloc] initWithIsViewingSelfProfile:YES];
    lemWatch(_helper);
    _state = (LEMScanState){0};

    // The screen puts the logger into a dictionary, so it may not be nil.
    id logger = [[objc_getClass("FBProfileEngagementEventsLogger") alloc]
        initWithProfileSessionID:NSUUID.UUID.UUIDString session:session];
    _page = session && _helper && logger
                ? [[objc_getClass("FBProfileFriendListViewController") alloc] initWithSession:session targetID:account
                                                                                       helper:_helper
                                                                profileEngagementEventsLogger:logger]
                : nil;
    if (!_page) {
        [self closeWithProblem:FBPL(@"analysis.problem.version")];
        return;
    }
    if ([_page respondsToSelector:@selector(fb_setFallbackIntentHandlingAncestorVC:)] && self.presentingViewController)
        [_page fb_setFallbackIntentHandlingAncestorVC:self.presentingViewController];
    [self addChildViewController:_page];
    _page.view.frame = self.view.bounds;
    _page.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _page.view.userInteractionEnabled = NO;
    [self.view insertSubview:_page.view belowSubview:_shade];
    [_page didMoveToParentViewController:self];

    _step.text = [NSString stringWithFormat:FBPL(@"analysis.scan.step"), (long)_kind + 1, (long)LEMPeopleKinds,
                                            [self nameOfKind:_kind]];
    _count.text = FBPL(@"analysis.scan.opening");
    [_bar setProgress:0 animated:NO];
    FBPTraceLine(@"analysis · list %ld opened", (long)_kind);

    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 / LEMScanTicksPerSecond repeats:YES
                                               block:^(NSTimer *timer) { [weakSelf tick]; }];
}

- (void)closeList {
    [_timer invalidate];
    _timer = nil;
    lemWatch(nil);
    [_page willMoveToParentViewController:nil];
    [_page.view removeFromSuperview];
    [_page removeFromParentViewController];
    _page = nil;
    _helper = nil;
}

- (void)tick {
    LEMScanSight sight = {0};
    os_unfair_lock_lock(&gLock);
    id list = gList;
    sight.answered = gAnswered;
    sight.read = (NSInteger)gOrder.count;
    sight.total = gTotal;
    os_unfair_lock_unlock(&gLock);
    sight.listed = (NSInteger)[list count];
    if ([list respondsToSelector:@selector(hasNextPage)]) sight.hasNext = [list hasNextPage];
    else sight.hasNext = sight.listed < sight.total; // a list that cannot say so is not taken for a whole one
    if ([list respondsToSelector:@selector(isLoadingNext)]) sight.loading = [list isLoadingNext];
    if ([list respondsToSelector:@selector(paginationLoadHadError)]) sight.failed = [list paginationLoadHadError];
    [self show:sight];

    LEMScanStep step = LEMScanNext(&_state, sight);
    switch (step) {
        case LEMScanWait: break;
        case LEMScanScroll: [self scrollToEnd]; break;
        case LEMScanLoad: [self loadOnFrom:list]; break;
        case LEMScanDone:
        case LEMScanPartial: [self takeList:list sight:sight complete:step == LEMScanDone]; break;
        case LEMScanFail:
            FBPTraceLine(@"analysis · list %ld never came", (long)_kind);
            [_problems addObject:[NSString stringWithFormat:FBPL(@"analysis.problem.list"), [self nameOfKind:_kind]]];
            [self next];
            break;
    }
}

- (void)show:(LEMScanSight)sight {
    if (!sight.answered) return;
    NSInteger got = MAX(sight.read, sight.listed);
    if (sight.total > 0) {
        _count.text = [NSString stringWithFormat:FBPL(@"analysis.scan.countof"), (long)got, (long)MAX(sight.total, got)];
        [_bar setProgress:MIN(1.0f, (float)got / (float)sight.total) animated:YES];
    } else {
        _count.text = [NSString stringWithFormat:FBPL(@"analysis.scan.count"), (long)got];
    }
}

/// The app's list is the tallest scroll view that fills the page.
static UIScrollView *lemListView(UIView *view, NSInteger depth) {
    if (depth > 12) return nil;
    UIScrollView *best = nil;
    if ([view isKindOfClass:UIScrollView.class] && view.bounds.size.height > 200) best = (UIScrollView *)view;
    for (UIView *child in view.subviews) {
        UIScrollView *found = lemListView(child, depth + 1);
        if (found && found.contentSize.height > best.contentSize.height) best = found;
    }
    return best;
}

- (void)scrollToEnd {
    UIScrollView *view = lemListView(_page.view, 0);
    UIEdgeInsets inset = view.adjustedContentInset;
    CGFloat end = view.contentSize.height + inset.bottom - view.bounds.size.height;
    if (!view || end <= -inset.top || fabs(view.contentOffset.y - end) < 1) return;
    [view setContentOffset:CGPointMake(view.contentOffset.x, end) animated:NO];
}

- (void)loadOnFrom:(id)list {
    id session = LEMUserSession();
    id service = [session respondsToSelector:@selector(graphQLService)] ? [session graphQLService] : nil;
    if (!service || ![list respondsToSelector:@selector(loadNextPageWithService:pageSize:loadUUID:callbackQueue:)]) return;
    FBPTraceLine(@"analysis · asked for the next page after %lu", (unsigned long)[list count]);
    [list loadNextPageWithService:service pageSize:50 loadUUID:NSUUID.UUID.UUIDString
                    callbackQueue:dispatch_get_main_queue()];
}

- (void)takeList:(id)list sight:(LEMScanSight)sight complete:(BOOL)complete {
    // Rows off screen may not have been made; then the entries themselves are asked.
    if (sight.read < sight.listed) {
        id helper = _helper;
        for (id entry in (NSArray *)list) {
            id actor = [entry respondsToSelector:@selector(graphQLID)] && [entry respondsToSelector:@selector(name)]
                           ? entry : ([entry respondsToSelector:@selector(node)] ? [entry node] : nil);
            lemSeen(helper, actor);
        }
    }
    NSMutableArray<LEMPerson *> *people = [NSMutableArray array];
    os_unfair_lock_lock(&gLock);
    for (NSString *number in gOrder) [people addObject:gPeople[number]];
    os_unfair_lock_unlock(&gLock);

    NSString *own = LEMAccountNumber();
    [people filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LEMPerson *person, NSDictionary *bindings) {
        return ![person.number isEqualToString:own];
    }]];
    if (!list) complete = NO; // an answer without a list is not an empty list
    // A few entries have no name any more (closed accounts); more than that is not a whole list.
    if (complete && (NSInteger)people.count + MAX(3, sight.listed / 20) < sight.listed) complete = NO;
    BOOL taken = [_book takeKind:(LEMPeopleKind)_kind people:people total:sight.total complete:complete date:NSDate.date];
    if (taken) _changed = [_book save] || _changed;
    FBPTraceLine(@"analysis · list %ld · %lu people of %ld entries, Facebook says %ld · %@ · %@", (long)_kind,
                 (unsigned long)people.count, (long)sight.listed, (long)sight.total,
                 complete ? @"to the end" : @"stopped short", taken ? @"kept" : @"not kept");
    if (!complete)
        [_problems addObject:[NSString stringWithFormat:FBPL(@"analysis.problem.partial"), [self nameOfKind:_kind]]];
    else if (!taken) [_problems addObject:FBPL(@"analysis.problem.odd")];
    [self next];
}

- (void)next {
    [self closeList];
    if (++_kind >= LEMPeopleKinds) {
        [self closeWithProblem:_problems.count ? [_problems componentsJoinedByString:@"\n"] : nil];
        return;
    }
    _step.text = [NSString stringWithFormat:FBPL(@"analysis.scan.step"), (long)_kind + 1, (long)LEMPeopleKinds,
                                            [self nameOfKind:_kind]];
    _count.text = FBPL(@"analysis.scan.opening");
    // A breath between lists, as a person would take.
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) strong = weakSelf;
        if (strong && !strong->_closing) [strong openList];
    });
}

- (void)stopTapped { [self closeWithProblem:FBPL(@"analysis.problem.stopped")]; }

- (void)closeWithProblem:(NSString *)problem {
    if (_closing) return;
    _closing = YES;
    [self closeList];
    UIApplication.sharedApplication.idleTimerDisabled = _wasIdleOff;
    BOOL changed = _changed;
    void (^done)(BOOL, NSString *) = _done;
    _done = nil;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(changed, problem); }];
}

@end

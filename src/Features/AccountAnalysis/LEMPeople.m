// See LEMPeople.h.

#import "LEMPeople.h"

@implementation LEMPerson
@end
@implementation LEMPeopleList
@end

static const NSInteger kFormat = 1;

@implementation LEMPeopleBook {
    NSString *_path;
    NSMutableDictionary<NSNumber *, LEMPeopleList *> *_lists;
    NSMutableDictionary<NSString *, LEMPerson *> *_people;
    NSMutableDictionary<NSString *, NSDate *> *_former;
    NSInteger _doubted;   // friends missing in a reading too odd to believe at once
}

+ (NSString *)folder {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
                         ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:@"LEMAnalysis"];
}

+ (instancetype)bookForAccount:(NSString *)account {
    NSString *name = [(account.length ? account : @"0") stringByAppendingPathExtension:@"plist"];
    return [[self alloc] initWithPath:[[self folder] stringByAppendingPathComponent:name.lastPathComponent]];
}

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _path = [path copy];
        [self clear];
        [self load];
    }
    return self;
}

- (void)clear {
    _lists = [NSMutableDictionary dictionary];
    _people = [NSMutableDictionary dictionary];
    _former = [NSMutableDictionary dictionary];
    _doubted = 0;
}

#pragma mark - The file

static id lemAs(id value, Class kind) { return [value isKindOfClass:kind] ? value : nil; }

- (void)load {
    NSDictionary *root = lemAs([NSDictionary dictionaryWithContentsOfFile:_path], NSDictionary.class);
    if ([lemAs(root[@"format"], NSNumber.class) integerValue] != kFormat) return;

    NSDictionary *people = lemAs(root[@"people"], NSDictionary.class);
    for (NSString *number in people) {
        NSDictionary *entry = lemAs(people[number], NSDictionary.class);
        NSString *name = lemAs(entry[@"n"], NSString.class);
        if (!name) continue;
        LEMPerson *person = [LEMPerson new];
        person.number = number;
        person.name = name;
        person.picture = lemAs(entry[@"p"], NSString.class);
        person.page = [lemAs(entry[@"g"], NSNumber.class) boolValue];
        _people[number] = person;
    }
    NSDictionary *lists = lemAs(root[@"lists"], NSDictionary.class);
    for (NSInteger kind = 0; kind < LEMPeopleKinds; kind++) {
        NSDictionary *entry = lemAs(lists[@(kind).stringValue], NSDictionary.class);
        NSArray *numbers = lemAs(entry[@"ids"], NSArray.class);
        NSDate *date = lemAs(entry[@"date"], NSDate.class);
        if (!numbers || !date) continue;
        LEMPeopleList *list = [LEMPeopleList new];
        NSMutableArray *kept = [NSMutableArray arrayWithCapacity:numbers.count];
        for (id number in numbers) if (lemAs(number, NSString.class) && _people[number]) [kept addObject:number];
        list.numbers = kept;
        list.total = [lemAs(entry[@"total"], NSNumber.class) integerValue];
        list.complete = [lemAs(entry[@"complete"], NSNumber.class) boolValue];
        list.date = date;
        _lists[@(kind)] = list;
    }
    NSDictionary *former = lemAs(root[@"former"], NSDictionary.class);
    for (NSString *number in former) {
        NSDate *date = lemAs(former[number], NSDate.class);
        if (date && _people[number]) _former[number] = date;
    }
    _doubted = [lemAs(root[@"doubted"], NSNumber.class) integerValue];
}

- (BOOL)save {
    NSMutableSet *used = [NSMutableSet setWithArray:_former.allKeys];
    NSMutableDictionary *lists = [NSMutableDictionary dictionary];
    for (NSNumber *kind in _lists) {
        LEMPeopleList *list = _lists[kind];
        [used addObjectsFromArray:list.numbers];
        lists[kind.stringValue] = @{ @"ids" : list.numbers, @"total" : @(list.total),
                                     @"complete" : @(list.complete), @"date" : list.date };
    }
    NSMutableDictionary *people = [NSMutableDictionary dictionaryWithCapacity:used.count];
    for (NSString *number in used) {
        LEMPerson *person = _people[number];
        if (!person) continue;
        NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithObject:person.name forKey:@"n"];
        if (person.picture) entry[@"p"] = person.picture;
        if (person.page) entry[@"g"] = @YES;
        people[number] = entry;
    }
    NSDictionary *root = @{ @"format" : @(kFormat), @"people" : people, @"lists" : lists,
                            @"former" : _former, @"doubted" : @(_doubted) };
    [NSFileManager.defaultManager createDirectoryAtPath:_path.stringByDeletingLastPathComponent
                            withIntermediateDirectories:YES attributes:nil error:NULL];
    return [root writeToFile:_path atomically:YES];
}

- (void)erase {
    [self clear];
    [NSFileManager.defaultManager removeItemAtPath:_path error:NULL];
}

#pragma mark - A fresh reading

- (LEMPeopleList *)listOfKind:(LEMPeopleKind)kind { return _lists[@(kind)]; }

- (BOOL)takeKind:(LEMPeopleKind)kind people:(NSArray<LEMPerson *> *)people
           total:(NSInteger)total complete:(BOOL)complete date:(NSDate *)date {
    LEMPeopleList *old = _lists[@(kind)];
    // Half a list says who is on it, not who is missing: it must not push out a whole one.
    if (!complete && (old.complete || !people.count)) return NO;

    NSMutableArray *numbers = [NSMutableArray arrayWithCapacity:people.count];
    NSMutableSet *seen = [NSMutableSet setWithCapacity:people.count];
    for (LEMPerson *person in people) {
        if (!person.number.length || !person.name.length || [seen containsObject:person.number]) continue;
        [seen addObject:person.number];
        [numbers addObject:person.number];
        _people[person.number] = person;
    }

    if (kind == LEMPeopleFriends && complete) {
        [_former removeObjectsForKeys:seen.allObjects];
        if (old.complete) {
            NSMutableArray *missing = [NSMutableArray array];
            for (NSString *number in old.numbers) if (![seen containsObject:number]) [missing addObject:number];
            NSInteger gone = (NSInteger)missing.count, had = (NSInteger)old.numbers.count;
            // Friends seldom leave by the dozen. More likely Facebook held some back, so
            // the old list stands until a second reading says the same.
            BOOL odd = gone > MAX(10, had * 3 / 10) || (gone == had && had > 2);
            if (odd && labs((long)(gone - _doubted)) > MAX(2, gone / 20)) {
                _doubted = gone;
                return NO;
            }
            for (NSString *number in missing) if (!_former[number]) _former[number] = date;
        }
        _doubted = 0;
    }

    LEMPeopleList *list = [LEMPeopleList new];
    list.numbers = numbers;
    list.total = total;
    list.complete = complete;
    list.date = date;
    _lists[@(kind)] = list;
    return YES;
}

#pragma mark - Comparing

- (BOOL)hasResults { return _lists[@(LEMPeopleFollowers)] && _lists[@(LEMPeopleFollowing)]; }

- (BOOL)followComplete {
    return _lists[@(LEMPeopleFollowers)].complete && _lists[@(LEMPeopleFollowing)].complete;
}

- (NSDate *)lastDate {
    NSDate *last = nil;
    for (LEMPeopleList *list in _lists.allValues) last = last ? [last laterDate:list.date] : list.date;
    return last;
}

- (BOOL)isFriend:(NSString *)number {
    return [_lists[@(LEMPeopleFriends)].numbers containsObject:number];
}

/// The numbers of a follow list. Friends follow each other unless one of them stopped it,
/// and on some profiles Facebook leaves every friend off these lists. A list with not one
/// friend on it is that kind, and friends then count as being on it.
- (NSSet<NSString *> *)follow:(LEMPeopleKind)kind {
    NSMutableSet *set = [NSMutableSet setWithArray:_lists[@(kind)].numbers ?: @[]];
    NSSet *friends = [NSSet setWithArray:_lists[@(LEMPeopleFriends)].numbers ?: @[]];
    if (friends.count && ![set intersectsSet:friends]) [set unionSet:friends];
    return set;
}

- (NSArray<LEMPerson *> *)peopleFrom:(LEMPeopleKind)kind notOn:(BOOL)absent {
    LEMPeopleKind other = kind == LEMPeopleFollowing ? LEMPeopleFollowers : LEMPeopleFollowing;
    NSSet *across = [self follow:other];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *number in _lists[@(kind)].numbers) {
        if ([across containsObject:number] != absent && _people[number]) [found addObject:_people[number]];
    }
    return found;
}

- (NSArray<LEMPerson *> *)notFollowingBack {
    return self.hasResults ? [self peopleFrom:LEMPeopleFollowing notOn:YES] : @[];
}

- (NSArray<LEMPerson *> *)fans {
    return self.hasResults ? [self peopleFrom:LEMPeopleFollowers notOn:YES] : @[];
}

- (NSArray<LEMPerson *> *)mutuals {
    if (!self.hasResults) return @[];
    NSSet *following = [self follow:LEMPeopleFollowing], *followers = [self follow:LEMPeopleFollowers];
    NSMutableSet *taken = [NSMutableSet set];
    NSMutableArray *found = [NSMutableArray array];
    // Friends come last: they are only on none of the two lists where Facebook left them off.
    for (NSNumber *kind in @[ @(LEMPeopleFollowing), @(LEMPeopleFollowers), @(LEMPeopleFriends) ]) {
        LEMPeopleList *list = _lists[kind];
        for (NSString *number in list.numbers) {
            if (![following containsObject:number] || ![followers containsObject:number]) continue;
            if ([taken containsObject:number] || !_people[number]) continue;
            [taken addObject:number];
            [found addObject:_people[number]];
        }
    }
    return found;
}

- (BOOL)friendsLeftOff {
    NSSet *friends = [NSSet setWithArray:[self listOfKind:LEMPeopleFriends].numbers ?: @[]];
    if (!self.hasResults || !friends.count) return NO;
    return ![friends intersectsSet:[NSSet setWithArray:[self listOfKind:LEMPeopleFollowing].numbers]] ||
           ![friends intersectsSet:[NSSet setWithArray:[self listOfKind:LEMPeopleFollowers].numbers]];
}

- (NSArray<LEMPerson *> *)formerFriends {
    NSArray *numbers = [_former.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult order = [self->_former[b] compare:self->_former[a]];
        return order != NSOrderedSame ? order : [a compare:b];
    }];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *number in numbers) {
        LEMPerson *known = _people[number];
        if (!known) continue;
        LEMPerson *person = [LEMPerson new];
        person.number = known.number;
        person.name = known.name;
        person.picture = known.picture;
        person.page = known.page;
        person.missedOn = _former[number];
        [found addObject:person];
    }
    return found;
}

- (void)forgetFormerFriends { [_former removeAllObjects]; }

@end

#pragma mark - What to do next

LEMScanStep LEMScanNext(LEMScanState *state, LEMScanSight sight) {
    const NSInteger second = LEMScanTicksPerSecond;
    state->ticks++;
    if (!sight.answered) return state->ticks > 40 * second ? LEMScanFail : LEMScanWait;

    NSInteger seen = sight.listed + sight.read;
    if (seen != state->seen) {
        state->seen = seen;
        state->idle = 0;
        state->errors = 0;
    } else {
        state->idle++;
    }
    if (sight.listed >= LEMScanMost) return LEMScanPartial;

    if (sight.hasNext) {
        if (sight.loading) return state->idle > 45 * second ? LEMScanPartial : LEMScanWait;
        if (sight.failed && state->idle % (5 * second) == 4 * second) {
            return ++state->errors > 3 ? LEMScanPartial : LEMScanLoad;
        }
        if (state->idle > 40 * second) return LEMScanPartial;
        // Scrolling is how the app is meant to load on; asking is for when it does not.
        return !sight.failed && state->idle % (5 * second) == 4 * second ? LEMScanLoad : LEMScanScroll;
    }

    if (sight.loading) return state->idle > 45 * second ? LEMScanPartial : LEMScanWait;
    // The first thing handed over can be an older copy, so the end has to hold for a while.
    if (state->idle < 4 * second) return LEMScanScroll;
    if (!sight.listed && !sight.read && sight.total > 0) {
        return state->idle > 15 * second ? LEMScanPartial : LEMScanWait;
    }
    return sight.failed ? LEMScanPartial : LEMScanDone;
}

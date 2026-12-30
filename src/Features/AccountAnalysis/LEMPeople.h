// Friends, followers and followed of one account, as last read, and what follows from
// comparing them. No view and no Facebook class in here, so all of it can be tested.
// Everything stays in one file on the phone.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LEMPeopleKind) {
    LEMPeopleFriends = 0,
    LEMPeopleFollowers = 1,
    LEMPeopleFollowing = 2,
};
enum { LEMPeopleKinds = 3 };

@interface LEMPerson : NSObject
@property (nonatomic, copy) NSString *number;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy, nullable) NSString *picture;
@property (nonatomic, assign) BOOL page;
/// When a former friend was first missed; nil elsewhere.
@property (nonatomic, strong, nullable) NSDate *missedOn;
@end

@interface LEMPeopleList : NSObject
@property (nonatomic, copy) NSArray<NSString *> *numbers;
/// What Facebook itself says the count is; 0 when it does not say.
@property (nonatomic, assign) NSInteger total;
/// Read to the last page.
@property (nonatomic, assign) BOOL complete;
@property (nonatomic, strong) NSDate *date;
@end

@interface LEMPeopleBook : NSObject

- (instancetype)initWithPath:(NSString *)path;
/// The book of an account, kept in Application Support.
+ (instancetype)bookForAccount:(NSString *)account;

- (nullable LEMPeopleList *)listOfKind:(LEMPeopleKind)kind;
/// Takes in a fresh reading. A partial one never replaces a complete one.
- (BOOL)takeKind:(LEMPeopleKind)kind people:(NSArray<LEMPerson *> *)people
           total:(NSInteger)total complete:(BOOL)complete date:(NSDate *)date;
- (BOOL)save;
- (void)erase;

@property (nonatomic, readonly) BOOL hasResults;       // both follow lists are there
@property (nonatomic, readonly) BOOL followComplete;   // and both were read to the end
@property (nonatomic, readonly, nullable) NSDate *lastDate;

- (NSArray<LEMPerson *> *)notFollowingBack;  // followed by me, not following me
- (NSArray<LEMPerson *> *)fans;              // following me, not followed by me
- (NSArray<LEMPerson *> *)mutuals;
/// Facebook keeps friends off a follow list, so they are taken to follow each other.
@property (nonatomic, readonly) BOOL friendsLeftOff;
/// Were on the friends list and are not any more. Facebook does not say why.
- (NSArray<LEMPerson *> *)formerFriends;
- (void)forgetFormerFriends;
- (BOOL)isFriend:(NSString *)number;

@end

#pragma mark - What to do next while a list is being read

typedef NS_ENUM(NSInteger, LEMScanStep) {
    LEMScanWait,
    LEMScanScroll,      // go to the end of the list, which makes the app load on
    LEMScanLoad,        // ask the app's own list for its next page
    LEMScanDone,        // last page reached
    LEMScanPartial,     // stopped short: keep what there is, marked as incomplete
    LEMScanFail,        // the list never came
};

/// What is seen of the list, twice a second.
typedef struct {
    BOOL answered;      // the app has handed the list over at least once
    BOOL hasNext, loading, failed;
    NSInteger listed;   // entries in the app's list
    NSInteger read;     // people taken from it
    NSInteger total;    // Facebook's own count, 0 when unknown
} LEMScanSight;

typedef struct {
    NSInteger ticks, idle, errors, seen;
} LEMScanState;

enum { LEMScanTicksPerSecond = 2, LEMScanMost = 10000 };

#ifdef __cplusplus
extern "C"
#endif
LEMScanStep LEMScanNext(LEMScanState *state, LEMScanSight sight);

NS_ASSUME_NONNULL_END

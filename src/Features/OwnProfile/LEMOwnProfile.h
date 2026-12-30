// Whose profile this is, for the decorative badge and counts. Nobody types a name any
// more: it is read once from the head of the person's own profile and kept for that
// account. Nothing of it leaves the phone.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The head of the signed-in person's own profile, as it stands on screen.
@interface LEMProfileHeader : NSObject
@property (nonatomic, strong) UIView *nameView;
@property (nonatomic, copy) NSString *name;
/// The button only one's own profile has: Dashboard, Edit profile, Add to story.
@property (nonatomic, strong) UIView *markerView;
/// Pieces of a real "N followers · N following" line between the two.
@property (nonatomic, copy) NSArray<UIView *> *followViews;
/// Pieces of the "N friends" line, which stands there when the other does not.
@property (nonatomic, copy) NSArray<UIView *> *friendsViews;
@end

#ifdef __cplusplus
extern "C" {
#endif

/// The person's display name: typed under Advanced, else learned. nil: not known yet.
NSString *_Nullable LEMOwnName(void);
/// The learned one alone, for Settings to show.
NSString *_Nullable LEMLearnedOwnName(void);

/// The signed-in session, a FBUserSession; nil until the app has made one.
id _Nullable LEMUserSession(void);
/// The account's number, "0" when it is not known.
NSString *LEMAccountNumber(void);

/// Walks the window; for a scheduled pass, never from inside layout.
LEMProfileHeader *_Nullable LEMFindOwnProfileHeader(void);
BOOL LEMTextIsOwnMarker(NSString *_Nullable text);
/// What a FoATextKitView draws; nil for any other view.
NSAttributedString *_Nullable LEMFoAText(UIView *view);

/// Marks text LEM has put its own line over: see-through, but still what the page says.
void LEMSetCovered(UIView *view, BOOL covered);

/// The parts with no view in them, apart so that they can be tested.
NSString *_Nullable LEMCleanName(NSString *_Nullable raw);
BOOL LEMTextIsFollowPiece(NSString *_Nullable text);
BOOL LEMTextIsFriendsPiece(NSString *_Nullable text);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

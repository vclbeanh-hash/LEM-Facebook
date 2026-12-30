// Reads the signed-in person's own friends, followers and followed off Facebook's own
// list screens. The screens are the app's, opened one after the other and moved along to
// the end; every request is the one the app sends for a person scrolling. Nothing is
// followed, unfollowed or sent anywhere.

#import <UIKit/UIKit.h>
#import "LEMPeople.h"

NS_ASSUME_NONNULL_BEGIN

@interface LEMPeopleScanController : UIViewController
/// done runs once, on the main thread, after the screen has closed. problem is a text for
/// the person, nil when all went well.
- (instancetype)initWithBook:(LEMPeopleBook *)book done:(void (^)(BOOL changed, NSString *_Nullable problem))done;
@end

NS_ASSUME_NONNULL_END

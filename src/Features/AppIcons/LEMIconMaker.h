// An icon of one's own from any picture. iOS lets an app change its icon only to pictures
// that came inside the app, so this one is a second icon on the Home Screen that opens the
// app: a web clip in a profile the person installs, and can delete like any app.

#import <UIKit/UIKit.h>

@interface LEMIconMaker : NSObject
+ (void)startFrom:(UIViewController *)page;
@end

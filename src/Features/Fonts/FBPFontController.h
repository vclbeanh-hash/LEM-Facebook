// Lists the original font plus every custom font bundled with the tweak, each
// previewed in its own typeface, and applies the chosen one.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FBPFontController : UITableViewController
/// The same page for the font of one thing (logo, name, title). init: the font of all.
- (instancetype)initForKey:(NSString *)key title:(NSString *)title;
@end

NS_ASSUME_NONNULL_END

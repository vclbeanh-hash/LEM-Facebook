// The looks of the menu: its ground, the head of the first page, the page of the themes
// and the preview of one's own profile. All in the colours of the theme that is on.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// Behind a table: the picture of the theme, washed out and dark. Plain without a theme.
UIView *LEMMenuGround(void);
/// What a card on it is filled with.
UIColor *LEMMenuCard(void);
/// The bars over it.
void LEMMenuDressBar(UINavigationController *_Nullable navigation);
/// Two colours for the tile behind an icon, always the same for the same icon.
NSArray *LEMMenuTile(NSString *icon);

/// Puts a theme on ("off" and "auto" as well).
void LEMMenuPickTheme(NSString *choice);
/// Frame, plate, name and logo take the colours of the theme.
void LEMMenuMatchAll(void);

#ifdef __cplusplus
}
#endif

/// The head of the first page: name and version, the themes, four switches.
@interface LEMMenuHome : UIView
@property (nonatomic, copy) void (^onAllThemes)(void);
/// switchAction is sent to target with a UISwitch, as from any row.
- (instancetype)initWithVersion:(NSString *)version target:(id)target makeSwitch:(UISwitch * (^)(NSString *key))makeSwitch;
- (void)refresh;
- (CGFloat)heightFor:(CGFloat)width;
@end

/// The themes as pictures.
@interface LEMThemeController : UIViewController
@end

/// One's own profile as it will look, and the names of the sections under it.
@interface LEMProfilePreview : UIView
@property (nonatomic, copy) void (^onSection)(NSInteger section);
- (void)refresh;
+ (CGFloat)height;
@end

/// Who made it: two cards beside each other.
extern NSString *const LEMMotto;
@interface LEMContactCell : UITableViewCell
@end

NS_ASSUME_NONNULL_END

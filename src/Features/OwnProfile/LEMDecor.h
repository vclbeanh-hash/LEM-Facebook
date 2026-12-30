// The frame around the picture and the title under it, on the signed-in person's own
// profile and on this phone only.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// Is a frame or a title asked for in Settings?
BOOL LEMDecorWanted(void);
/// Something at the head of a profile was drawn: look at the page once it has settled.
void LEMDecorLook(void);

/// The frames there are, "none" first.
NSArray<NSString *> *LEMFrameStyles(void);
/// The one chosen; an unknown one counts as "none".
NSString *LEMFrameStyle(void);
/// The one to draw: "season" is the season of now.
NSString *LEMFrameShown(void);
/// How far its ornaments reach, in radii of the picture.
CGFloat LEMFrameReach(NSString *style);
/// The plates a title can stand on: "plain" first, then "season", then each by itself.
NSArray<NSString *> *LEMPlateStyles(void);
NSString *LEMPlateStyle(void);
/// The frame and the title as they stand in Settings, around a picture of this radius in
/// the middle of the view: for the preview in the menu.
UIView *LEMDecorPreview(CGFloat radius);
/// A frame for a round picture of this radius, centred in the image. nil: none.
UIImage *_Nullable LEMFrameImage(NSString *style, CGFloat radius);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

// Colours that flow through words, with a light going over them now and then. The colours
// are cut by a picture of the words, so they can lie over any label or image.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// The colours of a mode of the pickers ("aurora", "rainbow", "tet", "sea", "custom"), in
/// the order they flow; own: the colour for "custom". Any other mode counts as "aurora".
NSArray<UIColor *> *LEMFlowColors(NSString *_Nullable mode, UIColor *_Nullable own);
/// All of them, in the order of the pickers.
NSArray<NSString *> *LEMColorModes(void);
/// The colour of a mode somewhere along the words, 0 to 1, for words that stand still.
UIColor *LEMFlowColorAt(NSString *_Nullable mode, UIColor *_Nullable own, CGFloat at);
/// FBPFontHooks.xm. nil: no such family.
UIFont *_Nullable LEMFontNamed(NSString *_Nullable family, CGFloat size, UIFontWeight weight);
/// The words of a label as it would draw them, on nothing.
UIImage *_Nullable LEMWordsShape(UILabel *label, CGSize size);

#ifdef __cplusplus
}
#endif

@interface LEMShimmerView : UIView
/// Little stars that light up around the words. Set before showShape.
@property (nonatomic) BOOL stars;
/// Where the words begin and end inside the view, as parts of its size: the stars go by it.
@property (nonatomic) CGRect wordsPart;
/// shape covers the whole view. darkWords: words in deep colours on something pale, over
/// which a white light would make them vanish. Asked again for the same, it does nothing.
- (void)showShape:(UIImage *)shape colors:(NSArray<UIColor *> *)colors darkWords:(BOOL)darkWords key:(NSString *)key;
@end

NS_ASSUME_NONNULL_END

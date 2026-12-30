// Posts the person does not want to see, by words in the text or, for an entry that
// starts with @, by who wrote it. Only looks at the feed as it arrives on this phone.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// One entry per line, tidied: no blanks, no doubles.
NSArray<NSString *> *LEMWordsFromText(NSString *_Nullable text);
/// The entry a post is hidden for, nil when it stays. Whole words, any case, accents as typed.
NSString *_Nullable LEMWordHit(NSArray<NSString *> *words, NSArray<NSString *> *texts, NSArray<NSString *> *authors);
/// What a feed story says and who says it, the shared post inside it included.
void LEMReadStory(id _Nullable story, NSMutableArray<NSString *> *texts, NSMutableArray<NSString *> *authors,
                  NSMutableArray<NSString *> *numbers);

/// Asked for every model the feed builds. Defined in LEMExtras.xm.
BOOL LEMModelHasHiddenWord(id model);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

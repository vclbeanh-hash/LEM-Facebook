#pragma once
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
void LEMStartTools(void);
void LEMPickWallpaper(UIViewController *owner);
void LEMClearWallpaper(void);
void LEMReelEnded(id controller);
UIImage *LEMPersonalImage(void);
#ifdef __cplusplus
}
#endif

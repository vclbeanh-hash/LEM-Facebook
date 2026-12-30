// LEM Facebook 1.1.30 • 2026-12-30 • GPL-3.0
#import "LEM130.h"
#import "FBPPrefs.h"
#import "FBPSettingsController.h"
#import "LEMMenu.h"
#import "LEMSeason.h"
#import <PhotosUI/PhotosUI.h>
#import <ImageIO/ImageIO.h>
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *picturePath(void) {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    return [base stringByAppendingPathComponent:@"LEM-Facebook/Wallpaper.jpg"];
}
static NSUInteger requestNumber;
static void warn(UIViewController *owner, NSString *message) {
    if (!owner.view.window || owner.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Ảnh nền cá nhân" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [owner presentViewController:alert animated:YES completion:nil];
}
void LEMClearWallpaper(void) {
    ++requestNumber;
    [NSFileManager.defaultManager removeItemAtPath:picturePath() error:nil];
    [FBPPrefs.shared setString:nil forKey:@"lemPhotoID"];
    [FBPPrefs.shared setBool:NO forKey:@"lemPhotoOn"];
    [FBPPrefs.shared commit];
}
@interface LEMPicker : NSObject <PHPickerViewControllerDelegate>
@property(nonatomic,weak) UIViewController *owner;
@end
@implementation LEMPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    UIViewController *owner=self.owner;
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *item=results.firstObject.itemProvider;
    if (!item) return;
    NSUInteger ticket=++requestNumber;
    CGSize screen=UIScreen.mainScreen.bounds.size;
    [item loadFileRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSURL *url, NSError *error) {
        CGImageSourceRef src=url ? CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL) : NULL;
        NSDictionary *opts=@{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                             (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
                             (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@2400};
        CGImageRef cg=src ? CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts) : NULL;
        if (src) CFRelease(src);
        NSData *jpeg=nil;
        if (cg) {
            UIImage *image=[UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
            CGSize target=CGSizeMake(1080,round(1080*MAX(screen.height,screen.width)/MAX(1,MIN(screen.width,screen.height))));
            CGFloat scale=MAX(target.width/image.size.width,target.height/image.size.height);
            CGSize fitted=CGSizeMake(image.size.width*scale,image.size.height*scale);
            UIGraphicsImageRendererFormat *fmt=[UIGraphicsImageRendererFormat defaultFormat];
            fmt.scale=1; fmt.opaque=YES;
            UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:target format:fmt];
            jpeg=[renderer JPEGDataWithCompressionQuality:0.88 actions:^(UIGraphicsImageRendererContext *ctx){
                [image drawInRect:CGRectMake((target.width-fitted.width)/2,(target.height-fitted.height)/2,fitted.width,fitted.height)];
            }];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ticket!=requestNumber) return;
            NSString *path=picturePath();
            [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            if (!jpeg || ![jpeg writeToFile:path options:NSDataWritingAtomic|NSDataWritingFileProtectionComplete error:nil]) {
                warn(owner,@"Không lưu được ảnh. Anh thử chọn ảnh khác nhé."); return;
            }
            NSURL *local=[NSURL fileURLWithPath:path];
            [local setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
            [FBPPrefs.shared setString:NSUUID.UUID.UUIDString forKey:@"lemPhotoID"];
            [FBPPrefs.shared setBool:YES forKey:@"lemPhotoOn"];
            NSString *theme=[FBPPrefs.shared stringForKey:FBPKeyLemSeason];
            if (![theme isEqualToString:@"auto"] && ![LEMSeasons() containsObject:theme]) LEMMenuPickTheme(@"auto");
            else [FBPPrefs.shared commit];
            if ([owner respondsToSelector:@selector(reloadCurrentCategory)])
                ((void(*)(id,SEL))objc_msgSend)(owner,@selector(reloadCurrentCategory));
        });
    }];
}
@end
void LEMPickWallpaper(UIViewController *owner) {
    PHPickerConfiguration *cfg=[PHPickerConfiguration new]; cfg.filter=PHPickerFilter.imagesFilter; cfg.selectionLimit=1;
    PHPickerViewController *picker=[[PHPickerViewController alloc] initWithConfiguration:cfg];
    LEMPicker *receiver=[LEMPicker new]; receiver.owner=owner;
    objc_setAssociatedObject(picker,@selector(picker:didFinishPicking:),receiver,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    picker.delegate=receiver;
    [owner presentViewController:picker animated:YES completion:nil];
}

static UIWindow *activeWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState!=UISceneActivationStateForegroundActive) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows)
            if (w.isKeyWindow && w.windowLevel==UIWindowLevelNormal && !w.hidden) return w;
    }
    return nil;
}
static UIButton *cover, *bubble;
static BOOL effects, shake, quick, automatic;
static void reveal(void) { [cover removeFromSuperview]; cover=nil; }
static void hidePage(UIWindow *w) {
    if (!w || cover) return;
    cover=[UIButton buttonWithType:UIButtonTypeCustom];
    cover.frame=w.bounds; cover.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    cover.backgroundColor=[UIColor colorWithRed:0.035 green:0.05 blue:0.09 alpha:1];
    cover.accessibilityViewIsModal=YES;
    [cover setTitle:@"Chạm để hiện lại Facebook" forState:UIControlStateNormal];
    [cover setImage:[UIImage systemImageNamed:@"eye.slash.fill"] forState:UIControlStateNormal];
    cover.tintColor=UIColor.whiteColor;
    [cover addAction:[UIAction actionWithHandler:^(__unused UIAction *a){ reveal(); }] forControlEvents:UIControlEventTouchUpInside];
    [w addSubview:cover];
}
static void ripple(UIWindow *w, CGPoint p) {
    if (UIAccessibilityIsReduceMotionEnabled() || !w || cover) return;
    UIColor *color=LEMSeasonTheme() ? LEMSeasonTint(LEMSeasonTheme()) : UIColor.systemCyanColor;
    UIView *ring=[[UIView alloc] initWithFrame:CGRectMake(0,0,30,30)];
    ring.userInteractionEnabled=NO; ring.center=p; ring.layer.cornerRadius=15;
    ring.layer.borderWidth=1.6; ring.layer.borderColor=color.CGColor;
    ring.backgroundColor=[color colorWithAlphaComponent:0.19];
    ring.transform=CGAffineTransformMakeScale(0.35,0.35);
    [w addSubview:ring];
    [UIView animateWithDuration:0.39 delay:0 options:UIViewAnimationOptionCurveEaseOut|UIViewAnimationOptionAllowUserInteraction animations:^{
        ring.transform=CGAffineTransformMakeScale(1.75,1.75); ring.alpha=0;
    } completion:^(__unused BOOL done){ [ring removeFromSuperview]; }];
}
static void (*sendOriginal)(UIApplication *,SEL,UIEvent *);
static void onEvent(UIApplication *app,SEL sel,UIEvent *event) {
    if (shake && event.type==UIEventTypeMotion && event.subtype==UIEventSubtypeMotionShake) {
        if (!cover) hidePage(activeWindow());
    }
    if (effects && !cover && event.type==UIEventTypeTouches) {
        for (UITouch *touch in event.allTouches) if (touch.phase==UITouchPhaseBegan && touch.window.isKeyWindow && touch.window.windowLevel==UIWindowLevelNormal)
            ripple(touch.window,[touch locationInView:touch.window]);
    }
    sendOriginal(app,sel,event);
}
static void (*oldShake)(UIWindow *,SEL,UIEventSubtype,UIEvent *);
static void motion(UIWindow *w,SEL s,UIEventSubtype kind,UIEvent *e) {
    if (shake && w.isKeyWindow && kind==UIEventSubtypeMotionShake) {
        if (!cover) hidePage(w);
        return;
    }
    oldShake(w,s,kind,e);
}
static void refresh(void);
static UIAction *toggle(NSString *title,NSString *icon,NSString *key) {
    UIAction *action=[UIAction actionWithTitle:title image:[UIImage systemImageNamed:icon] identifier:nil handler:^(__unused UIAction *a){
        [FBPPrefs.shared setBool:!FBPEnabled(key) forKey:key]; [FBPPrefs.shared commit];
    }];
    action.state=FBPEnabled(key)?UIMenuElementStateOn:UIMenuElementStateOff;
    return action;
}
static void alignButton(CGPoint point) {
    UIWindow *w=bubble.window; if (!w) return;
    UIEdgeInsets i=w.safeAreaInsets;
    CGFloat x=point.x<CGRectGetMidX(w.bounds)?i.left+31:w.bounds.size.width-i.right-31;
    bubble.center=CGPointMake(x,MAX(i.top+32,MIN(w.bounds.size.height-i.bottom-38,point.y)));
}
@interface LEMDragButton : UIButton
@end
@implementation LEMDragButton
- (void)drag:(UIPanGestureRecognizer *)pan {
    if (pan.state==UIGestureRecognizerStateChanged) self.center=[pan locationInView:self.window];
    if (pan.state==UIGestureRecognizerStateEnded || pan.state==UIGestureRecognizerStateCancelled) {
        [UIView animateWithDuration:.2 animations:^{alignButton(self.center);}];
    }
}
@end
static void refresh(void) {
    effects=FBPEnabled(@"lemTouch"); shake=FBPEnabled(@"lemShake");
    automatic=FBPEnabled(@"lemAutoReels"); quick=FBPEnabled(@"lemQuick");
    UIWindow *w=activeWindow();
    if (!quick) { [bubble removeFromSuperview]; bubble=nil; return; }
    if (!w) return;
    if (!bubble) {
        bubble=[[LEMDragButton alloc] initWithFrame:CGRectMake(0,0,48,48)];
        bubble.accessibilityLabel=@"LEM Quick Menu";
        bubble.showsMenuAsPrimaryAction=YES;
        bubble.layer.shadowOffset=CGSizeMake(0,3); bubble.layer.shadowRadius=8; bubble.layer.shadowOpacity=.22;
        UIVisualEffect *fx=nil;
        if (@available(iOS 26.0,*)) {
            Class glass=NSClassFromString(@"UIGlassEffect");
            if ([glass respondsToSelector:@selector(effect)]) fx=((id(*)(id,SEL))objc_msgSend)(glass,@selector(effect));
            else if ([glass respondsToSelector:NSSelectorFromString(@"effectWithStyle:")])
                fx=((id(*)(id,SEL,NSInteger))objc_msgSend)(glass,NSSelectorFromString(@"effectWithStyle:"),0);
        }
        UIVisualEffectView *material=[[UIVisualEffectView alloc] initWithEffect:fx ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        material.frame=bubble.bounds; material.userInteractionEnabled=NO; material.layer.cornerRadius=24;
        material.clipsToBounds=YES; material.layer.borderWidth=1; material.layer.borderColor=[UIColor colorWithWhite:1 alpha:.48].CGColor;
        [bubble insertSubview:material atIndex:0];
        [bubble setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
        [bubble addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:bubble action:@selector(drag:)]];
    }
    bubble.tintColor=LEMSeasonTheme()?LEMSeasonTint(LEMSeasonTheme()):UIColor.systemCyanColor;
    if (bubble.window!=w) { [w addSubview:bubble]; alignButton(CGPointMake(w.bounds.size.width,w.bounds.size.height*.65)); }
    else alignButton(bubble.center);
    if (cover && cover.window==w) [w bringSubviewToFront:cover];
    bubble.menu=[UIMenu menuWithTitle:@"LEM Quick Menu" children:@[
        toggle(@"Tự chuyển Reels",@"arrow.down.circle",@"lemAutoReels"),
        toggle(@"Hiệu ứng chạm",@"hand.tap",@"lemTouch"),
        toggle(@"Lắc để che",@"iphone.radiowaves.left.and.right",@"lemShake"),
        [UIAction actionWithTitle:@"Che ngay" image:[UIImage systemImageNamed:@"eye.slash"] identifier:nil handler:^(__unused UIAction *a){ hidePage(activeWindow()); }],
        [UIAction actionWithTitle:@"Cài đặt LEM" image:[UIImage systemImageNamed:@"gearshape"] identifier:nil handler:^(__unused UIAction *a){ [FBPSettingsController presentFromViewController:nil]; }]
    ]];
}
extern void MSHookMessageEx(Class,SEL,IMP,IMP *);
void LEMStartTools(void) {
    MSHookMessageEx(UIApplication.class,@selector(sendEvent:),(IMP)onEvent,(IMP *)&sendOriginal);
    MSHookMessageEx(UIWindow.class,@selector(motionEnded:withEvent:),(IMP)motion,(IMP *)&oldShake);
    for (NSString *name in @[FBPSettingsDidChangeNotification,UIApplicationDidBecomeActiveNotification,UIWindowDidBecomeKeyNotification,UIDeviceOrientationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){ refresh(); }];
    refresh();
}

// Only advance a full-height vertical pager inside the visible Reels viewer.
void LEMReelEnded(id controller) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{LEMReelEnded(controller);}); return; }
    if (!automatic || cover || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    UIWindow *w=activeWindow(); if (!w || w.rootViewController.presentedViewController.presentedViewController) return;
    static double last;
    double now=CACurrentMediaTime(); if (now-last<1) return;
    UIView *v=nil;
    if ([controller respondsToSelector:@selector(view)]) v=[controller view];
    if (![v isKindOfClass:UIView.class] || v.window!=w) v=nil;
    CGPoint middle=CGPointMake(CGRectGetMidX(w.bounds),CGRectGetMidY(w.bounds));
    UIView *hit=[w hitTest:middle withEvent:nil];
    BOOL inViewer=NO;
    for (UIResponder *r=hit;r;r=r.nextResponder) {
        NSString *name=NSStringFromClass(r.class);
        if ([name containsString:@"Shorts"] || [name containsString:@"Reels"]) inViewer=YES;
        if ([name containsString:@"Comment"] || [name containsString:@"Alert"] || [name containsString:@"Sheet"]) return;
    }
    if (v && !CGRectContainsPoint([v convertRect:v.bounds toView:w],middle)) return;
    if (!v && !inViewer) return;
    for (UIView *p=v ?: hit;p;p=p.superview) {
        if (![p isKindOfClass:UIScrollView.class]) continue;
        UIScrollView *s=(UIScrollView *)p;
        CGFloat h=s.bounds.size.height;
        if (h<w.bounds.size.height*.67 || s.bounds.size.width<w.bounds.size.width*.85 || s.contentSize.height<h*1.5) continue;
        if (!s.pagingEnabled && ![s isKindOfClass:UICollectionView.class]) continue;
        if (![hit isDescendantOfView:s] && hit!=s) continue;
        if (s.dragging || s.decelerating || s.tracking || !s.scrollEnabled) return;
        CGFloat next=s.contentOffset.y+h;
        if ([s isKindOfClass:UICollectionView.class]) {
            UICollectionView *cv=(UICollectionView *)s;
            NSIndexPath *index=[cv indexPathForItemAtPoint:[w convertPoint:middle toView:cv]];
            if (!index) return;
            UICollectionViewLayoutAttributes *current=[cv layoutAttributesForItemAtIndexPath:index];
            if (!current || current.size.height<h*.76) return;
            NSInteger section=index.section, item=index.item+1;
            while (section<cv.numberOfSections && item>=[cv numberOfItemsInSection:section]) {section++;item=0;}
            if (section>=cv.numberOfSections) return;
            UICollectionViewLayoutAttributes *dest=[cv layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:section]];
            if (!dest || dest.center.y-current.center.y<h*.60) return;
            next=CGRectGetMinY(dest.frame)-s.adjustedContentInset.top;
        }
        if (next>s.contentSize.height-h+s.adjustedContentInset.bottom+1) return;
        last=now; [s setContentOffset:CGPointMake(s.contentOffset.x,next) animated:YES]; return;
    }
}

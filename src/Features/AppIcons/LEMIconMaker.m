// See LEMIconMaker.h.
//
// 1.1.19 used the old photo picker with its own cutting page, then an alert, then a share
// sheet, each put up while the last one was still going away, and the app froze. Now the
// picture is only picked by the system; all the rest is one page of the settings, and the
// picture is made small away from the main thread before it is shown.

#import "LEMIconMaker.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"

#import <ImageIO/ImageIO.h>
#import <PhotosUI/PhotosUI.h>

#pragma mark - The page

@interface FBPLemIconPage : UIViewController <UIScrollViewDelegate, UITextFieldDelegate, UIDocumentPickerDelegate>
- (void)showPicture:(UIImage *)picture; // nil: it could not be read
@end

@implementation FBPLemIconPage {
    UIScrollView *_all, *_cut;
    UIImageView *_image;
    UITextField *_name;
    UIButton *_make;
    UILabel *_hint, *_steps;
    UIActivityIndicatorView *_wait;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.lemicon.own");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPPanelColor();

    _all = [UIScrollView new];
    _all.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _all.alwaysBounceVertical = YES;
    [self.view addSubview:_all];

    _name = [UITextField new];
    _name.text = @"Facebook";
    _name.placeholder = FBPL(@"row.lemicon.name");
    _name.font = FBPFont(17, UIFontWeightMedium);
    _name.textColor = UIColor.whiteColor;
    _name.textAlignment = NSTextAlignmentCenter;
    _name.backgroundColor = FBPCardColor();
    _name.layer.cornerRadius = 14;
    _name.returnKeyType = UIReturnKeyDone;
    _name.clearButtonMode = UITextFieldViewModeWhileEditing;
    _name.delegate = self;
    [_all addSubview:_name];

    _cut = [UIScrollView new];
    _cut.delegate = self;
    _cut.clipsToBounds = YES;
    _cut.showsHorizontalScrollIndicator = _cut.showsVerticalScrollIndicator = NO;
    _cut.backgroundColor = FBPCardColor();
    _cut.layer.cornerCurve = kCACornerCurveContinuous;
    _cut.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [_all addSubview:_cut];
    _image = [UIImageView new];
    [_cut addSubview:_image];
    _wait = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    [_wait startAnimating];
    [_all addSubview:_wait];

    _hint = [self lineOf:13 color:UIColor.secondaryLabelColor text:FBPL(@"row.lemicon.hint")];
    _hint.textAlignment = NSTextAlignmentCenter;
    _steps = [self lineOf:15 color:UIColor.labelColor text:FBPL(@"row.lemicon.steps")];

    _make = [UIButton buttonWithType:UIButtonTypeSystem];
    [_make setTitle:FBPL(@"row.lemicon.save") forState:UIControlStateNormal];
    [_make setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    _make.titleLabel.font = FBPFont(17, UIFontWeightSemibold);
    _make.backgroundColor = FBPTintColor();
    _make.layer.cornerRadius = 14;
    _make.enabled = NO;
    _make.alpha = 0.4;
    [_make addTarget:self action:@selector(makeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_all addSubview:_make];
}

- (UILabel *)lineOf:(CGFloat)size color:(UIColor *)color text:(NSString *)text {
    UILabel *label = [UILabel new];
    label.font = FBPFont(size, UIFontWeightRegular);
    label.textColor = color;
    label.numberOfLines = 0;
    label.text = text;
    [_all addSubview:label];
    return label;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat wide = self.view.bounds.size.width, edge = 24, inner = wide - edge * 2, y = 18, side = MIN(inner - 40, 260);
    _all.frame = self.view.bounds;
    _name.frame = CGRectMake(edge, y, inner, 50);
    y += 50 + 22;
    CGRect square = CGRectMake((wide - side) / 2, y, side, side);
    if (!CGRectEqualToRect(_cut.frame, square)) {
        _cut.frame = square;
        _cut.layer.cornerRadius = side * 0.224;
        _wait.center = CGPointMake(wide / 2, y + side / 2);
        [self fitPicture];
    }
    y += side + 12;
    CGFloat tall = [_hint sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
    _hint.frame = CGRectMake(edge, y, inner, tall);
    y += tall + 18;
    _make.frame = CGRectMake(edge, y, inner, 52);
    y += 52 + 22;
    tall = [_steps sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
    _steps.frame = CGRectMake(edge, y, inner, tall);
    _all.contentSize = CGSizeMake(wide, y + tall + 40);
}

- (void)showPicture:(UIImage *)picture {
    [self loadViewIfNeeded];
    [_wait stopAnimating];
    if (!picture) {
        _hint.text = FBPL(@"row.lemicon.failed");
        [self.view setNeedsLayout];
        return;
    }
    _image.image = picture;
    _make.enabled = YES;
    _make.alpha = 1;
    [self fitPicture];
}

/// The picture fills the square; moved and pinched from there.
- (void)fitPicture {
    CGSize size = _image.image.size;
    CGFloat side = _cut.bounds.size.width;
    if (side < 1 || size.width < 1 || size.height < 1) return;
    _cut.minimumZoomScale = _cut.maximumZoomScale = _cut.zoomScale = 1;
    CGFloat scale = MAX(side / size.width, side / size.height);
    _image.frame = CGRectMake(0, 0, size.width * scale, size.height * scale);
    _cut.contentSize = _image.frame.size;
    _cut.maximumZoomScale = 5;
    _cut.contentOffset = CGPointMake((_image.frame.size.width - side) / 2, (_image.frame.size.height - side) / 2);
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView { return scrollView == _cut ? _image : nil; }
- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }

- (void)makeTapped {
    [self.view endEditing:YES];
    const CGFloat side = 180;
    CGFloat scale = side / MAX(_cut.bounds.size.width, 1);
    CGPoint from = _cut.contentOffset;
    CGRect whole = _image.frame;
    UIImage *picture = _image.image;
    if (!picture) return;
    UIGraphicsImageRendererFormat *how = [UIGraphicsImageRendererFormat preferredFormat];
    how.scale = 1;
    how.opaque = YES;
    how.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    NSData *icon = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:how] PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.whiteColor setFill];
        [context fillRect:CGRectMake(0, 0, side, side)];
        [picture drawInRect:CGRectMake((whole.origin.x - from.x) * scale, (whole.origin.y - from.y) * scale, whole.size.width * scale, whole.size.height * scale)];
    }];
    NSString *name = [_name.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length) name = @"Facebook";
    NSString *clip = NSUUID.UUID.UUIDString, *all = NSUUID.UUID.UUIDString;
    NSDictionary *profile = @{
        @"PayloadType" : @"Configuration", @"PayloadVersion" : @1, @"PayloadUUID" : all,
        @"PayloadIdentifier" : [@"lem.icon." stringByAppendingString:all],
        @"PayloadDisplayName" : [@"LEM icon · " stringByAppendingString:name],
        @"PayloadDescription" : FBPL(@"row.lemicon.profile"),
        @"PayloadContent" : @[ @{
            @"PayloadType" : @"com.apple.webClip.managed", @"PayloadVersion" : @1, @"PayloadUUID" : clip,
            @"PayloadIdentifier" : [@"lem.icon.clip." stringByAppendingString:clip], @"PayloadDisplayName" : name,
            @"Label" : name, @"URL" : @"fb://", @"Icon" : icon ?: NSData.data,
            @"IsRemovable" : @YES, @"FullScreen" : @YES, @"Precomposed" : @YES, @"IgnoreManifestScope" : @YES,
        } ],
    };
    NSData *file = [NSPropertyListSerialization dataWithPropertyList:profile format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    NSURL *place = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"LEM-icon.mobileconfig"]];
    if (!icon.length || ![file writeToURL:place atomically:YES]) {
        [FBPToastManager.shared showMessage:FBPL(@"row.lemicon.failed") success:NO];
        return;
    }
    FBPTraceLine(@"icon · made, %lu bytes", (unsigned long)file.length);
    UIDocumentPickerViewController *save = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[ place ] asCopy:YES];
    save.delegate = self;
    [self presentViewController:save animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [FBPToastManager.shared showMessage:FBPL(@"row.lemicon.saved") success:YES];
}

@end

#pragma mark - Picking

@interface LEMIconMaker () <PHPickerViewControllerDelegate>
@property (nonatomic, weak) UIViewController *page;
@end

static LEMIconMaker *gMaker; // while a picture is being picked

/// Small and upright, straight from the file: a photo of 48 million dots is never unpacked.
static UIImage *lemSmall(NSData *data) {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    NSDictionary *how = @{ (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways : @YES, (__bridge id)kCGImageSourceCreateThumbnailWithTransform : @YES,
                           (__bridge id)kCGImageSourceThumbnailMaxPixelSize : @1200, (__bridge id)kCGImageSourceShouldCacheImmediately : @YES };
    CGImageRef small = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)how);
    CFRelease(source);
    if (!small) return nil;
    UIImage *image = [UIImage imageWithCGImage:small];
    CGImageRelease(small);
    return image;
}

@implementation LEMIconMaker

+ (void)startFrom:(UIViewController *)page {
    PHPickerConfiguration *what = [PHPickerConfiguration new];
    what.filter = PHPickerFilter.imagesFilter;
    what.selectionLimit = 1;
    what.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCompatible;
    gMaker = [LEMIconMaker new];
    gMaker.page = page;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:what];
    picker.delegate = gMaker;
    [page presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    UIViewController *page = self.page;
    NSItemProvider *item = results.firstObject.itemProvider;
    FBPTraceLine(@"icon · picked %@", item.registeredTypeIdentifiers.firstObject ?: @"nothing");
    [picker dismissViewControllerAnimated:YES completion:^{
        gMaker = nil;
        if (!item || !page.navigationController) return;
        FBPLemIconPage *next = [FBPLemIconPage new];
        [page.navigationController pushViewController:next animated:YES];
        __weak FBPLemIconPage *held = next;
        __block BOOL done = NO;
        void (^show)(UIImage *) = ^(UIImage *image) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (!done) { done = YES; [held showPicture:image]; } });
        };
        [item loadDataRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSData *data, NSError *error) {
            FBPTraceLine(@"icon · read %lu bytes %@", (unsigned long)data.length, error.localizedDescription ?: @"");
            show(lemSmall(data));
        }];
        // A picture only in iCloud on a bad line: say so, instead of turning forever.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ show(nil); });
    }];
}

@end

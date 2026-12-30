// Livestream from a ready-made video.
//
// Facebook Live reads the camera and the mic through the ordinary AVFoundation
// path: an AVCaptureVideoDataOutput and an AVCaptureAudioDataOutput each hand
// their delegate -captureOutput:didOutputSampleBuffer:fromConnection:. We catch
// the delegate as it is set, swizzle that one method, and while the feature is
// on we swap every camera frame for the next frame of the chosen video and
// every mic buffer for the matching slice of the video's sound. Facebook sees
// an ordinary capture stream, so the video goes out as the live broadcast.
//
// The swap keeps each real buffer's timing (CMSampleBufferCreateCopyWithNewTiming),
// so the encoder's clock is untouched and picture and sound stay with it. The
// video is looped; the sound track is read in the mic's own PCM format, learnt
// from the first mic buffer, so the two fit together.
//
// EXPERIMENTAL. Resolution/rotation of the source and exact audio framing may
// still need tuning on a real broadcast.

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>

#pragma mark - State

static BOOL lemLiveActive(void) {
    if (!FBPEnabled(FBPKeyLemLiveVideo)) return NO;
    NSString *path = [FBPPrefs.shared stringForKey:FBPKeyLemLiveVideoPath];
    return path.length && [NSFileManager.defaultManager fileExistsAtPath:path];
}

static NSString *lemLivePath(void) {
    return [FBPPrefs.shared stringForKey:FBPKeyLemLiveVideoPath];
}

#pragma mark - The feeder

// One asset, two readers (video now, audio once the mic's format is known). Each
// reader is rebuilt when it reaches the end, so the video loops for ever.
@interface LEMLiveFeeder : NSObject
+ (instancetype)shared;
- (CMSampleBufferRef)nextVideoRetimedTo:(CMSampleBufferRef)camera CF_RETURNS_RETAINED;
- (CMSampleBufferRef)nextAudioRetimedTo:(CMSampleBufferRef)mic CF_RETURNS_RETAINED;
- (void)stop;
@end

@implementation LEMLiveFeeder {
    NSString *_path;
    AVAssetReader *_videoReader;
    AVAssetReaderTrackOutput *_videoOut;
    AVAssetReader *_audioReader;
    AVAssetReaderTrackOutput *_audioOut;
    AudioStreamBasicDescription _micFormat;   // learnt from the first mic buffer
    BOOL _haveMicFormat;
    NSLock *_lock;
}

+ (instancetype)shared {
    static LEMLiveFeeder *one;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ one = [LEMLiveFeeder new]; });
    return one;
}

- (instancetype)init {
    if ((self = [super init])) _lock = [NSLock new];
    return self;
}

- (AVAsset *)asset {
    NSString *path = lemLivePath();
    if (!path.length) return nil;
    return [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
}

// Video reader, 420v to sit next to a typical camera buffer.
- (void)openVideo {
    _videoReader = nil; _videoOut = nil;
    AVAsset *asset = [self asset];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!track) return;
    NSError *error = nil;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&error];
    if (!reader) return;
    AVAssetReaderTrackOutput *out = [[AVAssetReaderTrackOutput alloc]
        initWithTrack:track outputSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey :
                                              @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) }];
    out.alwaysCopiesSampleData = NO;
    if (![reader canAddOutput:out]) return;
    [reader addOutput:out];
    if (![reader startReading]) return;
    _videoReader = reader; _videoOut = out;
}

// Audio reader in the mic's own PCM format, so the slices drop straight in.
- (void)openAudio {
    _audioReader = nil; _audioOut = nil;
    if (!_haveMicFormat) return;
    AVAsset *asset = [self asset];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (!track) return;
    NSError *error = nil;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&error];
    if (!reader) return;
    NSMutableDictionary *settings = [@{
        AVFormatIDKey              : @(kAudioFormatLinearPCM),
        AVSampleRateKey            : @(_micFormat.mSampleRate),
        AVNumberOfChannelsKey      : @(_micFormat.mChannelsPerFrame),
        AVLinearPCMBitDepthKey     : @(_micFormat.mBitsPerChannel ?: 16),
        AVLinearPCMIsFloatKey      : @((_micFormat.mFormatFlags & kAudioFormatFlagIsFloat) ? YES : NO),
        AVLinearPCMIsBigEndianKey  : @((_micFormat.mFormatFlags & kAudioFormatFlagIsBigEndian) ? YES : NO),
        AVLinearPCMIsNonInterleaved: @((_micFormat.mFormatFlags & kAudioFormatFlagIsNonInterleaved) ? YES : NO),
    } mutableCopy];
    AVAssetReaderTrackOutput *out = [[AVAssetReaderTrackOutput alloc] initWithTrack:track outputSettings:settings];
    out.alwaysCopiesSampleData = NO;
    if (![reader canAddOutput:out]) return;
    [reader addOutput:out];
    if (![reader startReading]) return;
    _audioReader = reader; _audioOut = out;
}

- (void)reopenIfPathChanged {
    NSString *path = lemLivePath();
    if (_path && [_path isEqualToString:path]) return;
    _path = [path copy];
    _videoReader = nil; _videoOut = nil;
    _audioReader = nil; _audioOut = nil;
}

// Pull the next file sample, looping at the end. kind 0 video, 1 audio.
- (CMSampleBufferRef)pull:(int)kind CF_RETURNS_RETAINED {
    AVAssetReaderTrackOutput *out = kind ? _audioOut : _videoOut;
    AVAssetReader *reader = kind ? _audioReader : _videoReader;
    if (!out || !reader) return NULL;
    CMSampleBufferRef sample = [out copyNextSampleBuffer];
    if (sample) return sample;
    // End (or a stall): rebuild the reader and try once more so the video loops.
    if (kind) [self openAudio]; else [self openVideo];
    out = kind ? _audioOut : _videoOut;
    return out ? [out copyNextSampleBuffer] : NULL;
}

static CMSampleBufferRef lemRetime(CMSampleBufferRef file, CMSampleBufferRef ref) CF_RETURNS_RETAINED {
    if (!file) return NULL;
    CMSampleTimingInfo timing;
    memset(&timing, 0, sizeof(timing));
    timing.duration = CMSampleBufferGetDuration(ref);
    timing.presentationTimeStamp = CMSampleBufferGetPresentationTimeStamp(ref);
    timing.decodeTimeStamp = kCMTimeInvalid;
    CMSampleBufferRef copy = NULL;
    OSStatus status = CMSampleBufferCreateCopyWithNewTiming(kCFAllocatorDefault, file, 1, &timing, &copy);
    return status == noErr ? copy : NULL;
}

- (CMSampleBufferRef)nextVideoRetimedTo:(CMSampleBufferRef)camera {
    [_lock lock];
    [self reopenIfPathChanged];
    if (!_videoOut) [self openVideo];
    CMSampleBufferRef file = [self pull:0];
    CMSampleBufferRef out = lemRetime(file, camera);
    if (file) CFRelease(file);
    [_lock unlock];
    return out;
}

- (CMSampleBufferRef)nextAudioRetimedTo:(CMSampleBufferRef)mic {
    [_lock lock];
    [self reopenIfPathChanged];
    if (!_haveMicFormat) {
        CMFormatDescriptionRef fmt = CMSampleBufferGetFormatDescription(mic);
        const AudioStreamBasicDescription *asbd = fmt ? CMAudioFormatDescriptionGetStreamBasicDescription(fmt) : NULL;
        if (asbd) { _micFormat = *asbd; _haveMicFormat = YES; }
    }
    if (!_audioOut) [self openAudio];
    CMSampleBufferRef file = [self pull:1];
    CMSampleBufferRef out = lemRetime(file, mic);
    if (file) CFRelease(file);
    [_lock unlock];
    return out;
}

- (void)stop {
    [_lock lock];
    _videoReader = nil; _videoOut = nil;
    _audioReader = nil; _audioOut = nil;
    _path = nil;
    [_lock unlock];
}

@end

#pragma mark - Catching the capture delegate

// The delegate class is Facebook's own; its method is swizzled once, and the
// original kept per class so a buffer that isn't ours still goes straight on.
static NSMutableDictionary<NSString *, NSValue *> *gOriginals;
static NSLock *gSwizzleLock;

static IMP lemOriginalFor(Class klass) {
    IMP found = NULL;
    [gSwizzleLock lock];
    for (Class c = klass; c && !found; c = class_getSuperclass(c)) {
        NSValue *value = gOriginals[NSStringFromClass(c)];
        if (value) found = (IMP)value.pointerValue;
    }
    [gSwizzleLock unlock];
    return found;
}

static void lemCaptureReplacement(id self, SEL _cmd, AVCaptureOutput *output,
                                  CMSampleBufferRef sample, AVCaptureConnection *connection) {
    IMP original = lemOriginalFor(object_getClass(self));
    void (*orig)(id, SEL, id, CMSampleBufferRef, id) =
        (void (*)(id, SEL, id, CMSampleBufferRef, id))original;

    if (!lemLiveActive() || !sample || !CMSampleBufferIsValid(sample) || !CMSampleBufferDataIsReady(sample)) {
        if (orig) orig(self, _cmd, output, sample, connection);
        return;
    }
    CMFormatDescriptionRef fmt = CMSampleBufferGetFormatDescription(sample);
    CMMediaType media = fmt ? CMFormatDescriptionGetMediaType(fmt) : 0;
    CMSampleBufferRef swapped = NULL;
    if (media == kCMMediaType_Video) swapped = [LEMLiveFeeder.shared nextVideoRetimedTo:sample];
    else if (media == kCMMediaType_Audio) swapped = [LEMLiveFeeder.shared nextAudioRetimedTo:sample];

    if (swapped) {
        if (orig) orig(self, _cmd, output, swapped, connection);
        CFRelease(swapped);
    } else if (orig) {
        orig(self, _cmd, output, sample, connection);
    }
}

static void lemSwizzleDelegate(id delegate) {
    if (!delegate) return;
    Class klass = object_getClass(delegate);
    SEL sel = @selector(captureOutput:didOutputSampleBuffer:fromConnection:);
    [gSwizzleLock lock];
    NSString *key = NSStringFromClass(klass);
    if (!gOriginals[key]) {
        Method method = class_getInstanceMethod(klass, sel);
        if (method) {
            gOriginals[key] = [NSValue valueWithPointer:(const void *)method_getImplementation(method)];
            method_setImplementation(method, (IMP)lemCaptureReplacement);
            FBPTraceLine(@"live · hooked capture delegate %@", key);
        }
    }
    [gSwizzleLock unlock];
}

%group LEMLiveCapture

%hook AVCaptureVideoDataOutput
- (void)setSampleBufferDelegate:(id)delegate queue:(dispatch_queue_t)queue {
    lemSwizzleDelegate(delegate);
    %orig;
}
%end

%hook AVCaptureAudioDataOutput
- (void)setSampleBufferDelegate:(id)delegate queue:(dispatch_queue_t)queue {
    lemSwizzleDelegate(delegate);
    %orig;
}
%end

%end // LEMLiveCapture

#pragma mark - Init

void FBPInitLiveVideo(void) {
    static BOOL ready;
    if (ready) return;
    ready = YES;
    gOriginals = [NSMutableDictionary dictionary];
    gSwizzleLock = [NSLock new];
    %init(LEMLiveCapture);
}

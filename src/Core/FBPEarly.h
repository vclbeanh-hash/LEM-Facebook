// Asking about classes before the app has started. Included ahead of every source file.
//
// The tweak installs its hooks from a dyld initializer. The runtime's own lookups may start
// the class they are asked about, by running its +initialize. For UIKit's classes that can
// wait on another thread of UIKit, which itself waits for dyld to be done with us: neither
// goes on, and iOS kills the app after twenty seconds. Reported with 1.1.14 on iOS 18.0.1
// under a jailbreak. Until the app runs, method lists are read instead, which starts nothing.
#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#ifdef __cplusplus
extern "C" {
#endif
extern Method FBPFindMethod(Class cls, SEL sel);
/// Is the class of this name one of, or made from, the other? No message is sent to either.
extern BOOL FBPClassIsKind(Class cls, const char *base);
/// Called once, from the main queue: the runtime may be asked directly from now on.
extern void FBPAppHasStarted(void);
#ifdef __cplusplus
}
#endif
#ifndef FBP_PLAIN_RUNTIME
#define class_getInstanceMethod(cls, sel) FBPFindMethod((cls), (sel))
#define class_getClassMethod(cls, sel) FBPFindMethod(object_getClass((id)(cls)), (sel))
#endif
#endif

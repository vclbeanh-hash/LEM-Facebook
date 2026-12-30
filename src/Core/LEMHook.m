// MSHookMessageEx without Cydia Substrate.
//
// The Reels and Story downloaders call it by name. Hooks here go through the
// Objective-C runtime (Logos "internal"), so the dylib asks for no hooking library and
// a re-signed app needs none beside it. Same contract as Substrate's: the replacement
// goes on this very class, and *old is what a call reached before.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

__attribute__((visibility("hidden")))
void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *old) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || !replacement) return;
    IMP before = method_getImplementation(method);
    if (before == replacement) return;
    // Known before the switch: the replacement can be called at once.
    if (old) *old = before;
    // Inherited: the superclass keeps its own. Added only when this class has none.
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
        method_setImplementation(method, replacement);
    }
}

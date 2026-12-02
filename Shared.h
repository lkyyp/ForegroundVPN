#import <Foundation/Foundation.h>
#import <objc/message.h>

static NSString *const FVPNPath = @"/var/mobile/Library/Preferences/com.foregroundvpn.tweak.plist";
static inline NSDictionary *FVPNRead(void) {
    return [NSDictionary dictionaryWithContentsOfFile:FVPNPath] ?: @{};
}
static inline id FVPNGet(id object, const char *name) {
    SEL sel = sel_registerName(name);
    return [object respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(object, sel) : nil;
}

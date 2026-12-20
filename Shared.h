#import <Foundation/Foundation.h>
#import <objc/message.h>

static NSString *const FVPNPath = @"/var/mobile/Library/Preferences/com.foregroundvpn.tweak.plist";
static inline NSDictionary *FVPNRead(void) {
    return [NSDictionary dictionaryWithContentsOfFile:FVPNPath] ?: @{};
}
static NSString *const FVPNManagersKey = @"vpnManagers";

static inline NSArray<NSString *> *FVPNManagerIDs(void) {
    return @[@"com.openrung.app", @"com.shanlian.pro", @"com.ruikq.decar", @"com.liguangming.Shadowrocket"];
}

static inline NSArray<NSString *> *FVPNSelectedManagers(NSDictionary *settings) {
    id stored = settings[FVPNManagersKey];
    if (![stored isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *identifier in FVPNManagerIDs()) {
        if ([stored containsObject:identifier]) [result addObject:identifier];
    }
    return result;
}

static NSString *const FVPNSettingsChanged = @"com.foregroundvpn.tweak/settingsChanged";

// The signing application identifier may include Apple's ten-character Team ID.
static inline NSString *FVPNKnownManager(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    for (NSString *identifier in FVPNManagerIDs()) {
        if ([value isEqualToString:identifier]) return identifier;
        NSString *suffix = [@"." stringByAppendingString:identifier];
        if ([value hasSuffix:suffix] && [value length] == suffix.length + 10) {
            NSString *team = [value substringToIndex:10];
            NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"];
            if ([team rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound) return identifier;
        }
    }
    return nil;
}

static inline BOOL FVPNAllowsOwner(NSDictionary *settings, id applicationIdentifier, id application) {
    NSString *owner = FVPNKnownManager(applicationIdentifier);
    NSString *other = FVPNKnownManager(application);
    if (owner && other && ![owner isEqual:other]) return NO;
    owner = owner ?: other;
    return owner && [FVPNSelectedManagers(settings) containsObject:owner];
}

static inline id FVPNGet(id object, const char *name) {
    SEL sel = sel_registerName(name);
    return [object respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(object, sel) : nil;
}

#import "Shared.h"
#import <dlfcn.h>

static id VPNController(void) {
    static id controller;
    if (!controller) {
        dlopen("/System/Library/PreferenceBundles/VPNPreferences.bundle/VPNPreferences", RTLD_NOW);
        controller = [[NSClassFromString(@"VPNController") alloc] init];
    }
    return controller;
}

// Use the existing configuration. Never create or change the selected profile.
static void ApplyVPN(BOOL want) {
    id controller = VPNController();
    id store = FVPNGet(NSClassFromString(@"VPNConnectionStore"), "sharedInstance");
    SEL activeID = sel_registerName("activeVPNIDWithGrade:");
    if (![store respondsToSelector:activeID]) return;
    NSMutableSet *selectedKeys = [NSMutableSet set];
    SEL nameForID = sel_registerName("appNameForServiceID:withGrade:");
    for (NSUInteger grade = 0; grade < 4; grade++) {
        id identifier = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(store, activeID, grade);
        if (!identifier) continue;
        id uuid = FVPNGet(identifier, "UUIDString");
        if ([uuid isKindOfClass:NSString.class]) [selectedKeys addObject:[uuid lowercaseString]];
        if ([store respondsToSelector:nameForID]) {
            id name = ((id (*)(id, SEL, id, NSUInteger))objc_msgSend)(store, nameForID, identifier, grade);
            if ([name isKindOfClass:NSString.class] && ![name isEqualToString:@"Unknown"])
                [selectedKeys addObject:[name lowercaseString]];
        }
    }
    if (!selectedKeys.count) return;

    NSMutableArray *profiles = [NSMutableArray array];
    NSMutableArray *matches = [NSMutableArray array];
    SEL cellType = sel_registerName("cellType");
    for (id item in FVPNGet(controller, "specifiers")) {
        // PSLinkListCell: the Settings VPN list supplies a profile specifier.
        if ([item respondsToSelector:cellType] &&
            ((NSInteger (*)(id, SEL))objc_msgSend)(item, cellType) == 1) {
            [profiles addObject:item];
            id key = FVPNGet(item, "identifier");
            id name = FVPNGet(item, "name");
            if (([key isKindOfClass:NSString.class] && [selectedKeys containsObject:[key lowercaseString]]) ||
                ([name isKindOfClass:NSString.class] && [selectedKeys containsObject:[name lowercaseString]])) {
                [matches addObject:item];
            }
        }
    }
    id specifier = matches.count == 1 ? matches.firstObject : (profiles.count == 1 ? profiles.firstObject : nil);
    if (!specifier) return;
    const char *getters[] = {"getPersonalConnectionStateForSpecifier:", "getEnterpriseConnectionStateForSpecifier:"};
    const char *setters[] = {"setPersonalVPNActive:specifier:", "setEnterpriseVPNActive:specifier:"};
    BOOL known[2] = {NO, NO};
    BOOL on[2] = {NO, NO};
    for (int i = 0; i < 2; i++) {
        SEL getter = sel_registerName(getters[i]);
        if (![controller respondsToSelector:getter]) continue;
        id value = ((id (*)(id, SEL, id))objc_msgSend)(controller, getter, specifier);
        if (![value respondsToSelector:@selector(boolValue)]) continue;
        known[i] = YES;
        on[i] = [value boolValue];
    }
    if (want && (on[0] || on[1])) return;
    for (int i = 0; i < 2; i++) {
        SEL setter = sel_registerName(setters[i]);
        if (known[i] && on[i] != want && [controller respondsToSelector:setter]) {
            ((void (*)(id, SEL, BOOL, id))objc_msgSend)(controller, setter, want, specifier);
        }
    }
}

static void Tick(void) {
    static NSInteger previous = -1;
    static NSTimeInterval lastAttempt = -100;
    static NSTimeInterval lastError = -100;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    @try {
        NSDictionary *settings = FVPNRead();
        NSArray *selected = settings[@"selected"];
        if (![settings[@"enabled"] boolValue]) {
            previous = -1;
            return;
        }
        id sb = FVPNGet(NSClassFromString(@"UIApplication"), "sharedApplication");
        SEL front = sel_registerName("_accessibilityFrontMostApplication");
        if (![sb respondsToSelector:front]) return;
        id lock = FVPNGet(NSClassFromString(@"SBLockScreenManager"), "sharedInstance");
        SEL isLocked = sel_registerName("isUILocked");
        BOOL locked = [lock respondsToSelector:isLocked] && ((BOOL (*)(id, SEL))objc_msgSend)(lock, isLocked);
        id app = locked ? nil : FVPNGet(sb, "_accessibilityFrontMostApplication");
        NSString *identifier = FVPNGet(app, "bundleIdentifier");
        if (app && !identifier.length) return;
        BOOL want = identifier.length && [selected isKindOfClass:NSArray.class] && [selected containsObject:identifier];
        if (previous != want) {
            previous = want;
            lastAttempt = -100;
            return;
        }
        if (now - lastAttempt >= 5) {
            lastAttempt = now;
            ApplyVPN(want);
        }
    } @catch (NSException *exception) {
        if (now - lastError >= 30) {
            lastError = now;
            NSLog(@"[ForegroundVPN] %@: %@", exception.name, exception.reason);
        }
    }
}

__attribute__((constructor)) static void FVPNStart(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static dispatch_source_t timer;
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                                  500 * NSEC_PER_MSEC, 100 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(timer, ^{ Tick(); });
        dispatch_resume(timer);
    });
}

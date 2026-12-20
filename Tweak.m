#import "Shared.h"
#import <dlfcn.h>

static NSDictionary *FVPNSettings;
static NSUInteger FVPNGeneration;
static BOOL FVPNRequestPending;
static NSUInteger FVPNRequestSerial;

static id FVPNController(void) {
    static id controller;
    if (!controller) {
        dlopen("/System/Library/PreferenceBundles/VPNPreferences.bundle/VPNPreferences", RTLD_NOW);
        controller = [[NSClassFromString(@"VPNController") alloc] init];
    }
    return controller;
}

// Settings' setters are grade-wide. Only operate when there is one
// unambiguous selected service; never choose a different VPN automatically.
static NSUUID *FVPNActiveService(id store) {
    SEL activeID = sel_registerName("activeVPNIDWithGrade:");
    if (![store respondsToSelector:activeID]) return nil;
    NSUUID *result = nil;
    for (NSUInteger grade = 0; grade < 4; grade++) {
        id identifier = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(store, activeID, grade);
        if (!identifier) continue;
        if (![identifier isKindOfClass:NSUUID.class]) return nil;
        if (result && ![result isEqual:identifier]) return nil;
        result = identifier;
    }
    return result;
}

static id FVPNSpecifier(id controller, NSUUID *serviceID, NSString *name) {
    id uuidMatch = nil, nameMatch = nil;
    NSUInteger uuidCount = 0, nameCount = 0;
    SEL cellType = sel_registerName("cellType");
    for (id item in FVPNGet(controller, "specifiers")) {
        if (![item respondsToSelector:cellType] ||
            ((NSInteger (*)(id, SEL))objc_msgSend)(item, cellType) != 1) continue;
        id key = FVPNGet(item, "identifier");
        if (([key isKindOfClass:NSString.class] && [key caseInsensitiveCompare:serviceID.UUIDString] == NSOrderedSame) ||
            [serviceID isEqual:key]) {
            uuidMatch = item;
            uuidCount++;
        }
        id title = FVPNGet(item, "name");
        if (name.length && [title isEqual:name]) {
            // A row carrying a different explicit UUID must not match by name.
            NSUUID *rowID = [key isKindOfClass:NSUUID.class] ? key :
                ([key isKindOfClass:NSString.class] ? [[NSUUID alloc] initWithUUIDString:key] : nil);
            nameCount++;
            if (rowID && ![rowID isEqual:serviceID]) continue;
            nameMatch = item;
        }
    }
    if (uuidCount) return uuidCount == 1 ? uuidMatch : nil;
    return nameCount == 1 ? nameMatch : nil;
}

// -1 pauses automation (disabled, no managers, unresolved foreground, or
// a VPN management app being used manually); 0/1 are the desired states.
static NSInteger FVPNDesiredState(NSDictionary *settings) {
    if (![settings[@"enabled"] boolValue] || !FVPNSelectedManagers(settings).count) return -1;
    id sb = FVPNGet(NSClassFromString(@"UIApplication"), "sharedApplication");
    SEL front = sel_registerName("_accessibilityFrontMostApplication");
    if (![sb respondsToSelector:front]) return -1;
    id lock = FVPNGet(NSClassFromString(@"SBLockScreenManager"), "sharedInstance");
    SEL isLocked = sel_registerName("isUILocked");
    BOOL locked = [lock respondsToSelector:isLocked] && ((BOOL (*)(id, SEL))objc_msgSend)(lock, isLocked);
    id app = locked ? nil : FVPNGet(sb, "_accessibilityFrontMostApplication");
    NSString *identifier = FVPNGet(app, "bundleIdentifier");
    if (app && !identifier.length) return -1;
    // Preserve manual operation for all known VPN apps, even if unchecked.
    if (FVPNKnownManager(identifier) || [identifier isEqualToString:@"com.crossutility.quantumult-x"]) return -1;
    id selected = settings[@"selected"];
    return identifier.length && [selected isKindOfClass:NSArray.class] && [selected containsObject:identifier];
}

static void FVPNApplyState(id controller, id specifier, BOOL want) {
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

static void FVPNRequestState(BOOL want) {
    if (FVPNRequestPending) return;
    id controller = FVPNController();
    id store = FVPNGet(NSClassFromString(@"VPNConnectionStore"), "sharedInstance");
    NSUUID *serviceID = FVPNActiveService(store);
    if (!controller || !serviceID) return;
    // Use the configuration's owning application ID, not a display-name guess.
    // Load only the currently selected service through the OS configuration API.
    dlopen("/System/Library/Frameworks/NetworkExtension.framework/NetworkExtension", RTLD_NOW);
    id manager = FVPNGet(NSClassFromString(@"NEConfigurationManager"), "sharedManager");
    SEL load = sel_registerName("loadConfigurationWithID:withCompletionQueue:handler:");
    if (![manager respondsToSelector:load]) return;
    NSUInteger generation = FVPNGeneration;
    NSUInteger serial = ++FVPNRequestSerial;
    void (^completion)(id, NSError *) = ^(id configuration, NSError *error) {
        if (serial != FVPNRequestSerial) return;
        FVPNRequestPending = NO;
        @try {
            if (error || !configuration || generation != FVPNGeneration) return;
            if (![serviceID isEqual:FVPNGet(configuration, "identifier")]) return;
            if (!FVPNGet(configuration, "VPN") || FVPNGet(configuration, "appVPN") || FVPNGet(configuration, "alwaysOnVPN")) return;
            NSDictionary *current = FVPNRead();
            if (!FVPNAllowsOwner(current, FVPNGet(configuration, "applicationIdentifier"),
                FVPNGet(configuration, "application")) || FVPNDesiredState(current) != (NSInteger)want) return;
            if (![serviceID isEqual:FVPNActiveService(store)]) return;
            id name = FVPNGet(configuration, "name");
            id specifier = FVPNSpecifier(controller, serviceID, [name isKindOfClass:NSString.class] ? name : nil);
            if (!specifier) {
                // Some Settings versions label the row with the owning app name.
                id displayName = FVPNGet(configuration, "applicationName");
                if ([displayName isKindOfClass:NSString.class] && ![displayName isEqual:name])
                    specifier = FVPNSpecifier(controller, serviceID, displayName);
            }
            if (specifier) FVPNApplyState(controller, specifier, want);
        } @catch (NSException *exception) {
            NSLog(@"[ForegroundVPN] VPN request: %@", exception.name);
        }
    };
    FVPNRequestPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (FVPNRequestPending && serial == FVPNRequestSerial) {
            FVPNRequestPending = NO;
            FVPNRequestSerial++;
        }
    });
    @try {
        ((void (*)(id, SEL, id, dispatch_queue_t, id))objc_msgSend)(manager, load, serviceID, dispatch_get_main_queue(), completion);
    } @catch (NSException *exception) {
        FVPNRequestPending = NO;
        @throw;
    }
}

static void FVPNTick(void) {
    static NSInteger previous = -1;
    static NSTimeInterval lastAttempt = -100;
    static NSTimeInterval lastError = -100;
    static NSUInteger previousGeneration;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    @try {
        NSInteger want = FVPNDesiredState(FVPNSettings);
        if (previous != want || previousGeneration != FVPNGeneration) {
            previous = want;
            FVPNGeneration++;
            previousGeneration = FVPNGeneration;
            lastAttempt = -100;
            return;
        }
        if (want >= 0 && now - lastAttempt >= 5) {
            lastAttempt = now;
            FVPNRequestState((BOOL)want);
        }
    } @catch (NSException *exception) {
        if (now - lastError >= 30) {
            lastError = now;
            NSLog(@"[ForegroundVPN] %@: %@", exception.name, exception.reason);
        }
    }
}

static void FVPNSettingsDidChange(CFNotificationCenterRef center, void *observer,
                                  CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        FVPNSettings = FVPNRead();
        FVPNGeneration++;
    });
}

__attribute__((constructor)) static void FVPNStart(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
            FVPNSettingsDidChange, (__bridge CFStringRef)FVPNSettingsChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        FVPNSettings = FVPNRead();
        static dispatch_source_t timer;
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                                  500 * NSEC_PER_MSEC, 100 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(timer, ^{ FVPNTick(); });
        dispatch_resume(timer);
    });
}

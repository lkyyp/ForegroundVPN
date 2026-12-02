#import <UIKit/UIKit.h>
#import "../Shared.h"
#import <dlfcn.h>

// Minimal declarations; the implementation is in Preferences.framework.
@interface PSListController : UIViewController
- (NSArray *)specifiers;
@end
@interface PSSpecifier : NSObject
+ (instancetype)groupSpecifierWithName:(NSString *)name;
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target
    set:(SEL)setter get:(SEL)getter detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
@end

@interface FVPNRootController : PSListController
@property (nonatomic, strong) NSArray *rows;
@end

@implementation FVPNRootController
- (PSSpecifier *)switchNamed:(NSString *)name key:(NSString *)key {
    PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:name target:self
       set:@selector(saveValue:specifier:) get:@selector(readValue:) detail:Nil cell:6 edit:Nil];
    [row setProperty:key forKey:@"key"];
    return row;
}

- (NSArray *)specifiers {
    if (self.rows) return self.rows;
    self.title = @"ForegroundVPN";
    NSDictionary *required = @{
        @"com.zhiliaoapp.musically": @"TikTok", @"com.seastar.turrit": @"Turrit",
        @"ph.telegra.Telegraph": @"Telegram", @"org.coolstar.SileoStore": @"Sileo",
        @"com.opa334.Dopamine": @"Dopamine"
    };
    NSMutableDictionary *apps = [@{
        @"com.tencent.xin": @"微信", @"com.tencent.mqq": @"QQ", @"tv.danmaku.bilianime": @"哔哩哔哩",
        @"com.apple.mobilesafari": @"Safari", @"com.google.chrome.ios": @"Chrome",
        @"com.google.ios.youtube": @"YouTube", @"com.burbn.instagram": @"Instagram",
        @"com.atebits.Tweetie2": @"X", @"net.whatsapp.WhatsApp": @"WhatsApp",
        @"com.openai.chat": @"ChatGPT", @"com.reddit.Reddit": @"Reddit",
        @"com.facebook.Facebook": @"Facebook", @"com.hammerandchisel.discord": @"Discord"
    } mutableCopy];
    [apps addEntriesFromDictionary:required];
    dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_NOW);
    @try {
        id ws = FVPNGet(NSClassFromString(@"LSApplicationWorkspace"), "defaultWorkspace");
        for (id proxy in FVPNGet(ws, "allInstalledApplications")) {
            NSString *identifier = FVPNGet(proxy, "applicationIdentifier");
            NSString *name = FVPNGet(proxy, "localizedName");
            if (identifier.length && name.length) apps[identifier] = name;
        }
    } @catch (NSException *e) {
        NSLog(@"[ForegroundVPN] Application list: %@", e.reason);
    }
    NSMutableArray *rows = [NSMutableArray arrayWithObjects:
        [PSSpecifier groupSpecifierWithName:@"自动控制系统 VPN"],
        [self switchNamed:@"启用" key:@"enabled"],
        [PSSpecifier groupSpecifierWithName:@"指定应用（可多选）"], nil];
    NSMutableArray *otherIDs = [NSMutableArray arrayWithArray:apps.allKeys];
    [otherIDs removeObjectsInArray:required.allKeys];
    NSComparator byName = ^NSComparisonResult(id a, id b) {
        NSComparisonResult result = [apps[a] localizedStandardCompare:apps[b]];
        return result == NSOrderedSame ? [a compare:b] : result;
    };
    for (NSString *identifier in [required.allKeys sortedArrayUsingComparator:byName])
        [rows addObject:[self switchNamed:apps[identifier] key:identifier]];
    [rows addObject:[PSSpecifier groupSpecifierWithName:@"其他应用"]];
    for (NSString *identifier in [otherIDs sortedArrayUsingComparator:byName])
        [rows addObject:[self switchNamed:apps[identifier] key:identifier]];
    self.rows = rows;
    return rows;
}

- (id)readValue:(PSSpecifier *)row {
    NSString *key = [row propertyForKey:@"key"];
    NSDictionary *config = FVPNRead();
    if ([key isEqualToString:@"enabled"]) return config[key] ?: @NO;
    NSArray *selected = config[@"selected"];
    return @([selected isKindOfClass:NSArray.class] && [selected containsObject:key]);
}

- (void)saveValue:(NSNumber *)value specifier:(PSSpecifier *)row {
    NSString *key = [row propertyForKey:@"key"];
    NSMutableDictionary *settings = [FVPNRead() mutableCopy];
    if ([key isEqualToString:@"enabled"]) settings[key] = @([value boolValue]);
    else {
        NSArray *old = settings[@"selected"];
        NSMutableSet *selected = [NSMutableSet setWithArray:[old isKindOfClass:NSArray.class] ? old : @[]];
        if ([value boolValue]) [selected addObject:key];
        else [selected removeObject:key];
        settings[@"selected"] = selected.allObjects;
    }
    if (![settings writeToFile:FVPNPath atomically:YES]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"保存失败"
            message:@"请重开设置页面后重试。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end

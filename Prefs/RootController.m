#import <UIKit/UIKit.h>
#import "../Shared.h"
#import <dlfcn.h>

#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>

@interface FVPNRootController : PSListController
@end

@implementation FVPNRootController
- (PSSpecifier *)switchNamed:(NSString *)name key:(NSString *)key {
    PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:name target:self
       set:@selector(saveValue:specifier:) get:@selector(readValue:) detail:Nil cell:PSSwitchCell edit:Nil];
    [row setProperty:key forKey:@"key"];
    return row;
}

- (NSMutableArray *)specifiers {
    if (_specifiers) return _specifiers;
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
        [self switchNamed:@"启用" key:@"enabled"], nil];
    PSSpecifier *managersGroup = [PSSpecifier groupSpecifierWithName:@"VPN 管理软件（可多选）"];
    [managersGroup setProperty:@"仅自动控制已勾选软件所属、且在系统 VPN 中已选定的配置。全部关闭时暂停自动控制。" forKey:@"footerText"];
    [rows addObject:managersGroup];
    NSDictionary *fallbackNames = @{@"com.openrung.app": @"OpenRung", @"com.shanlian.pro": @"闪连",
        @"com.ruikq.decar": @"Decar", @"com.liguangming.Shadowrocket": @"Shadowrocket"};
    for (NSString *identifier in FVPNManagerIDs()) {
        NSString *title = [NSString stringWithFormat:@"%@ (%@)", apps[identifier] ?: fallbackNames[identifier], identifier];
        PSSpecifier *row = [self switchNamed:title key:identifier];
        [row setProperty:FVPNManagersKey forKey:@"FVPNSelectionGroup"];
        [rows addObject:row];
    }
    [rows addObject:[PSSpecifier groupSpecifierWithName:@"指定应用（可多选）"]];
    NSMutableArray *otherIDs = [NSMutableArray arrayWithArray:apps.allKeys];
    [otherIDs removeObjectsInArray:required.allKeys];
    [otherIDs removeObjectsInArray:FVPNManagerIDs()];
    NSComparator byName = ^NSComparisonResult(id a, id b) {
        NSComparisonResult result = [apps[a] localizedStandardCompare:apps[b]];
        return result == NSOrderedSame ? [a compare:b] : result;
    };
    for (NSString *identifier in [required.allKeys sortedArrayUsingComparator:byName])
        [rows addObject:[self switchNamed:apps[identifier] key:identifier]];
    [rows addObject:[PSSpecifier groupSpecifierWithName:@"其他应用"]];
    for (NSString *identifier in [otherIDs sortedArrayUsingComparator:byName])
        [rows addObject:[self switchNamed:apps[identifier] key:identifier]];
    _specifiers = rows;
    return _specifiers;
}

- (id)readValue:(PSSpecifier *)row {
    NSString *key = [row propertyForKey:@"key"];
    NSDictionary *config = FVPNRead();
    if ([key isEqualToString:@"enabled"]) return config[key] ?: @NO;
    BOOL managerRow = [[row propertyForKey:@"FVPNSelectionGroup"] isEqual:FVPNManagersKey];
    NSArray *selected = managerRow ? FVPNSelectedManagers(config) : config[@"selected"];
    return @([selected isKindOfClass:NSArray.class] && [selected containsObject:key]);
}

- (void)saveValue:(NSNumber *)value specifier:(PSSpecifier *)row {
    NSString *key = [row propertyForKey:@"key"];
    NSMutableDictionary *settings = [FVPNRead() mutableCopy];
    if ([key isEqualToString:@"enabled"]) settings[key] = @([value boolValue]);
    else {
        BOOL managerRow = [[row propertyForKey:@"FVPNSelectionGroup"] isEqual:FVPNManagersKey];
        NSString *group = managerRow ? FVPNManagersKey : @"selected";
        NSArray *old = managerRow ? FVPNSelectedManagers(settings) : settings[group];
        NSMutableSet *selected = [NSMutableSet setWithArray:[old isKindOfClass:NSArray.class] ? old : @[]];
        if ([value boolValue]) [selected addObject:key];
        else [selected removeObject:key];
        settings[group] = selected.allObjects;
    }
    if (![settings writeToFile:FVPNPath atomically:YES]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"保存失败"
            message:@"请重开设置页面后重试。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    } else {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)FVPNSettingsChanged, NULL, NULL, YES);
    }
}
@end

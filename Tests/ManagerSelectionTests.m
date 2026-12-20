#import "../Shared.h"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        assert(FVPNManagerIDs().count == 4);
        assert(FVPNSelectedManagers(@{}).count == 0);
        assert(FVPNSelectedManagers(@{FVPNManagersKey: @YES}).count == 0);
        assert(FVPNSelectedManagers(@{@"selected": FVPNManagerIDs()}).count == 0);
        for (NSString *identifier in FVPNManagerIDs()) {
            NSArray *selected = FVPNSelectedManagers(@{FVPNManagersKey: @[identifier, identifier, @"other.app"]});
            assert(selected.count == 1 && [selected.firstObject isEqual:identifier]);
            assert([FVPNKnownManager(identifier) isEqual:identifier]);
            assert([FVPNKnownManager([@"ABCDE12345." stringByAppendingString:identifier]) isEqual:identifier]);
            assert(FVPNKnownManager([@"other." stringByAppendingString:identifier]) == nil);
            assert(FVPNKnownManager([identifier stringByAppendingString:@".extension"]) == nil);
        }
        assert(FVPNSelectedManagers(@{FVPNManagersKey: FVPNManagerIDs()}).count == 4);
        NSString *a = FVPNManagerIDs()[0], *b = FVPNManagerIDs()[1];
        NSDictionary *onlyA = @{FVPNManagersKey: @[a]};
        assert(FVPNAllowsOwner(onlyA, a, nil));
        assert(FVPNAllowsOwner(onlyA, nil, a));
        assert(!FVPNAllowsOwner(onlyA, b, nil));
        assert(!FVPNAllowsOwner(onlyA, a, b));
        assert(!FVPNAllowsOwner(onlyA, nil, nil));
        assert(!FVPNAllowsOwner(@{}, a, nil));
        assert(FVPNKnownManager(nil) == nil);
        assert(FVPNKnownManager(@42) == nil);
        NSLog(@"Manager selection tests passed");
    }
    return 0;
}

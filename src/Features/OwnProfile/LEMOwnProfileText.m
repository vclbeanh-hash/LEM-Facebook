// Which words stand at the head of a profile. See LEMOwnProfile.h.

#import "LEMOwnProfile.h"

static NSString *lemLower(NSString *text) {
    return [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
               precomposedStringWithCanonicalMapping].lowercaseString;
}

BOOL LEMTextIsOwnMarker(NSString *text) {
    if (!text.length || text.length > 60) return NO;
    NSString *lower = lemLower(text);
    // The start of it: a button's label can go on with its kind ("…, nút").
    for (NSString *marker in @[ @"bảng điều khiển", @"xem bảng điều khiển", @"chỉnh sửa trang cá nhân",
                                @"thêm vào tin", @"dashboard", @"professional dashboard", @"view dashboard",
                                @"edit profile", @"add to story" ])
        if ([lower hasPrefix:marker] && lower.length <= marker.length + 14) return YES;
    return NO;
}

BOOL LEMTextIsFollowPiece(NSString *text) {
    if (!text.length || text.length > 120) return NO;
    NSString *lower = lemLower(text);
    if ([lower containsString:@"người theo dõi"] || [lower containsString:@"đang theo dõi"]) return YES;
    // English: the word alone, or after a number ("10 followers · 4 following").
    if ([lower isEqualToString:@"followers"] || [lower isEqualToString:@"follower"] || [lower isEqualToString:@"following"]) return YES;
    return [NSCharacterSet.decimalDigitCharacterSet characterIsMember:[lower characterAtIndex:0]] &&
           ([lower containsString:@"follower"] || [lower containsString:@"following"]);
}

BOOL LEMTextIsFriendsPiece(NSString *text) {
    if (!text.length || text.length > 60) return NO;
    NSString *lower = lemLower(text);
    if (!lower.length || [lower containsString:@"chung"] || [lower containsString:@"mutual"] ||
        [lower containsString:@"common"]) return NO;
    if ([lower isEqualToString:@"người bạn"] || [lower isEqualToString:@"friends"]) return YES;
    // Never the heading "Bạn bè" of the section further down: the line has a number.
    if (![NSCharacterSet.decimalDigitCharacterSet characterIsMember:[lower characterAtIndex:0]]) return NO;
    return [lower containsString:@"người bạn"] || [lower containsString:@"bạn bè"] || [lower containsString:@"friend"];
}

NSString *LEMCleanName(NSString *raw) {
    if (!raw.length) return nil;
    NSString *line = [raw componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet].firstObject;
    NSRange nick = [line rangeOfString:@"("];
    if (nick.location != NSNotFound && nick.location > 1) line = [line substringToIndex:nick.location];
    // The badge leaves a stand-in character behind the name.
    line = [line stringByReplacingOccurrencesOfString:@"\uFFFC" withString:@""];
    NSMutableCharacterSet *edge = [NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];
    [edge addCharactersInString:@"\u200B\u200C\u200D\u200E\u200F\u2060\uFEFF"];
    line = [line stringByTrimmingCharactersInSet:edge];
    if (line.length < 2 || line.length > 60) return nil;
    if ([line rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location == NSNotFound) return nil;
    if ([NSCharacterSet.decimalDigitCharacterSet characterIsMember:[line characterAtIndex:0]] &&
        (LEMTextIsFollowPiece(line) || LEMTextIsFriendsPiece(line))) return nil;
    if (LEMTextIsFollowPiece(line) || LEMTextIsFriendsPiece(line) || LEMTextIsOwnMarker(line)) return nil;
    return line;
}

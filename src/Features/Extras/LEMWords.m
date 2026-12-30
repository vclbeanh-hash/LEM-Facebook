// See LEMWords.h.

#import "LEMWords.h"

NSArray<NSString *> *LEMWordsFromText(NSString *text) {
    NSMutableArray *words = [NSMutableArray array];
    NSCharacterSet *blank = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *word = [line stringByTrimmingCharactersInSet:blank].precomposedStringWithCanonicalMapping;
        if ([word hasPrefix:@"@"]) {
            NSString *name = [[word substringFromIndex:1] stringByTrimmingCharactersInSet:blank];
            word = name.length ? [@"@" stringByAppendingString:name] : @"";
        }
        if (!word.length) continue;
        BOOL known = NO;
        for (NSString *other in words) if ([other caseInsensitiveCompare:word] == NSOrderedSame) known = YES;
        if (!known) [words addObject:word];
    }
    return words;
}

/// Letters of scripts that put spaces between words; "hot" is not in "photo", but Thai
/// and Chinese have no such edges to look for.
static BOOL lemHasEdges(unichar c) {
    return (c < 0x0E00 || (c >= 0x1E00 && c < 0x2000)) && [NSCharacterSet.alphanumericCharacterSet characterIsMember:c];
}

static BOOL lemSays(NSString *text, NSString *word) {
    NSRange left = NSMakeRange(0, text.length);
    while (left.length >= word.length) {
        NSRange at = [text rangeOfString:word options:NSCaseInsensitiveSearch range:left];
        if (at.location == NSNotFound || !at.length) return NO;
        BOOL starts = at.location == 0 || !lemHasEdges([word characterAtIndex:0]) ||
                      !lemHasEdges([text characterAtIndex:at.location - 1]);
        NSUInteger end = NSMaxRange(at);
        BOOL ends = end >= text.length || !lemHasEdges([word characterAtIndex:word.length - 1]) ||
                    !lemHasEdges([text characterAtIndex:end]);
        if (starts && ends) return YES;
        left = NSMakeRange(at.location + 1, text.length - at.location - 1);
    }
    return NO;
}

NSString *LEMWordHit(NSArray<NSString *> *words, NSArray<NSString *> *texts, NSArray<NSString *> *authors) {
    for (NSString *word in words) {
        BOOL author = [word hasPrefix:@"@"];
        NSString *sought = author ? [word substringFromIndex:1] : word;
        if (!sought.length) continue;
        for (NSString *text in author ? authors : texts) if (lemSays(text, sought)) return word;
    }
    return nil;
}

#pragma mark - Reading a story

// The models have no methods of their own to look for: a field that is not there throws.
static id lemField(id model, NSString *name) {
    if (!model) return nil;
    @try {
        return [model valueForKey:name];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static void lemKeep(id value, NSMutableArray *list) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return;
    // Facebook may hand over "ế" as a letter and its marks; typed words are one letter.
    [list addObject:((NSString *)value).precomposedStringWithCanonicalMapping];
}

static void lemReadStory(id story, NSInteger depth, NSMutableArray *texts, NSMutableArray *authors, NSMutableArray *numbers) {
    if (!story) return;
    lemKeep(lemField(lemField(story, @"message"), @"text"), texts);
    id actors = lemField(story, @"actors");
    if ([actors isKindOfClass:NSArray.class]) {
        for (id actor in (NSArray *)actors) {
            lemKeep(lemField(actor, @"name"), authors);
            if (depth == 0) lemKeep(lemField(actor, @"graphQLID"), numbers);
        }
    }
    if (depth < 1) lemReadStory(lemField(story, @"attachedStory"), depth + 1, texts, authors, numbers);
}

void LEMReadStory(id story, NSMutableArray<NSString *> *texts, NSMutableArray<NSString *> *authors,
                  NSMutableArray<NSString *> *numbers) {
    lemReadStory(story, 0, texts, authors, numbers);
}

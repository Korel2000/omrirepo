/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import "AURManager.h"
#import "AURStreamClient.h"
#import <notify.h>

static NSString *const kPrefsPath   = @"/var/mobile/Library/Preferences/com.omri.newsiri.plist";
static NSString *const kPrefsChanged = @"com.omri.newsiri/prefsChanged";

@interface AURManager ()
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *history;
@property (nonatomic, strong) AURStreamClient *activeClient;  // keep alive mid-stream
@end

@implementation AURManager

+ (instancetype)shared {
    static AURManager *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [AURManager new];
        s.history = [NSMutableArray array];
        [s reload];
        int t1; notify_register_dispatch(kPrefsChanged.UTF8String, &t1,
            dispatch_get_main_queue(), ^(int t){ [s reload]; });
        int t2; notify_register_dispatch("com.omri.newsiri/resetContext", &t2,
            dispatch_get_main_queue(), ^(int t){ [s resetContext]; });
    });
    return s;
}

- (void)reload {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath] ?: @{};
    self.enabled      = [d[@"enabled"] boolValue];
    self.advancedMode = d[@"advancedMode"] ? [d[@"advancedMode"] boolValue] : YES;
    self.service      = (AURService)[d[@"service"] integerValue];
    self.apiKey       = d[@"apiKey"] ?: @"";
    self.triggerWord  = d[@"triggerWord"] ?: @"";
    self.systemPrompt = d[@"systemPrompt"] ?:
        @"You are a concise, helpful voice assistant. Reply in the user's language, in 1-3 short sentences unless asked for detail.";
    self.model        = d[@"model"] ?:
        (self.service == AURServiceGemini ? @"gemini-2.0-flash" : @"gpt-4o-mini");
}

- (void)resetContext { [self.history removeAllObjects]; }

#pragma mark - Routing

- (BOOL)shouldRoute:(NSString *)utterance {
    if (!self.enabled || self.apiKey.length == 0 || utterance.length == 0) return NO;
    if (self.triggerWord.length > 0) {
        return [utterance.lowercaseString hasPrefix:self.triggerWord.lowercaseString];
    }
    return YES;
}

- (NSString *)stripTrigger:(NSString *)u {
    if (self.triggerWord.length == 0) return u;
    NSRange r = [u.lowercaseString rangeOfString:self.triggerWord.lowercaseString];
    if (r.location == 0) {
        NSString *rest = [u substringFromIndex:NSMaxRange(r)];
        return [rest stringByTrimmingCharactersInSet:
                [NSCharacterSet characterSetWithCharactersInString:@" ,.-"]];
    }
    return u;
}

#pragma mark - Streaming ask

- (void)askStreaming:(NSString *)utterance
             onToken:(void (^)(NSString *))onToken
              onDone:(void (^)(NSString *, NSError *))onDone {

    NSString *prompt = [self stripTrigger:utterance];
    NSURLRequest *req = [self streamingRequestForPrompt:prompt];

    AURStreamClient *client = [[AURStreamClient alloc] initWithService:self.service];
    self.activeClient = client;  // retain until done

    __weak typeof(self) weakSelf = self;
    [client runRequest:req onToken:onToken onDone:^(NSString *full, NSError *error) {
        typeof(self) strong = weakSelf;
        if (full.length) {
            [strong.history addObject:@{@"role": @"user", @"content": prompt}];
            [strong.history addObject:@{@"role": @"assistant", @"content": full}];
            while (strong.history.count > 12) [strong.history removeObjectAtIndex:0];
        }
        strong.activeClient = nil;
        if (onDone) onDone(full, error);
    }];
}

- (NSURLRequest *)streamingRequestForPrompt:(NSString *)prompt {
    return self.service == AURServiceOpenAI
        ? [self openAIRequest:prompt]
        : [self geminiRequest:prompt];
}

- (NSMutableURLRequest *)openAIRequest:(NSString *)prompt {
    NSMutableArray *messages = [NSMutableArray array];
    [messages addObject:@{@"role": @"system", @"content": self.systemPrompt}];
    [messages addObjectsFromArray:self.history];
    [messages addObject:@{@"role": @"user", @"content": prompt}];

    NSDictionary *body = @{@"model": self.model, @"messages": messages, @"stream": @YES};
    NSMutableURLRequest *req = [self jsonRequest:@"https://api.openai.com/v1/chat/completions"
                                            body:body];
    [req setValue:[@"Bearer " stringByAppendingString:self.apiKey]
        forHTTPHeaderField:@"Authorization"];
    return req;
}

- (NSMutableURLRequest *)geminiRequest:(NSString *)prompt {
    NSMutableArray *contents = [NSMutableArray array];
    for (NSDictionary *m in self.history) {
        NSString *role = [m[@"role"] isEqualToString:@"assistant"] ? @"model" : @"user";
        [contents addObject:@{@"role": role, @"parts": @[@{@"text": m[@"content"]}]}];
    }
    [contents addObject:@{@"role": @"user", @"parts": @[@{@"text": prompt}]}];

    NSDictionary *body = @{
        @"system_instruction": @{@"parts": @[@{@"text": self.systemPrompt}]},
        @"contents": contents
    };
    NSString *url = [NSString stringWithFormat:
        @"https://generativelanguage.googleapis.com/v1beta/models/%@:streamGenerateContent?alt=sse&key=%@",
        self.model, self.apiKey];
    return [self jsonRequest:url body:body];
}

- (NSMutableURLRequest *)jsonRequest:(NSString *)url body:(NSDictionary *)body {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"text/event-stream" forHTTPHeaderField:@"Accept"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    return req;
}

#pragma mark - Speech cleanup

+ (NSString *)plainForSpeech:(NSString *)markdown {
    if (markdown.length == 0) return markdown;
    NSMutableString *s = markdown.mutableCopy;

    // Links [text](url) -> text
    NSRegularExpression *link = [NSRegularExpression
        regularExpressionWithPattern:@"\\[([^\\]]+)\\]\\([^\\)]+\\)" options:0 error:nil];
    [link replaceMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@"$1"];

    // Strip emphasis / code / heading markers.
    for (NSString *tok in @[@"**", @"__", @"*", @"`", @"#", @"~~"]) {
        [s replaceOccurrencesOfString:tok withString:@""
                              options:0 range:NSMakeRange(0, s.length)];
    }
    // Bullet dashes at line starts.
    NSRegularExpression *bul = [NSRegularExpression
        regularExpressionWithPattern:@"(?m)^\\s*[-\\*]\\s+" options:0 error:nil];
    [bul replaceMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@""];

    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

@end

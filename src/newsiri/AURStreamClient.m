/*
 * newsiri — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#import "AURStreamClient.h"

@interface AURStreamClient () <NSURLSessionDataDelegate>
@property (nonatomic, assign) AURService service;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableString *lineBuffer;   // partial SSE buffer
@property (nonatomic, strong) NSMutableString *full;         // accumulated answer
@property (nonatomic, copy)   void (^onToken)(NSString *);
@property (nonatomic, copy)   void (^onDone)(NSString *, NSError *);
@property (nonatomic, assign) BOOL finished;
@end

@implementation AURStreamClient

- (instancetype)initWithService:(AURService)service {
    if ((self = [super init])) {
        _service = service;
        _lineBuffer = [NSMutableString string];
        _full = [NSMutableString string];
    }
    return self;
}

- (void)runRequest:(NSURLRequest *)request
           onToken:(void (^)(NSString *))onToken
            onDone:(void (^)(NSString *, NSError *))onDone {
    self.onToken = onToken;
    self.onDone = onDone;

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForRequest = 25;
    self.session = [NSURLSession sessionWithConfiguration:cfg
                                                delegate:self
                                           delegateQueue:[NSOperationQueue mainQueue]];
    [[self.session dataTaskWithRequest:request] resume];
}

#pragma mark - NSURLSessionDataDelegate

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveData:(NSData *)data {

    NSString *chunk = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!chunk) return;
    [self.lineBuffer appendString:chunk];

    // Process complete lines; keep any trailing partial line in the buffer.
    NSRange nl;
    while ((nl = [self.lineBuffer rangeOfString:@"\n"]).location != NSNotFound) {
        NSString *line = [self.lineBuffer substringToIndex:nl.location];
        [self.lineBuffer deleteCharactersInRange:NSMakeRange(0, nl.location + 1)];
        [self handleLine:[line stringByTrimmingCharactersInSet:
                          NSCharacterSet.whitespaceCharacterSet]];
    }
}

- (void)handleLine:(NSString *)line {
    if (line.length == 0) return;
    if (![line hasPrefix:@"data:"]) return;

    NSString *payload = [[line substringFromIndex:5]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([payload isEqualToString:@"[DONE]"]) return;  // OpenAI sentinel

    NSData *d = [payload dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    if (![json isKindOfClass:NSDictionary.class]) return;

    NSString *delta = [self deltaFromJSON:json];
    if (delta.length) {
        [self.full appendString:delta];
        if (self.onToken) self.onToken(delta);
    }
}

- (NSString *)deltaFromJSON:(NSDictionary *)json {
    @try {
        if (self.service == AURServiceOpenAI) {
            return json[@"choices"][0][@"delta"][@"content"];
        } else {
            return json[@"candidates"][0][@"content"][@"parts"][0][@"text"];
        }
    } @catch (__unused id e) { return nil; }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    didCompleteWithError:(NSError *)error {
    if (self.finished) return;
    self.finished = YES;

    NSString *text = self.full.copy;
    if (error && text.length == 0) {
        if (self.onDone) self.onDone(nil, error);
    } else if (text.length == 0) {
        NSError *e = [NSError errorWithDomain:@"NewSiri" code:2
            userInfo:@{NSLocalizedDescriptionKey: @"Empty response"}];
        if (self.onDone) self.onDone(nil, e);
    } else {
        if (self.onDone) self.onDone(text, nil);
    }
    [self.session finishTasksAndInvalidate];
}

@end

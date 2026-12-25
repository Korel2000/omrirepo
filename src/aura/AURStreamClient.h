#import <Foundation/Foundation.h>
#import "AURManager.h"

// Parses a provider's SSE stream and emits plain-text deltas.
@interface AURStreamClient : NSObject

- (instancetype)initWithService:(AURService)service;

- (void)runRequest:(NSURLRequest *)request
           onToken:(void (^)(NSString *delta))onToken
            onDone:(void (^)(NSString *full, NSError *error))onDone;

@end

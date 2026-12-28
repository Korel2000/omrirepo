/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#pragma once
// Shared by XNoAds, FacebookNoAds and ThreadsNoAds. NA_NAME and NA_VERSION come from the build.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

void NALog(NSString *line);                                             // each line once per launch
// Replaces a method if it exists and has the expected types, else does nothing. `types` is the return type
// and then the arguments: v void, @ object, B bool, d double, q whole number, ^ pointer. Asking twice is harmless. Answers whether the method is replaced.
BOOL NAHook(NSString *className, NSString *selector, const char *types, id (^make)(IMP original, SEL sel));
void NADrop(NSString *className, NSString *selector);                   // the method, which returns nothing, does nothing
void NABool(NSString *className, NSString *selector, BOOL value);       // the method always answers `value`
BOOL NAAsk(id obj, NSString *selector);                                 // calls a bool getter if there is one
id NAGet(id obj, NSString *selector);                                   // calls an object getter if there is one
NSArray<NSString *> *NAAppClasses(BOOL (^match)(const char *name));     // names of the app's own classes

void NAInstall(int level);                                              // written by each tweak; runs twice

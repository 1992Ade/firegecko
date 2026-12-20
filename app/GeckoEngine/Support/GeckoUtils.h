// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

BOOL getEntitlementValue(NSString *key);
int spawnRoot(NSString *path, NSArray<NSString *> *args);

/// FireGecko: runs `block` and returns the reason of an Objective-C exception
/// it raised (Swift cannot catch them), or nil.
NSString *_Nullable FireGeckoCatchException(NS_NOESCAPE void (^block)(void));

NS_ASSUME_NONNULL_END

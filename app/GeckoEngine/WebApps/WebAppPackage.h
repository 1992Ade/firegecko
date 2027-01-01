// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

// Makes the small app behind a web app's Home Screen icon: the launcher
// built with FireGecko (tools/firegecko/webapp-launcher) under its own
// identifier, in an IPA that TrollStore's own tool signs and installs.

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

/// Replaces `oldId` with `newId` (same length) in an arm64 Mach-O's ad hoc
/// signature, and updates the hashes that cover it. False if nothing matched.
bool FGSignatureRename(uint8_t *binary, size_t size, const char *oldId, const char *newId);

typedef struct { uint8_t *bytes; size_t size, capacity; uint8_t *directory; size_t directorySize, directoryCapacity; uint16_t count; } FGZip;
/// A zip with stored (uncompressed) files. False when out of memory.
bool FGZipAdd(FGZip *zip, const char *path, const void *bytes, size_t size, bool executable);
bool FGZipFinish(FGZip *zip);
void FGZipFree(FGZip *zip);

#ifdef __OBJC__
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Installs the icon's app with TrollStore. Blocks meanwhile: not on the main
/// thread. nil when installed, otherwise what failed.
NSString *_Nullable FGInstallWebAppLauncher(NSString *appId, NSString *name, NSString *address,
                                            NSDictionary<NSString *, NSData *> *icons);
/// Removes the web clip an earlier FireGecko installed for this web app.
void FGRemoveProfile(NSString *identifier);
NS_ASSUME_NONNULL_END
#endif

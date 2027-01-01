// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

#include "WebAppPackage.h"
#include <CommonCrypto/CommonDigest.h>
#include <stdlib.h>
#include <string.h>

#pragma mark - Signature

static uint32_t big32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }
static uint32_t little32(const uint8_t *p) { return (uint32_t)p[3] << 24 | (uint32_t)p[2] << 16 | (uint32_t)p[1] << 8 | p[0]; }

bool FGSignatureRename(uint8_t *binary, size_t size, const char *oldId, const char *newId) {
    size_t length = strlen(oldId);
    if (length == 0 || strlen(newId) != length || size < 32 || little32(binary) != 0xfeedfacf) return false;
    // LC_CODE_SIGNATURE: where the signature is.
    uint32_t commands = little32(binary + 16);
    size_t offset = 32, start = 0, extent = 0;
    for (uint32_t i = 0; i < commands; i++) {
        if (offset + 16 > size) return false;
        uint32_t command = little32(binary + offset), commandSize = little32(binary + offset + 4);
        if (commandSize < 8 || commandSize > size - offset) return false;
        if (command == 0x1d) { start = little32(binary + offset + 8); extent = little32(binary + offset + 12); }
        offset += commandSize;
    }
    if (start == 0 || start > size || extent > size - start || extent < 12) return false;
    uint8_t *signature = binary + start;
    if (big32(signature) != 0xfade0cc0) return false;

    int replaced = 0;
    for (size_t i = 0; i + length <= extent; i++) {
        if (memcmp(signature + i, oldId, length) == 0) {
            memcpy(signature + i, newId, length);
            replaced++;
            i += length - 1;
        }
    }
    if (replaced == 0) return false;

    // Every code directory holds a hash of each other part (requirements 2,
    // entitlements 5 and 7), just before the hashes of the code pages.
    uint32_t count = big32(signature + 8);
    if (count > 64 || 12 + (size_t)count * 8 > extent) return false;
    bool hashed = false;
    for (uint32_t d = 0; d < count; d++) {
        uint32_t type = big32(signature + 12 + d * 8), at = big32(signature + 16 + d * 8);
        if (type != 0 && (type < 0x1000 || type > 0x1004)) continue;
        if (at > extent || extent - at < 44) return false;
        uint8_t *directory = signature + at;
        if (big32(directory) != 0xfade0c02) return false;
        uint32_t hashes = big32(directory + 16), slots = big32(directory + 24);
        uint8_t hashSize = directory[36], hashType = directory[37];
        if ((hashType != 1 && hashType != 2) || hashSize > (hashType == 1 ? 20 : 32)) return false;
        for (uint32_t b = 0; b < count; b++) {
            uint32_t slot = big32(signature + 12 + b * 8), blob = big32(signature + 16 + b * 8);
            if ((slot != 2 && slot != 5 && slot != 7) || slot > slots) continue;
            if (blob > extent || extent - blob < 8) return false;
            uint32_t blobSize = big32(signature + blob + 4);
            size_t target = (size_t)hashes - (size_t)slot * hashSize;
            if (blobSize > extent - blob || target > extent - at - hashSize) return false;
            uint8_t digest[CC_SHA256_DIGEST_LENGTH];
            if (hashType == 1) CC_SHA1(signature + blob, blobSize, digest);
            else CC_SHA256(signature + blob, blobSize, digest);
            memcpy(directory + target, digest, hashSize);
        }
        hashed = true;
    }
    return hashed;
}

#pragma mark - Zip

static uint32_t crc32Of(const uint8_t *bytes, size_t size) {
    uint32_t crc = 0xffffffff;
    for (size_t i = 0; i < size; i++) {
        crc ^= bytes[i];
        for (int bit = 0; bit < 8; bit++) crc = crc >> 1 ^ (0xedb88320 & (0 - (crc & 1)));
    }
    return ~crc;
}

static bool append(uint8_t **bytes, size_t *size, size_t *capacity, const void *more, size_t length) {
    if (*size + length > *capacity) {
        size_t wanted = (*size + length) * 2;
        uint8_t *grown = realloc(*bytes, wanted);
        if (!grown) return false;
        *bytes = grown;
        *capacity = wanted;
    }
    if (length) memcpy(*bytes + *size, more, length);
    *size += length;
    return true;
}

static uint8_t *put16(uint8_t *p, uint32_t v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); return p + 2; }
static uint8_t *put32(uint8_t *p, uint32_t v) { return put16(put16(p, v & 0xffff), v >> 16); }

bool FGZipAdd(FGZip *zip, const char *path, const void *bytes, size_t size, bool executable) {
    uint32_t crc = crc32Of(bytes, size), at = (uint32_t)zip->size, name = (uint32_t)strlen(path);
    uint8_t common[26], *p = common;   // From "version needed" to "extra length".
    p = put16(p, 20); p = put16(p, 0x800); p = put16(p, 0);        // 2.0, UTF-8 names, stored.
    p = put16(p, 0); p = put16(p, (2026 - 1980) << 9 | 1 << 5 | 1); // 1 January 2026.
    p = put32(p, crc); p = put32(p, (uint32_t)size); p = put32(p, (uint32_t)size);
    p = put16(p, name); p = put16(p, 0);
    uint8_t local[4], central[6], tail[14];
    put32(local, 0x04034b50);
    put16(put32(central, 0x02014b50), 3 << 8 | 20);                // Made on Unix: permissions count.
    p = put16(tail, 0); p = put16(p, 0); p = put16(p, 0);
    p = put32(p, (uint32_t)(executable ? 0100755 : 0100644) << 16); put32(p, at);
    zip->count++;
    return append(&zip->bytes, &zip->size, &zip->capacity, local, 4)
        && append(&zip->bytes, &zip->size, &zip->capacity, common, 26)
        && append(&zip->bytes, &zip->size, &zip->capacity, path, name)
        && append(&zip->bytes, &zip->size, &zip->capacity, bytes, size)
        && append(&zip->directory, &zip->directorySize, &zip->directoryCapacity, central, 6)
        && append(&zip->directory, &zip->directorySize, &zip->directoryCapacity, common, 26)
        && append(&zip->directory, &zip->directorySize, &zip->directoryCapacity, tail, 14)
        && append(&zip->directory, &zip->directorySize, &zip->directoryCapacity, path, name);
}

bool FGZipFinish(FGZip *zip) {
    uint8_t end[22], *p = put32(end, 0x06054b50);
    uint32_t at = (uint32_t)zip->size;
    p = put32(p, 0); p = put16(p, zip->count); p = put16(p, zip->count);
    p = put32(p, (uint32_t)zip->directorySize); p = put32(p, at); put16(p, 0);
    return append(&zip->bytes, &zip->size, &zip->capacity, zip->directory, zip->directorySize)
        && append(&zip->bytes, &zip->size, &zip->capacity, end, 22);
}

void FGZipFree(FGZip *zip) {
    free(zip->bytes);
    free(zip->directory);
    memset(zip, 0, sizeof *zip);
}

#pragma mark - App

#ifdef __OBJC__
#import <dlfcn.h>
#import <objc/message.h>
#import "../Support/GeckoUtils.h"

// The launcher is built with this identifier (package-tipa.sh).
static NSString *const kTemplateId = @"com.1992ade.firegecko.webapp.000000000000";

static BOOL addFile(FGZip *zip, NSString *path, NSData *data, BOOL executable) {
    return data != nil && FGZipAdd(zip, path.UTF8String, data.bytes, data.length, executable);
}

static NSData *makePackage(NSString *identifier, NSString *name, NSString *address, NSDictionary<NSString *, NSData *> *icons,
                           NSString **failure) {
    NSString *resources = NSBundle.mainBundle.resourcePath;
    // Base64: TrollStore signs again every program it finds in FireGecko, and
    // the identifier below would no longer be where it is expected.
    NSData *text = [NSData dataWithContentsOfFile:[resources stringByAppendingPathComponent:@"WebAppLauncher.b64"]];
    NSMutableData *binary = text ? [[NSMutableData alloc] initWithBase64EncodedData:text options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
    if (!binary) { *failure = @"launcher missing from FireGecko"; return nil; }
    if (!FGSignatureRename(binary.mutableBytes, binary.length, kTemplateId.UTF8String, identifier.UTF8String)) {
        *failure = @"launcher signature not recognized";
        return nil;
    }
    NSDictionary *iconFiles = @{ @"CFBundlePrimaryIcon": @{ @"CFBundleIconFiles": @[@"AppIcon60x60"], @"UIPrerenderedIcon": @YES } };
    NSDictionary *padIconFiles = @{ @"CFBundlePrimaryIcon": @{ @"CFBundleIconFiles": @[@"AppIcon60x60", @"AppIcon76x76"], @"UIPrerenderedIcon": @YES } };
    NSArray *orientations = @[ @"UIInterfaceOrientationPortrait", @"UIInterfaceOrientationLandscapeLeft",
                               @"UIInterfaceOrientationLandscapeRight" ];
    NSDictionary *info = @{
        @"CFBundleIdentifier": identifier, @"CFBundleExecutable": @"WebAppLauncher",
        @"CFBundleName": name, @"CFBundleDisplayName": name, @"CFBundlePackageType": @"APPL",
        @"CFBundleInfoDictionaryVersion": @"6.0", @"CFBundleShortVersionString": @"1.0", @"CFBundleVersion": @"1",
        @"CFBundleSupportedPlatforms": @[@"iPhoneOS"], @"DTPlatformName": @"iphoneos", @"LSRequiresIPhoneOS": @YES,
        @"MinimumOSVersion": @"15.0", @"UIDeviceFamily": @[@1, @2], @"UIRequiredDeviceCapabilities": @[@"arm64"],
        @"UILaunchStoryboardName": @"WebAppLauncher", @"UISupportedInterfaceOrientations": orientations,
        @"CFBundleIcons": iconFiles, @"CFBundleIcons~ipad": padIconFiles,
        @"FGAddress": address, @"FGBrowser": NSBundle.mainBundle.bundleIdentifier,
    };
    NSData *plist = [NSPropertyListSerialization dataWithPropertyList:info format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];

    FGZip zip = {0};
    NSString *app = @"Payload/WebApp.app/";
    BOOL made = addFile(&zip, [app stringByAppendingString:@"Info.plist"], plist, NO)
        && addFile(&zip, [app stringByAppendingString:@"WebAppLauncher"], binary, YES)
        && addFile(&zip, [app stringByAppendingString:@"PkgInfo"], [@"APPL????" dataUsingEncoding:NSASCIIStringEncoding], NO);
    for (NSString *file in icons) made = made && addFile(&zip, [app stringByAppendingString:file], icons[file], NO);
    NSString *screen = [resources stringByAppendingPathComponent:@"WebAppLauncher.storyboardc"];
    for (NSString *file in [NSFileManager.defaultManager subpathsAtPath:screen]) {
        NSString *path = [screen stringByAppendingPathComponent:file];
        BOOL folder = NO;
        if ([NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&folder] && !folder) {
            made = made && addFile(&zip, [NSString stringWithFormat:@"%@WebAppLauncher.storyboardc/%@", app, file], [NSData dataWithContentsOfFile:path], NO);
        }
    }
    made = made && FGZipFinish(&zip);
    NSData *package = made ? [NSData dataWithBytes:zip.bytes length:zip.size] : nil;
    FGZipFree(&zip);
    if (!package) *failure = @"package not made";
    return package;
}

/// Where an installed app is; nil when it isn't.
static NSString *installedPath(NSString *identifier) {
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL find = NSSelectorFromString(@"applicationProxyForIdentifier:"), bundle = NSSelectorFromString(@"bundleURL");
    if (![proxyClass respondsToSelector:find]) return nil;
    id proxy = ((id (*)(id, SEL, NSString *))objc_msgSend)(proxyClass, find, identifier);
    if (![proxy respondsToSelector:bundle]) return nil;
    NSString *path = ((NSURL *(*)(id, SEL))objc_msgSend)(proxy, bundle).path;
    return path && [NSFileManager.defaultManager fileExistsAtPath:path] ? path : nil;
}

/// TrollStore's tool that installs apps, or TrollStore Lite's.
static NSString *trollStoreHelper(void) {
    for (NSString *store in @[@"com.opa334.TrollStore", @"com.opa334.TrollStoreLite"]) {
        NSString *helper = [installedPath(store) stringByAppendingPathComponent:@"trollstorehelper"];
        if (helper && [NSFileManager.defaultManager fileExistsAtPath:helper]) return helper;
    }
    return nil;
}

NSString *FGInstallWebAppLauncher(NSString *appId, NSString *name, NSString *address, NSDictionary<NSString *, NSData *> *icons) {
    NSString *identifier = [[kTemplateId substringToIndex:kTemplateId.length - 12] stringByAppendingString:appId];
    if (identifier.length != kTemplateId.length) return @"unexpected web app id";
    NSString *helper = trollStoreHelper();
    if (!helper) return @"TrollStore not found";
    NSString *failure = nil;
    NSData *package = makePackage(identifier, name, address, icons, &failure);
    if (!package) return failure;

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"webapp-%@.ipa", appId]];
    NSError *error = nil;
    if (![package writeToFile:path options:NSDataWritingAtomic error:&error]) return error.localizedDescription ?: @"package not written";
    int result = spawnRoot(helper, @[@"install", path]);
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    if (result != 0) return [NSString stringWithFormat:@"TrollStore error %d", result];
    // A tool stopped by iOS also ends with 0.
    for (int i = 0; i < 20; i++) {
        if (installedPath(identifier)) return nil;
        [NSThread sleepForTimeInterval:0.1];
    }
    return @"TrollStore finished, app not installed";
}

void FGRemoveProfile(NSString *identifier) {
    if (!dlopen("/System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration", RTLD_NOW)) return;
    Class connectionClass = NSClassFromString(@"MCProfileConnection");
    SEL shared = NSSelectorFromString(@"sharedConnection"), remove = NSSelectorFromString(@"removeProfileWithIdentifier:");
    if (![connectionClass respondsToSelector:shared]) return;
    id connection = ((id (*)(id, SEL))objc_msgSend)(connectionClass, shared);
    if ([connection respondsToSelector:remove]) ((void (*)(id, SEL, NSString *))objc_msgSend)(connection, remove, identifier);
}
#endif

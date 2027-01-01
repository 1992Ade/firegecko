#ifndef Client_Client_Bridging_Header_h
#define Client_Client_Bridging_Header_h

#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonCrypto.h>

#import "FSReadingList.h"

#import "ThirdParty/Apple/UIImage+ImageEffects.h"

#import "Account-Bridging-Header.h"
#import "Shared-Bridging-Header.h"
#import "Storage-Bridging-Header.h"

// Gecko (FireGecko). Other targets include this header without Gecko's paths.
#if __has_include(<GeckoView/GeckoViewSwiftSupport.h>)
#import "../../GeckoEngine/Support/GeckoUtils.h"
#import "../../GeckoEngine/WebApps/WebAppPackage.h"
#import <GeckoView/GeckoViewSwiftSupport.h>
#import <GeckoView/IOSBootstrap.h>
#endif

#endif

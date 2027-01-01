// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

// The app behind a web app's Home Screen icon: opens FireGecko on the web
// app, and quits. iOS hands every web clip to Safari first, which shows for a
// moment; FrontBoard opens FireGecko directly for an app that has the right to
// launch others (the entitlements).

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/message.h>

static void logLine(NSString *text) {
    NSString *path = @"/var/mobile/Documents/FireGecko/webapp-launcher.txt";
    NSString *line = [NSString stringWithFormat:@"%@ %@ %@\n", NSDate.date, NSBundle.mainBundle.bundleIdentifier, text];
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!file || file.seekToEndOfFile > 100000) {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    [file writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [file closeFile];
}

@interface FGLauncher : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic) BOOL opening;
@end

@implementation FGLauncher

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.backgroundColor = UIColor.whiteColor;
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    if (self.opening) return;
    self.opening = YES;
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSURL *address = [NSURL URLWithString:info[@"FGAddress"]];
    NSString *browser = info[@"FGBrowser"];

    dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_NOW);
    Class serviceClass = NSClassFromString(@"FBSSystemService");
    SEL shared = NSSelectorFromString(@"sharedService"), port = NSSelectorFromString(@"createClientPort");
    SEL open = NSSelectorFromString(@"openApplication:options:clientPort:withResult:");
    id service = [serviceClass respondsToSelector:shared] ? ((id (*)(id, SEL))objc_msgSend)(serviceClass, shared) : nil;
    if (![service respondsToSelector:port] || ![service respondsToSelector:open]) {
        logLine(@"no FBSSystemService");
        [self openAsking:address];
        return;
    }
    unsigned int clientPort = ((unsigned int (*)(id, SEL))objc_msgSend)(service, port);
    void (^result)(NSError *) = ^(NSError *error) {
        if (!error) return;
        logLine([NSString stringWithFormat:@"FrontBoard: %@", error]);
        dispatch_async(dispatch_get_main_queue(), ^{ [self openAsking:address]; });
    };
    ((void (*)(id, SEL, NSString *, NSDictionary *, unsigned int, id))objc_msgSend)(
        service, open, browser, @{ @"__PayloadURL": address }, clientPort, result);
}

/// The ordinary way, with iOS's confirmation, if FrontBoard refused.
- (void)openAsking:(NSURL *)address {
    [UIApplication.sharedApplication openURL:address options:@{} completionHandler:^(BOOL opened) {
        if (!opened) logLine(@"FireGecko not opened");
        self.opening = NO;
    }];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    exit(0);   // The next tap on the icon starts again from here.
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(FGLauncher.class));
    }
}

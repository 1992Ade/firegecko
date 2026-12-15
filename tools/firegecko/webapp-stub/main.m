// Home screen launcher for a FireGecko web app.
// FireGecko copies this binary into a small app bundle per web app (with the
// web app's name, icon and FGWebAppID in Info.plist), which TrollStore installs.
// Opening it hands over to FireGecko, which shows the web app full screen.

#import <UIKit/UIKit.h>

@interface FGWebAppStubDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static UIColor *FGColorFromHex(NSString *hex) {
    if (![hex hasPrefix:@"#"]) return nil;
    NSString *value = [hex substringFromIndex:1];
    if (value.length == 3) {
        NSMutableString *expanded = [NSMutableString string];
        for (NSUInteger i = 0; i < 3; i++) {
            unichar c = [value characterAtIndex:i];
            [expanded appendFormat:@"%C%C", c, c];
        }
        value = expanded;
    }
    if (value.length < 6) return nil;
    unsigned int rgb = 0;
    [[NSScanner scannerWithString:[value substringToIndex:6]] scanHexInt:&rgb];
    return [UIColor colorWithRed:((rgb >> 16) & 0xff) / 255.0
                           green:((rgb >> 8) & 0xff) / 255.0
                            blue:(rgb & 0xff) / 255.0
                           alpha:1];
}

@implementation FGWebAppStubDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *controller = [UIViewController new];
    NSString *theme = [NSBundle.mainBundle objectForInfoDictionaryKey:@"FGThemeColor"];
    controller.view.backgroundColor = FGColorFromHex(theme) ?: UIColor.systemBackgroundColor;
    self.window.rootViewController = controller;
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *identifier = [bundle objectForInfoDictionaryKey:@"FGWebAppID"];
    NSString *scheme = [bundle objectForInfoDictionaryKey:@"FGWebAppURLScheme"] ?: @"firegecko-webapp";
    if (identifier.length == 0) return;
    NSURLComponents *components = [NSURLComponents new];
    components.scheme = scheme;
    components.host = @"open";
    components.queryItems = @[[NSURLQueryItem queryItemWithName:@"id" value:identifier]];
    [application openURL:components.URL options:@{} completionHandler:nil];
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(FGWebAppStubDelegate.class));
    }
}

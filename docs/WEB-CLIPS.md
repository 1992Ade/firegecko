# Web app icons as web clips (configuration profile)

How FireGecko put web apps on the Home Screen until 1.7.4, and still does when
TrollStore can't install the icon's app. Written down for anyone who wants to
reuse it, [Reynard](https://github.com/minh-ton/reynard-browser) first: it needs
one private entitlement and no second app.

Code: `installWebClip` in
[`WebAppInstaller.swift`](../app/GeckoEngine/WebApps/WebAppInstaller.swift)
(add the icon) and `FGRemoveProfile` in
[`WebAppPackage.m`](../app/GeckoEngine/WebApps/WebAppPackage.m) (remove it).

## How it works

1. The app declares its own URL scheme (`CFBundleURLTypes`), here
   `firegecko-webapp`, and opens `firegecko-webapp://open?id=<web app>` as a full
   screen web app.
2. It builds a configuration profile in memory: a property list with one
   `com.apple.webClip.managed` payload.
3. It gives the profile to iOS with the private `ManagedConfiguration` framework:
   `-[MCProfileConnection installProfileData:outError:]` on `sharedConnection`.
   iOS returns the profile's identifier, or nil and an error.
4. The icon shows up at once: no respring, and no profile to confirm in Settings.

Needed entitlement (TrollStore or jailbreak):

```xml
<key>com.apple.managedconfiguration.profiled-access</key>
<true/>
```

## The profile

```xml
<dict>
  <key>PayloadType</key>              <string>Configuration</string>
  <key>PayloadVersion</key>           <integer>1</integer>
  <key>PayloadIdentifier</key>        <string>com.example.webapp.ID</string>
  <key>PayloadUUID</key>              <string>a new UUID</string>
  <key>PayloadDisplayName</key>       <string>Browser – Site name</string>
  <key>PayloadRemovalDisallowed</key> <false/>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key>        <string>com.apple.webClip.managed</string>
      <key>PayloadVersion</key>     <integer>1</integer>
      <key>PayloadIdentifier</key>  <string>com.example.webapp.ID.clip</string>
      <key>PayloadUUID</key>        <string>another new UUID</string>
      <key>PayloadDisplayName</key> <string>Site name</string>
      <key>Label</key>              <string>Site name</string>
      <key>URL</key>                <string>your-scheme://open?id=ID</string>
      <key>Icon</key>               <data>PNG</data>
      <key>IsRemovable</key>        <true/>
      <key>Precomposed</key>        <true/>
      <key>FullScreen</key>         <false/>
    </dict>
  </array>
</dict>
```

Keep `PayloadIdentifier` the same for the same web app: installing it again
replaces the icon. `-[MCProfileConnection removeProfileWithIdentifier:]` removes
it. Each profile is listed in Settings → General → VPN & Device Management.

## Limits

- **Safari shows first.** iOS hands every web clip to Safari, which then opens the
  app. Seen on iOS 15. `TargetApplicationBundleIdentifier` in the web clip didn't
  change it there; FireGecko isn't a browser to iOS, which may be why.
- **Registration:** with the app registered as User in TrollStore, the icon stays
  in Safari. Keep it on System.
- **iOS 12** asks for a confirmation each time a web clip opens another app.
- Installing the same kind of profile by hand, from a `.mobileconfig` file, didn't
  work in our tests on iOS 15.

## What FireGecko does now

A tiny app per web app, installed with TrollStore's own tool
(`trollstorehelper install <ipa>`, started as root), opens the browser directly
through `FBSSystemService`. Safari is never involved, and the icon is deleted
from the Home Screen like any other app. See
[`tools/firegecko/webapp-launcher`](../tools/firegecko/webapp-launcher) and
`WebAppPackage.m`.

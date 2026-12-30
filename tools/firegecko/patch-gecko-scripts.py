#!/usr/bin/env python3
"""Changes to Gecko's own scripts in the packaged app. They are plain files in
GeckoView.framework, so the engine (hours to build) stays as it is.

Usage: patch-gecko-scripts.py <GeckoView.framework>/Frameworks
"""
import sys

path = f"{sys.argv[1]}/modules/GeckoViewSettings.sys.mjs"
text = open(path, encoding="utf-8").read()
old = """    this._userAgentMode = aMode;
    this.browsingContext.customUserAgent = this.customUserAgent;
"""
new = """    this._userAgentMode = aMode;
    this.browsingContext.customUserAgent = this.customUserAgent;
    this.forgetBrowserCheck();
"""
if text.count(old) != 1:
    sys.exit(f"error: userAgentMode setter found {text.count(old)} times in {path}")
text = text.replace(old, new)
old = """  get browsingContext() {
"""
if text.count(old) != 1:
    sys.exit("error: browsingContext getter not found")
text = text.replace(old, """  // FireGecko: DataDome's cookie stands for the browser it checked. Kept
  // after going from the mobile to the desktop version (or back), it comes
  // with another identity, and the site blocks the visitor. Without it the
  // site checks the browser again; sign-ins and other cookies stay.
  forgetBrowserCheck() {
    try {
      const uri = this.browser.currentURI;
      if (!uri?.schemeIs("https") && !uri?.schemeIs("http")) {
        return;
      }
      const site = Services.eTLD.getBaseDomain(uri);
      const contextId =
        this.browser.contentPrincipal?.originAttributes
          ?.geckoViewSessionContextId ?? "";
      for (const cookie of Services.cookies.cookies) {
        const host = cookie.host.replace(/^\\./, "");
        if (
          cookie.name === "datadome" &&
          (host === site || host.endsWith(`.${site}`)) &&
          (cookie.originAttributes.geckoViewSessionContextId ?? "") ===
            contextId
        ) {
          Services.cookies.remove(
            cookie.host,
            cookie.name,
            cookie.path,
            cookie.originAttributes
          );
        }
      }
    } catch (e) {
      warn`Could not forget the browser check: ${e}`;
    }
  }

"""+old)
open(path, "w", encoding="utf-8").write(text)
print("Gecko scripts patched: GeckoViewSettings")

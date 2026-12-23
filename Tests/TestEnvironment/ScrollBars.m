@import Foundation;

/// Keeps the scroll bars that lie over the text for the whole run.
///
/// AppKit starts with them and finds out later whether a mouse is connected. It then gives every
/// scroll view the bars that take space, which makes the text column narrower in the middle of
/// whichever test runs at that moment. This choice exists only in the process of the tests. A test
/// of the other scroll bars sets them itself.
__attribute__((constructor)) static void keepOverlayScrollBars(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *domain = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy];
    domain[@"AppleShowScrollBars"] = @"WhenScrolling";
    [defaults setVolatileDomain:domain forName:NSArgumentDomain];
}

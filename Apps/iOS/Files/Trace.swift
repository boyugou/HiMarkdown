import Foundation

enum Trace {
    static func log(_ text: String) { NSLog("TRACE %@ %@", Thread.isMainThread ? "main" : "back", text) }
}

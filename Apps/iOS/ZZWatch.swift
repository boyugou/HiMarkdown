import ObjectiveC
import UIKit

func zzLog(_ text: String) {
    let file = URL(fileURLWithPath: "/tmp/hm-watch.log")
    if !FileManager.default.fileExists(atPath: file.path) { try? Data().write(to: file) }
    guard let handle = try? FileHandle(forWritingTo: file) else { return }
    _ = try? handle.seekToEnd()
    handle.write(Data("\(Date().timeIntervalSince1970) \(text)\n".utf8))
    try? handle.close()
}

private func zzStack() -> String {
    "\n   " + Thread.callStackSymbols.dropFirst().prefix(45).joined(separator: "\n   ")
}

extension UndoManager {
    @objc func zz_removeAllActions() {
        zzLog("removeAllActions can \(canUndo) \(self)" + (canUndo ? zzStack() : ""))
        zz_removeAllActions()
    }

    @objc func zz_removeAllActions(withTarget target: Any) {
        zzLog("removeAllActions(withTarget) can \(canUndo) \(self) \(type(of: target))" + (canUndo ? zzStack() : ""))
        zz_removeAllActions(withTarget: target)
    }

    @objc func zz_undo() {
        zzLog("undo can \(canUndo) \(self)" + zzStack())
        zz_undo()
    }

    static func zzWatch() {
        let type: AnyClass = NSClassFromString("_UITextUndoManager") ?? UndoManager.self
        for (old, new) in [
            (#selector(UndoManager.removeAllActions as (UndoManager) -> () -> Void),
             #selector(zz_removeAllActions as (UndoManager) -> () -> Void)),
            (#selector(UndoManager.removeAllActions(withTarget:)), #selector(zz_removeAllActions(withTarget:))),
            (#selector(UndoManager.undo as (UndoManager) -> () -> Void),
             #selector(zz_undo as (UndoManager) -> () -> Void))
        ] {
            guard let first = class_getInstanceMethod(type, old), let second = class_getInstanceMethod(type, new)
            else { continue }
            if class_addMethod(type, old, method_getImplementation(second), method_getTypeEncoding(second)) {
                class_replaceMethod(type, new, method_getImplementation(first), method_getTypeEncoding(first))
            } else {
                method_exchangeImplementations(first, second)
            }
        }
        zzLog("======== launched, watching \(type)")
        UIApplication.zzWatchEvents()
    }
}

extension UIApplication {
    @objc func zz_sendEvent(_ event: UIEvent) {
        if let presses = event as? UIPressesEvent {
            for press in presses.allPresses where press.phase == .began {
                let responder = connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
                zzLog("press \(press.key?.keyCode.rawValue ?? -1) flags \(press.key?.modifierFlags.rawValue ?? -1) "
                    + "responder \(press.responder.map { String(describing: type(of: $0)) } ?? "nil") window \(responder != nil)")
            }
        }
        zz_sendEvent(event)
    }

    static func zzWatchEvents() {
        let first = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:)))
        let second = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.zz_sendEvent(_:)))
        if let first, let second { method_exchangeImplementations(first, second) }
    }
}

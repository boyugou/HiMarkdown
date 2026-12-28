import Foundation
import MarkdownRender

extension DiagramRenderer {
    static let shared = DiagramRenderer {
        guard let script = Bundle.main.url(forResource: "mermaid.bundle", withExtension: "js") else { return nil }
        return try? String(contentsOf: script, encoding: .utf8)
    }
}

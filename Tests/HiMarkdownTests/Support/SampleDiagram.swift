import CoreGraphics
import Foundation
@testable import MarkdownRender

enum SampleDiagram {
    /// A gray page, for tests that need a diagram but not Mermaid.
    static func picture(width: CGFloat = 120, height: CGFloat = 80) -> DiagramPicture {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: width, height: height)
        let context = CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) }!
        context.beginPDFPage(nil)
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(box)
        context.endPDFPage()
        context.closePDF()
        return DiagramPicture(pdf: data as Data)!
    }
}

import CoreGraphics
import Foundation

/// What a person chooses about the pages of a PDF file.
public struct PDFPageSetup: Codable, Equatable, Sendable {
    public enum Paper: String, Codable, CaseIterable, Sendable {
        case a4, usLetter, a5, usLegal

        /// In points.
        public var size: CGSize {
            switch self {
            case .a4: CGSize(width: 595.28, height: 841.89)
            case .usLetter: CGSize(width: 612, height: 792)
            case .a5: CGSize(width: 419.53, height: 595.28)
            case .usLegal: CGSize(width: 612, height: 1008)
            }
        }

        /// The paper that offices and homes of a region use: US Letter in the
        /// regions that the Unicode locale data lists for it, A4 everywhere else.
        public static func usual(in region: Locale.Region?) -> Paper {
            let letter: Set<Locale.Region> = [
                .belize, .canada, .chile, .colombia, .costaRica, .elSalvador, .guatemala, .mexico,
                .nicaragua, .panama, .philippines, .puertoRico, .unitedStates, .venezuela
            ]
            return region.map(letter.contains) == true ? .usLetter : .a4
        }
    }

    public enum Margins: String, Codable, CaseIterable, Sendable {
        case narrow, normal, wide

        /// The distance between the text and each edge of the paper, in points:
        /// half an inch, three quarters of an inch, or one and a quarter inches.
        public var width: CGFloat {
            switch self {
            case .narrow: 36
            case .normal: 54
            case .wide: 90
            }
        }
    }

    public var paper: Paper
    public var margins: Margins
    /// A document of one page has no number even when this is on.
    public var numbersPages: Bool
    public var startsHeadingsOnNewPage: Bool

    public init(
        paper: Paper = .usual(in: Locale.current.region),
        margins: Margins = .normal,
        numbersPages: Bool = true,
        startsHeadingsOnNewPage: Bool = false
    ) {
        self.paper = paper
        self.margins = margins
        self.numbersPages = numbersPages
        self.startsHeadingsOnNewPage = startsHeadingsOnNewPage
    }

    /// The part of the paper that the text may use.
    public var textArea: CGRect {
        CGRect(origin: .zero, size: paper.size).insetBy(dx: margins.width, dy: margins.width)
    }

    public static let storageKey = "himarkdown.pdfPageSetup"

    /// The last choice, or the usual pages of the region before there is one.
    public static func stored(in defaults: UserDefaults = .standard) -> PDFPageSetup {
        defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(PDFPageSetup.self, from: $0) }
            ?? PDFPageSetup()
    }

    public func store(in defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.storageKey)
    }
}

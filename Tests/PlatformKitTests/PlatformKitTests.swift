import XCTest
@testable import PlatformKit

final class PlatformKitTests: XCTestCase {
    func testSRGBRoundTripComponents() {
        let color = PlatformColor.srgb(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
        let c = color.srgbComponents
        XCTAssertEqual(c.red, 0.2, accuracy: 0.01)
        XCTAssertEqual(c.green, 0.4, accuracy: 0.01)
        XCTAssertEqual(c.blue, 0.6, accuracy: 0.01)
        XCTAssertEqual(c.alpha, 1, accuracy: 0.01)
    }

    func testSemanticColorsResolve() {
        // Each semantic accessor must return a usable color on the host platform.
        let colors: [PlatformColor] = [
            .editorBackground, .primaryLabel, .secondaryLabelText,
            .accentControl, .linkText, .codeSurface,
        ]
        for color in colors {
            // Resolving sRGB components must not trap; alpha within range.
            XCTAssert((0...1).contains(color.srgbComponents.alpha))
        }
    }

    func testPackedRGBAIsStableAndOrdered() {
        let opaqueRed = PlatformColor.srgb(red: 1, green: 0, blue: 0, alpha: 1)
        XCTAssertEqual(opaqueRed.packedRGBA, 0xFF0000FF)
        let halfAlphaGreen = PlatformColor.srgb(red: 0, green: 1, blue: 0, alpha: 0.5)
        // alpha 0.5 -> 128 (0x80)
        XCTAssertEqual(halfAlphaGreen.packedRGBA & 0xFF, 0x80)
    }
}

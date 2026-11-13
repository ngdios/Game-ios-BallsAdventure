import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import BallsAdventure

/// 1:1 port of the Android JUnit test `BallSkinsPreviewTest.kt`: renders every ball with the store's thumbnail
/// code; writes a contact sheet PNG when the BALL_SHEET environment variable is set.
final class BallSkinsPreviewTest: XCTestCase {
    func testEveryBallRenders() {
        let size = 180
        let cols = 8
        let n = BallCatalog.count
        let rows = (n + cols - 1) / cols
        var sheet = [UInt32](repeating: 0, count: cols * size * rows * size)
        for id in 0..<n {
            let px = BallSkins.thumbnail(id, size)
            XCTAssertEqual(px.count, size * size)
            guard px.count == size * size else { continue }
            // the centre pixel must be opaque
            XCTAssertEqual((px[(size / 2) * size + size / 2] >> 24) & 255, 255, "ball \(id)")
            for y in 0..<size {
                for x in 0..<size { sheet[((id / cols) * size + y) * (cols * size) + (id % cols) * size + x] = px[y * size + x] }
            }
        }
        if let path = ProcessInfo.processInfo.environment["BALL_SHEET"],
           let img = TexImage.cgImage(sheet, cols * size, rows * size),
           let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dst, img, nil)
            CGImageDestinationFinalize(dst)
        }
    }
}

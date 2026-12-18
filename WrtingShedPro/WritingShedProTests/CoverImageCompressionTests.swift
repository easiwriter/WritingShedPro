import XCTest
import UIKit
@testable import Writing_Shed_Pro

final class CoverImageCompressionTests: XCTestCase {
    func testLargeHighEntropyCoverDoesNotExpandToPNG() throws {
        let image = try makeNoiseImage(width: 1_200, height: 1_600)

        let compressed = try XCTUnwrap(CoverImageEditorView.compressImage(image))

        XCTAssertLessThanOrEqual(compressed.count, 1_000_000)
        XCTAssertEqual(compressed.prefix(2), Data([0xFF, 0xD8]))
    }

    private func makeNoiseImage(width: Int, height: Int) throws -> UIImage {
        var bytes = Data(count: width * height * 4)
        bytes.withUnsafeMutableBytes { rawBuffer in
            guard let pixels = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            var value: UInt32 = 0x1234_5678
            for offset in stride(from: 0, to: rawBuffer.count, by: 4) {
                value = value &* 1_664_525 &+ 1_013_904_223
                pixels[offset] = UInt8(truncatingIfNeeded: value)
                pixels[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
                pixels[offset + 2] = UInt8(truncatingIfNeeded: value >> 16)
                pixels[offset + 3] = 255
            }
        }

        let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
        let image = try XCTUnwrap(
            CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            )
        )
        return UIImage(cgImage: image)
    }
}

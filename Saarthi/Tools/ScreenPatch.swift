import UIKit

/// Compares the part of the page around a point in two screenshots. Method and limit follow mobile-dive's `ScreenPatch`; see NOTICE.
enum ScreenPatch {
    static let limit = 34.0

    /// Mean difference from 0 to 255 in a box of 14% by 5% around the point, given as fractions of the picture.
    static func change(_ old: UIImage, _ new: UIImage, x: Double, y: Double) -> Double? {
        guard let a = greys(old, x, y), let b = greys(new, x, y) else { return nil }
        return zip(a, b).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count)
    }

    private static func greys(_ image: UIImage, _ x: Double, _ y: Double) -> [UInt8]? {
        guard let cg = image.cgImage else { return nil }
        let w = Double(cg.width), h = Double(cg.height), bw = w * 0.14, bh = h * 0.05
        let box = CGRect(x: min(max(0, x * w - bw / 2), w - bw), y: min(max(0, y * h - bh / 2), h - bh), width: bw, height: bh)
        guard let part = cg.cropping(to: box.integral) else { return nil }
        var out = [UInt8](repeating: 0, count: 16 * 12)
        let ok = out.withUnsafeMutableBytes { bytes -> Bool in
            guard let c = CGContext(data: bytes.baseAddress, width: 16, height: 12, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            c.interpolationQuality = .low
            c.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 12))
            return true
        }
        return ok ? out : nil
    }
}

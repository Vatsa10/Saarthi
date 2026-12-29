import Foundation
import zlib

extension Data {
    /// The same bytes as a gzip file, or nil when that fails.
    var gzipped: Data? {
        guard !isEmpty, let packed = try? (self as NSData).compressed(using: .zlib) as Data else { return nil }
        let sum = withUnsafeBytes { UInt32(truncatingIfNeeded: crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(count))) }
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3])
        out.append(packed)
        for v in [sum, UInt32(truncatingIfNeeded: count)] { Swift.withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        return out
    }
}

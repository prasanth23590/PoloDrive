import Foundation

/// The file format for sensor data: small blocks that are only ever added at the end. Each block has a checksum, so a write that was cut
/// short by a crash costs that block and nothing else, and later blocks are still found.
///
/// Block: "PDL1" (locations) or "PDM1" (motion), number of samples (UInt16), samples, CRC-32 of everything before it. Little endian.
public enum SampleLog {
    private static let locationMagic: UInt32 = 0x314C_4450   // "PDL1"
    private static let motionMagic: UInt32 = 0x314D_4450     // "PDM1"
    /// Time, latitude and longitude as Double, seven Floats.
    private static let locationSize = 3 * 8 + 7 * 4
    /// Milliseconds since the block began, nine Floats. The block starts with its own time as a Double.
    private static let motionSize = 2 + 9 * 4

    public static func encode(_ samples: [LocationSample]) -> Data {
        blocks(samples, most: 1000) { part in
            var b = Bytes(locationMagic, count: part.count)
            for s in part {
                b.add(s.time.timeIntervalSince1970.bitPattern); b.add(s.latitude.bitPattern); b.add(s.longitude.bitPattern)
                for v in [s.altitude, s.speed, s.course, s.horizontalAccuracy, s.verticalAccuracy, s.speedAccuracy, s.courseAccuracy] { b.add(Float(v).bitPattern) }
            }
            return b.sealed()
        }
    }

    public static func encode(_ samples: [MotionSample]) -> Data {
        // Offsets are milliseconds in 16 bits, so a block covers less than a minute.
        var out = Data(), part: [MotionSample] = []
        func flush() {
            guard let first = part.first else { return }
            var b = Bytes(motionMagic, count: part.count)
            b.add(first.time.timeIntervalSince1970.bitPattern)
            for s in part {
                b.add(UInt16((s.time.timeIntervalSince(first.time) * 1000).rounded()))
                for v in [s.acceleration, s.gravity, s.rotation] { for n in [v.x, v.y, v.z] { b.add(Float(n).bitPattern) } }
            }
            out.append(b.sealed())
            part.removeAll(keepingCapacity: true)
        }
        for s in samples {
            if let first = part.first, part.count >= 1000 || !(0..<60).contains(s.time.timeIntervalSince(first.time)) { flush() }
            part.append(s)
        }
        flush()
        return out
    }

    public static func locations(in data: Data) -> [LocationSample] {
        var out: [LocationSample] = []
        read(data, locationMagic, head: 0, size: locationSize) { raw, at, count in
            for i in 0..<count {
                var p = at + i * locationSize
                func double() -> Double { defer { p += 8 }; return Double(bitPattern: raw.little(p)) }
                func float() -> Double { defer { p += 4 }; return Double(Float(bitPattern: raw.little(p))) }
                let time = double(), latitude = double(), longitude = double()
                let altitude = float(), speed = float(), course = float()
                out.append(LocationSample(time: Date(timeIntervalSince1970: time), latitude: latitude, longitude: longitude, altitude: altitude, speed: speed,
                                          course: course, horizontalAccuracy: float(), verticalAccuracy: float(), speedAccuracy: float(), courseAccuracy: float()))
            }
        }
        return out
    }

    public static func motion(in data: Data) -> [MotionSample] {
        var out: [MotionSample] = []
        read(data, motionMagic, head: 8, size: motionSize) { raw, at, count in
            let start = Double(bitPattern: raw.little(at))
            for i in 0..<count {
                var p = at + 8 + i * motionSize
                let offset: UInt16 = raw.little(p)
                p += 2
                func vector() -> Vector3 {
                    defer { p += 12 }
                    func float(_ k: Int) -> Double { Double(Float(bitPattern: raw.little(p + 4 * k))) }
                    return Vector3(float(0), float(1), float(2))
                }
                out.append(MotionSample(time: Date(timeIntervalSince1970: start + Double(offset) / 1000), acceleration: vector(), gravity: vector(), rotation: vector()))
            }
        }
        return out
    }

    private static func blocks<S>(_ samples: [S], most: Int, _ encode: (ArraySlice<S>) -> Data) -> Data {
        stride(from: 0, to: samples.count, by: most).reduce(into: Data()) { $0.append(encode(samples[$1..<min($1 + most, samples.count)])) }
    }

    /// Calls `body` with the position of the samples of every intact block.
    private static func read(_ data: Data, _ magic: UInt32, head: Int, size: Int, _ body: (UnsafeRawBufferPointer, Int, Int) -> Void) {
        data.withUnsafeBytes { raw in
            var at = 0
            while at + 6 + head + 4 <= raw.count {
                guard raw.little(at) == magic else { at += 1; continue }
                let count = Int(raw.little(at + 4) as UInt16), end = at + 6 + head + count * size
                guard end + 4 <= raw.count, raw.little(end) == CRC32.of(raw[at..<end]) else { at += 1; continue }
                body(raw, at + 6, count)
                at = end + 4
            }
        }
    }

    private struct Bytes {
        var data = Data()
        init(_ magic: UInt32, count: Int) { add(magic); add(UInt16(count)) }
        mutating func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func sealed() -> Data {
            var copy = self
            copy.add(data.withUnsafeBytes { CRC32.of($0[...]) })
            return copy.data
        }
    }
}

private extension UnsafeRawBufferPointer {
    func little<T: FixedWidthInteger>(_ at: Int) -> T { T(littleEndian: loadUnaligned(fromByteOffset: at, as: T.self)) }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func of(_ bytes: Slice<UnsafeRawBufferPointer>) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}

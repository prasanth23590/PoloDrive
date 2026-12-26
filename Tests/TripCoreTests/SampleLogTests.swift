import XCTest
@testable import TripCore

final class SampleLogTests: XCTestCase {
    private func assertSame(_ a: [LocationSample], _ b: [LocationSample], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, file: file, line: line)
        for (x, y) in zip(a, b) {
            XCTAssertEqual(x.time.timeIntervalSince1970, y.time.timeIntervalSince1970, accuracy: 0.0005, file: file, line: line)
            XCTAssertEqual(x.latitude, y.latitude, file: file, line: line)          // positions keep every digit
            XCTAssertEqual(x.longitude, y.longitude, file: file, line: line)
            for k in [\LocationSample.altitude, \.speed, \.course, \.horizontalAccuracy, \.verticalAccuracy, \.speedAccuracy, \.courseAccuracy] {
                XCTAssertEqual(x[keyPath: k], y[keyPath: k], accuracy: 0.001, file: file, line: line)
            }
        }
    }

    func testLocationsSurviveTheRoundTrip() {
        let samples = drive(seconds: 20, speed: 13.37) + [fix(30, speed: -1, accuracy: -1, course: -1)]
        assertSame(SampleLog.locations(in: SampleLog.encode(samples)), samples)
    }

    func testMotionSurvivesTheRoundTripAcrossFrames() {
        let samples = motions(0, 200)                     // longer than one frame can hold
        let back = SampleLog.motion(in: SampleLog.encode(samples))
        XCTAssertEqual(back.count, samples.count)
        for (x, y) in zip(back, samples) {
            XCTAssertEqual(x.time.timeIntervalSince(y.time), 0, accuracy: 0.0011)
            XCTAssertEqual(x.gravity.y, y.gravity.y, accuracy: 1e-6)
            XCTAssertEqual(x.rotation.z, y.rotation.z, accuracy: 1e-6)
            XCTAssertEqual(x.acceleration.z, y.acceleration.z, accuracy: 1e-6)
        }
    }

    func testAnHourOfMotionStaysUnderFourMegabytes() {
        let minute = SampleLog.encode(motions(0, 60)).count
        XCTAssertGreaterThan(minute, 0)
        XCTAssertLessThan(minute * 60, 4_000_000)
    }

    func testAWriteCutShortLosesOnlyThatWrite() {
        let first = drive(seconds: 4, speed: 10), second = drive(from: 5, seconds: 4, speed: 10)
        let whole = SampleLog.encode(first) + SampleLog.encode(second)
        assertSame(SampleLog.locations(in: whole.dropLast(7)), first)
    }

    func testSamplesWrittenAfterACutAreStillFound() {
        let a = drive(seconds: 4, speed: 10), b = drive(from: 5, seconds: 4, speed: 10), c = drive(from: 100, seconds: 4, speed: 10)
        let file = SampleLog.encode(a) + SampleLog.encode(b).dropLast(30) + SampleLog.encode(c)
        assertSame(SampleLog.locations(in: file), a + c)
    }

    func testDamagedBytesDoNotBecomeSamples() throws {
        let a = drive(seconds: 4, speed: 10), b = drive(from: 5, seconds: 4, speed: 10)
        var file = SampleLog.encode(a) + SampleLog.encode(b)
        let spot = try XCTUnwrap(file.indices.dropLast(39).last)
        file[spot] ^= 0xFF
        assertSame(SampleLog.locations(in: file), a)
        XCTAssertEqual(SampleLog.locations(in: Data(repeating: 0, count: 5000)), [])
        XCTAssertEqual(SampleLog.motion(in: SampleLog.encode(a)), [])
    }
}

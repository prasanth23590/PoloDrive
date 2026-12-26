import XCTest
@testable import TripCore

final class TurntableTests: XCTestCase {
    private let table = Turntable(frames: 48)      // one every 7.5 degrees

    func testEachFrameStandsForTheAnglesAroundIt() {
        XCTAssertEqual(table.frame(at: 0), 0)
        XCTAssertEqual(table.frame(at: 3.7), 0)
        XCTAssertEqual(table.frame(at: 3.8), 1)
        XCTAssertEqual(table.frame(at: 90), 12)
        XCTAssertEqual(table.frame(at: 352.5), 47)
    }

    func testItGoesRoundAndRoundInBothDirections() {
        XCTAssertEqual(table.frame(at: 357), 0)
        XCTAssertEqual(table.frame(at: 360), 0)
        XCTAssertEqual(table.frame(at: 727.5), 1)
        XCTAssertEqual(table.frame(at: -7.5), 47)
        XCTAssertEqual(table.frame(at: -367.5), 47)
    }

    func testEveryAngleHasAFrame() {
        for angle in stride(from: -1000.0, to: 1000, by: 0.37) { XCTAssertTrue((0..<48).contains(table.frame(at: angle)), "\(angle)") }
    }
}

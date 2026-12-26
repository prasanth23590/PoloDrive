import XCTest
@testable import TripCore

final class DriveWatchTests: XCTestCase {
    private func watch(_ speeds: [Double], accuracy: Double = 5, activity: DriveWatch.Activity? = nil) -> DriveWatch {
        var w = DriveWatch(since: t0, stoppedByHand: nil)
        w.activity = activity
        for (i, s) in speeds.enumerated() { w.add(fix(Double(i), speed: s, accuracy: accuracy)) }
        return w
    }

    func testDrivingStartsATripAtTheFirstMovingFix() {
        XCTAssertEqual(watch([0, 1, 6, 8, 9]).verdict(at: at(5)), .driving(since: at(2)))
    }

    func testAParkedPhoneIsNotDriving() {
        XCTAssertEqual(watch([0, 0, 0, 0]).verdict(at: at(4)), .waiting)
        XCTAssertEqual(watch([0, 0, 0, 0]).verdict(at: at(91)), .notDriving)
    }

    func testWalkingIsNotDriving() {
        XCTAssertEqual(watch(Array(repeating: 1.6, count: 80), activity: .walking).verdict(at: at(91)), .notDriving)
    }

    func testOneWildFixIsNotDriving() {
        XCTAssertEqual(watch([0, 0, 20, 0, 0, 15, 0]).verdict(at: at(8)), .waiting)
        XCTAssertEqual(watch([9, 9, 9, 9], accuracy: 300).verdict(at: at(8)), .waiting)
    }

    func testSlowTrafficCountsWhenThePhoneSaysCar() {
        XCTAssertEqual(watch([2.5, 3, 2.5]).verdict(at: at(4)), .waiting)
        XCTAssertEqual(watch([2.5, 3, 2.5], activity: .automotive).verdict(at: at(4)), .driving(since: at(0)))
    }

    func testABicycleIsNotACar() {
        XCTAssertEqual(watch([6, 7, 7, 7], activity: .cycling).verdict(at: at(5)), .waiting)
    }

    func testStopByHandIsRespectedForHalfAnHour() {
        for (minutes, expected) in [(5.0, DriveWatch.Verdict.notDriving), (31, .driving(since: at(0)))] {
            var w = DriveWatch(since: t0, stoppedByHand: at(-minutes * 60))
            for i in 0..<4 { w.add(fix(Double(i), speed: 12)) }
            XCTAssertEqual(w.verdict(at: at(4)), expected)
        }
    }

    func testFixesOfTheDriveAreKeptForTheTrip() {
        XCTAssertEqual(watch([0, 6, 8, 9]).fixes.count, 4)
    }

    func testPassengerMarkSurvivesOldFiles() throws {
        let old = #"{"id":"C292CF5F-BD51-46B3-ABD9-F6EB8ECC27D6","start":0,"source":"automatic"}"#
        XCTAssertNil(try JSONDecoder().decode(TripInfo.self, from: Data(old.utf8)).passenger)
    }
}

import XCTest
@testable import TripCore

final class TripStateTests: XCTestCase {
    private func recording(source: TripSource = .shortcut) -> TripState {
        var s = TripState()
        _ = s.handle(.start(source), at: at(0))
        return s
    }

    func testStartBeginsATrip() {
        var s = TripState()
        XCTAssertEqual(s.handle(.start(.shortcut), at: at(0)), [.begin(.shortcut, at: at(0))])
        XCTAssertEqual(s.phase, .recording)
    }

    func testSecondStartDoesNothing() {
        var s = recording()
        XCTAssertEqual(s.handle(.start(.shortcut), at: at(5)), [])
        XCTAssertEqual(s.handle(.start(.manual), at: at(6)), [])
        XCTAssertEqual(s.phase, .recording)
    }

    func testEndWithoutATripDoesNothing() {
        var s = TripState()
        XCTAssertEqual(s.handle(.end(.shortcut), at: at(0)), [])
        XCTAssertEqual(s.handle(.end(.manual), at: at(1)), [])
        XCTAssertEqual(s.phase, .idle)
    }

    func testUnpluggingWaitsThenEndsAtTheMomentOfUnplugging() {
        var s = recording()
        s.add(fix(290, speed: 10)); s.add(fix(291, speed: 10))
        XCTAssertEqual(s.handle(.end(.shortcut), at: at(300)), [])
        XCTAssertEqual(s.phase, .ending(since: at(300)))
        XCTAssertEqual(s.handle(.tick, at: at(300 + 179)), [])
        XCTAssertEqual(s.handle(.tick, at: at(300 + 181)), [.finish(at: at(300), .disconnected)])
        XCTAssertEqual(s.phase, .idle)
    }

    func testSecondUnplugKeepsTheFirstMoment() {
        var s = recording()
        _ = s.handle(.end(.shortcut), at: at(300))
        _ = s.handle(.end(.shortcut), at: at(400))
        XCTAssertEqual(s.handle(.tick, at: at(481)), [.finish(at: at(300), .disconnected)])
    }

    func testBriefDisconnectContinuesTheSameTrip() {
        var s = recording()
        _ = s.handle(.end(.shortcut), at: at(300))
        XCTAssertEqual(s.handle(.start(.shortcut), at: at(300 + 170)), [])
        XCTAssertEqual(s.phase, .recording)
        XCTAssertEqual(s.handle(.tick, at: at(300 + 200)), [])
    }

    func testReconnectAfterMoreThanThreeMinutesIsANewTrip() {
        // iOS may have suspended the app, so no tick arrived in between.
        var s = recording()
        _ = s.handle(.end(.shortcut), at: at(300))
        XCTAssertEqual(s.handle(.start(.shortcut), at: at(900)), [.finish(at: at(300), .disconnected), .begin(.shortcut, at: at(900))])
        XCTAssertEqual(s.phase, .recording)
    }

    func testSoundLeavingAStandingCarEndsTheTripThere() {
        // The End Trip automation did not run, but sound no longer goes to the car.
        var s = recording()
        s.add(fix(290, speed: 6)); s.add(fix(291, speed: 5)); s.add(fix(292, speed: 0))
        XCTAssertEqual(s.handle(.carLeft, at: at(300)), [])
        XCTAssertTrue(s.isGuessing)
        for i in 301...470 { s.add(fix(Double(i), speed: 1.4)) }       // walking away
        XCTAssertEqual(s.handle(.tick, at: at(481)), [.finish(at: at(300), .disconnected)])
    }

    func testSoundLeavingAMovingCarEndsNothing() {
        // A phone call or headphones.
        var s = recording()
        _ = s.handle(.carLeft, at: at(300))
        s.add(fix(301, speed: 12)); s.add(fix(302, speed: 12))
        XCTAssertEqual(s.phase, .recording)
        XCTAssertFalse(s.isGuessing)
        XCTAssertEqual(s.handle(.tick, at: at(490)), [])
    }

    func testSoundComingBackContinuesTheTrip() {
        var s = recording()
        _ = s.handle(.carLeft, at: at(300))
        XCTAssertEqual(s.handle(.start(.shortcut), at: at(400)), [])
        XCTAssertEqual(s.handle(.tick, at: at(500)), [])
        XCTAssertEqual(s.phase, .recording)
    }

    func testARealEndSignalIsNotUndoneByDrivingOn() {
        var s = recording()
        _ = s.handle(.carLeft, at: at(300))
        _ = s.handle(.end(.shortcut), at: at(302))
        s.add(fix(303, speed: 12)); s.add(fix(304, speed: 12))
        XCTAssertFalse(s.isGuessing)
        XCTAssertEqual(s.handle(.tick, at: at(483)), [.finish(at: at(300), .disconnected)])
    }

    func testStopButtonEndsAtOnce() {
        var s = recording(source: .manual)
        XCTAssertEqual(s.handle(.end(.manual), at: at(100)), [.finish(at: at(100), .stopped)])
        XCTAssertEqual(s.phase, .idle)
    }

    func testStopButtonAfterUnpluggingEndsAtTheMomentOfUnplugging() {
        var s = recording()
        _ = s.handle(.end(.shortcut), at: at(300))
        XCTAssertEqual(s.handle(.end(.manual), at: at(330)), [.finish(at: at(300), .disconnected)])
    }

    func testMissingEndSignalEndsAfterTenMinutesAndTrimsTheTail() {
        var s = recording()
        s.add(fix(1000, speed: 8)); s.add(fix(1001, speed: 6))
        for i in 1002...1500 { s.add(fix(Double(i), speed: 0)) }
        XCTAssertEqual(s.handle(.tick, at: at(1001 + 599)), [])
        XCTAssertEqual(s.handle(.tick, at: at(1001 + 601)), [.finish(at: at(1001), .stationary)])
    }

    func testMissingEndSignalWithoutGPSAlsoEnds() {
        // Parked in a basement: no fixes at all after the last one at the entrance.
        var s = recording()
        s.add(fix(600, speed: 5)); s.add(fix(601, speed: 5))
        XCTAssertEqual(s.handle(.tick, at: at(601 + 601)), [.finish(at: at(601), .stationary)])
    }

    func testTrafficJamDoesNotEndTheTrip() {
        // Ten minutes of standing with a short crawl now and then.
        var s = recording()
        for minute in 0..<40 {
            let start = Double(minute) * 60
            s.add(fix(start, speed: 2.5)); s.add(fix(start + 1, speed: 2.5)); s.add(fix(start + 2, speed: 0))
            XCTAssertEqual(s.handle(.tick, at: at(start + 30)), [])
        }
        XCTAssertEqual(s.phase, .recording)
    }

    func testWalkingAwayIsNotDriving() {
        var s = recording()
        s.add(fix(100, speed: 10)); s.add(fix(101, speed: 10))
        for i in 102...702 { s.add(fix(Double(i), speed: 1.5)) }
        XCTAssertEqual(s.handle(.tick, at: at(702)), [.finish(at: at(101), .stationary)])
    }

    func testOneWildFixDoesNotKeepAParkedCarDriving() {
        var s = recording()
        s.add(fix(100, speed: 10)); s.add(fix(101, speed: 10))
        s.add(fix(400, speed: 0)); s.add(fix(401, speed: 20)); s.add(fix(402, speed: 0))
        s.add(fix(500, speed: 9, accuracy: 200)); s.add(fix(501, speed: 9, accuracy: 200))     // poor
        s.add(fix(510, speed: 9, speedAccuracy: -1)); s.add(fix(511, speed: 9, speedAccuracy: -1)) // invalid speed
        XCTAssertEqual(s.handle(.tick, at: at(702)), [.finish(at: at(101), .stationary)])
    }

    func testRecoveryShortlyAfterAKillContinuesTheTrip() {
        let driven = drive(seconds: 300, speed: 12)
        var s = TripState(restoring: at(0), endingSince: nil, locations: driven)
        XCTAssertEqual(s.phase, .recording)
        XCTAssertEqual(s.handle(.tick, at: at(420)), [])
    }

    func testRecoveryLongAfterAKillEndsWhereTheCarLastMoved() {
        let driven = drive(seconds: 300, speed: 12)
        var s = TripState(restoring: at(0), endingSince: nil, locations: driven)
        XCTAssertEqual(s.handle(.tick, at: at(9000)), [.finish(at: at(300), .stationary)])
        XCTAssertEqual(s.phase, .idle)
    }

    func testRecoveryRemembersTheUnplugging() {
        let driven = drive(seconds: 300, speed: 12)
        var s = TripState(restoring: at(0), endingSince: at(290), locations: driven)
        XCTAssertEqual(s.handle(.tick, at: at(9000)), [.finish(at: at(290), .disconnected)])
    }

    func testAStartSignalThatLaunchesTheAppAfterAKillSeparatesTheTrips() {
        let driven = drive(seconds: 300, speed: 12)
        var s = TripState(restoring: at(0), endingSince: nil, locations: driven)
        XCTAssertEqual(s.handle(.start(.shortcut), at: at(9000)), [.finish(at: at(300), .stationary), .begin(.shortcut, at: at(9000))])
    }
}

import XCTest
@testable import TripCore

final class TripStoreTests: XCTestCase {
    private var root: URL!
    private var store: TripStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = TripStore(folder: root)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    /// What the app does during a drive: a write every five seconds.
    private func record(_ info: TripInfo, _ fixes: [LocationSample], motion: [MotionSample] = []) throws {
        for i in stride(from: 0, to: fixes.count, by: 5) { try store.append(Array(fixes[i..<min(i + 5, fixes.count)]), [], to: info.id) }
        if !motion.isEmpty { try store.append([], motion, to: info.id) }
    }

    func testATripIsKeptWithItsSummary() throws {
        let info = try store.begin(.shortcut, at: at(0))
        try record(info, drive(seconds: 300, speed: 15), motion: motions(0, 300))
        guard case .kept(let trip) = try store.finish(info, at: at(300), .disconnected) else { return XCTFail("not kept") }
        XCTAssertEqual(trip.end, at(300))
        XCTAssertEqual(trip.reason, .disconnected)
        XCTAssertEqual(trip.source, .shortcut)
        XCTAssertEqual(trip.summary?.distance ?? 0, 4500, accuracy: 20)
        XCTAssertEqual(trip.summary?.gaps, [])
        XCTAssertEqual(store.all(), [trip])
        XCTAssertEqual(try store.fixes(trip).count, 301)
        XCTAssertEqual(try store.motion(trip).count, 7500)
    }

    func testWhatHappenedAfterTheEndIsNotPartOfTheTrip() throws {
        let info = try store.begin(.shortcut, at: at(0))
        try record(info, drive(seconds: 480, speed: 15), motion: motions(0, 480))
        guard case .kept(let trip) = try store.finish(info, at: at(300), .disconnected) else { return XCTFail("not kept") }
        XCTAssertEqual(trip.summary?.distance ?? 0, 4500, accuracy: 20)
        XCTAssertEqual(try store.fixes(trip).last?.time, at(300))
        XCTAssertLessThanOrEqual(try XCTUnwrap(store.motion(trip).last).time, at(300))
    }

    func testAnOldPositionFromBeforeTheStartIsLeftOut() throws {
        let info = try store.begin(.manual, at: at(0))
        try record(info, [fix(-3000, speed: 0, GeoPoint(13.2, 77.7))] + drive(seconds: 300, speed: 15))
        guard case .kept(let trip) = try store.finish(info, at: at(300), .stopped) else { return XCTFail("not kept") }
        XCTAssertEqual(trip.summary?.distance ?? 0, 4500, accuracy: 20)
    }

    func testShortTripsAreRemoved() throws {
        for (seconds, speed) in [(100, 15.0), (300, 1.6)] {          // under 2 minutes; under 500 m
            let info = try store.begin(.shortcut, at: at(0))
            try record(info, drive(seconds: seconds, speed: speed))
            guard case .tooShort = try store.finish(info, at: at(Double(seconds)), .disconnected) else { return XCTFail("kept") }
        }
        XCTAssertEqual(store.all(), [])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }

    func testALongDriveWithUnusablePositionsIsNotThrownAway() throws {
        // Every fix has a good position but an invalid speed, so none is used and the distance is 0. The car clearly went somewhere.
        let info = try store.begin(.shortcut, at: at(0))
        try record(info, drive(seconds: 300, speed: 15).map { var f = $0; f.speedAccuracy = -1; return f })
        guard case .kept(let trip) = try store.finish(info, at: at(300), .disconnected) else { return XCTFail("thrown away") }
        XCTAssertEqual(trip.summary?.rejected, 301)
        XCTAssertEqual(try store.fixes(trip).count, 301)
    }

    func testAParkedPhoneWithWildPositionsIsStillTooShort() throws {
        // Indoors: positions jump by a kilometre, and say themselves that they are that uncertain.
        let info = try store.begin(.shortcut, at: at(0))
        try record(info, (0...300).map { fix(Double($0), speed: -1, GeoPoint(12.9763 + ($0 % 20 == 0 ? 0.009 : 0), 77.5929), accuracy: 1200) })
        guard case .tooShort = try store.finish(info, at: at(300), .disconnected) else { return XCTFail("kept") }
    }

    func testATripThatCannotBeReadIsNotThrownAway() throws {
        let info = try store.begin(.shortcut, at: at(0))
        // Stands in for a file that iOS will not open, for example before the first unlock after a restart.
        try FileManager.default.createDirectory(at: root.appendingPathComponent(info.id.uuidString).appendingPathComponent("location.log"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.finish(info, at: at(300), .disconnected))
        XCTAssertEqual(store.all().map(\.id), [info.id])
    }

    func testAKilledAppFindsItsTripAgain() throws {
        var info = try store.begin(.shortcut, at: at(0))
        try record(info, drive(seconds: 300, speed: 15))
        info.endingSince = at(295)
        try store.save(info)

        let relaunched = TripStore(folder: root)
        let open = try XCTUnwrap(relaunched.all().first { $0.end == nil })
        XCTAssertEqual(open, info)
        var state = TripState(restoring: open.start, endingSince: open.endingSince, locations: try relaunched.fixes(open))
        guard case .finish(let end, let reason)? = state.handle(.tick, at: at(5000)).first else { return XCTFail("not finished") }
        guard case .kept(let trip) = try relaunched.finish(open, at: end, reason) else { return XCTFail("not kept") }
        XCTAssertEqual(trip.end, at(295))
        XCTAssertEqual(trip.summary?.distance ?? 0, 4425, accuracy: 30)
    }

    func testRecordingGoesOnInTheSameTripAfterAKill() throws {
        let info = try store.begin(.shortcut, at: at(0))
        try record(info, drive(seconds: 200, speed: 15), motion: motions(0, 200))
        // The last write before the kill was cut short.
        let file = root.appendingPathComponent(info.id.uuidString).appendingPathComponent("location.log")
        try (Data(contentsOf: file) + SampleLog.encode(drive(from: 201, seconds: 4, speed: 15, metresAlready: 3015)).dropLast(20)).write(to: file)

        let relaunched = TripStore(folder: root), open = try XCTUnwrap(relaunched.all().first)
        try relaunched.append(drive(from: 260, seconds: 200, speed: 15, metresAlready: 3900), motions(260, 460), to: open.id)
        guard case .kept(let trip) = try relaunched.finish(open, at: at(460), .disconnected) else { return XCTFail("not kept") }
        XCTAssertEqual(trip.summary?.gaps, [Gap(start: at(200), end: at(260), cause: .notRunning)])
        XCTAssertEqual(trip.summary?.distance ?? 0, 6900, accuracy: 30)
    }

    func testNewestTripComesFirstAndADamagedOneDoesNotHideTheOthers() throws {
        var ids: [UUID] = []
        for start in [0.0, 10_000, 5_000] {
            let info = try store.begin(.manual, at: at(start))
            try record(info, drive(from: start, seconds: 300, speed: 15))
            _ = try store.finish(info, at: at(start + 300), .stopped)
            ids.append(info.id)
        }
        try Data("{".utf8).write(to: root.appendingPathComponent(ids[2].uuidString).appendingPathComponent("trip.json"))
        XCTAssertEqual(store.all().map(\.id), [ids[1], ids[0]])
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(ids[2].uuidString).path), "a damaged trip stays on the phone")
    }

    func testDeletingLeavesNothingBehind() throws {
        let info = try store.begin(.manual, at: at(0))
        try record(info, drive(seconds: 300, speed: 15), motion: motions(0, 300))
        try store.delete(info.id)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }
}

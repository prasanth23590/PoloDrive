import XCTest
@testable import TripCore

final class CarTests: XCTestCase {
    func testThePoloIsTheStandardCar() {
        XCTAssertEqual(Car.standard.id, "vw-polo-10tsi-mt")
        XCTAssertEqual(Car.standard.name, "Volkswagen Polo Highline Plus")
        XCTAssertEqual(Car.standard.tank, 45)
        XCTAssertEqual(Car.standard.rated, 18.24)
        XCTAssertEqual(Car.with(id: nil), .standard)
        XCTAssertEqual(Car.with(id: "a car of a later version"), .standard)
    }

    func testEveryCarOnSaleWithThe10And15Engines() {
        // Saved in settings and in every trip, so an id must never change or disappear.
        XCTAssertEqual(Set(Car.all.map(\.id)), ["vw-polo-10tsi-mt",
            "vw-taigun-10tsi-mt", "vw-taigun-10tsi-at", "vw-taigun-15tsi-dsg", "vw-virtus-10tsi-mt", "vw-virtus-10tsi-at", "vw-virtus-15tsi-dsg",
            "skoda-kushaq-10tsi-mt", "skoda-kushaq-10tsi-at", "skoda-kushaq-15tsi-dsg", "skoda-slavia-10tsi-mt", "skoda-slavia-10tsi-at", "skoda-slavia-15tsi-dsg",
            "skoda-kylaq-10tsi-mt", "skoda-kylaq-10tsi-at"])
        XCTAssertEqual(Car.all.count, 15)
        for car in Car.all {
            XCTAssertEqual(Car.with(id: car.id), car)
            XCTAssertTrue((40...60).contains(car.tank), car.id)
            if let rated = car.rated { XCTAssertTrue((15...22).contains(rated), car.id) }
        }
    }

    func testAMissingRatedFigureIsNotMadeUp() {
        let car = Car.with(id: "vw-virtus-10tsi-mt")
        XCTAssertEqual(car.model, "Virtus")
        XCTAssertNil(car.rated)
    }

    func testATripRemembersItsCar() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), store = TripStore(folder: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let info = try store.begin(.manual, at: at(0), car: "skoda-kushaq-15tsi-dsg")
        XCTAssertEqual(store.trip(info.id)?.car, "skoda-kushaq-15tsi-dsg")
    }

    func testATripFromBeforeThereWasAChoiceStillOpens() throws {
        let old = #"{"id":"C292CF5F-BD51-46B3-ABD9-F6EB8ECC27D6","start":0,"source":"shortcut"}"#
        XCTAssertNil(try JSONDecoder().decode(TripInfo.self, from: Data(old.utf8)).car)
    }
}

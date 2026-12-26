import Foundation

/// The cars to choose from: my Polo, and the Volkswagens and Skodas on sale in India in December 2026 with the 1.0 and 1.5 TSI engines.
/// Recording works the same in all of them. The figures are for the fuel log.
public struct Car: Equatable, Identifiable, Sendable {
    /// Saved in the settings and in every trip. Never change one.
    public var id: String
    public var brand: String, model: String, engine: String, gearbox: String
    /// Litres.
    public var tank: Double
    /// km/l by the ARAI test, which is always better than real driving. None where Volkswagen has not published it yet.
    public var rated: Double?

    public var name: String { "\(brand) \(model)" }
    public var details: String { "\(engine), \(gearbox)" }

    public static let standard = all[0]
    /// A car that this version does not know counts as the Polo.
    public static func with(id: String?) -> Car { all.first { $0.id == id } ?? standard }

    // Polo: Volkswagen India's brochure of January 2021. All others: autocarindia.com, read on 26 December 2026.
    public static let all: [Car] = [
        Car(id: "vw-polo-10tsi-mt", brand: "Volkswagen", model: "Polo Highline Plus", engine: "1.0 TSI", gearbox: "6-speed manual", tank: 45, rated: 18.24),
        Car(id: "vw-taigun-10tsi-mt", brand: "Volkswagen", model: "Taigun", engine: "1.0 TSI", gearbox: "6-speed manual", tank: 50, rated: 19.98),
        Car(id: "vw-taigun-10tsi-at", brand: "Volkswagen", model: "Taigun", engine: "1.0 TSI", gearbox: "8-speed automatic", tank: 50, rated: 19.54),
        Car(id: "vw-taigun-15tsi-dsg", brand: "Volkswagen", model: "Taigun", engine: "1.5 TSI", gearbox: "7-speed DSG", tank: 50, rated: 18.85),
        Car(id: "vw-virtus-10tsi-mt", brand: "Volkswagen", model: "Virtus", engine: "1.0 TSI", gearbox: "6-speed manual", tank: 45, rated: nil),
        Car(id: "vw-virtus-10tsi-at", brand: "Volkswagen", model: "Virtus", engine: "1.0 TSI", gearbox: "8-speed automatic", tank: 45, rated: 19.93),
        Car(id: "vw-virtus-15tsi-dsg", brand: "Volkswagen", model: "Virtus", engine: "1.5 TSI", gearbox: "7-speed DSG", tank: 45, rated: 19.06),
        Car(id: "skoda-kushaq-10tsi-mt", brand: "Skoda", model: "Kushaq", engine: "1.0 TSI", gearbox: "6-speed manual", tank: 50, rated: 19.66),
        Car(id: "skoda-kushaq-10tsi-at", brand: "Skoda", model: "Kushaq", engine: "1.0 TSI", gearbox: "8-speed automatic", tank: 50, rated: 19.09),
        Car(id: "skoda-kushaq-15tsi-dsg", brand: "Skoda", model: "Kushaq", engine: "1.5 TSI", gearbox: "7-speed DSG", tank: 50, rated: 18.72),
        Car(id: "skoda-slavia-10tsi-mt", brand: "Skoda", model: "Slavia", engine: "1.0 TSI", gearbox: "6-speed manual", tank: 45, rated: 19.76),
        Car(id: "skoda-slavia-10tsi-at", brand: "Skoda", model: "Slavia", engine: "1.0 TSI", gearbox: "8-speed automatic", tank: 45, rated: 19.5),
        Car(id: "skoda-slavia-15tsi-dsg", brand: "Skoda", model: "Slavia", engine: "1.5 TSI", gearbox: "7-speed DSG", tank: 45, rated: 18.79),
        Car(id: "skoda-kylaq-10tsi-mt", brand: "Skoda", model: "Kylaq", engine: "1.0 TSI", gearbox: "6-speed manual", tank: 45, rated: 19.68),
        Car(id: "skoda-kylaq-10tsi-at", brand: "Skoda", model: "Kylaq", engine: "1.0 TSI", gearbox: "6-speed automatic", tank: 45, rated: 19.05),
    ]
}

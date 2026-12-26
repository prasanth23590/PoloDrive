import SwiftUI
import TripCore

enum CarChoice {
    static let key = "car.chosen"
    static var id: String { UserDefaults.standard.string(forKey: key) ?? Car.standard.id }
}

extension Car {
    /// Only my own car has been drawn (tools/car). The others show a symbol.
    var hasPicture: Bool { id == Car.standard.id }
}

/// The car on its backdrop. The picture is transparent and has a light and a dark version, each with light to match.
struct CarPicture: View {
    let car: Car
    var body: some View {
        LinearGradient(colors: [Color(light: 0xF6F6F3, dark: 0x343A46), Color(light: 0xE4E8F0, dark: 0x20242D)], startPoint: .top, endPoint: .bottom)
            .aspectRatio(1.5, contentMode: .fit)
            .overlay {
                if car.hasPicture { Image("Car/hero").resizable().scaledToFit().padding(.horizontal, 6).padding(.top, 26) } else {
                    Image(systemName: "car.side.fill").resizable().scaledToFit().foregroundStyle(Color.brand).padding(.horizontal, 64)
                }
            }
            .accessibilityElement().accessibilityLabel("Picture of your \(car.model)").accessibilityAddTraits(.isImage)
    }
}

/// The car from the side, for the head of a list.
struct CarSide: View {
    let car: Car
    var body: some View {
        if car.hasPicture { Image("Car/side").resizable().scaledToFit().frame(maxWidth: 300).frame(maxWidth: .infinity).accessibilityHidden(true) }
    }
}

struct CarView: View {
    @AppStorage(CarChoice.key) private var chosen = Car.standard.id
    private var names: [String] { Car.all.map(\.name).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    var body: some View {
        List {
            ForEach(names, id: \.self) { name in
                Section(name) {
                    ForEach(Car.all.filter { $0.name == name }) { car in
                        Button { chosen = car.id } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(car.details).foregroundStyle(Color.ink)
                                    Text(figures(car)).font(.app(.footnote)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if car.id == chosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor).accessibilityHidden(true) }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(car.id == chosen ? .isSelected : [])
                    }
                }
            }
            Section {} footer: { Text("Rated mileage comes from the ARAI test in a laboratory. Real driving uses more. Each trip remembers the car that was chosen when it began.") }
        }
        .font(.app(.body))
        .themedList()
        .navigationTitle("Your Car").navigationBarTitleDisplayMode(.inline)
    }

    private func figures(_ car: Car) -> String {
        "\(Int(car.tank)) litre tank, " + (car.rated.map { "rated \($0.formatted(.number.precision(.fractionLength(0...2)))) km/l" } ?? "rated mileage not published yet")
    }
}

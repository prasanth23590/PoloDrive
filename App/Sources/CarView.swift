import SwiftUI
import TripCore

enum CarChoice {
    static let key = "car.chosen"
    static var id: String { UserDefaults.standard.string(forKey: key) ?? Car.standard.id }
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

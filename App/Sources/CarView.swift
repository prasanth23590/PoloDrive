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

/// The car on its backdrop. Mine can be turned with a finger; the others show a symbol.
struct CarPicture: View {
    let car: Car
    @AppStorage("car.turned") private var turned = false

    var body: some View {
        LinearGradient(colors: [Color(light: 0xF6F6F3, dark: 0x343A46), Color(light: 0xE4E8F0, dark: 0x20242D)], startPoint: .top, endPoint: .bottom)
            .aspectRatio(1.4, contentMode: .fit)
            .overlay {
                if car.hasPicture { TurnableCar(name: car.model, turned: $turned).padding(.top, 22) } else {
                    Image(systemName: "car.side.fill").resizable().scaledToFit().foregroundStyle(Color.brand).padding(.horizontal, 64).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if car.hasPicture, !turned {
                    Label("Drag to turn", systemImage: "arrow.left.and.right").font(.app(.caption, .semibold)).foregroundStyle(.secondary).padding(14).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .animation(.default, value: turned)
    }
}

/// A turntable: 48 Blender pictures of a full turn. A sideways drag leafs through them, and the car runs on a little when the finger lets go.
private struct TurnableCar: View {
    private enum Drag { case none, turning(from: Double), scrolling }
    let name: String
    @Binding var turned: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = 0.0
    @State private var drag = Drag.none
    /// Degrees for each point the finger moves: a swipe across the card is about half a turn.
    private let speed = 0.55

    var body: some View {
        CarFrame(angle: angle, dark: scheme == .dark)
            .contentShape(.rect)
            // Beside the scrolling of the page, not instead of it: the first movement decides which of the two it is.
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { move in
                if case .none = drag { drag = abs(move.translation.width) > abs(move.translation.height) ? .turning(from: angle) : .scrolling }
                if case .turning(let from) = drag { angle = from - move.translation.width * speed }
            }.onEnded { move in
                if case .turning(let from) = drag {
                    turned = true
                    if !reduceMotion { withAnimation(.easeOut(duration: 0.9)) { angle = from - move.predictedEndTranslation.width * speed } }
                }
                drag = .none
            })
            .accessibilityElement()
            .accessibilityLabel("Picture of your \(name)")
            .accessibilityHint("Swipe up or down to turn the car")
            .accessibilityAdjustableAction { angle += $0 == .increment ? 45 : -45 }
    }
}

/// Animatable, so that every angle between two values gets its own picture.
private struct CarFrame: View, Animatable {
    var angle: Double
    let dark: Bool
    var animatableData: Double { get { angle } set { angle = newValue } }

    var body: some View {
        if let image = CarFrames.image(at: angle, dark: dark) { Image(uiImage: image).resizable().scaledToFit() }
    }
}

@MainActor
private enum CarFrames {
    static let table = Turntable(frames: 48)
    /// Unpacked pictures take about 2 MB each, so only the latest ones stay.
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 24
        return c
    }()

    static func image(at angle: Double, dark: Bool) -> UIImage? {
        let name = String(format: "%@-%02d", dark ? "dark" : "light", table.frame(at: angle))
        if let ready = cache.object(forKey: name as NSString) { return ready }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "Turn"), let file = UIImage(contentsOfFile: url.path(percentEncoded: false)) else { return nil }
        let image = file.preparingForDisplay() ?? file
        cache.setObject(image, forKey: name as NSString)
        return image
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

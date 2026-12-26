import MapKit
import SwiftUI
import TripCore

// The look of the bike app (EasyTurn): quiet surfaces, one colour, Figtree, and the vehicle as the loudest thing on the screen. The colour is a
// deep blue after the car, so that the two apps are easy to tell apart.

extension Color {
    init(light: UInt32, dark: UInt32, alpha: (light: Double, dark: Double) = (1, 1)) {
        self.init(uiColor: UIColor { traits in
            let night = traits.userInterfaceStyle == .dark, hex = night ? dark : light
            return UIColor(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: night ? alpha.dark : alpha.light)
        })
    }
    /// Screens with cards and pictures.
    static let canvas = Color(light: 0xFFFFFF, dark: 0x111318)
    /// Behind lists, so that their white rows show.
    static let backdrop = Color(light: 0xF3F4F7, dark: 0x111318)
    static let surface = Color(light: 0xFFFFFF, dark: 0x1B1E25)
    static let hairline = Color(light: 0xE5E8ED, dark: 0x2B3038)
    static let ink = Color(light: 0x1B2130, dark: 0xF2F4F8)
    /// The main action and what it is written in. The same blue as `accentColor`, light on dark at night.
    static let fill = Color(light: 0x1D4AA0, dark: 0x8DB4FF)
    static let onFill = Color(light: 0xFFFFFF, dark: 0x0A1A38)
    static let tint = Color(light: 0xE6ECF8, dark: 0x1B2944)
    /// Under white symbols that iOS draws, such as map markers, in both appearances.
    static let brand = Color(light: 0x1D4AA0, dark: 0x2A5CBD)
    static let caution = Color(light: 0x9A5B00, dark: 0xF2B35E)
    static let cautionTint = Color(light: 0xFCF1DD, dark: 0x3A2C14)
    static let good = Color(light: 0x1F9461, dark: 0x4CCB8E)
}

extension Color {
    /// One hue from slow to fast, for the bands of `Route.bands`. On the dark map the fast end is the bright one. Lightness steps and contrast
    /// were checked with a palette validator, also for colour-blind eyes.
    static func speed(_ band: Int, _ scheme: ColorScheme) -> Color {
        let hex: [UInt32] = scheme == .dark ? [0x3D66B8, 0x5C88E0, 0x86ACF5, 0xB4CEFF, 0xE8F0FF] : [0x86ACEF, 0x5585DC, 0x2F60C0, 0x1D4295, 0x0F2558]
        let c = hex[min(max(band, 0), hex.count - 1)]
        return Color(light: c, dark: c)     // fixed, because MapKit does not follow dark mode
    }
}

extension CLLocationCoordinate2D {
    init(_ p: GeoPoint) { self.init(latitude: p.latitude, longitude: p.longitude) }
}

extension Font {
    /// Figtree in the sizes of the system's text styles, so it grows with the text size the driver chose.
    static func app(_ style: TextStyle, _ weight: Weight? = nil) -> Font {
        let size: CGFloat = switch style {
        case .largeTitle: 32
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
        return app(size: size, weight ?? (style == .headline ? .semibold : .regular), relativeTo: style)
    }

    static func app(size: CGFloat, _ weight: Weight, relativeTo style: TextStyle) -> Font {
        .custom(weight == .regular ? "Figtree-Regular" : weight == .bold ? "Figtree-Bold" : "Figtree-SemiBold", size: size, relativeTo: style)
    }
}

/// Light, dark, or whatever the iPhone does.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "look.appearance"
    var id: String { rawValue }
    var title: String { switch self { case .system: "Same as iPhone"; case .light: "Light"; case .dark: "Dark" } }

    /// Set on the window, so that sheets and alerts follow at once.
    @MainActor func apply() {
        let style: UIUserInterfaceStyle = switch self { case .system: .unspecified; case .light: .light; case .dark: .dark }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach { $0.overrideUserInterfaceStyle = style } }
    }

    /// The parts UIKit draws: titles and tab names.
    @MainActor static func styleBars() {
        func font(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold), maximumPointSize: size * 1.4)
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: font("Figtree-Bold", 32, .largeTitle)]
        UINavigationBar.appearance().titleTextAttributes = [.font: font("Figtree-SemiBold", 17, .headline)]
        UITabBarItem.appearance().setTitleTextAttributes([.font: UIFont(name: "Figtree-SemiBold", size: 11) ?? .systemFont(ofSize: 11)], for: .normal)
    }
}

private struct MainButton: ButtonStyle {
    let filled: Bool
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, filled: filled) }

    private struct Face: View {
        let configuration: Configuration, filled: Bool
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(.app(.headline, .bold))
                .foregroundStyle(filled ? Color.onFill : Color.ink)
                .padding(.horizontal, 20).padding(.vertical, 8).frame(minHeight: 56)
                .background { if filled { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.fill) } }
                .overlay { if !filled { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.ink, lineWidth: 1.5) } }
                .contentShape(.rect(cornerRadius: 16, style: .continuous))
                .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
        }
    }
}

extension View {
    /// The one main action on a screen.
    func primaryAction() -> some View { buttonStyle(MainButton(filled: true)) }
    func secondaryAction() -> some View { buttonStyle(MainButton(filled: false)) }

    /// A raised surface: a soft shadow by day, a hairline at night, where a shadow cannot be seen.
    func raised(_ shape: some InsettableShape) -> some View {
        background(Color.surface, in: shape)
            .overlay { shape.strokeBorder(Color(light: 0x141C2E, dark: 0x2B3038, alpha: (0.05, 1)), lineWidth: 1) }
            .shadow(color: Color(light: 0x141C2E, dark: 0, alpha: (0.10, 0)), radius: 12, y: 5)
    }

    func card() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).raised(.rect(cornerRadius: 22, style: .continuous))
    }

    /// Lists keep the system's behaviour on the app's own background.
    func themedList() -> some View { scrollContentBackground(.hidden).background(Color.backdrop) }
}

/// A symbol on a soft square, at the start of a row.
struct IconTile: View {
    let symbol: String
    var caution = false

    var body: some View {
        Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
            .foregroundStyle(caution ? Color.caution : Color.accentColor)
            .frame(width: 46, height: 46)
            .background(caution ? Color.cautionTint : Color.tint, in: .rect(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A small floating label with a coloured dot.
struct StatusChip: View {
    let text: String, dot: Color

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(dot).frame(width: 8, height: 8)
            Text(text).font(.app(.footnote, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 13).frame(minHeight: 34)
        .raised(.capsule)
        .accessibilityElement(children: .combine)
    }
}

/// A number with what it is underneath.
struct Figure: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.app(.title3, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.app(.footnote)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small Apple map of a place, or of a trip when there is more than one point. A symbol stands in until it is drawn, and offline.
struct MapThumb: View {
    let id: String
    let points: () async -> [GeoPoint]
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?
    static let size: CGFloat = 64

    var body: some View {
        ZStack {
            Color.tint
            if let image { Image(uiImage: image).resizable() } else { Image(systemName: "map").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.accentColor) }
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .accessibilityHidden(true)
        .task(id: "\(id) \(scheme)") {
            let key = "\(id) \(scheme)" as NSString
            if let ready = Self.cache.object(forKey: key) { image = ready; return }
            guard let drawn = await Self.draw(await points(), dark: scheme == .dark), !Task.isCancelled else { return }
            Self.cache.setObject(drawn, forKey: key)
            image = drawn
        }
    }

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 200
        return c
    }()

    @MainActor private static func draw(_ all: [GeoPoint], dark: Bool) async -> UIImage? {
        guard let first = all.first else { return nil }
        let step = max(1, all.count / 80), points = stride(from: 0, to: all.count, by: step).map { all[$0] } + (all.last.map { [$0] } ?? [])
        let options = MKMapSnapshotter.Options()
        let lats = points.map(\.latitude), lons = points.map(\.longitude)
        // Drawn at twice the size it is shown in, so that street names stay out of the way.
        options.size = CGSize(width: size * 2, height: size * 2)
        options.region = all.count == 1
            ? MKCoordinateRegion(center: .init(first), latitudinalMeters: 1600, longitudinalMeters: 1600)
            : MKCoordinateRegion(center: .init(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2),
                                 span: .init(latitudeDelta: max(0.004, (lats.max()! - lats.min()!) * 1.45), longitudeDelta: max(0.004, (lons.max()! - lons.min()!) * 1.45)))
        let look = MKStandardMapConfiguration(emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = look
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        guard let map = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let line = (UIColor(named: "AccentColor") ?? .systemBlue).resolvedColor(with: options.traitCollection), edge: UIColor = dark ? .black : .white
        let dot: [(CGFloat, UIColor)] = [(15, edge), (10, line)], stroke: [(CGFloat, UIColor)] = [(10, edge), (6, line)]
        return UIGraphicsImageRenderer(size: options.size).image { _ in
            map.image.draw(at: .zero)
            if all.count == 1 {
                let c = map.point(for: .init(first))
                for (r, color) in dot { color.setFill(); UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill() }
            } else {
                let path = UIBezierPath()
                for (i, p) in points.enumerated() {
                    let at = map.point(for: .init(p))
                    if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
                }
                path.lineCapStyle = .round; path.lineJoinStyle = .round
                for (width, color) in stroke { path.lineWidth = width; color.setStroke(); path.stroke() }
            }
        }
    }
}

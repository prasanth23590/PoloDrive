import CoreLocation
import CoreMotion
import SwiftData
import SwiftUI
import TripCore

struct HomeView: View {
    @Environment(TripRecorder.self) private var recorder
    @Environment(\.openURL) private var openURL
    @Query(sort: \Trip.start, order: .reverse) private var trips: [Trip]
    @AppStorage(CarChoice.key) private var chosen = Car.standard.id

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    car
                    if let problem = recorder.problem { problemCard(problem) }
                    if recorder.current != nil { current } else {
                        SetupCard()
                        Button { recorder.start(.manual) } label: { Label("Start a Trip", systemImage: "record.circle").frame(maxWidth: .infinity) }
                            .secondaryAction()
                            .disabled(![.authorizedAlways, .authorizedWhenInUse].contains(recorder.access))
                        if recorder.access == .authorizedAlways {
                            Text("Trips start by themselves. This button is only for when one doesn\u{2019}t.").font(.app(.footnote)).foregroundStyle(.secondary)
                        }
                    }
                    if let last = trips.first {
                        section("Last Trip")
                        NavigationLink(value: last.id) { TripRow(trip: last) }.buttonStyle(.plain)
                        section("This Week")
                        week
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 28)
                .animation(.snappy, value: recorder.current?.id)
            }
            .background(Color.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                if let trip = trips.first(where: { $0.id == id }) { TripDetailView(trip: trip) }
            }
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.app(.title3, .bold)).accessibilityAddTraits(.isHeader).padding(.top, 6)
    }

    private var car: some View {
        VStack(alignment: .leading, spacing: 14) {
            CarPicture(car: Car.with(id: chosen))
                .overlay(alignment: .topLeading) { status.padding(12) }
                .clipShape(.rect(cornerRadius: 26, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(Car.with(id: chosen).model).font(.app(.title2, .bold))
                Text(Car.with(id: chosen).details).font(.app(.subheadline)).foregroundStyle(.secondary)
            }
        }
    }

    private var status: StatusChip {
        if recorder.current != nil { return StatusChip(text: "Recording", dot: .red) }
        switch recorder.access {
        case .authorizedAlways: return StatusChip(text: "Ready", dot: .good)
        case .authorizedWhenInUse: return StatusChip(text: "Ready while the app is open", dot: .caution)
        default: return StatusChip(text: "Location is off", dot: .caution)
        }
    }

    private var current: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let start = recorder.current?.start ?? time.date
            VStack(alignment: .leading, spacing: 14) {
                Label(ending ? "Ends in a moment unless CarPlay returns" : "Recording", systemImage: "record.circle").font(.app(.headline)).foregroundStyle(.red)
                HStack(spacing: 14) {
                    Figure(value: Duration.seconds(max(0, time.date.timeIntervalSince(start))).formatted(.time(pattern: .hourMinuteSecond)), label: "since \(start.formatted(date: .omitted, time: .shortened))")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Figure(value: TripText.distance(recorder.route.distance), label: "distance").frame(maxWidth: .infinity, alignment: .leading)
                }
                Button { recorder.end(.manual) } label: { Text("Stop").frame(maxWidth: .infinity) }.secondaryAction()
            }
            .card()
        }
    }

    private var ending: Bool { if case .ending = recorder.phase { true } else { false } }

    private func problemCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: "exclamationmark.triangle.fill", caution: true)
            VStack(alignment: .leading, spacing: 10) {
                Text(text).font(.app(.subheadline))
                HStack(spacing: 20) {
                    if recorder.access != .authorizedAlways, let url = URL(string: UIApplication.openSettingsURLString) { Button("Open Settings") { openURL(url) } }
                    Button("OK") { recorder.problem = nil }
                }
                .font(.app(.headline))
            }
        }
        .card()
    }

    private var week: some View {
        let from = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let mine = trips.filter { $0.start >= from && !$0.passenger }
        return HStack(spacing: 14) {
            Figure(value: TripText.distance(mine.reduce(0) { $0 + $1.distance }), label: "driven").frame(maxWidth: .infinity, alignment: .leading)
            Figure(value: TripText.duration(mine.reduce(0) { $0 + $1.duration }), label: "on the road").frame(maxWidth: .infinity, alignment: .leading)
            Figure(value: "\(mine.count)", label: mine.count == 1 ? "trip" : "trips").frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }
}

/// What is still missing before trips are recorded by themselves, one step at a time.
struct SetupCard: View {
    @Environment(TripRecorder.self) private var recorder
    @Environment(\.openURL) private var openURL
    @AppStorage(SetupStatus.startSeen) private var startSeen: Double = 0
    @AppStorage("setup.always.asked") private var askedForAlways = false

    var body: some View {
        if let step {
            HStack(alignment: .top, spacing: 14) {
                IconTile(symbol: step.symbol)
                VStack(alignment: .leading, spacing: 4) {
                    Text(step.title).font(.app(.headline))
                    Text(step.text).font(.app(.subheadline)).foregroundStyle(.secondary)
                    step.action.font(.app(.headline)).padding(.top, 6)
                }
            }
            .card()
        }
    }

    private var step: (symbol: String, title: String, text: String, action: AnyView)? {
        switch recorder.access {
        case .notDetermined:
            return ("location.fill", "Allow Location", "GPS is what this app records. Everything stays on this iPhone.", AnyView(Button("Continue") { recorder.askForAccess() }))
        case .authorizedWhenInUse:
            let text = "Trips that start by themselves need location access set to \u{201C}Always\u{201D}, because the app is not open then. It is used only during a trip."
            // iOS shows its question once. After that, only the Settings app can change the answer.
            if askedForAlways { return ("location.fill", "Change Location to \u{201C}Always\u{201D}", text, AnyView(settingsButton)) }
            return ("location.fill", "Allow Location Always", text, AnyView(Button("Continue") { askedForAlways = true; recorder.askForAccess() }))
        case .denied, .restricted:
            return ("location.slash", "Location Is Off", "Without it nothing can be recorded.", AnyView(settingsButton))
        default:
            if !recorder.precise { return ("location.fill", "Turn On Precise Location", "Without it, positions are off by kilometres.", AnyView(settingsButton)) }
            if recorder.motionAllowed == .notDetermined {
                return ("figure.walk.motion", "Allow Motion", "It tells driving from walking and cycling, for drives without CarPlay.", AnyView(Button("Continue") { recorder.askForMotion() }))
            }
            if startSeen == 0 {
                return ("car.fill", "Start With CarPlay", "Two short automations start and end your trips. It takes a few minutes, once.", AnyView(NavigationLink("Show Me How") { AutomationSetupView() }))
            }
            return nil
        }
    }

    private var settingsButton: some View {
        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
    }
}

import MapKit
import SwiftData
import SwiftUI
import TripCore

struct TripRow: View {
    let trip: Trip
    @Environment(TripLibrary.self) private var library

    var body: some View {
        HStack(spacing: 14) {
            MapThumb(id: trip.id.uuidString) { [store = library.store, id = trip.id] in
                await Task.detached { () -> [GeoPoint] in
                    guard let info = store.trip(id), let fixes = try? store.fixes(info) else { return [] }
                    return Route(fixes).fixes.map(\.point)
                }.value
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(trip.title).font(.app(.headline)).foregroundStyle(Color.ink).lineLimit(1)
                Text("\(TripText.distance(trip.distance)) \u{00B7} \(TripText.duration(trip.duration))").font(.app(.subheadline)).foregroundStyle(.secondary).monospacedDigit()
                HStack(spacing: 6) {
                    Text(trip.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    if trip.passenger { Label("Not driving", systemImage: "person.fill") } else if trip.wasDetected { Label("Detected", systemImage: "sparkles") }
                    if trip.lostTime > 0 { Label("Incomplete", systemImage: "exclamationmark.triangle").foregroundStyle(Color.caution) }
                }
                .font(.app(.footnote)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct TripsView: View {
    @Environment(TripLibrary.self) private var library
    @Query(sort: \Trip.start, order: .reverse) private var trips: [Trip]
    @AppStorage(CarChoice.key) private var chosen = Car.standard.id
    @State private var search = ""
    @State private var path: [UUID] = []

    private var found: [Trip] {
        search.isEmpty ? trips : trips.filter {
            "\($0.title) \($0.startPlace ?? "") \($0.endPlace ?? "") \($0.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))".localizedStandardContains(search)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if trips.isEmpty {
                    VStack(spacing: 0) {
                        CarSide(car: Car.with(id: chosen)).padding(.horizontal, 40).padding(.top, 24)
                        ContentUnavailableView("No Trips Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                               description: Text("Trips of at least 500 m and 2 minutes appear here."))
                    }
                } else { list }
            }
            .background(Color.canvas)
            .navigationTitle("Trips")
            .navigationDestination(for: UUID.self) { id in
                if let trip = trips.first(where: { $0.id == id }) { TripDetailView(trip: trip) }
            }
        }
        #if DEBUG
        .task { if Demo.opensTrip, let first = trips.first { path = [first.id] } }
        #endif
    }

    private var list: some View {
        let months = Dictionary(grouping: found) { Calendar.current.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
        return List {
            if search.isEmpty {
                CarSide(car: Car.with(id: chosen)).listRowInsets(.init(top: 0, leading: 20, bottom: 0, trailing: 20)).listRowSeparator(.hidden).listRowBackground(Color.canvas)
            }
            ForEach(months.keys.sorted(by: >), id: \.self) { month in
                let mine = months[month] ?? []
                HStack(alignment: .firstTextBaseline) {
                    Text(month, format: .dateTime.month(.wide).year()).font(.app(.title3, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(TripText.distance(mine.filter { !$0.passenger }.reduce(0) { $0 + $1.distance })).font(.app(.subheadline)).foregroundStyle(.secondary).monospacedDigit()
                }
                .listRowInsets(.init(top: 18, leading: 20, bottom: 4, trailing: 20)).listRowSeparator(.hidden).listRowBackground(Color.canvas)
                ForEach(mine) { trip in
                    NavigationLink(value: trip.id) { TripRow(trip: trip) }
                        .listRowInsets(.init(top: 8, leading: 20, bottom: 8, trailing: 20)).listRowSeparator(.hidden).listRowBackground(Color.canvas)
                }
                .onDelete { offsets in offsets.map { mine[$0] }.forEach(library.delete) }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .searchable(text: $search, prompt: "Place or date")
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
    }
}

struct TripDetailView: View {
    let trip: Trip
    @Environment(TripLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var info: TripInfo?
    @State private var pieces: [Route.Piece] = []
    @State private var loaded = false
    @State private var shared: SharedFile?
    @State private var preparing = false
    @State private var problem: String?
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if pieces.isEmpty {
                    Group {
                        if loaded { Label("There is no route to show.", systemImage: "map").foregroundStyle(.secondary) } else { ProgressView() }
                    }
                    .frame(maxWidth: .infinity, minHeight: 400).background(Color.tint)
                } else { map }
                VStack(alignment: .leading, spacing: 20) {
                    title
                    numbers
                    if let summary = info?.summary {
                        Divider().overlay(Color.hairline)
                        recording(summary)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 26).padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.canvas, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
                .padding(.top, -28)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.canvas)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { if preparing { ProgressView() } else { menu } }
        .sheet(item: $shared) { ShareSheet(file: $0.url) }
        .alert("Couldn\u{2019}t Prepare the File", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
        .alert("Rename Trip", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Save") { library.rename(trip, to: name.trimmingCharacters(in: .whitespaces)) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this trip?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Trip", role: .destructive) { dismiss(); library.delete(trip) }
        }
        .task(id: trip.id) { await load() }
    }

    private func load() async {
        let store = library.store, id = trip.id
        let result = await Task.detached(priority: .userInitiated) { () -> (TripInfo?, [Route.Piece]) in
            let info = store.trip(id)
            return (info, info.flatMap { try? store.fixes($0) }.map { Route($0).pieces } ?? [])
        }.value
        (info, pieces) = result
        loaded = true
    }

    private var menu: some View {
        Menu {
            Section("Share") {
                Button("Route as GPX", systemImage: "map") { share("gpx") { store, title, trip in try Export.gpx(name: title, fixes: store.fixes(trip), gaps: trip.summary?.gaps ?? []) } }
                Button("Positions as CSV", systemImage: "tablecells") { share("csv") { store, _, trip in try Export.csv(store.fixes(trip)) } }
                Button("Motion as CSV", systemImage: "waveform.path") { share("motion.csv") { store, _, trip in try Export.csv(store.motion(trip)) } }
            }
            Button(trip.passenger ? "I Was Driving" : "I Wasn\u{2019}t Driving", systemImage: "person") { library.setPassenger(trip, !trip.passenger) }
            Button("Rename", systemImage: "pencil") { name = trip.name ?? ""; renaming = true }
            Button("Delete Trip", systemImage: "trash", role: .destructive) { confirmDelete = true }
        } label: { Label("More", systemImage: "ellipsis.circle") }
    }

    /// An hour of motion is 90,000 lines, so the file is written away from the main thread.
    private func share(_ ending: String, _ text: @escaping @Sendable (TripStore, String, TripInfo) throws -> String) {
        guard let info else { return }
        let store = library.store, title = trip.title
        let url = URL.temporaryDirectory.appending(path: "Trip \(info.start.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))).\(ending)")
        preparing = true
        Task {
            let result = await Task.detached { Result { try text(store, title, info).write(to: url, atomically: true, encoding: .utf8) } }.value
            preparing = false
            switch result {
            case .success: shared = SharedFile(url: url)
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }

    private var map: some View {
        Map(interactionModes: [.pan, .zoom]) {
            ForEach(pieces.indices, id: \.self) { i in
                let line = MapPolyline(coordinates: pieces[i].points.map { CLLocationCoordinate2D($0) })
                switch pieces[i].kind {
                case .gap: line.stroke(Color.gray, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 8]))
                case .speed(let band): line.stroke(Color.speed(band, scheme), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }
            }
            if let a = pieces.first?.points.first { Marker("Start", systemImage: "flag.fill", coordinate: .init(a)).tint(.green) }
            if let b = pieces.last?.points.last {
                if Car.with(id: info?.car).hasPicture {
                    // The car stands where the trip ended, pointing the way it came in. The map always has north on top.
                    Annotation("End", coordinate: .init(b), anchor: .center) {
                        Image("Car/top").resizable().scaledToFit().frame(height: 46).rotationEffect(.degrees(heading)).accessibilityHidden(true)
                    }
                } else { Marker("End", systemImage: "flag.checkered", coordinate: .init(b)).tint(Color.brand) }
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .safeAreaPadding(.top, 100)     // the trip stays clear of the buttons
        .safeAreaPadding(.bottom, 32)   // the sheet below must not cover Apple's name
        .frame(height: 420)
    }

    private var heading: Double {
        guard let end = pieces.last?.points, let b = end.last, let a = end.last(where: { $0.distance(to: b) > 8 }) ?? end.first else { return 0 }
        return a.direction(to: b)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(trip.title).font(.app(.title, .bold)).accessibilityAddTraits(.isHeader)
            Text("\(trip.start.formatted(.dateTime.weekday(.wide).day().month(.wide))), \((trip.start..<max(trip.start, trip.end)).formatted(date: .omitted, time: .shortened))")
                .font(.app(.subheadline)).foregroundStyle(.secondary)
            if trip.passenger { Text("You weren\u{2019}t driving. This trip doesn\u{2019}t count.").font(.app(.footnote)).foregroundStyle(Color.caution) }
            else if trip.wasDetected { Text("Started by itself without CarPlay. If you weren\u{2019}t driving, say so in the menu above.").font(.app(.footnote)).foregroundStyle(.secondary) }
            if let car = info?.car.map({ Car.with(id: $0) }) { Text("\(car.name), \(car.details)").font(.app(.footnote)).foregroundStyle(.secondary) }
            legend.padding(.top, 6)
        }
    }

    /// Slow to fast, in words as well as colour.
    private var legend: some View {
        let ends = Route.bands.map { Int($0) }
        let names = ["under \(ends[0])"] + zip(ends, ends.dropFirst()).map { "\($0)\u{2013}\($1)" } + ["over \(ends.last ?? 0) km/h"]
        return HStack(spacing: 10) {
            ForEach(names.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Capsule().fill(Color.speed(i, scheme)).frame(width: 12, height: 5)
                    Text(names[i]).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("The line is coloured by speed: \(names.joined(separator: ", "))")
    }

    private var numbers: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 16) {
            Figure(value: TripText.distance(trip.distance), label: "distance")
            Figure(value: TripText.duration(trip.duration), label: "in total")
            Figure(value: TripText.duration(trip.movingTime), label: "moving")
            Figure(value: TripText.speed(trip.duration > 0 ? trip.distance / trip.duration : 0), label: "average")
            Figure(value: TripText.speed(info?.summary?.movingSpeed ?? 0), label: "average moving")
            Figure(value: TripText.speed(trip.topSpeed), label: "top")
        }
    }

    /// Phase 1 is about whether everything was recorded, so the holes are listed one by one, each with its reason.
    private func recording(_ s: TripSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Recording").font(.app(.title3, .bold))
            HStack(spacing: 14) {
                IconTile(symbol: s.gaps.isEmpty ? "checkmark" : trip.lostTime > 0 ? "exclamationmark.triangle" : "antenna.radiowaves.left.and.right.slash", caution: trip.lostTime > 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.gaps.isEmpty ? "No gaps" : s.gaps.count == 1 ? "1 gap" : "\(s.gaps.count) gaps").font(.app(.headline))
                    Text("\(s.fixes) positions used, \(s.rejected) left out as inaccurate").font(.app(.subheadline)).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            ForEach(s.gaps.indices, id: \.self) { i in
                let gap = s.gaps[i]
                HStack {
                    Label(gap.cause.title, systemImage: gap.cause.symbol).foregroundStyle(gap.cause == .notRunning ? Color.caution : Color.ink)
                    Spacer()
                    Text("\(gap.start.formatted(date: .omitted, time: .shortened)), \(TripText.short(gap.duration))").foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.app(.subheadline))
            }
            if s.gapDistance > 0 {
                Text("\(TripText.distance(s.gapDistance)) of the distance is a straight line across gaps. No speed is shown for them.").font(.app(.footnote)).foregroundStyle(.secondary)
            }
        }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { [file] _, _, _, _ in try? FileManager.default.removeItem(at: file) }
        return sheet
    }
    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}

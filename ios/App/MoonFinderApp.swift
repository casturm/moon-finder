import SwiftUI

@main
struct MoonFinderApp: App {
    @State private var model: PlannerModel

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--uitest-fixture") {
            let instant = Date(timeIntervalSince1970: 1_774_490_400)
            _model = State(initialValue: PlannerModel(clock: { instant }))
            return
        }
        #endif
        _model = State(initialValue: PlannerModel())
    }

    var body: some Scene {
        WindowGroup { PlannerView(model: model) }
    }
}

struct PlannerView: View {
    @Bindable var model: PlannerModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("moonFinder.minimal") private var minimalTheme = false
    @State private var panel: Panel?
    @State private var showingCompass = false

    private enum Panel: String, Identifiable {
        case time = "Time"
        case observer = "Observer"

        var id: Self { self }
    }

    private var accent: Color {
        minimalTheme ? .white : Color(red: 1, green: 0.84, blue: 0.53)
    }

    var body: some View {
        GeometryReader { geometry in
            let active = scenePhase == .active
            let reading = Astronomy.moon(at: model.session.instant, observer: model.session.coordinates)
            ScrollView {
                VStack(spacing: 14) {
                    header
                    moonImage(reading, diskSize: min(295, max(124, geometry.size.height * 0.34),
                                                     geometry.size.width - 32))
                    timeline
                    moonDetails(reading)
                    Text(sourceLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("observer-source")
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .background { themeBackdrop }
            .environment(\.colorScheme, .dark)
            .tint(accent)
            .sheet(item: $panel) { selected in
                controlPanel(selected)
            }
            .fullScreenCover(isPresented: $showingCompass) { FindMoonView() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { model.pausePlayback() }
            }
            .task(id: active && model.session.mode == .live) {
                guard active && model.session.mode == .live else { return }
                model.refreshNow()
                while await wait(.seconds(1)) { model.refreshNow() }
            }
            .task(id: active && model.session.mode == .playing) {
                guard active && model.session.mode == .playing else { return }
                while await wait(.seconds(1)) { model.playbackTick() }
            }

        }
    }

    private var themeBackdrop: some View {
        ZStack {
            Color.black
            if minimalTheme {
                RadialGradient(colors: [Color(white: 0.16), .black],
                               center: UnitPoint(x: 0.5, y: 0.28), startRadius: 0, endRadius: 340)
            } else {
                GeometryReader { sky in
                    Image("Landscape")
                        .resizable()
                        .scaledToFill()
                        .frame(width: sky.size.width, height: sky.size.height)
                        .clipped()
                }
                LinearGradient(colors: [.black.opacity(0.1), .clear, .black.opacity(0.52)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func wait(_ duration: Duration) async -> Bool {
        do {
            try await Task.sleep(for: duration)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack { appTitle; Spacer(minLength: 8); headerButtons }
            VStack(alignment: .leading, spacing: 6) { appTitle; headerButtons }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var appTitle: some View {
        Text("Moon Finder").font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private var headerButtons: some View {
        HStack(spacing: 8) {
            Button {
                panel = .observer
            } label: {
                Label("Observer map", systemImage: "map")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
            Button {
                showingCompass = true
            } label: {
                Label("Find the Moon", systemImage: "location.north.circle")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
            Menu {
                Picker("Theme", selection: $minimalTheme) {
                    Text("Landscape").tag(false)
                    Text("Minimal").tag(true)
                }
            } label: {
                Label("Theme", systemImage: "circle.lefthalf.filled")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .font(.title3)
        .buttonStyle(.borderless)
    }

    private func controlPanel(_ selected: Panel) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch selected {
                    case .time:
                        timeControls
                    case .observer:
                        locationControls(Astronomy.moon(at: model.session.instant,
                                                        observer: model.session.coordinates))
                    }
                }
                .frame(maxWidth: 560)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(selected.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { panel = nil }
                }
            }
        }
        .presentationDetents(selected == .time ? [.medium, .large] : [.large])
        .presentationDragIndicator(.visible)
    }

    private func moonImage(_ reading: MoonReading, diskSize: CGFloat) -> some View {
        MoonDisk(reading: reading)
            .equatable()
            .frame(width: diskSize, height: diskSize)
            .padding(8)
            .frame(maxWidth: .infinity)
            .shadow(color: .black.opacity(0.5), radius: 12)
    }

    private func moonDetails(_ reading: MoonReading) -> some View {
        VStack(spacing: 8) {
            Text(reading.name)
                .font(.title3.weight(.medium))
                .tracking(1.7)
                .textCase(.uppercase)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("phase")
            Text("\(reading.fraction.formatted(.percent.precision(.fractionLength(0)))) illuminated")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ViewThatFits {
                HStack(spacing: 24) { angleReadouts(reading) }
                VStack(spacing: 12) { angleReadouts(reading) }
            }
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(.thinMaterial, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.16)) }
            if reading.belowHorizon {
                Label("Moon below horizon", systemImage: "moon")
                    .font(.caption)
                    .accessibilityIdentifier("horizon-status")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func angleReadouts(_ reading: MoonReading) -> some View {
        Group {
            VStack {
                Text("\(bearing(reading.azimuth))° \(reading.direction)")
                    .font(.title2.monospacedDigit())
                Text("True bearing").font(.subheadline)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("True bearing \(bearing(reading.azimuth)) degrees \(cardinal(reading.direction))")
            VStack {
                Text("\(elevation(reading.altitude))°").font(.title2.monospacedDigit())
                Text("Elevation").font(.subheadline)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Elevation \(elevation(reading.altitude)) degrees")
        }
    }

    private func bearing(_ azimuth: Double) -> String {
        Astronomy.normalize((azimuth * 10).rounded() / 10).formatted(.number.precision(.fractionLength(1)))
    }

    private func elevation(_ altitude: Double) -> String {
        altitude.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1)))
    }

    private func cardinal(_ abbreviation: String) -> String {
        ["N": "north", "NE": "northeast", "E": "east", "SE": "southeast", "S": "south",
         "SW": "southwest", "W": "west", "NW": "northwest"][abbreviation] ?? abbreviation
    }

    private var timestamp: String {
        let calendar = model.session.time.calendar
        var format = Date.FormatStyle(date: .abbreviated, time: .shortened)
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        return model.session.instant.formatted(format)
    }

    private var timeline: some View {
        VStack(spacing: 6) {
            timeScrubber
            ViewThatFits(in: .horizontal) {
                HStack { timelineStatus; Spacer(minLength: 8); quickTimeButtons }
                VStack(alignment: .leading, spacing: 4) { timelineStatus; quickTimeButtons }
            }
            Button {
                panel = .time
            } label: {
                Label("Time controls", systemImage: "chevron.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens date and time controls")
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                if drag.translation.height < -24,
                   abs(drag.translation.height) > abs(drag.translation.width) {
                    panel = .time
                }
            })
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .background(.thinMaterial, in: .rect(cornerRadius: 16))
    }

    private var timelineStatus: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(timestamp)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .accessibilityIdentifier("timestamp")
            Text(model.session.mode.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("time-mode")
        }
    }

    private var quickTimeButtons: some View {
        HStack(spacing: 4) {
            Button {
                model.togglePlayback()
            } label: {
                Label(model.session.mode == .playing ? "Pause" : "Play",
                      systemImage: model.session.mode == .playing ? "pause.fill" : "play.fill")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(model.session.instant == model.session.time.range.upperBound)
            .accessibilityHint("Advance one calendar day each second")
            Button("Now") { model.now() }.frame(minHeight: 44)
        }
        .buttonStyle(.borderless)
    }

    private var timeControls: some View {
        let zone = model.session.time.calendar.timeZone
        return VStack(alignment: .leading, spacing: 12) {
            Text("Device time zone · \(zone.identifier)").font(.footnote).foregroundStyle(.secondary)
            Group {
                DatePicker("Date", selection: Binding(get: { model.session.instant }, set: model.editDay),
                           in: model.session.time.range, displayedComponents: .date)
                    .accessibilityIdentifier("date-picker")
                DatePicker("Local time", selection: Binding(get: { model.session.instant }, set: model.editClock),
                           in: model.session.time.range, displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("clock-picker")
            }
            .environment(\.calendar, model.session.time.calendar)
            .environment(\.timeZone, zone)
            ViewThatFits {
                HStack { timeButtons }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { timeButtons }
            }
            ViewThatFits {
                HStack { minuteButtons }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { minuteButtons }
            }
        }
    }

    private var timeScrubber: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                let interval = 5.0
                let count = Int(size.width / (2 * interval))
                let marks = Path { path in
                    for tick in -count...count {
                        let x = size.width / 2 + Double(tick) * interval
                        let height = tick == 0 ? 17.0 : (tick.isMultiple(of: 6) ? 10.0 : 5.0)
                        path.move(to: CGPoint(x: x, y: (size.height - height) / 2))
                        path.addLine(to: CGPoint(x: x, y: (size.height + height) / 2))
                    }
                }
                context.stroke(marks, with: .color(accent.opacity(0.85)), lineWidth: 1)
            }
            .frame(height: 18)
            Text("Drag to preview time")
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 48)
        .overlay {
            TimelinePan(onChange: model.scrub, onEnd: model.endScrub)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("time-scrubber")
        .accessibilityLabel("Preview time")
        .accessibilityHint("Adjust by 15 minutes")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.adjustMinutes(15)
            case .decrement: model.adjustMinutes(-15)
            @unknown default: break
            }
        }
    }

    private var timeButtons: some View {
        Group {
            Button("Previous day") { model.step(-1) }
                .disabled(model.session.instant == model.session.time.range.lowerBound)
            Button("Next day") { model.step(1) }
                .disabled(model.session.instant == model.session.time.range.upperBound)
        }
        .buttonStyle(.bordered)
    }

    private var minuteButtons: some View {
        Group {
            Button("−15 minutes") { model.adjustMinutes(-15) }
                .accessibilityLabel("Earlier by 15 minutes")
            Button("+15 minutes") { model.adjustMinutes(15) }
                .accessibilityLabel("Later by 15 minutes")
        }
        .buttonStyle(.bordered)
    }

    private func locationControls(_ reading: MoonReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(sourceLabel).font(.headline)
            Text("\(model.session.coordinates.latitude.formatted(.number.precision(.fractionLength(6)))), \(model.session.coordinates.longitude.formatted(.number.precision(.fractionLength(6))))")
                .font(.subheadline.monospacedDigit())
            Button("Use my location", systemImage: "location") { model.useGPS() }
                .buttonStyle(.bordered)
            if let status = model.locationStatus { Text(status).font(.callout) }
            ObserverMap(coordinates: model.session.coordinates, reading: reading, select: model.usePin)
            CoordinateEntry(select: model.usePin)
        }
    }

    private var sourceLabel: String {
        switch model.session.source {
        case .sample: "Sample observer · Portland, Oregon"
        case .pin: "Selected observer · Map pin"
        case .gps: "Current observer · GPS"
        }
    }

}

private struct FindMoonView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = PlannerModel()

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let portrait = geometry.size.height > geometry.size.width
                let hasLocation = model.session.source == .gps
                let active = HeadingContext(visible: true, foreground: scenePhase == .active,
                                            portrait: portrait, physicalObserver: hasLocation).allowsGuidance
                let reading = hasLocation
                    ? Astronomy.moon(at: model.headingClock, observer: model.session.coordinates)
                    : nil
                let guidance = reading.flatMap { reading in
                    active && model.headingSupported && !model.heading.rejected
                        ? model.heading.guidance(target: reading.azimuth, now: model.headingClock)
                        : nil
                }
                let size = min(340, max(120, geometry.size.width - 48))
                ScrollView {
                    VStack(spacing: 16) {
                        ZStack {
                            CompassDial(bearingLabel: reading.map(bearingLabel), guidance: guidance,
                                        centerY: size / 2)
                                .accessibilityHidden(true)
                            if !hasLocation {
                                Button("Use my location", systemImage: "location.fill") { model.useGPS() }
                                    .buttonStyle(.borderedProminent)
                                    .buttonBorderShape(.capsule)
                                    .controlSize(.large)
                                    .disabled(model.session.gpsRequest != nil)
                            } else if let guidance {
                                compassCue(guidance)
                                    .font(.title3.weight(.semibold).monospacedDigit())
                            }
                        }
                        .frame(width: size, height: size)

                        if let reading {
                            Text("Moon bearing \(bearingLabel(reading))")
                                .font(.subheadline.monospacedDigit())
                            if reading.belowHorizon {
                                Label("Moon below horizon", systemImage: "moon")
                                    .font(.subheadline)
                            }
                        }
                        if let status = status(portrait: portrait, hasLocation: hasLocation,
                                               hasGuidance: guidance != nil) {
                            Text(status)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .onChange(of: active, initial: true) { _, enabled in model.headingActivity(active: enabled) }
                .onDisappear { model.headingActivity(active: false) }
                .task(id: active) {
                    while !Task.isCancelled {
                        model.checkHeading()
                        try? await Task.sleep(for: active ? .milliseconds(100) : .seconds(1))
                    }
                }
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.13).ignoresSafeArea())
            .navigationTitle("Find the Moon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func bearingLabel(_ reading: MoonReading) -> String {
        let bearing = Astronomy.normalize(reading.azimuth.rounded())
        return "\(bearing.formatted(.number.precision(.fractionLength(0))))° \(reading.direction)"
    }

    private func status(portrait: Bool, hasLocation: Bool, hasGuidance: Bool) -> String? {
        if !hasLocation { return model.locationStatus }
        if !portrait { return "Return to portrait for compass guidance." }
        if !model.headingSupported || model.heading.rejected {
            return "True heading unavailable. Hold your iPhone flat and move away from magnets or metal."
        }
        return hasGuidance ? nil : "Hold your iPhone flat while the compass gets a heading."
    }

    private func compassCue(_ guide: HeadingGuide.Guidance) -> some View {
        let degrees = abs(guide.turn).formatted(.number.precision(.fractionLength(0...1)))
        let right = guide.turn > 0
        let angle = guide.approximate ? "≈\(degrees)°" : "\(degrees)°"
        let direction = right ? "right" : "left"

        return Group {
            if guide.aligned {
                Label("Aligned", systemImage: "circle.fill")
                    .foregroundStyle(Color.mint)
                    .accessibilityLabel("Aligned within 5 degrees")
            } else if abs(guide.turn) < 1 {
                Label("Alignment unconfirmed", systemImage: "circle.dotted")
                    .foregroundStyle(Color.orange)
            } else {
                HStack(spacing: 8) {
                    if !right { Image(systemName: "chevron.left") }
                    Text(angle)
                    if right { Image(systemName: "chevron.right") }
                }
                .foregroundStyle(guide.approximate ? Color.orange : Color.white)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Turn \(direction) \(guide.approximate ? "about " : "")\(degrees) degrees")
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
        .background(.white.opacity(0.08), in: Capsule())
    }

}

private struct CompassDial: View {
    let bearingLabel: String?
    let guidance: HeadingGuide.Guidance?
    let centerY: CGFloat

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: centerY)
            let outer = min(size.width * 0.46, centerY - 22, size.height - centerY - 12)
            let inner = outer - 14

            func point(_ degrees: Double, radius: CGFloat) -> CGPoint {
                let radians = degrees * .pi / 180
                return CGPoint(x: center.x + radius * sin(radians),
                               y: center.y - radius * cos(radians))
            }

            func ring(radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                       width: radius * 2, height: radius * 2))
            }

            context.stroke(ring(radius: (outer + inner) / 2),
                           with: .color(.black.opacity(0.25)), lineWidth: 19)
            context.stroke(ring(radius: outer), with: .color(.white.opacity(0.42)), lineWidth: 1)
            context.stroke(ring(radius: inner), with: .color(.white.opacity(0.24)), lineWidth: 1)

            for tick in stride(from: 0, to: 360, by: 5) {
                if tick == 0 && bearingLabel != nil { continue }
                let major = tick.isMultiple(of: 15)
                let notch = Path { path in
                    path.move(to: point(Double(tick), radius: outer))
                    path.addLine(to: point(Double(tick), radius: outer - (major ? 7 : 3)))
                }
                context.stroke(notch, with: .color(.white.opacity(major ? 0.82 : 0.42)), lineWidth: 1)
            }

            if let bearingLabel {
                let target = Path { path in
                    path.move(to: point(0, radius: outer - 7))
                    path.addLine(to: point(-4, radius: outer + 2))
                    path.addLine(to: point(4, radius: outer + 2))
                    path.closeSubpath()
                }
                context.fill(target, with: .color(.white))
                context.draw(Text(bearingLabel).font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.white), at: point(0, radius: outer + 13))
            }

            if let guidance {
                // A right turn means the phone currently points left of the Moon's bearing.
                let marker = point(-guidance.turn, radius: inner)
                let dot = Path(ellipseIn: CGRect(x: marker.x - 4, y: marker.y - 4, width: 8, height: 8))
                let color: Color = guidance.approximate ? .orange : (guidance.aligned ? .mint : .cyan)
                context.fill(dot, with: .color(color))
                context.stroke(dot, with: .color(.black.opacity(0.55)), lineWidth: 1)
            }
        }
    }
}

private struct CoordinateEntry: View {
    let select: (ObserverCoordinates) -> Void
    @Environment(\.locale) private var locale
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var invalid = false
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Enter coordinates").font(.headline)
            field("Latitude", value: $latitude)
            field("Longitude", value: $longitude)
            Button("Use coordinates") {
                guard let lat = parse(latitude), let lon = parse(longitude),
                      let point = ObserverCoordinates(latitude: lat, longitude: lon) else {
                    invalid = true
                    return
                }
                invalid = false
                editing = false
                select(point)
            }
            .buttonStyle(.bordered)
            if invalid {
                Text("Enter latitude from −90 to 90 and longitude from −180 to 180.")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("coordinate-error")
            }
        }
    }

    private func field(_ label: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).accessibilityHidden(true)
            TextField(label, text: value)
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
                .focused($editing)
                .accessibilityIdentifier(label.lowercased())
        }
    }

    private func parse(_ text: String) -> Double? {
        let number = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "−", with: "-")
        return Double(number) ?? Double(number.replacingOccurrences(of: locale.decimalSeparator ?? ".", with: "."))
    }
}

import Foundation

struct PlannerCalendar {
    var calendar: Calendar

    init(timeZone: TimeZone = .autoupdatingCurrent) {
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
    }

    var range: ClosedRange<Date> {
        let start = calendar.date(from: DateComponents(year: 1900, month: 1, day: 1))!
        let end = calendar.date(from: DateComponents(year: 2101, month: 1, day: 1))!
        return start...end.addingTimeInterval(-0.001)
    }

    func clamp(_ instant: Date) -> Date {
        let limits = range
        return min(max(instant, limits.lowerBound), limits.upperBound)
    }

    func step(_ instant: Date, days: Int) -> Date {
        let start = calendar.startOfDay(for: instant)
        guard let day = calendar.date(byAdding: .day, value: days, to: start) else { return instant }
        return localTime(on: day, matching: instant)
    }

    func localTime(on day: Date, matching instant: Date) -> Date {
        let start = calendar.startOfDay(for: day)
        let time = calendar.dateComponents([.hour, .minute, .second], from: instant)
        // JavaScript chooses the first repeated time and advances by the size of a DST gap.
        let result = calendar.nextDate(after: start.addingTimeInterval(-1), matching: time,
                                       matchingPolicy: .nextTimePreservingSmallerComponents,
                                       repeatedTimePolicy: .first) ?? start
        let fraction = instant.timeIntervalSince1970 - floor(instant.timeIntervalSince1970)
        return clamp(result.addingTimeInterval(fraction))
    }
}

struct PlannerSession {
    enum TimeMode: String { case live = "Live", selected = "Preview", playing = "Playing" }
    enum Source { case sample, pin, gps }
    static let minutesPerPoint = 2.0

    private(set) var instant: Date
    private(set) var mode: TimeMode = .live
    private(set) var coordinates = ObserverCoordinates.portland
    private(set) var source: Source = .sample
    private(set) var gpsRequest: UUID?
    private var dragStart: Date?
    let time: PlannerCalendar

    init(now: Date, time: PlannerCalendar = PlannerCalendar()) {
        self.time = time
        instant = time.clamp(now)
    }

    mutating func now(_ date: Date) {
        dragStart = nil
        instant = time.clamp(date)
        mode = .live
    }

    mutating func edit(_ date: Date) {
        dragStart = nil
        instant = time.clamp(date)
        mode = .selected
    }

    mutating func step(_ days: Int) { edit(time.step(instant, days: days)) }

    mutating func togglePlayback() {
        dragStart = nil
        mode = mode == .playing || instant >= time.range.upperBound ? .selected : .playing
    }

    mutating func pausePlayback() {
        if mode == .playing { mode = .selected }
    }

    mutating func updateLive(_ date: Date) {
        if mode == .live { now(date) }
    }

    mutating func playbackTick() {
        guard mode == .playing else { return }
        instant = time.step(instant, days: 1)
        if instant >= time.range.upperBound { mode = .selected }
    }

    mutating func scrub(points: Double) {
        guard points.isFinite else { return }
        let anchor = dragStart ?? instant
        dragStart = anchor
        mode = .selected
        instant = time.clamp(anchor.addingTimeInterval(points * Self.minutesPerPoint * 60))
    }

    mutating func endScrub() { dragStart = nil }

    mutating func selectPin(_ point: ObserverCoordinates) {
        gpsRequest = nil
        coordinates = point
        source = .pin
    }

    mutating func beginGPS() -> UUID {
        let id = UUID()
        gpsRequest = id
        return id
    }

    mutating func receiveGPS(_ point: ObserverCoordinates, request: UUID) {
        guard gpsRequest == request else { return }
        gpsRequest = nil
        coordinates = point
        source = .gps
    }

    mutating func failGPS(request: UUID) {
        if gpsRequest == request { gpsRequest = nil }
    }
}

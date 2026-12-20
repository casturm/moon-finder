import Foundation
import Observation

@Observable
final class PlannerModel {
    private(set) var session: PlannerSession
    private(set) var locationStatus: String?
    private(set) var heading = HeadingGuide()
    private(set) var headingClock: Date
    private(set) var headingSupported = true

    @ObservationIgnored private let sensors = LocationSensors()
    @ObservationIgnored private let clock: () -> Date

    init(clock: @escaping () -> Date = Date.init, time: PlannerCalendar = PlannerCalendar()) {
        self.clock = clock
        let now = clock()
        headingClock = now
        session = PlannerSession(now: now, time: time)
        sensors.onFix = { [weak self] id, result in self?.receiveFix(id: id, result: result) }
        sensors.onHeading = { [weak self] sample in
            guard let self else { return }
            headingClock = clock()
            heading.receive(sample, now: headingClock)
        }
    }

    private func receiveFix(id: UUID, result: Result<ObserverCoordinates, Error>) {
        guard session.gpsRequest == id else { return }
        switch result {
        case .success(let coordinates):
            session.receiveGPS(coordinates, request: id)
            locationStatus = nil
        case .failure(let error):
            session.failGPS(request: id)
            locationStatus = error.localizedDescription
        }
    }

    func useGPS() {
        locationStatus = "Finding your location…"
        let id = session.beginGPS()
        sensors.locate(id: id)
    }

    func usePin(_ point: ObserverCoordinates) {
        session.selectPin(point)
        sensors.cancelFix()
        locationStatus = nil
        headingActivity(active: false)
    }

    func headingActivity(active: Bool) {
        guard active != heading.enabled else { return }
        headingClock = clock()
        heading.setEnabled(active, now: headingClock)
        if active {
            headingSupported = sensors.startHeading()
        } else {
            sensors.stopHeading()
        }
    }

    func checkHeading() {
        headingClock = clock()
        heading.update(now: headingClock)
    }

    func refreshNow() { session.updateLive(clock()) }
    func now() { session.now(clock()) }
    func editDay(_ day: Date) {
        session.edit(session.time.localTime(on: day, matching: session.instant))
    }

    func editClock(_ date: Date) {
        session.edit(session.time.localTime(on: session.instant, matching: date))
    }
    func step(_ days: Int) { session.step(days) }
    func togglePlayback() { session.togglePlayback() }
    func pausePlayback() { session.pausePlayback() }
    func playbackTick() { session.playbackTick() }
    func scrub(_ points: Double) { session.scrub(points: points) }
    func endScrub() { session.endScrub() }

    func adjustMinutes(_ minutes: Double) {
        session.edit(session.instant.addingTimeInterval(minutes * 60))
    }
}

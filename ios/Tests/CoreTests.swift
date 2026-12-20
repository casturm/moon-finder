import Foundation
import XCTest

final class CoreTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    private let epoch = Date(timeIntervalSince1970: 1_774_490_400)

    func testCoordinatesAndAstronomy() {
        XCTAssertNil(ObserverCoordinates(latitude: .nan, longitude: 0))
        XCTAssertNil(ObserverCoordinates(latitude: 90.1, longitude: 0))
        XCTAssertNil(ObserverCoordinates(latitude: 0, longitude: -.infinity))
        let reading = Astronomy.moon(at: epoch, observer: .portland)
        XCTAssertEqual(reading, Astronomy.moon(at: epoch, observer: .portland))
        XCTAssertTrue((0..<360).contains(reading.azimuth))
        XCTAssertTrue((-90...90).contains(reading.altitude))
        XCTAssertTrue((0...1).contains(reading.fraction))
        XCTAssertNotEqual(reading.azimuth, Astronomy.moon(at: epoch.addingTimeInterval(3_600), observer: .portland).azimuth)
        let origin = ObserverCoordinates(latitude: 0, longitude: 179.99)!
        let east = origin.destination(bearing: 90, meters: 5_000)
        XCTAssertLessThan(east.longitude, -179)
        XCTAssertEqual(east.latitude, 0, accuracy: 0.000001)
    }

    func testQuarterLightsFollowScreenRotation() {
        let waxing = DiskLight(fraction: 0.5, rotation: 0)
        let waning = DiskLight(fraction: 0.5, rotation: 180)
        let down = DiskLight(fraction: 0.5, rotation: 90)
        XCTAssertEqual(waxing.x, 1, accuracy: 0.000001)
        XCTAssertEqual(waning.x, -1, accuracy: 0.000001)
        XCTAssertEqual(down.y, 1, accuracy: 0.000001)
        XCTAssertEqual(waning.z, 0)
    }

    func testCalendarDaysAndDSTNormalization() {
        let time = PlannerCalendar(timeZone: zone)
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            time.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        let spring = date(2026, 3, 7, 12)
        let fall = date(2026, 10, 31, 12)
        XCTAssertEqual(time.step(spring, days: 1).timeIntervalSince(spring), 23 * 3600)
        XCTAssertEqual(time.step(fall, days: 1).timeIntervalSince(fall), 25 * 3600)
        XCTAssertEqual(time.step(date(2028, 2, 28, 12), days: 1), date(2028, 2, 29, 12))
        XCTAssertEqual(time.step(date(2026, 3, 7, 2, 30), days: 1), date(2026, 3, 8, 3, 30))
        XCTAssertEqual(time.localTime(on: date(2026, 3, 8, 12), matching: date(2026, 3, 7, 2, 30)),
                       date(2026, 3, 8, 3, 30))
        XCTAssertEqual(time.step(date(2026, 10, 31, 1, 30), days: 1).timeIntervalSince1970,
                       ISO8601DateFormatter().date(from: "2026-11-01T08:30:00Z")!.timeIntervalSince1970)
    }

    func testTimeTransitionsScrubAndBoundaries() {
        let time = PlannerCalendar(timeZone: zone)
        var session = PlannerSession(now: epoch, time: time)
        XCTAssertEqual(session.mode, .live)
        session.togglePlayback()
        session.playbackTick()
        let start = time.step(epoch, days: 1)
        XCTAssertEqual(session.instant, start)
        session.scrub(points: 10)
        session.playbackTick()
        session.updateLive(epoch)
        XCTAssertEqual(session.mode, .selected)
        XCTAssertEqual(session.instant, start.addingTimeInterval(1200))
        session.scrub(points: 10)
        XCTAssertEqual(session.instant, start.addingTimeInterval(1200))
        session.scrub(points: -10)
        XCTAssertEqual(session.instant, start.addingTimeInterval(-1200))
        session.endScrub()
        session.togglePlayback()
        session.pausePlayback()
        session.playbackTick()
        XCTAssertEqual(session.instant, start.addingTimeInterval(-1200))
        session.now(epoch)
        XCTAssertEqual(session.instant, epoch)
        session.edit(time.range.lowerBound.addingTimeInterval(-3600))
        XCTAssertEqual(session.instant, time.range.lowerBound)
        session.step(-1)
        XCTAssertEqual(session.instant, time.range.lowerBound)
        session.edit(time.range.upperBound.addingTimeInterval(-3600))
        session.togglePlayback()
        session.playbackTick()
        XCTAssertEqual(session.instant, time.range.upperBound)
        XCTAssertEqual(session.mode, .selected)
    }

    func testDelayedGPSCannotOverwritePin() {
        var session = PlannerSession(now: epoch)
        let delayed = session.beginGPS()
        let pin = ObserverCoordinates(latitude: 45.37, longitude: -121.70)!
        session.selectPin(pin)
        session.receiveGPS(.portland, request: delayed)
        XCTAssertEqual(session.coordinates, pin)
        XCTAssertEqual(session.source, .pin)
        let wanted = session.beginGPS()
        session.receiveGPS(.portland, request: delayed)
        XCTAssertEqual(session.source, .pin)
        session.receiveGPS(.portland, request: wanted)
        XCTAssertEqual(session.source, .gps)
    }

    func testHeadingWrapAlignmentQualityAndRecovery() {
        var guide = HeadingGuide()
        guide.setEnabled(true, now: epoch)
        func feed(_ heading: Double, _ accuracy: Double, _ offset: Double) {
            let time = epoch.addingTimeInterval(offset)
            guide.receive(HeadingSample(trueHeading: heading, accuracy: accuracy, timestamp: time), now: time)
        }
        func guidance(_ bearing: Double, at offset: Double) -> HeadingGuide.Guidance? {
            guide.guidance(target: bearing, now: epoch.addingTimeInterval(offset))
        }
        feed(359, 10, 0)
        XCTAssertEqual(guidance(1, at: 0)?.turn, 2)
        XCTAssertEqual(guidance(4, at: 0)?.aligned, true)
        XCTAssertEqual(guidance(5, at: 0)?.aligned, false)
        feed(1, 10, 0.1)
        XCTAssertEqual(guidance(359, at: 0.1)?.turn, -2)
        feed(-1, 10, 0.2)
        XCTAssertTrue(guide.rejected)
        XCTAssertNil(guidance(1, at: 0.2))
        feed(1, 31, 1)
        feed(1, 31, 2.4)
        XCTAssertEqual(guidance(1, at: 2.4)?.approximate, false)
        XCTAssertEqual(guidance(1, at: 2.4)?.aligned, false)
        guide.update(now: epoch.addingTimeInterval(2.6))
        XCTAssertEqual(guidance(1, at: 2.6)?.approximate, true)
        feed(1, 25, 2.7)
        XCTAssertEqual(guidance(1, at: 2.7)?.approximate, true)
        feed(1, 20, 3)
        XCTAssertEqual(guidance(1, at: 3)?.approximate, false)
        XCTAssertNotNil(guidance(1, at: 5.99))
        XCTAssertNil(guidance(1, at: 6))
        let active = HeadingContext(visible: true, foreground: true, portrait: true, physicalObserver: true)
        let suspended = [
            HeadingContext(visible: false, foreground: true, portrait: true, physicalObserver: true),
            HeadingContext(visible: true, foreground: false, portrait: true, physicalObserver: true),
            HeadingContext(visible: true, foreground: true, portrait: false, physicalObserver: true),
            HeadingContext(visible: true, foreground: true, portrait: true, physicalObserver: false)
        ]
        for (index, context) in suspended.enumerated() {
            let offset = Double(10 + 4 * index)
            XCTAssertFalse(context.allowsGuidance)
            guide.setEnabled(context.allowsGuidance, now: epoch.addingTimeInterval(offset))
            XCTAssertNil(guidance(1, at: offset))
            guide.setEnabled(active.allowsGuidance, now: epoch.addingTimeInterval(offset + 1))
            feed(1, 10, offset + 0.5)
            XCTAssertNil(guidance(1, at: offset + 1))
            feed(1, 10, offset + 2)
            XCTAssertNotNil(guidance(1, at: offset + 2))
        }
    }
}

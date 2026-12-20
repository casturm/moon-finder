import Foundation

struct HeadingContext {
    let visible: Bool
    let foreground: Bool
    let portrait: Bool
    let physicalObserver: Bool

    var allowsGuidance: Bool { visible && foreground && portrait && physicalObserver }
}

struct HeadingSample {
    let trueHeading: Double
    let accuracy: Double
    let timestamp: Date
}

struct HeadingGuide {
    struct Guidance: Equatable {
        let heading: Double
        let turn: Double
        let approximate: Bool
        let aligned: Bool
    }

    private(set) var enabled = false
    private(set) var rejected = false
    private var enabledAt: Date?
    private var sample: HeadingSample?
    private var poorSince: Date?
    private var approximate = false

    mutating func setEnabled(_ value: Bool, now: Date) {
        guard enabled != value else { return }
        enabled = value
        enabledAt = value ? now : nil
        clear()
    }

    private mutating func clear() {
        sample = nil
        poorSince = nil
        approximate = false
        rejected = false
    }

    mutating func update(now: Date) {
        guard let sample else { return }
        if now.timeIntervalSince(sample.timestamp) >= 3 {
            clear()
        } else if sustainedUncertainty(now: now) {
            approximate = true
        }
    }

    private func sustainedUncertainty(now: Date) -> Bool {
        guard let poorSince else { return false }
        return now.timeIntervalSince(poorSince) >= 1.5
    }

    mutating func receive(_ reading: HeadingSample, now: Date) {
        guard let enabledAt, reading.timestamp >= enabledAt, reading.timestamp <= now,
              now.timeIntervalSince(reading.timestamp) < 3 else { return }
        if let sample, reading.timestamp < sample.timestamp { return }
        update(now: now)
        guard (0..<360).contains(reading.trueHeading), (0...180).contains(reading.accuracy) else {
            clear()
            rejected = true
            return
        }
        rejected = false
        sample = reading
        if reading.accuracy <= 20 {
            poorSince = nil
            approximate = false
        } else if reading.accuracy > 30 {
            poorSince = poorSince ?? reading.timestamp
            if sustainedUncertainty(now: now) { approximate = true }
        } else {
            poorSince = nil
        }
    }

    func guidance(target: Double, now: Date) -> Guidance? {
        guard enabled, let sample, (0..<3).contains(now.timeIntervalSince(sample.timestamp)) else { return nil }
        let turn = Astronomy.shortestTurn(target: target, heading: sample.trueHeading)
        let uncertain = approximate || sustainedUncertainty(now: now)
        return Guidance(heading: sample.trueHeading, turn: turn, approximate: uncertain,
                        aligned: !uncertain && sample.accuracy <= 30 && abs(turn) <= 5)
    }
}

import Foundation

struct ObserverCoordinates: Equatable {
    let latitude: Double
    let longitude: Double

    init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    static let portland = ObserverCoordinates(latitude: 45.514615, longitude: -122.641564)!

    func destination(bearing: Double, meters: Double) -> ObserverCoordinates {
        let angle = meters / 6_371_000
        let heading = bearing * Astronomy.radians
        let lat = latitude * Astronomy.radians
        let lon = longitude * Astronomy.radians
        let nextLatSine = sin(lat) * cos(angle) + cos(lat) * sin(angle) * cos(heading)
        let nextLat = asin(min(1, max(-1, nextLatSine)))
        let nextLon = lon + atan2(sin(heading) * sin(angle) * cos(lat),
                                  cos(angle) - sin(lat) * sin(nextLat))
        return ObserverCoordinates(
            latitude: nextLat / Astronomy.radians,
            longitude: Astronomy.shortestTurn(target: nextLon / Astronomy.radians, heading: 0)
        )!
    }
}

struct MoonReading: Encodable, Equatable {
    let name: String
    let phase: Double
    let fraction: Double
    let azimuth: Double
    let altitude: Double
    let rotation: Double
    let direction: String
    let surfaceRotation: Double

    enum CodingKeys: String, CodingKey {
        case name, phase, fraction, azimuth, altitude, rotation, direction
    }

    var belowHorizon: Bool { altitude < 0 }
}

// Position and illumination ported from SunCalc 1.9.0 by Vladimir Agafonkin.
// See Resources/Credits.txt for license and the web model conventions.
enum Astronomy {
    static let radians = Double.pi / 180
    private static let obliquity = 23.4397 * radians
    private static let names = [
        "New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous",
        "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent"
    ]
    private static let directions = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    static func normalize(_ degrees: Double) -> Double {
        ((degrees.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360))
    }

    static func shortestTurn(target: Double, heading: Double) -> Double {
        normalize(target - heading + 180) - 180
    }

    private static func equatorial(longitude: Double, latitude: Double) -> (ra: Double, dec: Double) {
        (atan2(sin(longitude) * cos(obliquity) - tan(latitude) * sin(obliquity), cos(longitude)),
         asin(sin(latitude) * cos(obliquity) + cos(latitude) * sin(obliquity) * sin(longitude)))
    }

    static func moon(at instant: Date, observer: ObserverCoordinates) -> MoonReading {
        let days = instant.timeIntervalSince1970 / 86_400 - 0.5 + 2_440_588 - 2_451_545
        let meanLongitude = radians * (218.316 + 13.176396 * days)
        let lunarAnomaly = radians * (134.963 + 13.064993 * days)
        let lunarArgument = radians * (93.272 + 13.229350 * days)
        let moon = equatorial(longitude: meanLongitude + radians * 6.289 * sin(lunarAnomaly),
                              latitude: radians * 5.128 * sin(lunarArgument))
        let moonDistance = 385_001 - 20_905 * cos(lunarAnomaly)

        let solarAnomaly = radians * (357.5291 + 0.98560028 * days)
        let solarCorrection = radians * (1.9148 * sin(solarAnomaly) + 0.02 * sin(2 * solarAnomaly)
                                         + 0.0003 * sin(3 * solarAnomaly))
        let sun = equatorial(longitude: solarAnomaly + solarCorrection + radians * 102.9372 + .pi,
                             latitude: 0)
        let raDifference = sun.ra - moon.ra
        let separationCosine = sin(sun.dec) * sin(moon.dec) + cos(sun.dec) * cos(moon.dec) * cos(raDifference)
        let separation = acos(min(1, max(-1, separationCosine)))
        let sunDistance = 149_598_000.0
        let incidence = atan2(sunDistance * sin(separation), moonDistance - sunDistance * cos(separation))
        let limbAngle = atan2(cos(sun.dec) * sin(raDifference),
                              sin(sun.dec) * cos(moon.dec) - cos(sun.dec) * sin(moon.dec) * cos(raDifference))
        let phase = 0.5 + 0.5 * incidence * (limbAngle < 0 ? -1 : 1) / .pi

        let lat = radians * observer.latitude
        let westLongitude = radians * -observer.longitude
        let hourAngle = radians * (280.16 + 360.9856235 * days) - westLongitude - moon.ra
        let altitudeSine = sin(lat) * sin(moon.dec) + cos(lat) * cos(moon.dec) * cos(hourAngle)
        let geometricAltitude = asin(min(1, max(-1, altitudeSine)))
        let refractionInput = max(0, geometricAltitude)
        let correction = 0.0002967 / tan(refractionInput + 0.00312536 / (refractionInput + 0.08901179))
        let southAzimuth = atan2(sin(hourAngle), cos(hourAngle) * sin(lat) - tan(moon.dec) * cos(lat))
        let azimuth = normalize(southAzimuth / radians + 180)
        let parallactic = atan2(sin(hourAngle), tan(lat) * cos(moon.dec) - sin(moon.dec) * cos(hourAngle))

        // Fixed IAU pole, as in the web surface model. Screen angles increase clockwise.
        let poleRA = 269.9949 * radians
        let poleDec = 66.5392 * radians
        let poleAngle = atan2(cos(poleDec) * sin(poleRA - moon.ra),
                              sin(poleDec) * cos(moon.dec) - cos(poleDec) * sin(moon.dec) * cos(poleRA - moon.ra))
        return MoonReading(
            name: names[Int((phase * 8).rounded()) % 8], phase: phase, fraction: (1 + cos(incidence)) / 2,
            azimuth: azimuth, altitude: (geometricAltitude + correction) / radians,
            rotation: -90 - (limbAngle - parallactic) / radians,
            direction: directions[Int((azimuth / 45).rounded()) % 8],
            surfaceRotation: (parallactic - poleAngle) / radians
        )
    }
}

struct DiskLight {
    let x: Double
    let y: Double
    let z: Double

    init(fraction: Double, rotation: Double) {
        z = 2 * fraction - 1
        let projected = sqrt(max(0, 1 - z * z))
        x = projected * cos(rotation * Astronomy.radians)
        y = projected * sin(rotation * Astronomy.radians)
    }
}

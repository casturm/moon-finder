import Foundation

private struct Fixture: Decodable {
    let id: String
    let instant: Date
    let coordinates: ObserverCoordinates

    private enum Key: String, CodingKey {
        case id, utc, iso, date, instant, timestamp, time, dateISO, instantUTC, isoDate, at, dateUtc, utcInstant
        case latitude, longitude, lat, lon, lng, location, observer, coordinates
    }

    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: Key.self)
        id = try row.decode(String.self, forKey: .id)
        let dateKeys: [Key] = [.utc, .iso, .date, .instant, .timestamp, .time, .dateISO, .instantUTC, .isoDate, .at, .dateUtc, .utcInstant]
        let timestamp = try dateKeys.lazy.compactMap { try row.decodeIfPresent(String.self, forKey: $0) }.first
        let dateParser = ISO8601DateFormatter()
        dateParser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plainParser = ISO8601DateFormatter()
        guard let timestamp, let parsed = dateParser.date(from: timestamp) ?? plainParser.date(from: timestamp) else {
            throw DecodingError.dataCorruptedError(forKey: .utc, in: row, debugDescription: "Expected an ISO 8601 instant with time zone")
        }
        instant = parsed
        let nestedKey = [Key.location, .observer, .coordinates].first { row.contains($0) }
        let position = try nestedKey.map { try row.nestedContainer(keyedBy: Key.self, forKey: $0) } ?? row
        let lat = try position.decodeIfPresent(Double.self, forKey: .latitude)
            ?? position.decode(Double.self, forKey: .lat)
        let lon = try position.decodeIfPresent(Double.self, forKey: .longitude)
            ?? position.decodeIfPresent(Double.self, forKey: .lon)
            ?? position.decode(Double.self, forKey: .lng)
        guard let point = ObserverCoordinates(latitude: lat, longitude: lon) else {
            throw DecodingError.dataCorruptedError(forKey: .latitude, in: position, debugDescription: "Coordinates outside valid range")
        }
        coordinates = point
    }
}

private struct Output: Encodable {
    let id: String
    let reading: MoonReading

    func encode(to encoder: Encoder) throws {
        try reading.encode(to: encoder)
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(id, forKey: .id)
    }

    private enum Key: String, CodingKey { case id }
}

@main
enum Parity {
    static func main() throws {
        let input = try CommandLine.arguments.dropFirst().first.map {
            try Data(contentsOf: URL(fileURLWithPath: $0))
        } ?? FileHandle.standardInput.readDataToEndOfFile()
        let fixtures = try JSONDecoder().decode([Fixture].self, from: input)
        guard Set(fixtures.map(\.id)).count == fixtures.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let output = fixtures.map { Output(id: $0.id, reading: Astronomy.moon(at: $0.instant, observer: $0.coordinates)) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileHandle.standardOutput.write(contentsOf: encoder.encode(output) + Data([10]))
    }
}

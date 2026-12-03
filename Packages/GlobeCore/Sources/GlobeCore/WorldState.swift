import Foundation

public enum ApplyResult: String, Sendable { case accepted, duplicate, historical }

/// A value-semantic reducer. Keep its full history when duplicate detection must survive restarts.
public struct WorldState: Sendable {
    public private(set) var entities: [String: SpatialEvent] = [:]
    public private(set) var events: [SpatialEvent] = []
    private var byID: [UUID: SpatialEvent] = [:]
    private var revisions: [String: [Int: SpatialEvent]] = [:]
    private var latest: [String: Int] = [:]
    public init() {}

    @discardableResult
    public mutating func apply(_ event: SpatialEvent) throws -> ApplyResult {
        try event.validate()
        if let previous = byID[event.id] {
            guard previous == event else { throw GlobeError.conflict("Event UUID reused with different content") }
            return .duplicate
        }
        let key = event.entityKey
        if revisions[key]?[event.rev] != nil {
            throw GlobeError.conflict("Entity revision already exists; retry its original UUID")
        }
        byID[event.id] = event
        revisions[key, default: [:]][event.rev] = event
        events.append(event)
        guard event.rev > latest[key, default: 0] else { return .historical }
        latest[key] = event.rev
        if event.op == .delete { entities.removeValue(forKey: key) }
        else { entities[key] = event }
        return .accepted
    }

    @discardableResult
    public mutating func applyBatch(_ batch: [SpatialEvent]) throws -> [ApplyResult] {
        var candidate = self
        let results = try batch.map { try candidate.apply($0) }
        self = candidate
        return results
    }
}

public enum NDJSON {
    public static func encode(_ events: [SpatialEvent]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var output = Data()
        for event in events {
            try event.validate()
            let line = try encoder.encode(event)
            guard line.count <= 1_048_576 else { throw GlobeError.invalid("Event exceeds 1 MiB") }
            output.append(line)
            output.append(10)
            guard output.count <= 67_108_864 else { throw GlobeError.invalid("Recording exceeds 64 MiB") }
        }
        return output
    }

    public static func decode(_ data: Data) throws -> [SpatialEvent] {
        guard data.count <= 67_108_864 else { throw GlobeError.invalid("Recording exceeds 64 MiB") }
        let decoder = JSONDecoder()
        return try data.split(separator: 10).enumerated().map { index, line in
            guard line.count <= 1_048_576 else { throw GlobeError.invalid("Line \(index + 1) exceeds 1 MiB") }
            do {
                let event = try decoder.decode(SpatialEvent.self, from: Data(line))
                try event.validate()
                return event
            } catch {
                throw GlobeError.invalid("Line \(index + 1): \(error)")
            }
        }
    }
}

/// Atomic local snapshot export for the foundation release. Segmented resumable archives are planned.
public enum Recording {
    public static func save(events: [SpatialEvent], to url: URL) throws {
        let data = try NDJSON.encode(events)
        try data.write(to: url, options: .atomic)
    }
    public static func load(from url: URL) throws -> [SpatialEvent] {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = attributes[.size] as? NSNumber, size.int64Value <= 67_108_864 else {
            throw GlobeError.invalid("Recording exceeds 64 MiB")
        }
        return try NDJSON.decode(Data(contentsOf: url))
    }
    public static func replay(_ events: [SpatialEvent], through count: Int? = nil) throws -> WorldState {
        var state = WorldState()
        let limit = count ?? events.count
        guard (0...events.count).contains(limit) else { throw GlobeError.invalid("Replay cursor out of bounds") }
        try state.applyBatch(Array(events.prefix(limit)))
        return state
    }
}

public enum Geodesy {
    /// WGS84 ECEF in metres. X intersects Greenwich, Z points north.
    public static func ecef(longitude: Double, latitude: Double, altitude: Double = 0) throws -> SIMD3<Double> {
        try Geometry.point([longitude, latitude, altitude]).validate()
        let longitudeRadians = longitude * .pi / 180
        let latitudeRadians = latitude * .pi / 180
        let eccentricitySquared = 6.69437999014e-3
        let n = 6_378_137.0 / sqrt(1 - eccentricitySquared * pow(sin(latitudeRadians), 2))
        return SIMD3(
            (n + altitude) * cos(latitudeRadians) * cos(longitudeRadians),
            (n + altitude) * cos(latitudeRadians) * sin(longitudeRadians),
            (n * (1 - eccentricitySquared) + altitude) * sin(latitudeRadians)
        )
    }
    /// RealityKit +Y north, +Z Greenwich, +X east, scaled to an equatorial radius.
    public static func globePosition(longitude: Double, latitude: Double, altitude: Double = 0, radius: Double = 0.3) throws -> SIMD3<Float> {
        guard radius.isFinite, radius > 0 else { throw GlobeError.invalid("Invalid globe radius") }
        let ecef = try ecef(longitude: longitude, latitude: latitude, altitude: altitude)
        let scale = radius / 6_378_137.0
        return SIMD3(Float(ecef.y * scale), Float(ecef.z * scale), Float(ecef.x * scale))
    }
}

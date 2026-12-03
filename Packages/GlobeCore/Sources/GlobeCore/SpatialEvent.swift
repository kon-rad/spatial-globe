import Foundation

public enum GlobeError: Error, Equatable {
    case invalid(String)
    case conflict(String)
}

public enum JSONValue: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), null, array([JSONValue]), object([String: JSONValue])
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(Double.self) { self = .number(value) }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .bool(let value): try c.encode(value)
        case .null: try c.encodeNil()
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }
    func validate(depth: Int = 0) throws {
        guard depth <= 16 else { throw GlobeError.invalid("Property nesting exceeds 16") }
        switch self {
        case .number(let value):
            guard value.isFinite else { throw GlobeError.invalid("Nonfinite property") }
        case .array(let values):
            guard values.count <= 4096 else { throw GlobeError.invalid("Property array too large") }
            try values.forEach { try $0.validate(depth: depth + 1) }
        case .object(let values):
            guard values.count <= 256 else { throw GlobeError.invalid("Too many properties") }
            try values.values.forEach { try $0.validate(depth: depth + 1) }
        default: break
        }
    }
}

public enum Geometry: Codable, Equatable, Sendable {
    case point([Double]), lineString([[Double]]), polygon([[[Double]]])
    enum CodingKeys: String, CodingKey { case type, coordinates }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "Point": self = .point(try c.decode([Double].self, forKey: .coordinates))
        case "LineString": self = .lineString(try c.decode([[Double]].self, forKey: .coordinates))
        case "Polygon": self = .polygon(try c.decode([[[Double]]].self, forKey: .coordinates))
        default: throw GlobeError.invalid("Unsupported geometry type")
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .point(let coordinates): try c.encode("Point", forKey: .type); try c.encode(coordinates, forKey: .coordinates)
        case .lineString(let coordinates): try c.encode("LineString", forKey: .type); try c.encode(coordinates, forKey: .coordinates)
        case .polygon(let coordinates): try c.encode("Polygon", forKey: .type); try c.encode(coordinates, forKey: .coordinates)
        }
    }
    public func validate() throws {
        let positions: [[Double]]
        switch self {
        case .point(let point): positions = [point]
        case .lineString(let line):
            guard line.count >= 2 else { throw GlobeError.invalid("LineString needs two positions") }
            positions = line
        case .polygon(let rings):
            guard !rings.isEmpty, rings.allSatisfy({ $0.count >= 4 && $0.first == $0.last }) else {
                throw GlobeError.invalid("Polygon rings must contain four positions and be closed")
            }
            positions = rings.flatMap { $0 }
        }
        guard positions.count <= 10_000 else { throw GlobeError.invalid("Too many coordinates") }
        for position in positions {
            guard (2...3).contains(position.count), position.allSatisfy(\.isFinite),
                  (-180...180).contains(position[0]), (-90...90).contains(position[1]) else {
                throw GlobeError.invalid("Invalid longitude, latitude or altitude")
            }
        }
    }
}

public struct Source: Codable, Equatable, Sendable {
    public var id: String
    public var quality: String
    public init(id: String, quality: String) { self.id = id; self.quality = quality }
}

public struct SpatialEvent: Codable, Equatable, Sendable, Identifiable {
    public enum Operation: String, Codable, Sendable { case upsert, delete }
    public var v: Int
    public var id: UUID
    public var layer: String
    public var entity: String
    public var rev: Int
    public var op: Operation
    public var observedAt: String
    public var geometry: Geometry?
    public var properties: [String: JSONValue]
    public var source: Source
    public init(v: Int = 1, id: UUID = UUID(), layer: String, entity: String, rev: Int = 1, op: Operation = .upsert, observedAt: String, geometry: Geometry? = nil, properties: [String: JSONValue] = [:], source: Source) {
        self.v = v; self.id = id; self.layer = layer; self.entity = entity; self.rev = rev
        self.op = op; self.observedAt = observedAt; self.geometry = geometry
        self.properties = properties; self.source = source
    }
    public var entityKey: String { "\(layer.utf8.count):\(layer)\(entity)" }
    public func validate() throws {
        guard v == 1, rev > 0, rev <= 9_007_199_254_740_991 else { throw GlobeError.invalid("Unsupported version or revision") }
        guard [layer, entity, source.id, source.quality].allSatisfy({ !$0.isEmpty && $0.utf8.count <= 256 }) else {
            throw GlobeError.invalid("Missing or oversized identity")
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fractional = formatter.date(from: observedAt)
        formatter.formatOptions = [.withInternetDateTime]
        guard observedAt.hasSuffix("Z"), fractional != nil || formatter.date(from: observedAt) != nil else {
            throw GlobeError.invalid("observedAt must be a UTC RFC 3339 timestamp")
        }
        if op == .upsert {
            guard let geometry else { throw GlobeError.invalid("Upsert requires geometry") }
            try geometry.validate()
        } else if geometry != nil { throw GlobeError.invalid("Delete cannot have geometry") }
        try JSONValue.object(properties).validate()
    }
}

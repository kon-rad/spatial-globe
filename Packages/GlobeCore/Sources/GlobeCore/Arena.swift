import Foundation

public struct Place: Codable, Sendable {
    public let lat, lon: Double
    public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
    var valid: Bool { abs(lat) <= 90 && abs(lon) <= 180 }
    func offset(_ p: Place) -> (Double, Double) {
        let x = (p.lon - lon).remainder(dividingBy: 360)
        return (x * 111320 * cos(lat * .pi / 180), (p.lat - lat) * 111320)
    }
}

public enum Arena {
    public static let layer = "alphaarena.flights"
    public static func flights(_ data: Data, near origin: Place, previous: [SpatialEvent]) throws -> [SpatialEvent] {
        struct Feed: Decodable { let time: Int; let states: [[JSONValue]] }
        let feed = try JSONDecoder().decode(Feed.self, from: data)
        guard origin.valid, (1...253402300799).contains(feed.time) else { throw GlobeError.invalid("Bad snapshot") }
        guard feed.time > (previous.map(\.rev).max() ?? 0) else { return [] }
        let stamp = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(feed.time)))
        let source = Source(id: "AlphaArena / OpenSky", quality: "observed")
        var rows: [(Double, String, String, Place)] = []
        for row in feed.states {
            guard row.count >= 7, case .string(let id) = row[0], id.count == 6, id.allSatisfy(\.isHexDigit),
                  case .number(let lon) = row[5], case .number(let lat) = row[6] else { continue }
            let point = Place(lat: lat, lon: lon)
            guard point.valid else { continue }
            var title = ""
            if case .string(let name) = row[1] { title = name.trimmingCharacters(in: .whitespaces) }
            let (x,y) = origin.offset(point)
            rows.append((hypot(x,y), id.lowercased(), title.isEmpty ? id : title, point))
        }
        guard !rows.isEmpty || feed.states.isEmpty else { throw GlobeError.invalid("No usable aircraft") }
        var ids = Set<String>()
        var events: [SpatialEvent] = []
        for (_, id, name, p) in rows.sorted(by: { $0.0 < $1.0 }) where ids.insert(id).inserted {
            events.append(SpatialEvent(layer: layer, entity: id, rev: feed.time, observedAt: stamp,
                geometry: .point([p.lon,p.lat]), properties: ["title": .string(name)], source: source))
            if events.count == 100 { break }
        }
        for old in previous where !ids.contains(old.entity) {
            events.append(SpatialEvent(layer: layer, entity: old.entity, rev: feed.time,
                                       op: .delete, observedAt: stamp, source: source))
        }
        return events
    }
}

public struct District: Codable, Sendable {
    public struct Strip: Codable, Sendable {
        public let east, north, length, width, height, angle: Double
        public let wall: Bool
    }
    public let version: Int
    public let credit: String
    public let origin: Place
    public let strips: [Strip]

    public static func load(_ data: Data, origin: Place) throws -> District {
        struct Way: Decodable { let tags: [String:String]; let geometry: [Place?] }
        struct Reply: Decodable { let elements: [Way]; let remark: String? }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard origin.valid, reply.remark == nil else { throw GlobeError.invalid("Incomplete district") }
        var walls = [Strip](), roads = [Strip]()
        for way in reply.elements.prefix(250) {
            let tags = way.tags
            let wall = tags["building"] != nil && tags["building"] != "no"
            let type = tags["highway"] ?? ""
            guard wall || (!type.isEmpty && !["motorway","trunk","construction","motorway_link","steps"].contains(type)
                && tags["access"] != "private" && tags["access"] != "no" && tags["foot"] != "no"
                && tags["tunnel"] == nil && tags["bridge"] == nil) else { continue }
            let metres = Double(tags["height"] ?? "") ?? ((Double(tags["building:levels"] ?? "") ?? 4) * 3)
            let path = ["footway","pedestrian","path","living_street"].contains(type)
            for (a,b) in zip(way.geometry,way.geometry.dropFirst()) {
                guard let a, let b, a.valid, b.valid else { continue }
                let (x,y) = origin.offset(a), (u,v) = origin.offset(b)
                let length = hypot(u-x,v-y)
                guard length > 0.3, max(hypot(x,y),hypot(u,v)) < 320 else { continue }
                let strip = Strip(east:(x+u)/2, north:(y+v)/2, length:length, width:wall ? 0.35 : (path ? 2 : 5),
                                  height:wall ? min(200,max(2,metres)) : 0.04, angle:atan2(v-y,u-x), wall:wall)
                if wall { walls.append(strip) } else { roads.append(strip) }
            }
        }
        guard !roads.isEmpty else { throw GlobeError.invalid("No nearby streets") }
        roads.sort { a,b in
            let da = hypot(a.east,a.north) + (a.width == 2 ? 0 : 60)
            let db = hypot(b.east,b.north) + (b.width == 2 ? 0 : 60)
            return da < db
        }
        return District(version:1, credit:"© OpenStreetMap contributors • https://www.openstreetmap.org/copyright",
                        origin:origin, strips:Array(roads.prefix(700)) + Array(walls.prefix(700)))
    }
}

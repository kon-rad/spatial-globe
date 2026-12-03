import XCTest
@testable import GlobeCore

final class GlobeCoreTests: XCTestCase {
    func event(rev: Int = 1, op: SpatialEvent.Operation = .upsert) -> SpatialEvent {
        SpatialEvent(layer: "test", entity: "one", rev: rev, op: op, observedAt: "2026-12-04T00:00:00Z", geometry: op == .delete ? nil : .point([0, 0]), source: Source(id: "fixture", quality: "synthetic"))
    }
    func testDuplicateAndConflict() throws {
        var state = WorldState()
        let first = event()
        XCTAssertEqual(try state.apply(first), .accepted)
        XCTAssertEqual(try state.apply(first), .duplicate)
        var conflict = first
        conflict.geometry = .point([1, 1])
        XCTAssertThrowsError(try state.apply(conflict))
        XCTAssertEqual(state.events.count, 1)
    }
    func testTombstoneRejectsResurrectionAndRetainsHistory() throws {
        var state = WorldState()
        try state.apply(event(rev: 3, op: .delete))
        XCTAssertEqual(try state.apply(event(rev: 2)), .historical)
        XCTAssertTrue(state.entities.isEmpty)
        try state.apply(event(rev: 4))
        XCTAssertEqual(state.entities.count, 1)
        XCTAssertEqual(state.events.count, 3)
    }
    func testRevisionConflictAndAtomicBatch() throws {
        var state = WorldState()
        let first = event()
        var conflict = event()
        conflict.geometry = .point([10, 10])
        XCTAssertThrowsError(try state.applyBatch([first, conflict]))
        XCTAssertTrue(state.events.isEmpty)
    }
    func testReplayRoundTripAtEveryCursor() throws {
        let events = [event(), event(rev: 3), event(rev: 2), event(rev: 4, op: .delete)]
        let data = try NDJSON.encode(events)
        let decoded = try NDJSON.decode(data)
        XCTAssertEqual(decoded, events)
        var live = WorldState()
        for (index, event) in events.enumerated() {
            try live.apply(event)
            XCTAssertEqual(try Recording.replay(decoded, through: index + 1).entities, live.entities)
        }
    }
    func testValidation() throws {
        var invalid = event()
        invalid.v = 2
        XCTAssertThrowsError(try invalid.validate())
        invalid = event()
        invalid.observedAt = "yesterday"
        XCTAssertThrowsError(try invalid.validate())
        XCTAssertThrowsError(try Geometry.point([181, 0]).validate())
        XCTAssertThrowsError(try Geometry.point([0, .infinity]).validate())
        XCTAssertThrowsError(try Geometry.polygon([[[0, 0], [1, 0], [1, 1], [0, 1]]]).validate())
        try Geometry.polygon([[[0, 0], [1, 0], [1, 1], [0, 0]]]).validate()
    }
    func testGeodesyAxes() throws {
        let greenwich = try Geodesy.globePosition(longitude: 0, latitude: 0)
        XCTAssertEqual(greenwich.z, 0.3, accuracy: 0.0001)
        XCTAssertEqual(try Geodesy.globePosition(longitude: 90, latitude: 0).x, 0.3, accuracy: 0.0001)
        XCTAssertGreaterThan(try Geodesy.globePosition(longitude: 0, latitude: 90).y, 0.29)
        XCTAssertEqual(try Geodesy.globePosition(longitude: -180, latitude: 0).z, try Geodesy.globePosition(longitude: 180, latitude: 0).z)
    }
    func testFileRoundTripAndCorruption() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let events = [event()]
        try Recording.save(events: events, to: url)
        XCTAssertEqual(try Recording.load(from: url), events)
        XCTAssertThrowsError(try NDJSON.decode(Data("{broken}\n".utf8)))
    }
}

import XCTest
@testable import GlobeCore

final class ArenaTests: XCTestCase {
    let center = Place(lat: 3.1579, lon: 101.7123)

    func testSnapshotReplacementAndReplay() throws {
        let data = Data(#"{"time":123,"states":[["abcdef","ABC ",null,0,0,101,3],["123456",null,null,0,0,null,4]]}"#.utf8)
        let first = try Arena.flights(data, near:center, previous:[])
        XCTAssertEqual(first.count,1)
        XCTAssertTrue(try Arena.flights(data, near:center, previous:first).isEmpty)
        let next = try Arena.flights(Data(#"{"time":124,"states":[]}"#.utf8), near:center, previous:first)
        var state = WorldState()
        try state.applyBatch(NDJSON.decode(NDJSON.encode(first + next)))
        XCTAssertTrue(state.entities.isEmpty)
    }

    func testDistrictAtDateLine() throws {
        let data = Data(#"{"elements":[{"tags":{"highway":"footway"},"geometry":[{"lon":179.9999,"lat":0},{"lon":-179.9999,"lat":0}]}]}"#.utf8)
        let district = try District.load(data, origin:Place(lat:0,lon:180))
        XCTAssertEqual(district.strips[0].length,22.264,accuracy:0.01)
        XCTAssertThrowsError(try District.load(data, origin:center))
    }
}

# GlobeCore

Foundation-only Swift package for the first Spatial Globe app and interoperable event files. Requires Swift 6.0 or newer. Supports macOS 14 and visionOS 2 deployment targets. Linux portability is intended and requires a Linux CI result.

## Build and test

Run from this directory.

```sh
swift build
swift test
```

## Create and apply an observation

```swift
import GlobeCore

let event = SpatialEvent(
    layer: "example.rain",
    entity: "gauge-17",
    observedAt: "2026-12-04T03:00:00Z",
    geometry: .point([101.69, 3.14]),
    properties: ["rainMm": .number(2.4)],
    source: Source(id: "example", quality: "synthetic")
)
var state = WorldState()
try state.apply(event)
```

SpatialEvent has public mutable fields and a public initializer. ID defaults to a new UUID, revision to 1, version to 1 and operation to upsert. A delete must omit geometry. Every decoded event must pass validate() before use. WorldState does this automatically.

Geometry supports point, lineString and polygon. Coordinates use longitude then latitude, with optional ellipsoid altitude in metres. Rings must close and contain at least four positions. Validation caps total positions at 10,000 and rejects nonfinite coordinates. JSONValue represents property values using string, number, bool, null, array and object cases.

WorldState.entities maps entityKey to the latest active SpatialEvent. entityKey is length-prefixed to prevent layer/entity collisions. WorldState.events retains accepted history including late observations and tombstones. apply returns accepted, duplicate or historical. Retry the same UUID and content for idempotence. A reused UUID with different content or a new UUID for an existing entity revision fails. Lower unseen revisions enter history without replacing current state. applyBatch validates on a temporary value and commits the whole batch only if all events succeed.

## Record and replay

```swift
try Recording.save(events: state.events, to: fileURL)
let events = try Recording.load(from: fileURL)
let replay = try Recording.replay(events)
let earlier = try Recording.replay(events, through: 1)
```

The foundation recording is UTF-8 NDJSON, one complete SpatialEvent per line in acceptance order. NDJSON.encode and NDJSON.decode work directly on Data. Recording.save atomically replaces a local file. The replay cursor is an event count, from zero through the number of events. Duplicate records have no state effect.

Limits are 1 MiB per line and 64 MiB per file. Files are loaded into memory. This release does not implement the design's segmented, compressed, checksummed archive, durable continuous writer or acceptedAt/cursor envelope. Callers own retention, credential handling and authorization. Never place credentials in event properties.

## Rendering coordinates

Geodesy.ecef(longitude:latitude:altitude:) returns WGS84 Cartesian metres as SIMD3<Double>. Geodesy.globePosition(longitude:latitude:altitude:radius:) returns SIMD3<Float> in RealityKit axes, with +Y north, +Z Greenwich and +X east. Radius defaults to 0.3 metres. Conversion retains Double precision until the scene-space result.

The package has no UI, network client or cloud credentials. It exposes value types suitable for an actor-owned ingestion pipeline.

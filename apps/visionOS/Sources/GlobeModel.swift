import Foundation
import Observation
import GlobeCore
import UniformTypeIdentifiers

struct ObservationPoint: Identifiable, Equatable {
    let id: String
    let title: String
    let latitude: Double
    let longitude: Double
    let source: String
}

@MainActor @Observable
final class GlobeModel {
    var status = "Fetch earthquakes to begin. Recordings stay on this device until exported."
    var busy = false
    var recording = false
    var replaying = false
    var replayFraction = 1.0
    var recordings: [URL] = []
    private var live = WorldState()
    private var displayed = WorldState()
    private var recordedEvents: [SpatialEvent] = []
    private var replayEvents: [SpatialEvent] = []
    private var activeRecording: URL?

    var points: [ObservationPoint] {
        displayed.entities.values.compactMap { event in
            guard case .point(let coordinates) = event.geometry else { return nil }
            let title: String
            if case .string(let value) = event.properties["title"] { title = value } else { title = event.entity }
            return ObservationPoint(id: event.entityKey, title: title, latitude: coordinates[1],
                                    longitude: coordinates[0], source: "\(event.source.id) · \(event.observedAt)")
        }.sorted { $0.id < $1.id }
    }

    init() { refreshRecordings() }

    private var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
    }

    func fetchEarthquakes() async {
        guard !replaying else { return }
        busy = true
        defer { busy = false }
        do {
            let url = URL(string: "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/2.5_day.geojson")!
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  data.count <= 10_000_000 else { throw GlobeError.invalid("USGS response failed or exceeded the size limit") }
            let feed = try JSONDecoder().decode(USGSFeed.self, from: data)
            let events = try feed.features.map { feature in
                guard feature.geometry.coordinates.count >= 2,
                      feature.properties.updated > 0,
                      feature.properties.updated < Double(Int.max) else {
                    throw GlobeError.invalid("USGS observation has invalid coordinates or revision")
                }
                var properties: [String: JSONValue] = ["title": .string(feature.properties.title)]
                if feature.geometry.coordinates.count > 2 {
                    properties["depthKm"] = .number(feature.geometry.coordinates[2])
                }
                return SpatialEvent(layer: "usgs.earthquakes", entity: feature.id,
                             rev: max(1, Int(feature.properties.updated)),
                             observedAt: ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: feature.properties.time / 1000)),
                             geometry: .point(Array(feature.geometry.coordinates.prefix(2))),
                             properties: properties,
                             source: Source(id: "USGS", quality: "observed"))
            }
            // Preserve event IDs for unchanged reports so repeat fetches remain idempotent.
            let stableEvents = events.map { event -> SpatialEvent in
                if let previous = live.entities[event.entityKey], previous.rev == event.rev { return previous }
                return event
            }
            try commit(stableEvents)
            status = "Loaded \(events.count) USGS earthquakes. Reports may be revised."
        } catch { status = "Earthquake update failed: \(error.localizedDescription)" }
    }

    private func commit(_ events: [SpatialEvent]) throws {
        var next = live
        try next.applyBatch(events)
        if recording, let url = activeRecording {
            let nextRecording = recordedEvents + events
            try Recording.save(events: nextRecording, to: url)
            recordedEvents = nextRecording
        }
        live = next
        if !replaying { displayed = live }
    }

    var destination = Place(lat: 3.1579, lon: 101.7123)
    var districtID = UUID()
    var district: District?
    var exportURL: URL?
    var streetIndex = 0
    var walking = false
    private var flightTime = 0

    func loadArena(city: Bool) async {
        guard !busy, !replaying else { return }
        busy = true
        defer { busy = false }
        let center = destination
        let coords = "\(center.lat),\(center.lon)"
        do {
            let query = "[out:json][timeout:10];(way[highway](around:180,\(coords));way[building](around:180,\(coords)););out geom 250;"
            var parts = URLComponents(string: city ? "https://overpass-api.de/api/interpreter" : "https://alphaarena.store/api/flights")!
            parts.queryItems = city ? [.init(name: "data", value: query)] :
                [.init(name: "lat", value: String(center.lat)), .init(name: "lon", value: String(center.lon))]
            var request = URLRequest(url: parts.url!, timeoutInterval: 25)
            request.setValue("SpatialGlobe/1.0 (https://github.com/kon-rad/spatial-globe)", forHTTPHeaderField: "User-Agent")
            let (data,response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 12000000 else { throw URLError(.badServerResponse) }
            guard !replaying else { return }
            if city {
                let block = try await Task.detached { try District.load(data, origin: center) }.value
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("District.json")
                try JSONEncoder().encode(block).write(to: url, options: .atomic)
                districtID = UUID()
                district = block
                streetIndex = 0
                exportURL = url
                status = "District ready. Heights are approximate."
            } else {
                let current = live.entities.values.filter { $0.layer == Arena.layer }
                let batch = try await Task.detached { try Arena.flights(data, near: center, previous: current) }.value
                guard let first = batch.first, first.rev > flightTime else { status = "No newer flight snapshot."; return }
                try commit(batch)
                flightTime = first.rev
                status = "AlphaArena · \(batch.filter { $0.op == .upsert }.count) aircraft · \(first.observedAt)"
            }
        } catch { status = "Could not load \(city ? "streets" : "flights"). \(error.localizedDescription)" }
    }

    func toggleRecording() {
        if recording {
            recording = false
            activeRecording = nil
            status = "Recording saved locally."
            refreshRecordings()
            return
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("session-\(UUID().uuidString).ndjson")
            let events = Array(live.entities.values).sorted { $0.entityKey < $1.entityKey }
            try Recording.save(events: events, to: url)
            recordedEvents = events
            activeRecording = url
            recording = true
            status = "Recording live events locally. Fetch updates to add observations."
        } catch { status = "Could not start recording: \(error.localizedDescription)" }
    }

    func replay(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let events = try Recording.load(from: url)
            var state = WorldState()
            try state.applyBatch(events)
            replayEvents = events
            displayed = state
            replaying = true
            replayFraction = 1
            status = "Replay · \(events.count) events · \(url.lastPathComponent)"
        } catch { status = "Could not open recording: \(error.localizedDescription)" }
    }

    func seek() {
        do {
            var state = WorldState()
            let count = Int((Double(replayEvents.count) * replayFraction).rounded(.down))
            try state.applyBatch(Array(replayEvents.prefix(count)))
            displayed = state
        } catch { status = "Replay failed: \(error.localizedDescription)" }
    }

    func returnToLive() {
        replaying = false
        displayed = live
        status = "Live workspace. Fetch to refresh observations."
    }

    private func refreshRecordings() {
        recordings = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "ndjson" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

private struct USGSFeed: Decodable {
    let features: [Feature]
    struct Feature: Decodable {
        let id: String
        let geometry: Shape
        let properties: Properties
    }
    struct Shape: Decodable { let coordinates: [Double] }
    struct Properties: Decodable {
        let title: String
        let updated: Double
        let time: Double
    }
}

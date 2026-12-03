import Foundation
import Observation
import GlobeCore
import UniformTypeIdentifiers

struct ObservationPoint: Identifiable {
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
            var next = live
            try next.applyBatch(stableEvents)
            if recording, let url = activeRecording {
                let nextRecording = recordedEvents + stableEvents
                try Recording.save(events: nextRecording, to: url)
                recordedEvents = nextRecording
            }
            live = next
            if !replaying { displayed = live }
            status = "Loaded \(events.count) USGS earthquakes. Reports may be revised."
        } catch { status = "Earthquake update failed: \(error.localizedDescription)" }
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
            status = "Recording USGS events locally. Fetch updates to add observations."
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

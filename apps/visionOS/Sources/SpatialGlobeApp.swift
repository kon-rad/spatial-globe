import SwiftUI
import RealityKit
import GlobeCore

@main
struct SpatialGlobeApp: App {
    @State private var model = GlobeModel()

    var body: some SwiftUI.Scene {
        WindowGroup {
            ControlPanel(model: model)
        }
        WindowGroup(id: "globe") {
            GlobeView(model: model)
        }
        .windowStyle(.volumetric)
        .defaultSize(width: 0.8, height: 0.8, depth: 0.8, in: .meters)
    }
}

struct GlobeView: View {
    let model: GlobeModel
    @State private var rotation = 0.0

    var body: some View {
        RealityView { content in
            let root = Entity()
            root.name = "world"
            let earth = ModelEntity(mesh: .generateSphere(radius: 0.26),
                                    materials: [SimpleMaterial(color: .init(red: 0.04, green: 0.18, blue: 0.25, alpha: 1), isMetallic: false)])
            root.addChild(earth)
            content.add(root)
        } update: { content in
            guard let root = content.entities.first else { return }
            root.orientation = simd_quatf(angle: Float(rotation), axis: [0, 1, 0])
            for child in root.children.filter({ $0.name == "observation" }) { child.removeFromParent() }
            for observation in model.points {
                let marker = ModelEntity(mesh: .generateSphere(radius: 0.005),
                                         materials: [UnlitMaterial(color: .orange)])
                marker.name = "observation"
                guard let position = try? Geodesy.globePosition(
                    longitude: observation.longitude, latitude: observation.latitude, radius: 0.265
                ) else { continue }
                marker.position = position
                root.addChild(marker)
            }
        }
        .overlay(alignment: .bottom) {
            HStack {
                Button("Rotate left", systemImage: "arrow.counterclockwise") { rotation -= .pi / 8 }
                Button("Reset") { rotation = 0 }
                Button("Rotate right", systemImage: "arrow.clockwise") { rotation += .pi / 8 }
            }
            .padding()
            .glassBackgroundEffect()
        }
        .accessibilityLabel("Globe showing \(model.points.count) observations. Use the observations list for details.")
    }
}

struct ControlPanel: View {
    @Bindable var model: GlobeModel
    @Environment(\.openWindow) private var openWindow
    @State private var importing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(model.replaying ? "Replay" : "Live workspace").font(.headline)
                    Text(model.status).foregroundStyle(.secondary)
                    Button("Open globe", systemImage: "globe") { openWindow(id: "globe") }
                    Button("Fetch USGS earthquakes", systemImage: "arrow.clockwise") {
                        Task { await model.fetchEarthquakes() }
                    }.disabled(model.busy || model.replaying)
                    Button(model.recording ? "Stop recording" : "Record locally", systemImage: model.recording ? "stop.circle" : "record.circle") {
                        model.toggleRecording()
                    }.disabled(model.replaying)
                    Button("Import event recording", systemImage: "square.and.arrow.down") { importing = true }
                        .disabled(model.recording)
                    if model.replaying {
                        Slider(value: $model.replayFraction, in: 0...1)
                            .onChange(of: model.replayFraction) { _, _ in model.seek() }
                            .accessibilityLabel("Replay position")
                        Button("Return to live") { model.returnToLive() }
                    }
                }
                if !model.recordings.isEmpty {
                    Section("Local recordings") {
                        ForEach(model.recordings, id: \.self) { url in
                            Button(url.deletingPathExtension().lastPathComponent) { model.replay(url) }
                                .disabled(model.recording)
                            ShareLink(item: url) { Label("Export recording", systemImage: "square.and.arrow.up") }
                        }
                    }
                }
                Section("Observations") {
                    ForEach(model.points) { point in
                        VStack(alignment: .leading) {
                            Text(point.title)
                            Text("\(point.latitude, specifier: "%.3f")°, \(point.longitude, specifier: "%.3f")°")
                            Text(point.source).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Data") {
                    Text("Earthquakes from USGS. Depth is kept as a source measurement. Markers are placed on the globe surface.")
                    Link("USGS earthquake information", destination: URL(string: "https://earthquake.usgs.gov")!)
                }
            }
            .navigationTitle("Spatial Globe")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, .data]) { result in
                switch result {
                case .success(let url): model.replay(url)
                case .failure(let error): model.status = error.localizedDescription
                }
            }
        }
        .frame(minWidth: 550, minHeight: 500)
    }
}

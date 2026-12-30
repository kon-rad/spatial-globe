import SwiftUI
import MapKit
import RealityKit
import GlobeCore

struct CityControls: View {
    @Bindable var model: GlobeModel
    @State private var query = "Kuala Lumpur"
    @State private var place = "KLCC"
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openImmersiveSpace) private var enter
    @Environment(\.dismissImmersiveSpace) private var leave

    var body: some View {
        Section("AlphaArena · City explorer") {
            HStack {
                TextField("City or landmark", text: $query)
                Button("Locate") {
                    Task {
                        model.busy = true
                        defer { model.busy = false }
                        let request = MKLocalSearch.Request()
                        request.naturalLanguageQuery = query
                        do {
                            let result = try await MKLocalSearch(request: request).start()
                            guard let item = result.mapItems.first else { throw URLError(.resourceUnavailable) }
                            let c = item.placemark.coordinate
                            model.destination = Place(lat: c.latitude, lon: c.longitude)
                            place = item.name ?? query
                            model.districtID = UUID()
                            model.district = nil
                            model.exportURL = nil
                            model.status = "Confirm the location below before loading."
                        } catch { model.status = "Place unavailable. Try including the country." }
                    }
                }
            }.disabled(model.busy || model.walking || model.replaying)
            Text("\(place) · \(model.destination.lat, specifier: "%.4f"), \(model.destination.lon, specifier: "%.4f")")
            HStack {
                Button("3D city") { openWindow(id:"cityMap") }
                Button("Nearest flights") { Task { await model.loadArena(city: false) } }
                Button("Load district") { Task { await model.loadArena(city: true) } }
            }.disabled(model.busy || model.walking || model.replaying)
            if let district = model.district, !model.replaying {
                HStack {
                    Button("Tabletop") { openWindow(id: "district") }
                    Button(model.walking ? "Exit street" : "Enter street") {
                        Task {
                            if model.walking { await leave(); model.walking = false }
                            else if case .opened = await enter(id: "street") { model.walking = true }
                            else { model.status = "Street view did not open." }
                        }
                    }
                    if let url = model.exportURL { ShareLink("Unreal export", item: url) }
                }.disabled(model.busy)
                if model.walking {
                    let roads = district.strips.prefix { !$0.wall }
                    Button("Previous street") { model.streetIndex = max(0,model.streetIndex - 1) }
                        .disabled(model.streetIndex == 0)
                    Button("Next street") { model.streetIndex = min(roads.count - 1,model.streetIndex + 1) }
                        .disabled(model.streetIndex + 1 >= roads.count)
                    Button("Return to start") { model.streetIndex = 0 }
                }
            }
            Text("Approximate streets and building walls. Select a street in life-size view to move. Use for exploration only.")
            Link("© OpenStreetMap contributors · ODbL", destination: URL(string:"https://www.openstreetmap.org/copyright")!)
        }
    }
}

struct DistrictView: View {
    let model: GlobeModel
    let lifeSize: Bool
    @State private var zoom: Float = 1
    var body: some View {
        RealityView { content in
            let root = Entity()
            content.add(root)
            guard let block = model.district else { return }
            let mesh = MeshResource.generateBox(size: 1)
            for (i,s) in block.strips.enumerated() {
                let color: UIColor = s.wall ? .init(red:0.19,green:0.36,blue:0.48,alpha:1) :
                    (s.width == 2 ? .systemMint : .systemTeal)
                let part = ModelEntity(mesh: mesh, materials: [SimpleMaterial(color:color,isMetallic:false)])
                part.name = String(i)
                part.scale = [Float(s.length),Float(s.height),Float(s.width)]
                part.position = [Float(s.east),Float(s.height/2),-Float(s.north)]
                part.orientation = simd_quatf(angle: Float(s.angle),axis:[0,1,0])
                if lifeSize && !s.wall {
                    part.components.set(InputTargetComponent())
                    part.components.set(CollisionComponent(shapes:[.generateBox(size:[1,1,1])]))
                }
                root.addChild(part)
            }
        } update: { content in
            guard let root = content.entities.first, let block = model.district,
                  block.strips.indices.contains(model.streetIndex) else { return }
            let spawn = block.strips[model.streetIndex]
            let scale: Float = lifeSize ? 1 : 0.0011 * zoom
            root.scale = SIMD3(repeating:scale)
            root.position = [-Float(spawn.east)*scale,lifeSize ? -0.05 : -0.12,Float(spawn.north)*scale]
        }
        .id(model.districtID)
        .gesture(SpatialTapGesture().targetedToAnyEntity().onEnded { hit in
            if lifeSize, let index = Int(hit.entity.name) { model.streetIndex = index }
        })
        .overlay(alignment: .bottom) {
            if !lifeSize {
                HStack {
                    Text("District")
                    Slider(value:$zoom,in:0.5...6)
                    Text("© OpenStreetMap contributors")
                }.padding().glassBackgroundEffect()
            }
        }
    }
}

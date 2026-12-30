import SwiftUI
import RealityKit
import GlobeCore

@MainActor
enum Earth {
    static func make() async throws -> Entity {
        guard let url = Bundle.main.url(forResource: "BlueMarble", withExtension: "jpg") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let texture = try await TextureResource(contentsOf: url)
        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        let earth = ModelEntity(mesh: try surface(), materials: [material])
        earth.components.set(InputTargetComponent())
        earth.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.26)]))
        // Back faces are hidden behind Earth except at the limb.
        for (radius, alpha): (Float, Float) in [(0.2615,0.44),(0.263,0.19),(0.265,0.08)] {
            var glow = UnlitMaterial(color: .cyan)
            glow.faceCulling = .front
            glow.blending = .transparent(opacity: .init(floatLiteral: alpha))
            earth.addChild(ModelEntity(mesh: .generateSphere(radius:radius),materials:[glow]))
        }
        return earth
    }

    private static func surface() throws -> MeshResource {
        let cols = 256, rows = 128
        var positions = [SIMD3<Float>]()
        var uv = [SIMD2<Float>]()
        var indices = [UInt32]()
        // Match Geodesy.globePosition, including WGS84 flattening.
        // Split the antimeridian so no triangle interpolates across the whole map.
        for y in 0...rows {
            let v = Double(y) / Double(rows)
            for x in 0...cols {
                let u = Double(x) / Double(cols)
                positions.append(try Geodesy.globePosition(longitude:u*360-180, latitude:v*180-90, radius:0.26))
                uv.append([Float(u),Float(v)])
                if x < cols && y < rows {
                    let a = UInt32(y*(cols+1)+x), b = a + UInt32(cols+1)
                    if y > 0 { indices += [a,a+1,b] }
                    if y < rows-1 { indices += [a+1,b+1,b] }
                }
            }
        }
        var mesh = MeshDescriptor(name:"WGS84")
        mesh.positions = .init(positions)
        mesh.textureCoordinates = .init(uv)
        mesh.primitives = .triangles(indices)
        return try MeshResource.generate(from:[mesh])
    }
}

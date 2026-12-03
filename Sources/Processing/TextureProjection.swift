import simd

struct TexturedMesh: Equatable {
    struct Group: Equatable {
        var keyframe: Int?
        var indices: [UInt32]
    }

    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var groups: [Group] = []
}

enum TextureProjection {
    static func assign(_ mesh: MeshData, cameras: [PinholeCamera], depthRange: ClosedRange<Float>,
                       isVisible: (Int, SIMD3<Float>) -> Bool = { _, _ in true }) -> [Int?] {
        (0..<mesh.indices.count / 3).map { face in
            let corners = (0..<3).map { mesh.positions[Int(mesh.indices[face * 3 + $0])] }
            let center = (corners[0] + corners[1] + corners[2]) / 3
            let cross = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            guard simd_length_squared(cross) > 0 else { return nil }
            let normal = simd_normalize(cross)
            var best: (index: Int, score: Float)?
            for (index, camera) in cameras.enumerated() {
                let toCamera = camera.position - center
                let distance = simd_length(toCamera)
                let facing = simd_dot(normal, toCamera / distance)
                guard facing > 0.2, corners.allSatisfy({ camera.project($0).map { depthRange.contains($0.depth) } ?? false }) else { continue }
                let score = facing / distance
                if score > (best?.score ?? 0), isVisible(index, center) { best = (index, score) }
            }
            return best?.index
        }
    }

    static func build(_ mesh: MeshData, assignment: [Int?], cameras: [PinholeCamera]) -> TexturedMesh {
        var result = TexturedMesh()
        var groupIndex: [Int?: Int] = [:]
        for (face, keyframe) in assignment.enumerated() {
            let group: Int
            if let existing = groupIndex[keyframe] {
                group = existing
            } else {
                group = result.groups.count
                groupIndex[keyframe] = group
                result.groups.append(TexturedMesh.Group(keyframe: keyframe, indices: []))
            }
            for k in 0..<3 {
                let vertex = Int(mesh.indices[face * 3 + k])
                let position = mesh.positions[vertex]
                var uv = SIMD2<Float>(0, 0)
                if let keyframe, let hit = cameras[keyframe].project(position) {
                    uv = SIMD2(hit.pixel.x / cameras[keyframe].imageSize.x, 1 - hit.pixel.y / cameras[keyframe].imageSize.y)
                }
                result.groups[group].indices.append(UInt32(result.positions.count))
                result.positions.append(position)
                result.normals.append(vertex < mesh.normals.count ? mesh.normals[vertex] : .zero)
                result.uvs.append(uv)
            }
        }
        return result
    }
}

enum Gravity {
    // ARKit camera axes follow the landscape-right sensor; CoreMotion device axes follow portrait.
    static func inDeviceFrame(cameraTransform: simd_float4x4) -> SIMD3<Double> {
        let camera = simd_float3x3(cameraTransform).transpose * SIMD3<Float>(0, -1, 0)
        return SIMD3(Double(camera.y), Double(-camera.x), Double(camera.z))
    }
}

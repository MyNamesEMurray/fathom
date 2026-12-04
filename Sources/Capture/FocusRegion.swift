import simd

struct FocusRegion: Codable, Equatable {
    var center: SIMD3<Float>
    var radius: Float = 0.3
    var below: Float = 0.3
    var above: Float = 0.6

    func contains(_ point: SIMD3<Float>) -> Bool {
        let offset = point - center
        return simd_length(SIMD2(offset.x, offset.z)) <= radius && offset.y >= -below && offset.y <= above
    }

    func crop(_ mesh: MeshData) -> MeshData {
        var result = MeshData(positions: mesh.positions, normals: mesh.normals)
        let hasClasses = mesh.faceClasses.count == mesh.indices.count / 3
        for face in 0..<mesh.indices.count / 3 {
            let corners = mesh.indices[face * 3..<face * 3 + 3]
            guard corners.allSatisfy({ contains(mesh.positions[Int($0)]) }) else { continue }
            result.indices += corners
            if hasClasses { result.faceClasses.append(mesh.faceClasses[face]) }
        }
        return MeshCleanup.compact(result)
    }
}

enum ModelScale {
    static func estimate(reference: [Int: SIMD3<Float>], model: [Int: SIMD3<Float>]) -> Float? {
        let ids = reference.keys.filter { model[$0] != nil }.sorted()
        var ratios: [Float] = []
        for (n, a) in ids.enumerated() {
            for b in ids[(n + 1)...] {
                let modelDistance = simd_distance(model[a]!, model[b]!)
                let realDistance = simd_distance(reference[a]!, reference[b]!)
                if modelDistance > 1e-4, realDistance > 0.02 { ratios.append(realDistance / modelDistance) }
            }
        }
        guard !ratios.isEmpty else { return nil }
        return ratios.sorted()[ratios.count / 2]
    }
}

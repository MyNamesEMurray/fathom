import simd

struct PinholeCamera: Equatable {
    var transform: simd_float4x4
    var intrinsics: simd_float3x3
    var imageSize: SIMD2<Float>

    var position: SIMD3<Float> { KeyframeSelector.position(transform) }

    func project(_ world: SIMD3<Float>) -> (pixel: SIMD2<Float>, depth: Float)? {
        let local = transform.inverse * SIMD4(world, 1)
        let depth = -local.z
        guard depth > 0 else { return nil }
        let u = intrinsics[0][0] * local.x / depth + intrinsics[2][0]
        let v = -intrinsics[1][1] * local.y / depth + intrinsics[2][1]
        guard u >= 0, v >= 0, u < imageSize.x, v < imageSize.y else { return nil }
        return (SIMD2(u, v), depth)
    }

    func sees(_ point: SIMD3<Float>, normal: SIMD3<Float>, depthRange: ClosedRange<Float>, minFacing: Float = 0.17) -> Bool {
        guard let hit = project(point), depthRange.contains(hit.depth) else { return false }
        guard simd_length_squared(normal) > 0 else { return true }
        return simd_dot(simd_normalize(normal), simd_normalize(position - point)) >= minFacing
    }
}

struct CoverageGrid {
    let voxelSize: Float
    private(set) var counts: [SIMD3<Int32>: UInt16] = [:]

    init(voxelSize: Float) {
        self.voxelSize = voxelSize
    }

    func key(_ point: SIMD3<Float>) -> SIMD3<Int32> {
        SIMD3<Int32>((point / voxelSize).rounded(.down))
    }

    func views(at point: SIMD3<Float>) -> Int {
        Int(counts[key(point)] ?? 0)
    }

    mutating func record(camera: PinholeCamera, points: [SIMD3<Float>], normals: [SIMD3<Float>], depthRange: ClosedRange<Float>) {
        var seen = Set<SIMD3<Int32>>()
        for (i, point) in points.enumerated() where camera.sees(point, normal: Self.normal(normals, i), depthRange: depthRange) {
            seen.insert(key(point))
        }
        for voxel in seen {
            counts[voxel, default: 0] &+= 1
        }
    }

    func gain(camera: PinholeCamera, points: [SIMD3<Float>], normals: [SIMD3<Float>], depthRange: ClosedRange<Float>, targetViews: Int) -> Double? {
        var visible = 0, under = 0
        for (i, point) in points.enumerated() where camera.sees(point, normal: Self.normal(normals, i), depthRange: depthRange) {
            visible += 1
            if views(at: point) < targetViews { under += 1 }
        }
        return visible == 0 ? nil : Double(under) / Double(visible)
    }

    private static func normal(_ normals: [SIMD3<Float>], _ i: Int) -> SIMD3<Float> {
        i < normals.count ? normals[i] : .zero
    }
}

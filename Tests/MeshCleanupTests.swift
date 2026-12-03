import Testing
import simd
@testable import Fathom

private func grid(_ n: Int, offset: SIMD3<Float> = .zero, skip: Set<Int> = []) -> MeshData {
    var mesh = MeshData()
    for y in 0...n {
        for x in 0...n { mesh.positions.append(offset + SIMD3(Float(x), Float(y), 0)) }
    }
    for y in 0..<n {
        for x in 0..<n where !skip.contains(y * n + x) {
            let a = UInt32(y * (n + 1) + x), b = a + 1, c = a + UInt32(n + 1), d = c + 1
            mesh.indices += [a, b, d, a, d, c]
        }
    }
    return mesh
}

struct MeshCleanupTests {
    @Test func weldMergesDuplicateVertices() {
        let mesh = MeshData.merged([grid(1), grid(1, offset: SIMD3(1, 0, 0))])
        let welded = MeshCleanup.weld(mesh, tolerance: 0.001)
        #expect(mesh.positions.count == 8)
        #expect(welded.positions.count == 6)
        #expect(welded.indices.count == mesh.indices.count)
    }

    @Test func removesSmallFloaters() {
        let mesh = MeshData.merged([grid(10), grid(1, offset: SIMD3(50, 0, 0))])
        let cleaned = MeshCleanup.removeFloaters(mesh, minFraction: 0.05, minFaces: 200)
        #expect(cleaned.indices.count == 10 * 10 * 6)
    }

    @Test func fillsSmallHolesOnly() {
        let holed = grid(6, skip: [3 * 6 + 3])
        #expect(MeshCleanup.boundaryLoops(holed).count == 2)
        let filled = MeshCleanup.fillHoles(holed, maxEdges: 8)
        #expect(MeshCleanup.boundaryLoops(filled).count == 1)
        #expect(filled.indices.count == holed.indices.count + 4 * 3)
    }

    @Test func smoothingKeepsBoundaryAndFlattensBumps() {
        var mesh = grid(4)
        mesh.positions[12].z = 1
        let smoothed = MeshCleanup.smooth(mesh, iterations: 1, factor: 0.5)
        #expect(smoothed.positions[12].z < 1)
        #expect(smoothed.positions[0] == mesh.positions[0])
    }

    @Test func cleanProducesNormalsAndDropsUnusedVertices() {
        let cleaned = MeshCleanup.clean(MeshData.merged([grid(10), grid(1, offset: SIMD3(50, 0, 0))]))
        #expect(cleaned.positions.count == 121)
        #expect(cleaned.normals.count == cleaned.positions.count)
        #expect(abs(abs(cleaned.normals[60].z) - 1) < 1e-4)
    }
}

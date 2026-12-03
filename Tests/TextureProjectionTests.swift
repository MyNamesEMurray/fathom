import Testing
import simd
@testable import Fathom

private func camera(at position: SIMD3<Float>) -> PinholeCamera {
    var transform = matrix_identity_float4x4
    transform.columns.3 = SIMD4(position, 1)
    return PinholeCamera(transform: transform,
                         intrinsics: simd_float3x3(SIMD3(500, 0, 0), SIMD3(0, 500, 0), SIMD3(320, 240, 1)),
                         imageSize: SIMD2(640, 480))
}

private var quad: MeshData {
    MeshData(positions: [SIMD3(-0.1, -0.1, -1), SIMD3(0.1, -0.1, -1), SIMD3(0.1, 0.1, -1), SIMD3(-0.1, 0.1, -1)],
                            indices: [0, 1, 2, 0, 2, 3])
}

struct TextureProjectionTests {
    @Test func picksClosestFacingCamera() {
        let cameras = [camera(at: SIMD3(0, 0, 1)), camera(at: SIMD3(0, 0, 0.5)), camera(at: SIMD3(0, 0, -3))]
        #expect(TextureProjection.assign(quad, cameras: cameras, depthRange: 0.1...5) == [1, 1])
        #expect(TextureProjection.assign(quad, cameras: cameras, depthRange: 0.1...5) { index, _ in index != 1 } == [0, 0])
        #expect(TextureProjection.assign(quad, cameras: [cameras[2]], depthRange: 0.1...5) == [nil, nil])
    }

    @Test func buildsUVsInImageSpace() {
        let mesh = TextureProjection.build(quad, assignment: [0, nil], cameras: [camera(at: .zero)])
        #expect(mesh.positions.count == 6)
        #expect(mesh.groups.map(\.keyframe) == [0, nil])
        #expect(abs(mesh.uvs[0].x - 270.0 / 640) < 1e-5)
        #expect(abs(mesh.uvs[0].y - (1 - 290.0 / 480)) < 1e-5)
        #expect(mesh.uvs[3] == .zero)
    }

    @Test func gravityInDeviceAxes() {
        #expect(Gravity.inDeviceFrame(cameraTransform: matrix_identity_float4x4) == SIMD3(-1, 0, 0))
        let portrait = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3(0, 0, 1)))
        let g = Gravity.inDeviceFrame(cameraTransform: portrait)
        #expect(abs(g.x) < 1e-6 && abs(g.y + 1) < 1e-6 && abs(g.z) < 1e-6)
    }

    @Test func writesOBJAndMTL() {
        let mesh = TextureProjection.build(quad, assignment: [2, nil], cameras: [camera(at: .zero), camera(at: .zero), camera(at: .zero)])
        let obj = OBJWriter.obj(mesh, materialLibrary: "model.mtl")
        #expect(obj.hasPrefix("mtllib model.mtl\n"))
        #expect(obj.contains("usemtl keyframe2\nf 1/1/1 2/2/2 3/3/3\nusemtl untextured\nf 4/4/4 5/5/5 6/6/6\n"))
        let mtl = OBJWriter.mtl(mesh) { "frame-\($0).jpg" }
        #expect(mtl.contains("newmtl keyframe2"))
        #expect(mtl.contains("map_Kd frame-2.jpg"))
        #expect(mtl.contains("newmtl untextured"))
    }
}

struct DepthSamplerTests {
    @Test func hidesPointsBehindSensedSurface() {
        var sampler = DepthSampler(camera: camera(at: .zero), depths: [Float](repeating: 1, count: 640 * 480))
        sampler.tolerance = 0.05
        #expect(sampler.isVisible(SIMD3(0, 0, -1.02)))
        #expect(!sampler.isVisible(SIMD3(0, 0, -1.5)))
        #expect(!sampler.isVisible(SIMD3(0, 0, 1)))
        #expect(DepthSampler(camera: camera(at: .zero), depths: [Float](repeating: 0, count: 640 * 480)).isVisible(SIMD3(0, 0, -3)))
    }
}

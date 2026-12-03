import Foundation
import Testing
import simd
@testable import Fathom

private func pose(yawDegrees: Float = 0, at position: SIMD3<Float> = .zero) -> simd_float4x4 {
    var m = simd_float4x4(simd_quatf(angle: yawDegrees * .pi / 180, axis: SIMD3(0, 1, 0)))
    m.columns.3 = SIMD4(position, 1)
    return m
}

private var camera: PinholeCamera {
    PinholeCamera(
    transform: matrix_identity_float4x4,
    intrinsics: simd_float3x3(SIMD3(500, 0, 0), SIMD3(0, 500, 0), SIMD3(320, 240, 1)),
    imageSize: SIMD2(640, 480))
}

struct KeyframeSelectorTests {
    let policy = CapturePolicy.forMode(.object)

    func evaluate(_ s: KeyframeSelector, time: Double = 10, tracking: Bool = true, speed: Float = 0,
                  sharpness: Double = 100, pose p: simd_float4x4 = pose(), gain: Double? = nil) -> KeyframeVerdict {
        s.evaluate(time: time, trackingNormal: tracking, linearSpeed: speed, angularSpeed: 0, sharpness: sharpness, pose: p, gain: gain)
    }

    @Test func firstFrameAccepted() {
        #expect(evaluate(KeyframeSelector(policy: policy)) == .accept)
    }

    @Test func rejectsBadTrackingAndMotion() {
        let s = KeyframeSelector(policy: policy)
        #expect(evaluate(s, tracking: false) == .tracking)
        #expect(evaluate(s, speed: 1) == .motion)
    }

    @Test func rejectsRedundantAndTooSoon() {
        var s = KeyframeSelector(policy: policy)
        s.accept(pose: pose(), time: 10)
        #expect(evaluate(s, time: 10.1, pose: pose(yawDegrees: 30)) == .tooSoon)
        #expect(evaluate(s, time: 11, pose: pose(yawDegrees: 3)) == .redundant)
        #expect(evaluate(s, time: 11, pose: pose(yawDegrees: 30)) == .accept)
        #expect(evaluate(s, time: 11, pose: pose(at: SIMD3(0.5, 0, 0))) == .accept)
    }

    @Test func rejectsBlurRelativeToRecentFrames() {
        var s = KeyframeSelector(policy: policy)
        #expect(evaluate(s, sharpness: 1) == .accept)
        for _ in 0..<10 { s.noteSharpness(100) }
        #expect(evaluate(s, sharpness: 50) == .blur)
        #expect(evaluate(s, sharpness: 90) == .accept)
    }

    @Test func rejectsLowGainOnlyAfterFirstKeyframe() {
        var s = KeyframeSelector(policy: policy)
        #expect(evaluate(s, gain: 0) == .accept)
        s.accept(pose: pose(), time: 0)
        #expect(evaluate(s, pose: pose(yawDegrees: 40), gain: 0.01) == .noGain)
        #expect(evaluate(s, pose: pose(yawDegrees: 40), gain: 0.5) == .accept)
        #expect(evaluate(s, pose: pose(yawDegrees: 40), gain: nil) == .accept)
    }
}

struct MotionMeterTests {
    @Test func measuresSpeeds() {
        var m = MotionMeter()
        m.smoothing = 1
        m.update(pose: pose(), time: 0)
        m.update(pose: pose(yawDegrees: 90, at: SIMD3(1, 0, 0)), time: 2)
        #expect(abs(m.linearSpeed - 0.5) < 1e-4)
        #expect(abs(m.angularSpeed - .pi / 4) < 1e-4)
    }
}

struct SharpnessTests {
    func score(_ pixels: [UInt8], size: Int) -> Double {
        pixels.withUnsafeBytes { Sharpness.laplacianVariance(luma: $0, width: size, height: size, rowBytes: size, step: 1) }
    }

    @Test func blurLowersScore() {
        let size = 32
        let sharp = (0..<size * size).map { i in UInt8((i / size + i % size) % 2 == 0 ? 0 : 255) }
        let soft = (0..<size * size).map { i in UInt8((i / size + i % size) % 2 == 0 ? 100 : 155) }
        let flat = [UInt8](repeating: 128, count: size * size)
        #expect(score(flat, size: size) == 0)
        #expect(score(sharp, size: size) > score(soft, size: size))
        #expect(score(soft, size: size) > 0)
    }
}

struct CoverageTests {
    @Test func projectsLikeARKit() throws {
        let center = try #require(camera.project(SIMD3(0, 0, -1)))
        #expect(center.pixel == SIMD2(320, 240))
        #expect(center.depth == 1)
        let rightUp = try #require(camera.project(SIMD3(0.1, 0.1, -1)))
        #expect(abs(rightUp.pixel.x - 370) < 1e-3)
        #expect(abs(rightUp.pixel.y - 190) < 1e-3)
        #expect(camera.project(SIMD3(0, 0, 1)) == nil)
        #expect(camera.project(SIMD3(5, 0, -1)) == nil)
    }

    @Test func seesOnlyFacingSurfacesInRange() {
        let p = SIMD3<Float>(0, 0, -1)
        #expect(camera.sees(p, normal: SIMD3(0, 0, 1), depthRange: 0.2...2))
        #expect(!camera.sees(p, normal: SIMD3(0, 0, -1), depthRange: 0.2...2))
        #expect(!camera.sees(p, normal: .zero, depthRange: 2...3))
        #expect(camera.sees(p, normal: .zero, depthRange: 0.2...2))
    }

    @Test func gainDropsAsViewsAccumulate() throws {
        var grid = CoverageGrid(voxelSize: 0.05)
        let points = (0..<10).map { SIMD3<Float>(Float($0) * 0.06 - 0.3, 0, -1) }
        #expect(try #require(grid.gain(camera: camera, points: points, normals: [], depthRange: 0.2...2, targetViews: 2)) == 1)
        grid.record(camera: camera, points: points, normals: [], depthRange: 0.2...2)
        #expect(grid.views(at: points[0]) == 1)
        grid.record(camera: camera, points: points, normals: [], depthRange: 0.2...2)
        #expect(try #require(grid.gain(camera: camera, points: points, normals: [], depthRange: 0.2...2, targetViews: 2)) == 0)
        #expect(grid.gain(camera: camera, points: [SIMD3(0, 0, 5)], normals: [], depthRange: 0.2...2, targetViews: 2) == nil)
    }
}

struct MeshDataTests {
    let mesh = MeshData(positions: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)],
                        normals: [SIMD3(0, 0, 1), SIMD3(0, 0, 1), SIMD3(0, 0, 1)],
                        indices: [0, 1, 2], faceClasses: [3])

    @Test func roundTrips() throws {
        let data = mesh.encoded()
        #expect(data.count == 4 + 16 + 36 + 36 + 12 + 1)
        #expect(try MeshData(decoding: data) == mesh)
        #expect(throws: MeshData.DecodeError.self) { try MeshData(decoding: data.prefix(20)) }
        #expect(throws: MeshData.DecodeError.self) { try MeshData(decoding: Data("nope".utf8)) }
    }

    @Test func mergeOffsetsIndices() {
        let merged = MeshData.merged([mesh, mesh])
        #expect(merged.positions.count == 6)
        #expect(merged.indices == [0, 1, 2, 3, 4, 5])
        #expect(merged.faceClasses == [3, 3])
    }
}

struct ScanManifestTests {
    @Test func cameraRecordRoundTrips() throws {
        let posed = PinholeCamera(transform: pose(yawDegrees: 33, at: SIMD3(1, 2, 3)), intrinsics: camera.intrinsics, imageSize: camera.imageSize)
        let record = CameraRecord(posed)
        #expect(record.pinhole == posed)
        let manifest = ScanManifest(id: UUID(), created: Date(timeIntervalSince1970: 0), mode: .room,
                                    keyframes: [KeyframeRecord(index: 0, time: 1, image: "k0.heic", camera: record, depth: nil, sharpness: 2)])
        let decoded = try JSONDecoder().decode(ScanManifest.self, from: JSONEncoder().encode(manifest))
        #expect(decoded == manifest)
    }
}

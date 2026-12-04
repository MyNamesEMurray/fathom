import Foundation
import simd

struct ScanManifest: Codable, Equatable {
    var id: UUID
    var created: Date
    var mode: ScanMode
    var focus: FocusRegion?
    var keyframes: [KeyframeRecord] = []
}

struct KeyframeRecord: Codable, Equatable {
    var index: Int
    var time: Double
    var image: String
    var camera: CameraRecord
    var depth: DepthRecord?
    var sharpness: Double
}

struct DepthRecord: Codable, Equatable {
    var file: String
    var confidence: String?
    var camera: CameraRecord
}

struct CameraRecord: Codable, Equatable {
    var transform: [Float]
    var intrinsics: [Float]
    var width: Int
    var height: Int

    init(_ camera: PinholeCamera) {
        transform = (0..<4).flatMap { c in (0..<4).map { r in camera.transform[c][r] } }
        intrinsics = (0..<3).flatMap { c in (0..<3).map { r in camera.intrinsics[c][r] } }
        width = Int(camera.imageSize.x)
        height = Int(camera.imageSize.y)
    }

    var pinhole: PinholeCamera {
        var t = simd_float4x4()
        var k = simd_float3x3()
        for c in 0..<4 { for r in 0..<4 { t[c][r] = transform[c * 4 + r] } }
        for c in 0..<3 { for r in 0..<3 { k[c][r] = intrinsics[c * 3 + r] } }
        return PinholeCamera(transform: t, intrinsics: k, imageSize: SIMD2(Float(width), Float(height)))
    }
}

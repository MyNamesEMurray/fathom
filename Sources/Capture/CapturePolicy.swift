import Foundation

enum ScanMode: String, Codable, CaseIterable, Sendable {
    case object
    case room
}

struct CapturePolicy {
    var minAngle: Float
    var minTranslation: Float
    var minInterval: Double
    var maxLinearSpeed: Float
    var maxAngularSpeed: Float
    var minRelativeSharpness: Double
    var minGain: Double
    var targetViews: Int
    var depthRange: ClosedRange<Float>
    var voxelSize: Float

    static func forMode(_ mode: ScanMode) -> CapturePolicy {
        switch mode {
        case .object:
            CapturePolicy(minAngle: 10 * .pi / 180, minTranslation: 0.08, minInterval: 0.4,
                          maxLinearSpeed: 0.3, maxAngularSpeed: 50 * .pi / 180,
                          minRelativeSharpness: 0.75, minGain: 0.1, targetViews: 3,
                          depthRange: 0.15...2.0, voxelSize: 0.02)
        case .room:
            CapturePolicy(minAngle: 15 * .pi / 180, minTranslation: 0.35, minInterval: 0.4,
                          maxLinearSpeed: 0.7, maxAngularSpeed: 70 * .pi / 180,
                          minRelativeSharpness: 0.75, minGain: 0.1, targetViews: 3,
                          depthRange: 0.3...5.0, voxelSize: 0.08)
        }
    }
}

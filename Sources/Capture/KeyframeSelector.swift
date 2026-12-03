import simd

enum KeyframeVerdict: Equatable, Sendable {
    case accept
    case tracking
    case motion
    case tooSoon
    case redundant
    case blur
    case noGain
}

struct KeyframeSelector {
    let policy: CapturePolicy
    private(set) var poses: [simd_float4x4] = []
    private var lastTime = -Double.infinity
    private var recentSharpness: [Double] = []
    private let sharpnessWindow = 30
    private let minSharpnessSamples = 5

    init(policy: CapturePolicy) {
        self.policy = policy
    }

    mutating func noteSharpness(_ value: Double) {
        recentSharpness.append(value)
        if recentSharpness.count > sharpnessWindow {
            recentSharpness.removeFirst(recentSharpness.count - sharpnessWindow)
        }
    }

    var sharpnessBaseline: Double? {
        guard recentSharpness.count >= minSharpnessSamples else { return nil }
        let sorted = recentSharpness.sorted()
        return sorted[sorted.count / 2]
    }

    func evaluate(time: Double, trackingNormal: Bool, linearSpeed: Float, angularSpeed: Float,
                  sharpness: Double, pose: simd_float4x4, gain: Double?) -> KeyframeVerdict {
        guard trackingNormal else { return .tracking }
        guard linearSpeed <= policy.maxLinearSpeed, angularSpeed <= policy.maxAngularSpeed else { return .motion }
        guard time - lastTime >= policy.minInterval else { return .tooSoon }
        guard isNovel(pose) else { return .redundant }
        if let baseline = sharpnessBaseline, sharpness < baseline * policy.minRelativeSharpness { return .blur }
        if !poses.isEmpty, let gain, gain < policy.minGain { return .noGain }
        return .accept
    }

    mutating func accept(pose: simd_float4x4, time: Double) {
        poses.append(pose)
        lastTime = time
    }

    func isNovel(_ pose: simd_float4x4) -> Bool {
        let forward = Self.forward(pose)
        let position = Self.position(pose)
        return !poses.contains { kept in
            let cosine = min(max(simd_dot(forward, Self.forward(kept)), -1), 1)
            return acos(cosine) < policy.minAngle && simd_distance(position, Self.position(kept)) < policy.minTranslation
        }
    }

    static func forward(_ pose: simd_float4x4) -> SIMD3<Float> {
        -simd_normalize(SIMD3(pose.columns.2.x, pose.columns.2.y, pose.columns.2.z))
    }

    static func position(_ pose: simd_float4x4) -> SIMD3<Float> {
        SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z)
    }
}

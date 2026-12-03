import simd

struct MotionMeter {
    private var last: (pose: simd_float4x4, time: Double)?
    private(set) var linearSpeed: Float = 0
    private(set) var angularSpeed: Float = 0
    var smoothing: Float = 0.3

    mutating func update(pose: simd_float4x4, time: Double) {
        defer { last = (pose, time) }
        guard let last, time > last.time else { return }
        let dt = Float(time - last.time)
        let distance = simd_distance(KeyframeSelector.position(pose), KeyframeSelector.position(last.pose))
        let angle = Self.rotationAngle(from: last.pose, to: pose)
        linearSpeed += smoothing * (distance / dt - linearSpeed)
        angularSpeed += smoothing * (angle / dt - angularSpeed)
    }

    static func rotationAngle(from a: simd_float4x4, to b: simd_float4x4) -> Float {
        let ra = simd_float3x3(a), rb = simd_float3x3(b)
        let relative = ra.transpose * rb
        let trace = relative[0][0] + relative[1][1] + relative[2][2]
        return acos(min(max((trace - 1) / 2, -1), 1))
    }
}

extension simd_float3x3 {
    init(_ m: simd_float4x4) {
        self.init(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z),
                  SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                  SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
    }
}

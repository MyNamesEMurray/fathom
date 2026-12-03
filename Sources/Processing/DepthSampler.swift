import Foundation
import simd

struct DepthSampler {
    let camera: PinholeCamera
    let depths: [Float]
    var tolerance: Float = 0.05

    init(camera: PinholeCamera, depths: [Float]) {
        self.camera = camera
        self.depths = depths
    }

    init?(record: DepthRecord?, directory: URL) {
        guard let record, let data = try? Data(contentsOf: directory.appending(path: record.file)),
              data.count == record.camera.width * record.camera.height * MemoryLayout<Float>.size
        else { return nil }
        self.init(camera: record.camera.pinhole, depths: data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
    }

    func isVisible(_ point: SIMD3<Float>) -> Bool {
        guard let hit = camera.project(point) else { return false }
        let sensed = depths[Int(hit.pixel.y) * Int(camera.imageSize.x) + Int(hit.pixel.x)]
        return !(sensed.isFinite && sensed > 0) || hit.depth <= sensed + tolerance
    }
}

import Testing
import simd
@testable import Fathom

struct FocusRegionTests {
    let region = FocusRegion(center: SIMD3(0, 1, -1))

    @Test func containsOnlyNearbyPoints() {
        #expect(region.contains(SIMD3(0.1, 1.2, -1)))
        #expect(!region.contains(SIMD3(0, 1, -2)))
        #expect(!region.contains(SIMD3(0, 0.5, -1)))
        #expect(!region.contains(SIMD3(0, 1.7, -1)))
    }

    @Test func cropKeepsFacesInside() {
        let mesh = MeshData(positions: [SIMD3(0, 1, -1), SIMD3(0.1, 1, -1), SIMD3(0, 1.1, -1), SIMD3(0, 1, -3), SIMD3(0.1, 1, -3), SIMD3(0, 1.1, -3)],
                            indices: [0, 1, 2, 3, 4, 5], faceClasses: [1, 2])
        let cropped = region.crop(mesh)
        #expect(cropped.positions.count == 3)
        #expect(cropped.indices == [0, 1, 2])
        #expect(cropped.faceClasses == [1])
    }

    @Test func scaleFromCameraPositions() throws {
        let real: [Int: SIMD3<Float>] = [0: SIMD3(0, 0, 0), 1: SIMD3(0.3, 0, 0), 2: SIMD3(0, 0.3, 0.3), 3: SIMD3(1, 1, 1)]
        let model = real.filter { $0.key != 3 }.mapValues { $0 / 3 + SIMD3(5, 5, 5) }
        #expect(abs(try #require(ModelScale.estimate(reference: real, model: model)) - 3) < 1e-4)
        #expect(ModelScale.estimate(reference: real, model: [0: .zero]) == nil)
    }
}

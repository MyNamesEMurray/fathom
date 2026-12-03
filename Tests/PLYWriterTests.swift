import Foundation
import Testing
@testable import Fathom

struct PLYWriterTests {
    @Test func writesHeaderAndBinaryBody() throws {
        let mesh = MeshData(positions: [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0)],
                            normals: [SIMD3(0, 0, 1), SIMD3(0, 0, 1), SIMD3(0, 0, 1)], indices: [0, 1, 2])
        let data = PLYWriter.ply(mesh)
        let end = try #require(data.range(of: Data("end_header\n".utf8)))
        let header = String(decoding: data[..<end.upperBound], as: UTF8.self)
        #expect(header.contains("element vertex 3\n"))
        #expect(header.contains("property float nx\n"))
        #expect(header.contains("element face 1\n"))
        #expect(data.count - end.upperBound == 3 * 6 * 4 + 1 + 3 * 4)
        let firstX = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: end.upperBound + 12, as: Float.self) }
        #expect(firstX == 0)
        let secondX = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: end.upperBound + 24, as: Float.self) }
        #expect(secondX == 1)
    }
}

import Foundation
import simd

struct MeshData: Equatable {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []
    var faceClasses: [UInt8] = []

    enum DecodeError: Error {
        case badHeader
        case truncated
    }

    private static let magic = Data("FMS1".utf8)

    func encoded() -> Data {
        var data = Self.magic
        for count in [positions.count, normals.count, indices.count, faceClasses.count] {
            Self.append(UInt32(count), to: &data)
        }
        for vectors in [positions, normals] {
            for v in vectors {
                Self.append(v.x, to: &data)
                Self.append(v.y, to: &data)
                Self.append(v.z, to: &data)
            }
        }
        indices.withUnsafeBytes { data.append(contentsOf: $0) }
        data.append(contentsOf: faceClasses)
        return data
    }

    init(positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt32] = [], faceClasses: [UInt8] = []) {
        self.positions = positions
        self.normals = normals
        self.indices = indices
        self.faceClasses = faceClasses
    }

    init(decoding data: Data) throws {
        guard data.prefix(4) == Self.magic else { throw DecodeError.badHeader }
        var reader = Reader(data: data, offset: 4)
        let counts = try (0..<4).map { _ in Int(try reader.read(UInt32.self)) }
        positions = try (0..<counts[0]).map { _ in try reader.vector() }
        normals = try (0..<counts[1]).map { _ in try reader.vector() }
        indices = try (0..<counts[2]).map { _ in try reader.read(UInt32.self) }
        faceClasses = try (0..<counts[3]).map { _ in try reader.read(UInt8.self) }
    }

    static func merged(_ parts: [MeshData]) -> MeshData {
        var result = MeshData()
        for part in parts {
            let base = UInt32(result.positions.count)
            result.positions += part.positions
            result.normals += part.normals
            result.indices += part.indices.map { $0 + base }
            result.faceClasses += part.faceClasses
        }
        return result
    }

    private static func append<T>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
    }

    private struct Reader {
        let data: Data
        var offset: Int

        mutating func read<T>(_: T.Type) throws -> T {
            let size = MemoryLayout<T>.size
            guard offset + size <= data.count else { throw DecodeError.truncated }
            let value = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) }
            offset += size
            return value
        }

        mutating func vector() throws -> SIMD3<Float> {
            SIMD3(try read(Float.self), try read(Float.self), try read(Float.self))
        }
    }
}

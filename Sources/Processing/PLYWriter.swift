import Foundation

enum PLYWriter {
    static func ply(_ mesh: MeshData) -> Data {
        let hasNormals = mesh.normals.count == mesh.positions.count
        var header = ["ply", "format binary_little_endian 1.0", "comment Fathom LiDAR mesh, metres",
                      "element vertex \(mesh.positions.count)", "property float x", "property float y", "property float z"]
        if hasNormals { header += ["property float nx", "property float ny", "property float nz"] }
        header += ["element face \(mesh.indices.count / 3)", "property list uchar uint vertex_indices", "end_header"]
        var data = Data((header.joined(separator: "\n") + "\n").utf8)
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        for (i, p) in mesh.positions.enumerated() {
            append(p.x.bitPattern.littleEndian)
            append(p.y.bitPattern.littleEndian)
            append(p.z.bitPattern.littleEndian)
            if hasNormals {
                let n = mesh.normals[i]
                append(n.x.bitPattern.littleEndian)
                append(n.y.bitPattern.littleEndian)
                append(n.z.bitPattern.littleEndian)
            }
        }
        for face in 0..<mesh.indices.count / 3 {
            append(UInt8(3))
            for k in 0..<3 { append(mesh.indices[face * 3 + k].littleEndian) }
        }
        return data
    }
}

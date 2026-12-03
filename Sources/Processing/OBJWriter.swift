import Foundation

enum OBJWriter {
    static func materialName(_ keyframe: Int?) -> String {
        keyframe.map { "keyframe\($0)" } ?? "untextured"
    }

    static func obj(_ mesh: TexturedMesh, materialLibrary: String) -> String {
        var lines = ["mtllib \(materialLibrary)"]
        lines.reserveCapacity(mesh.positions.count * 3 + mesh.groups.count)
        for p in mesh.positions { lines.append("v \(p.x) \(p.y) \(p.z)") }
        for t in mesh.uvs { lines.append("vt \(t.x) \(t.y)") }
        for n in mesh.normals { lines.append("vn \(n.x) \(n.y) \(n.z)") }
        for group in mesh.groups {
            lines.append("usemtl \(materialName(group.keyframe))")
            for face in 0..<group.indices.count / 3 {
                let corners = (0..<3).map { k in
                    let i = group.indices[face * 3 + k] + 1
                    return "\(i)/\(i)/\(i)"
                }
                lines.append("f " + corners.joined(separator: " "))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func mtl(_ mesh: TexturedMesh, texture: (Int) -> String) -> String {
        mesh.groups.map { group in
            var lines = ["newmtl \(materialName(group.keyframe))", "Ka 1 1 1", "Kd 1 1 1", "Ks 0 0 0", "illum 1"]
            if let keyframe = group.keyframe { lines.append("map_Kd \(texture(keyframe))") }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}

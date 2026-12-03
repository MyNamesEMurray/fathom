import simd

enum MeshCleanup {
    struct Options {
        var weldTolerance: Float = 0.001
        var minComponentFraction: Double = 0.02
        var minComponentFaces = 200
        var maxHoleEdges = 24
        var smoothingIterations = 1
        var smoothingFactor: Float = 0.3
    }

    static func clean(_ mesh: MeshData, options: Options = Options()) -> MeshData {
        var result = weld(mesh, tolerance: options.weldTolerance)
        result = removeFloaters(result, minFraction: options.minComponentFraction, minFaces: options.minComponentFaces)
        result = fillHoles(result, maxEdges: options.maxHoleEdges)
        result = smooth(result, iterations: options.smoothingIterations, factor: options.smoothingFactor)
        result.normals = vertexNormals(result)
        return compact(result)
    }

    static func weld(_ mesh: MeshData, tolerance: Float) -> MeshData {
        var lookup: [SIMD3<Int32>: UInt32] = [:]
        var remap = [UInt32](repeating: 0, count: mesh.positions.count)
        var positions: [SIMD3<Float>] = []
        for (i, p) in mesh.positions.enumerated() {
            let key = SIMD3<Int32>((p / tolerance).rounded(.toNearestOrAwayFromZero))
            if let existing = lookup[key] {
                remap[i] = existing
            } else {
                let index = UInt32(positions.count)
                lookup[key] = index
                remap[i] = index
                positions.append(p)
            }
        }
        var indices: [UInt32] = [], classes: [UInt8] = []
        for face in 0..<mesh.indices.count / 3 {
            let a = remap[Int(mesh.indices[face * 3])], b = remap[Int(mesh.indices[face * 3 + 1])], c = remap[Int(mesh.indices[face * 3 + 2])]
            guard a != b, b != c, a != c else { continue }
            indices += [a, b, c]
            if face < mesh.faceClasses.count { classes.append(mesh.faceClasses[face]) }
        }
        return MeshData(positions: positions, normals: [], indices: indices, faceClasses: classes.count == indices.count / 3 ? classes : [])
    }

    static func removeFloaters(_ mesh: MeshData, minFraction: Double, minFaces: Int) -> MeshData {
        let faceCount = mesh.indices.count / 3
        guard faceCount > 0 else { return mesh }
        var parent = Array(0..<mesh.positions.count)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        for face in 0..<faceCount {
            let a = find(Int(mesh.indices[face * 3]))
            for k in 1...2 {
                let b = find(Int(mesh.indices[face * 3 + k]))
                if a != b { parent[b] = a }
            }
        }
        var sizes: [Int: Int] = [:]
        let roots = (0..<faceCount).map { find(Int(mesh.indices[$0 * 3])) }
        for root in roots { sizes[root, default: 0] += 1 }
        let largest = sizes.values.max() ?? 0
        let keepAbove = min(minFaces, max(1, Int(Double(largest) * minFraction)))
        var result = mesh
        result.indices = []
        result.faceClasses = []
        for face in 0..<faceCount where sizes[roots[face]]! >= keepAbove || sizes[roots[face]]! == largest {
            result.indices += mesh.indices[face * 3..<face * 3 + 3]
            if face < mesh.faceClasses.count { result.faceClasses.append(mesh.faceClasses[face]) }
        }
        return result
    }

    static func boundaryLoops(_ mesh: MeshData) -> [[UInt32]] {
        var edgeCount: [SIMD2<UInt32>: Int] = [:]
        var directed: [UInt32: UInt32] = [:]
        for face in 0..<mesh.indices.count / 3 {
            for k in 0..<3 {
                let a = mesh.indices[face * 3 + k], b = mesh.indices[face * 3 + (k + 1) % 3]
                edgeCount[SIMD2(min(a, b), max(a, b)), default: 0] += 1
            }
        }
        for face in 0..<mesh.indices.count / 3 {
            for k in 0..<3 {
                let a = mesh.indices[face * 3 + k], b = mesh.indices[face * 3 + (k + 1) % 3]
                if edgeCount[SIMD2(min(a, b), max(a, b))] == 1 { directed[b] = a }
            }
        }
        var loops: [[UInt32]] = []
        var visited = Set<UInt32>()
        for start in directed.keys.sorted() where !visited.contains(start) {
            var loop: [UInt32] = []
            var current = start
            while !visited.contains(current), let next = directed[current] {
                visited.insert(current)
                loop.append(current)
                current = next
            }
            if current == start, loop.count >= 3 { loops.append(loop) }
        }
        return loops
    }

    static func fillHoles(_ mesh: MeshData, maxEdges: Int) -> MeshData {
        var result = mesh
        let hasClasses = mesh.faceClasses.count == mesh.indices.count / 3
        for loop in boundaryLoops(mesh) where loop.count <= maxEdges {
            let center = loop.reduce(SIMD3<Float>.zero) { $0 + mesh.positions[Int($1)] } / Float(loop.count)
            let centerIndex = UInt32(result.positions.count)
            result.positions.append(center)
            for i in loop.indices {
                result.indices += [loop[i], loop[(i + 1) % loop.count], centerIndex]
                if hasClasses { result.faceClasses.append(0) }
            }
        }
        return result
    }

    static func smooth(_ mesh: MeshData, iterations: Int, factor: Float) -> MeshData {
        guard iterations > 0 else { return mesh }
        var neighbours = [Set<UInt32>](repeating: [], count: mesh.positions.count)
        for face in 0..<mesh.indices.count / 3 {
            for k in 0..<3 {
                let a = mesh.indices[face * 3 + k], b = mesh.indices[face * 3 + (k + 1) % 3]
                neighbours[Int(a)].insert(b)
                neighbours[Int(b)].insert(a)
            }
        }
        let boundary = Set(boundaryLoops(mesh).flatMap { $0 })
        var result = mesh
        for _ in 0..<iterations {
            let previous = result.positions
            for i in previous.indices where !neighbours[i].isEmpty && !boundary.contains(UInt32(i)) {
                let average = neighbours[i].reduce(SIMD3<Float>.zero) { $0 + previous[Int($1)] } / Float(neighbours[i].count)
                result.positions[i] = previous[i] + factor * (average - previous[i])
            }
        }
        return result
    }

    static func vertexNormals(_ mesh: MeshData) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: mesh.positions.count)
        for face in 0..<mesh.indices.count / 3 {
            let a = Int(mesh.indices[face * 3]), b = Int(mesh.indices[face * 3 + 1]), c = Int(mesh.indices[face * 3 + 2])
            let n = simd_cross(mesh.positions[b] - mesh.positions[a], mesh.positions[c] - mesh.positions[a])
            normals[a] += n
            normals[b] += n
            normals[c] += n
        }
        return normals.map { simd_length_squared($0) > 0 ? simd_normalize($0) : $0 }
    }

    static func compact(_ mesh: MeshData) -> MeshData {
        var remap = [Int32](repeating: -1, count: mesh.positions.count)
        var result = MeshData(faceClasses: mesh.faceClasses)
        for index in mesh.indices {
            let i = Int(index)
            if remap[i] < 0 {
                remap[i] = Int32(result.positions.count)
                result.positions.append(mesh.positions[i])
                if i < mesh.normals.count { result.normals.append(mesh.normals[i]) }
            }
            result.indices.append(UInt32(remap[i]))
        }
        return result
    }
}

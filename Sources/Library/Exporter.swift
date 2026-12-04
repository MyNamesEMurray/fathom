import Foundation
import ModelIO
import SceneKit
import SceneKit.ModelIO

enum ExportFormat: String, CaseIterable, Identifiable {
    case usdz = "USDZ"
    case obj = "OBJ + MTL + textures"
    case ply = "PLY (LiDAR mesh)"

    var id: Self { self }
}

enum Exporter {
    enum ExportError: LocalizedError {
        case notSupported(String)

        var errorDescription: String? {
            switch self {
            case .notSupported(let what): "This device cannot write \(what)."
            }
        }
    }

    static func files(_ format: ExportFormat, for scan: ScanSummary) throws -> [URL] {
        guard let result = scan.result, let model = scan.modelURL else { return [] }
        let folder = scan.directory.appending(path: "export", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "Fathom \(scan.created.formatted(.iso8601.year().month().day()))"
        switch (format, result.method) {
        case (.usdz, .photogrammetry) where result.scale == nil:
            return [try copy(model, to: folder.appending(path: "\(name).usdz"))]
        case (.usdz, _):
            let url = folder.appending(path: "\(name).usdz")
            guard let scene = try scan.scene(), scene.write(to: url, options: nil, delegate: nil, progressHandler: nil) else {
                throw ExportError.notSupported("USDZ")
            }
            return [url]
        case (.obj, .projectedTextures):
            return try FileManager.default.contentsOfDirectory(at: model.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        case (.obj, .photogrammetry):
            guard MDLAsset.canExportFileExtension("obj") else { throw ExportError.notSupported("OBJ") }
            guard let scene = try scan.scene() else { return [] }
            let asset = MDLAsset(scnScene: scene)
            asset.loadTextures()
            let url = folder.appending(path: "\(name).obj")
            try asset.export(to: url)
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix(name) && $0.pathExtension != "usdz" && $0.pathExtension != "ply" }
        case (.ply, _):
            let mesh = try MeshData(decoding: Data(contentsOf: scan.directory.appending(path: "mesh-clean.bin")))
            let url = folder.appending(path: "\(name).ply")
            try PLYWriter.ply(mesh).write(to: url)
            return [url]
        }
    }

    private static func copy(_ source: URL, to destination: URL) throws -> URL {
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
}

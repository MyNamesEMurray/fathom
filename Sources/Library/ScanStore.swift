import Foundation
import SceneKit

struct ScanSummary: Identifiable, Hashable {
    var id: UUID
    var directory: URL
    var created: Date
    var mode: ScanMode
    var keyframes: Int
    var thumbnail: URL?
    var result: ProcessingResult?

    var modelURL: URL? { result.map { directory.appending(path: $0.model) } }

    func scene() throws -> SCNScene? {
        guard let modelURL else { return nil }
        let scene = try SCNScene(url: modelURL)
        if let scale = result?.scale {
            let container = SCNNode()
            container.scale = SCNVector3(scale, scale, scale)
            scene.rootNode.childNodes.forEach(container.addChildNode)
            scene.rootNode.addChildNode(container)
        }
        return scene
    }
}

enum ScanStore {
    static var root: URL {
        URL.documentsDirectory.appending(path: "Scans", directoryHint: .isDirectory)
    }

    static func newScanDirectory(id: UUID) throws -> URL {
        let url = root.appending(path: id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func list() -> [ScanSummary] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap(load).sorted { $0.created > $1.created }
    }

    static func load(_ directory: URL) -> ScanSummary? {
        guard let data = try? Data(contentsOf: directory.appending(path: "scan.json")),
              let manifest = try? JSONDecoder().decode(ScanManifest.self, from: data)
        else { return nil }
        let result = (try? Data(contentsOf: directory.appending(path: "result.json")))
            .flatMap { try? JSONDecoder().decode(ProcessingResult.self, from: $0) }
        let cover = manifest.keyframes.isEmpty ? nil : manifest.keyframes[manifest.keyframes.count / 2]
        return ScanSummary(id: manifest.id, directory: directory, created: manifest.created, mode: manifest.mode,
                           keyframes: manifest.keyframes.count, thumbnail: cover.map { directory.appending(path: $0.image) },
                           result: result)
    }

    static func delete(_ scan: ScanSummary) {
        try? FileManager.default.removeItem(at: scan.directory)
    }
}

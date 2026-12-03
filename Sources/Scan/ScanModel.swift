import Foundation
import Observation

@MainActor @Observable
final class ScanModel {
    enum Phase: Equatable {
        case ready
        case scanning
        case saving
        case saved(keyframes: Int)
        case failed
    }

    var phase = Phase.ready
    var mode = ScanMode.object
    private(set) var status = ScanStatus()
    let engine = ScanEngine()

    init() {
        engine.setStatusHandler { [weak self] status in
            Task { @MainActor in self?.status = status }
        }
    }

    func preview() {
        phase = .ready
        engine.runPreview()
    }

    func start() {
        let id = UUID()
        do {
            engine.start(mode: mode, id: id, directory: try ScanStore.newScanDirectory(id: id))
            phase = .scanning
        } catch {
            phase = .failed
        }
    }

    func stop() {
        phase = .saving
        engine.stop { [weak self] directory in
            Task { @MainActor in
                guard let self else { return }
                self.phase = directory == nil ? .failed : .saved(keyframes: self.status.keyframes)
            }
        }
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
}

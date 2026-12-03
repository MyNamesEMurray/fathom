import Foundation
import Observation

@MainActor @Observable
final class ScanModel {
    enum Phase: Equatable {
        case ready
        case scanning
        case saving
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

    func stop(onSaved: @escaping @MainActor (URL) -> Void) {
        phase = .saving
        engine.stop { [weak self] directory in
            Task { @MainActor in
                if let directory {
                    onSaved(directory)
                } else {
                    self?.phase = .failed
                }
            }
        }
    }
}

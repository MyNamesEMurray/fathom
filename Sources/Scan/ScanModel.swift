import Foundation
import Observation
import UIKit

@MainActor @Observable
final class ScanModel {
    enum Phase: Equatable {
        case ready
        case scanning
        case saving
        case saved(keyframes: Int)
        case processing(ProcessingProgress)
        case processed(ProcessingResult)
        case failed
    }

    var phase = Phase.ready
    var mode = ScanMode.object
    private(set) var status = ScanStatus()
    let engine = ScanEngine()
    private let processor = ScanProcessor()
    private var lastScan: URL?
    private var processingTask: Task<Void, Never>?

    init() {
        engine.setStatusHandler { [weak self] status in
            Task { @MainActor in self?.status = status }
        }
        let processor = processor
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { _ in
            processor.abortPhotogrammetry()
        }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil) { _ in
            if ProcessInfo.processInfo.thermalState == .critical { processor.abortPhotogrammetry() }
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
                self.lastScan = directory
                self.phase = directory == nil ? .failed : .saved(keyframes: self.status.keyframes)
            }
        }
    }

    func process() {
        guard let directory = lastScan else { return }
        let keyframes = status.keyframes
        phase = .processing(ProcessingProgress(stage: "Starting"))
        engine.pause()
        let application = UIApplication.shared
        let background = application.beginBackgroundTask(withName: "Process scan")
        application.isIdleTimerDisabled = true
        processingTask = Task {
            do {
                let result = try await processor.process(directory) { [weak self] progress in
                    Task { @MainActor in
                        if case .processing = self?.phase { self?.phase = .processing(progress) }
                    }
                }
                phase = .processed(result)
            } catch is CancellationError {
                phase = .saved(keyframes: keyframes)
            } catch {
                phase = .failed
            }
            application.isIdleTimerDisabled = false
            application.endBackgroundTask(background)
        }
    }

    func cancelProcessing() {
        processingTask?.cancel()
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

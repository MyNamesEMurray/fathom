import Foundation
import Observation
import UIKit

@MainActor @Observable
final class ProcessingJob {
    enum State: Equatable {
        case idle
        case running(ProcessingProgress)
        case done(ProcessingResult)
        case failed
    }

    private(set) var state = State.idle
    private var task: Task<Void, Never>?

    func run(_ directory: URL) {
        guard task == nil else { return }
        state = .running(ProcessingProgress(stage: "Starting"))
        let application = UIApplication.shared
        let background = application.beginBackgroundTask(withName: "Process scan")
        application.isIdleTimerDisabled = true
        task = Task {
            do {
                let result = try await ScanProcessor.shared.process(directory) { [weak self] progress in
                    Task { @MainActor in
                        if case .running = self?.state { self?.state = .running(progress) }
                    }
                }
                state = .done(result)
            } catch is CancellationError {
                state = .idle
            } catch {
                state = .failed
            }
            task = nil
            application.isIdleTimerDisabled = false
            application.endBackgroundTask(background)
        }
    }

    func cancel() {
        task?.cancel()
    }
}

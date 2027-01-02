import Foundation

struct ContinuedProcessingRequest {
    enum Strategy { case fail }

    let bundleID: String
    let runID: UUID
    let strategy = Strategy.fail
    let title = "Blot is working on a task"
    let subtitle = "Getting started"

    static func pattern(_ bundleID: String) -> String { bundleID + ".task.*" }
    var identifier: String { bundleID + ".task." + runID.uuidString }
}

struct ContinuedProcessingProgress: Equatable {
    enum Step: String {
        case response = "Receiving a response"
        case tool = "Finished a step"
    }
    let completed: Int64
    let step: Step
    var total: Int64 { completed + 1 }
}

@MainActor
final class ContinuedProcessingRun {
    let request: ContinuedProcessingRequest
    private var progress: ContinuedProcessingProgress?
    private var report: ((ContinuedProcessingProgress) -> Void)?
    private var completion: ((Bool) -> Void)?
    private var expiration: (() -> Void)?
    var isActive: Bool { expiration != nil }

    init(request: ContinuedProcessingRequest, expiration: @escaping () -> Void) {
        self.request = request
        self.expiration = expiration
    }

    func track(report: @escaping (ContinuedProcessingProgress) -> Void, completion: @escaping (Bool) -> Void)
    {
        self.report = report
        self.completion = completion
        if let progress { report(progress) }
    }

    func advance(_ step: ContinuedProcessingProgress.Step) {
        guard expiration != nil else { return }
        let next = ContinuedProcessingProgress(completed: (progress?.completed ?? 0) + 1, step: step)
        progress = next
        report?(next)
    }

    func expire() {
        expiration?()
        finish(false)
    }

    func finish(_ success: Bool) {
        guard expiration != nil else { return }
        expiration = nil
        report = nil
        let end = completion
        completion = nil
        end?(success)
    }
}

#if os(iOS)
    import BackgroundTasks
    import UIKit

    @MainActor
    final class SystemContinuedProcessing {
        static let shared = SystemContinuedProcessing()

        private let scheduler = BGTaskScheduler.shared
        private var registered = false
        private var pending = [String: ContinuedProcessingRun]()

        func register() {
            guard let bundleID = Bundle.main.bundleIdentifier else { return }
            registered = register(ContinuedProcessingRequest.pattern(bundleID))
        }

        private func register(_ identifier: String) -> Bool {
            scheduler.register(forTaskWithIdentifier: identifier, using: .main) { task in
                MainActor.assumeIsolated { Self.shared.attach(task) }
            }
        }

        func submit(_ run: ContinuedProcessingRun) -> Bool {
            #if DEBUG && targetEnvironment(simulator)
                // Simulator does not support background scheduling. Exercise the app's lifecycle only.
                if StreamFixture.verifiesContinuedProcessing { return true }
            #endif
            guard UIApplication.shared.applicationState == .active,
                UIApplication.shared.isProtectedDataAvailable
            else { return false }
            let spec = run.request
            guard registered || register(spec.identifier) else { return false }
            let request = BGContinuedProcessingTaskRequest(
                identifier: spec.identifier, title: spec.title, subtitle: spec.subtitle)
            switch spec.strategy {
            case .fail: request.strategy = .fail
            }
            do {
                try scheduler.submit(request)
            } catch {
                return false
            }
            pending[spec.identifier] = run
            run.track(
                report: { _ in },
                completion: { [weak self] _ in
                    self?.pending[spec.identifier] = nil
                    self?.scheduler.cancel(taskRequestWithIdentifier: spec.identifier)
                })
            return true
        }

        private func attach(_ task: BGTask) {
            guard let run = pending.removeValue(forKey: task.identifier),
                let task = task as? BGContinuedProcessingTask
            else {
                task.setTaskCompleted(success: false)
                return
            }
            task.progress.totalUnitCount = 1
            task.expirationHandler = { [weak run] in
                Task { @MainActor in run?.expire() }
            }
            let title = run.request.title
            run.track(
                report: { progress in
                    task.progress.totalUnitCount = progress.total
                    task.progress.completedUnitCount = progress.completed
                    task.updateTitle(title, subtitle: progress.step.rawValue)
                },
                completion: { success in
                    if success { task.progress.completedUnitCount = task.progress.totalUnitCount }
                    task.setTaskCompleted(success: success)
                })
        }
    }
#endif

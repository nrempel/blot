import Foundation

#if DEBUG
    extension ComputerTask {
        static func hostedCardFixture(_ provider: HostedProvider) -> Self {
            var task = Self(prompt: "Check museum opening hours", testServer: true, provider: provider)
            task.creation = .confirmed
            task.state = .needsYou
            task.note = "Fixture run is waiting for review."
            return task
        }
    }

    extension ComputerSchedule {
        static func hostedCardFixture(_ provider: HostedProvider) -> Self {
            var job = Self(
                prompt: "Check museum opening hours",
                time: ScheduleTime(hour: 9, minute: 0, timezone: TimeZone.current.identifier)!, baseline: nil)
            job.provider = provider
            job.testServer = true
            job.creation = .confirmed
            job.hold = .user
            job.receipts = [
                Receipt(id: "fixture", started: .now, seen: .now, outcome: .missed, provider: provider)
            ]
            return job
        }
    }
#endif

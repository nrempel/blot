import Foundation

func checkInk() {
    let now = Date(timeIntervalSince1970: 120)
    assert(InkWetness.evaluate(lastConfirmed: now, now: now) == .wet)
    assert(InkWetness.evaluate(lastConfirmed: now - 59.9, now: now) == .wet)
    assert(InkWetness.evaluate(lastConfirmed: now - 60, now: now) == .dry(age: 60))
    assert(InkWetness.evaluate(lastConfirmed: now - 73, now: now) == .dry(age: 73))
    assert(InkWetness.evaluate(lastConfirmed: nil, now: now) == .dry(age: nil))
    assert(InkWetness.evaluate(lastConfirmed: now + 1, now: now) == .dry(age: nil))
    assert(InkWetness.evaluate(lastConfirmed: now - 29.9, now: now, dryAfter: 30) == .wet)
    assert(InkWetness.evaluate(lastConfirmed: now - 30, now: now, dryAfter: 30) == .dry(age: 30))
    assert(InkWetness.evaluate(lastConfirmed: now - 31, now: now, dryAfter: 30) == .dry(age: 31))
    assert(InkWetness.ageLabel(nil) == "Not confirmed")
    assert(InkWetness.ageLabel(0) == "just now")
    assert(InkWetness.ageLabel(120) == "2m ago")
    assert(InkWetness.ageLabel(3_600) == "1h ago")
    assert(InkWetness.ageLabel(86_400) == "1d ago")
    assert(InkWetness.ageLabel(259_200) == "3d ago")
    assert(InkWetness.ageLabel(-1) == "Not confirmed")
    assert(InkWetness.ageLabel(.nan) == "Not confirmed")
    assert(InkWetness.ageLabel(.infinity) == "Not confirmed")

    assert(InkStatus.allCases.count == 5)
    for status in InkStatus.allCases {
        assert(!status.label.isEmpty)
        assert(!status.symbolName.isEmpty)
    }
    assert(InkStatus.resolve(phase: .running, hasEvidence: false) == .working)
    assert(InkStatus.resolve(phase: .blocked, hasEvidence: false) == .needsYou)
    assert(InkStatus.resolve(phase: .paused, hasEvidence: false) == .paused)
    assert(InkStatus.resolve(phase: .finished, hasEvidence: true) == .ready)
    assert(InkStatus.resolve(phase: .partial, hasEvidence: true) == .ready)
    assert(InkStatus.resolve(phase: .partial, hasEvidence: true, needsChoice: true) == .needsYou)
    assert(InkStatus.resolve(phase: .finished, hasEvidence: false) == .stopped)
    assert(InkStatus.resolve(phase: .stopped, hasEvidence: true) == .stopped)
    assert(InkStatus.resolve(phase: .closed, hasEvidence: false) == .stopped)
    assert(InkStatus.resolve(phase: .finished, hasEvidence: true, failed: true) == .stopped)
    assert(
        InkStatus.resolve(phase: .finished, hasEvidence: false, needsChoice: true, failed: true)
            == .needsYou)
    assert(InkStatus.resolve(phase: .finished, hasEvidence: false, failed: true) == .stopped)
    print("Ink status and wetness checks passed")
}

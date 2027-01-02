import Foundation

private struct FakeSuggester: ChannelSuggesting {
    var ready = true
    var result: Result<ChannelSuggestion, Problem> = .success(ChannelSuggestion(name: nil, summary: nil))
    func suggest(role: String) async throws -> ChannelSuggestion { try result.get() }
}

@MainActor func checkChannelSuggestions() async {
    let role = "Keep track of every train booking, seat change and refund for the spring trip to the coast."
    let taken = { (name: String) in name.caseInsensitiveCompare("Travel") != .orderedSame }
    func run(_ suggester: FakeSuggester?, role text: String = role) async -> ChannelSuggestion? {
        await ChannelSuggestions.suggest(role: text, using: suggester, available: taken)
    }
    func fake(_ name: String?, _ summary: String?) -> FakeSuggester {
        FakeSuggester(result: .success(ChannelSuggestion(name: name, summary: summary)))
    }

    // No model, a model that is not ready, a refusal or an error all leave the form manual.
    let good = fake("Coast Trip", "Track bookings and refunds for the coast trip.")
    assert(!ChannelSuggestions.offered(role: role, using: nil))
    assert(!ChannelSuggestions.offered(role: role, using: FakeSuggester(ready: false)))
    assert(!ChannelSuggestions.offered(role: " \n", using: good))
    assert(!ChannelSuggestions.offered(role: String(repeating: "a", count: 601), using: good))
    assert(ChannelSuggestions.offered(role: role, using: good))
    let none = await run(nil)
    assert(none == nil)
    var unready = good
    unready.ready = false
    let skipped = await run(unready)
    assert(skipped == nil)
    let failed = await run(FakeSuggester(result: .failure(Problem("Refused"))))
    assert(failed == nil)
    let blank = await run(fake(" \n", "  "))
    assert(blank == nil)
    let whitespace = await run(good, role: "  ")
    assert(whitespace == nil)

    let usable = await run(good)
    assert(usable?.name == "Coast Trip")
    assert(usable?.summary == "Track bookings and refunds for the coast trip.")

    // Output is untrusted: one plain line each, within limits, and never an existing name.
    let messy = await run(fake(" \"Coast\n Trip.\" ", "**Track bookings\u{0007}\nand   refunds.**"))
    assert(messy == ChannelSuggestion(name: "Coast Trip", summary: "Track bookings and refunds."))
    let joined = await run(fake("می\u{200C}خواهم", nil))
    assert(joined?.name == "می\u{200C}خواهم")
    let duplicate = await run(fake("travel", "Track bookings."))
    assert(duplicate == ChannelSuggestion(name: nil, summary: "Track bookings."))
    let long = await run(fake(String(repeating: "n", count: 41), role + " And more."))
    assert(long == nil)
    let echoed = await run(fake("Coast Trip", role.uppercased()))
    assert(echoed == ChannelSuggestion(name: "Coast Trip", summary: nil))
    let short = await run(fake("Notes", "Track each sighting now."), role: "Track sightings.")
    assert(short == ChannelSuggestion(name: "Notes", summary: nil))
}

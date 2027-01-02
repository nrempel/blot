import Foundation

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--grok-fixture",
    let endpoint = URL(string: CommandLine.arguments[2])
{
    try await GrokChecks.run(endpoint)
    exit(EXIT_SUCCESS)
}

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--loopback-check" {
    do {
        try await runLoopbackCheck(
            CommandLine.arguments[2], folder: URL(fileURLWithPath: CommandLine.arguments[3]))
        exit(EXIT_SUCCESS)
    } catch {
        print("Local job was not confirmed")
        exit(EXIT_FAILURE)
    }
}

// Storage work can rerun its own checks alone: .build/check --storage
if CommandLine.arguments.contains("--storage") {
    setvbuf(stdout, nil, _IOLBF, 0)
    try StorageChecks.run()
    try StorageChecks.runStore()
    exit(EXIT_SUCCESS)
}

if CommandLine.arguments.contains("--archive-compatibility") {
    try ArchiveCompatibilityChecks.run()
    exit(EXIT_SUCCESS)
}

func rejects(_ action: () throws -> Void) {
    do {
        try action()
        fatalError("Expected rejection")
    } catch {}
}

var home = Channel(name: "Studio")
home.draft = "Review"
let first = home.submit()!
assert(home.submit() == nil)
home.draft = "Independent question"
let other = home.submit()!
home.draft = "Only iOS"
home.target = first.id
let revision = home.submit()!
assert(home.target == nil && revision.id == first.id && first.generation != revision.generation)
assert(home.workers[1].instructions == other.instructions)
var state = Workspace(home)
var travel = Channel(name: "Travel")
travel.draft = "Train tickets"
state.channels.append(travel)
state.open(travel.id)
assert(!state.update(first.id, generation: first.generation) { $0.answer = "late" })
assert(
    state.update(other.id, generation: other.generation) {
        $0.answer = "Result"
        $0.phase = .finished
    })
assert(state.channels[0].unread && travel.turns.isEmpty)
let archive = Archive(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
defer {
    try? FileManager.default.removeItem(at: archive.file)
    try? FileManager.default.removeItem(at: archive.file.appendingPathExtension("pages"))
}
try archive.save(state)
let restored = try archive.load()
assert(restored.selected == travel.id && restored.channels[1].draft == travel.draft)
assert(restored.channels[0].workers.map(\.phase) == [.paused, .finished])
assert(restored.channels[0].context(for: revision).count == 2)
try Data("corrupt".utf8).write(to: archive.file)
rejects { _ = try archive.load() }

let path = "/auth/callback?state=correct&code=c"
func checkSignInPresentation() {
    var browser = SignInPresentation()
    let first = UUID()
    let next = UUID()
    browser.begin(first)
    assert(browser.awaitingCallback(first) && !browser.awaitingCallback(next))
    guard case .failure = browser.complete(.failure(Problem.invalid)) else { fatalError() }
    assert(!browser.awaitingCallback(first))
    browser.begin(next)
    guard case .none = browser.dismissed() else { fatalError() }
    assert(browser.awaitingCallback(next))
    browser.present(next)
    assert(browser.awaitingCallback(next) && !browser.awaitingCallback(first))
    assert(browser.complete(.failure(Problem.invalid)) == nil)
    assert(!browser.awaitingCallback(next))
    guard case .deliver(.failure) = browser.dismissed() else { fatalError() }
    browser.present(first)
    guard let cancelled = browser.failure(.cancel, for: first),
        cancelled is CancellationError,
        case .failure(let delivered) = browser.complete(.failure(cancelled)),
        delivered is CancellationError,
        case .none = browser.dismissed()
    else { fatalError() }
    browser.present(first)  // Swipe dismissal without a Done event
    guard case .cancel = browser.dismissed(), case .none = browser.dismissed() else { fatalError() }
    browser.present(next)
    assert(browser.failure(.cancel, for: first) == nil)
    assert(browser.failure(.loadFailed, for: first) == nil)
    guard let failure = browser.failure(.loadFailed, for: next) as? Problem else { fatalError() }
    assert(failure.message.contains("Your draft is saved"))
    assert(browser.complete(.failure(failure)) == nil)
    assert(browser.failure(.cancel, for: next) == nil)
    guard case .deliver(.failure(let error)) = browser.dismissed(), case .none = browser.dismissed()
    else { fatalError() }
    assert((error as? Problem)?.message == failure.message)
    browser.present(first)
    browser.receivedCallback()
    assert(!browser.awaitingCallback(first))
    assert(browser.failure(.loadFailed, for: first) == nil)
    assert(browser.failure(.cancel, for: first) == nil)
    guard case .none = browser.dismissed(), !browser.awaitingCallback(first),
        case .success("after") = browser.complete(.success("after"))
    else { fatalError() }
    browser.present(next)
    browser.receivedCallback()
    assert(!browser.awaitingCallback(next))
    assert(browser.complete(.success("before")) == nil)
    guard case .deliver(.success("before")) = browser.dismissed(), case .none = browser.dismissed()
    else { fatalError() }
    print(
        "Safari deadline, dismissal, load failure, stale browser and both callback completion orders passed")
}
checkSignInPresentation()

func checkBrowserReturn() {
    func receive(_ query: String, registered: String? = nil) -> Result<Callback, Problem>? {
        Callback.receive("/auth/callback?" + query, state: "correct", registered: registered)
    }
    for query in [
        "error=access_denied", "state=wrong&error=server_error", "state=correct&state=correct&code=a",
    ] {
        if case .some = receive(query) { fatalError("Unbound return ended sign-in") }
    }
    let prefix = "state=correct&"
    for (query, expected) in [
        ("error=access_denied&code=private", Problem.Recovery.declined),
        ("error=temporarily_unavailable", .callbackFailed),
        ("error=server_error", .callbackFailed),
        ("error=private", .callbackFailed),
        ("code=private", .callbackFailed),
        ("client_id=issued", .callbackFailed),
        ("client_id=issued&code=private&code=again", .callbackFailed),
    ] {
        guard case .failure(let problem) = receive(prefix + query + "&error_description=private") else {
            fatalError()
        }
        assert(problem.recovery == expected && !problem.message.contains("private"))
    }
    for field in ["client_id", "client_id=", "client_id=other"] {
        guard case .failure(let problem) = receive(prefix + "code=a&" + field, registered: "issued") else {
            fatalError()
        }
        assert(problem.recovery == .callbackFailed)
    }
    guard case .success(let first) = receive(prefix + "code=a&client_id=issued"),
        case .success(let next) = receive(prefix + "code=b", registered: "issued")
    else { fatalError() }
    assert(first.client == next.client && next.code == "b")
    print("Browser ignores unrelated traffic and distinguishes incomplete, denied and valid returns")
}
checkBrowserReturn()
let callback = try Callback(path, state: "correct", registered: "issued")
assert(callback.client == "issued")
for suffix in ["&state=correct", "&error=access_denied", "&client_id=wrong", "&code=again"] {
    rejects { _ = try Callback(path + suffix, state: "correct", registered: "issued") }
}
rejects { _ = try Callback(path, state: "correct", registered: nil) }
rejects { _ = try Callback(path, state: "wrong", registered: "issued") }
let delta = try StreamEvent.read(#"data: {"type":"response.output_text.delta","delta":"Hello"}"#)
assert(delta == .append("Hello"))
let done = try StreamEvent.read(#"data: {"type":"response.completed"}"#)
assert(done == .complete)
do {
    _ = try StreamEvent.read(
        #"data: {"type":"response.failed","response":{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}}"#
    )
    fatalError()
} catch let failure as Problem { assert(failure.message == Problem.limit.message) }
for name in ["x/..", "x/y/z", "x/y?q", "https://example.org", "x/β"] {
    rejects { _ = try PublicHistory(name) }
}
let source = try PublicHistory("example/project")
let evidence = try source.decode(
    Data(
        #"[{"sha":"0123456789012345678901234567890123456789","commit":{"message":"Fix token=abc\nprivate body"}}]"#
            .utf8))
assert(evidence.first?.title == "Fix [redacted]" && evidence.first?.url.host == "github.com")
print("Workspace, recovery, callback, stream and public evidence checks passed")
assert(!Grant.permitsInference("openid email profile"))
assert(!Grant.permitsInference("resource.invoke chatgpt.tokens.use.directly"))
assert(Grant.permitsInference("openid chatgpt.tokens.use.direct resource.invoke"))
assert(AccessFailure.classify(code: "invalid_grant") == .revoked)
assert(AccessFailure.classify(code: nil, status: 503) == .unavailable)
assert(AccessFailure.classify(code: "subscription_sharing_usage_unavailable") == .unavailable)
assert(AccessFailure.classify(code: "subscription_sharing_usage_limit_exceeded") == .limit)
assert(AccessFailure.classify(code: nil, status: 403) == .restricted)
print("Plan grant and recovery checks passed")
let passage = try Passage(name: "notes.txt", bytes: Data("Release notes".utf8))
rejects { _ = try Passage(name: "too-big", bytes: Data(repeating: 65, count: 32_769)) }
rejects { _ = try Passage(name: "binary", bytes: Data([0, 1, 2])) }
var notes = Channel(name: "Notes", draft: "Summarize", passage: passage)
let attached = notes.submit()!
assert(notes.passage == nil && attached.passage == passage)
assert(notes.context(for: attached).last?["content"]?.contains(passage.text) == true)
notes.draft = "Another question"
let unrelated = notes.submit()!
assert(!notes.context(for: unrelated).description.contains(passage.text))
print("Attachment and destination checks passed")
var pair = Channel(name: "Review", draft: "Assess the plan", parallelReview: true)
let primary = pair.submit()!
let independent = pair.workers[1]
assert(primary.id != independent.id && pair.turns.count == 1)
assert(pair.context(for: primary) != pair.context(for: independent))
pair.target = independent.id
pair.draft = "Focus on cost"
let steered = pair.submit()!
assert(steered.id == independent.id && steered.generation != independent.generation)
assert(pair.workers.first?.generation == primary.generation && pair.target == nil)
pair.draft = "Define activation"
let question = pair.submit()!
assert(pair.turns.count == 2 && pair.workers.count == 3 && question.role == nil)
print("Independent assignment routing passed")
let clock = [
    "type": "function_call", "namespace": "blot", "name": "utc_now", "arguments": "{}", "call_id": "one",
]
let time = try DeviceCall(output: [clock], round: 0)?.result(
    now: Date(timeIntervalSince1970: 0), zone: TimeZone(secondsFromGMT: 0)!)
assert(time?["call_id"] == "one")
assert(
    time?["output"]
        == #"{"local":"1970-01-01T00:00:00Z","time_zone":"GMT","utc":"1970-01-01T00:00:00Z","utc_offset":"+00:00"}"#
)
rejects { _ = try DeviceCall(output: [clock, clock], round: 0) }
rejects { _ = try DeviceCall(output: [clock], round: 1) }
for (key, value) in [
    ("namespace", "foreign"), ("arguments", "{\"write\":true}"), ("name", "publish"), ("call_id", ""),
] {
    var malformed = clock
    malformed[key] = value
    rejects { _ = try DeviceCall(output: [malformed], round: 0) }
}
var mathCall = clock
mathCall["name"] = "calculate"
mathCall["call_id"] = "never-persist-this"
for invalid in [
    #"{"operation":"sum","values":["$1","2"]}"#,
    #"{"operation":"sum","values":["1","untrusted"]}"#,
    #"{"operation":"divide","values":["1","2"],"extra":true}"#,
] {
    mathCall["arguments"] = invalid
    let candidate = try DeviceCall(output: [mathCall], round: 0)
    assert(candidate?.pending == nil)
}
mathCall["arguments"] = #"{"operation":"divide","values":["1","0"]}"#
let delayed = try DeviceCall(output: [mathCall], round: 0)!.pending!
let payload = try JSONEncoder().encode(delayed)
assert(!String(decoding: payload, as: UTF8.self).contains("never-persist-this"))
rejects { _ = try delayed.calculate() }
print("Clock call authorization, local-only deferred inputs and bounded round trip passed")
var channels = Workspace()
let original = channels.selected
assert(!channels.availableName(" general ") && !channels.availableName("  "))
channels.channels.append(pair)
channels.open(pair.id)
channels.channels[1].archived = true
assert(channels.channels[1].runningCount == 3)
channels.remove(original)
assert(channels.channels.count == 2)
channels.remove(pair.id)
assert(channels.selected == original && channels.channels.count == 1)
assert(!channels.update(primary.id, generation: primary.generation) { $0.answer = "late" })
channels.channels.append(channels.channels[0])
rejects { try channels.restore() }
print("Channel archive, deletion and integrity checks passed")
var recovery = notes
assert(!recovery.editCopy(attached.id))
recovery.pauseRunning()
assert(recovery.editCopy(attached.id) && recovery.draft == "Summarize" && recovery.passage == passage)
assert(!recovery.editCopy(unrelated.id))
assert(recovery.turns.count == 2 && recovery.target == nil && !recovery.includeSource)
print("Manual recovery preserves existing drafts and never dispatches automatically")
let gitLink = "What changed in https://github.com/example/project/pull/12 since Friday?"
assert(PublicHistory.suggestedRepos(in: gitLink) == ["example/project"])
assert(
    PublicHistory.suggestedRepos(
        in: "https://github.com.evil.test/one/two https://github.com/user/%2E%2E https://pat@github.com/x/y"
    ).isEmpty)
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Vancouver")!
let iso = ISO8601DateFormatter()
let boundary = PublicHistory.suggestedDates(
    gitLink, now: iso.date(from: "2026-12-31T00:01:00Z")!, calendar: calendar)
// Time zone databases can differ on Vancouver’s winter offset. The
// picker promises midnight on the previous local Friday.
let friday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 0))!
assert(boundary?.start == friday)
let ignored = Evidence(id: "hidden", title: "Excluded", url: URL(string: "https://github.com")!)
var review = Channel(name: "Studio", draft: gitLink)
assert(review.suggestedRepo == "example/project")
let approved = try SourceSelection(
    repo: "example/project", rows: evidence + [ignored], selected: Set(evidence.map(\.id)), range: "Period",
    incomplete: false)
review.selection = approved
assert(review.submit() == nil)
review.repo = approved.repo
let report = review.submit()!
let reportContext = review.context(for: report).description
assert(reportContext.contains("Partial coverage") && !reportContext.contains("Excluded"))
assert(review.selection == nil && report.evidence == evidence)
review.draft = "New question"
let clean = review.submit()!
assert(clean.evidence.isEmpty && !review.context(for: clean).description.contains("Period"))
print("Source origin, local dates, one-shot selection and excluded evidence passed")

var sourceChannel = Channel(name: "Studio", draft: "Sensitive original instructions")
let originalWorker = sourceChannel.submit()!
sourceChannel.turns[0].workers[0].phase = .finished
sourceChannel.turns[0].workers[0].answer = "One approved finding"
sourceChannel.turns[0].workers[0].previous = ["Old finding"]
sourceChannel.draft = "Private draft"
var library = Workspace(sourceChannel)
let destination = Channel(name: "Planning")
library.channels.append(destination)
assert(library.results(in: destination.id, matching: "approved").isEmpty)
assert(library.results(in: sourceChannel.id, matching: "finding").count == 1)
library.channels[0].sharingGrant = UUID()
let match = library.results(in: destination.id, matching: "approved")[0]
library.channels[1].reference = match.link
library.channels[1].draft = "Compare"
let compare = library.channels[1].submit()!
let crossInput = try library.input(for: compare, in: library.channels[1])
assert(crossInput.count == 2 && crossInput.description.contains("One approved finding"))
assert(
    !crossInput.description.contains("Sensitive") && !crossInput.description.contains("Private draft")
        && !crossInput.description.contains("Old finding"))
assert(library.channels[1].reference == nil)
library.channels[0].sharingGrant = nil
rejects { _ = try library.input(for: compare, in: library.channels[1]) }
library.channels[0].sharingGrant = UUID()
assert(library.reviewed(match.link, in: destination.id) == nil)
let newer = library.results(in: destination.id, matching: "")[0].link
library.channels[0].target = originalWorker.id
_ = library.channels[0].submit()
assert(library.reviewed(newer, in: destination.id) == nil)
print("Explicit result sharing, isolation, grant rotation and stale revision checks passed")

var preferred = home
preferred.setPreference("Lead with a summary", from: home.turns[0].id)
assert(preferred.preferenceSource == home.turns[0].id && travel.preference.isEmpty)
preferred.setPreference("Show dates")
assert(preferred.preferenceSource == nil)
preferred.setPreference("")
assert(preferred.preference.isEmpty && preferred.turns.count == home.turns.count)
print("Scoped preference replacement and forgetting passed")

var composing = Channel(name: "Parallel", draft: "Review", parallelReview: true)
let mainTask = composing.submit()!
let reviewer = composing.workers[1]
composing.draft = "Main draft"
composing.address(mainTask.id)
assert(composing.draft.isEmpty)
composing.draft = "First reply"
composing.address(reviewer.id)
assert(composing.draft.isEmpty)
composing.draft = "Private review draft"
composing = try JSONDecoder().decode(Channel.self, from: JSONEncoder().encode(composing))
composing.address(mainTask.id)
assert(composing.draft == "First reply")
_ = composing.submit()
assert(composing.draft == "Main draft" && composing.target == nil)
composing.turns[0].workers[0].answer = "First revision"
composing.address(mainTask.id)
composing.draft = "Second reply"
_ = composing.submit()
composing.address(mainTask.id)
composing.draft = "Third reply"
let third = composing.submit()!
let sequence = composing.context(for: third).compactMap { $0["content"] }
assert(
    Array(sequence.suffix(5)) == ["Review", "First reply", "First revision", "Second reply", "Third reply"])
assert(!sequence.contains("Private review draft"))
composing.address(reviewer.id)
assert(composing.draft == "Private review draft")
composing.address(nil)
assert(composing.draft == "Main draft")
print("Recipient-specific drafts, relaunch and correction chronology passed")
assert(third.answer(beforeRevisionAt: 1) == "First revision")
assert(third.answer(beforeRevisionAt: 0) == nil && third.unplacedAnswers.isEmpty)
var historic = third
historic.answerPositions = nil
assert(historic.answer(beforeRevisionAt: 1) == nil && historic.unplacedAnswers == ["First revision"])
var returning = restored
assert(returning.channels[0].changes.map(\.id) == [revision.id, other.id])
assert(returning.channels[1].changes.isEmpty)
returning.open(home.id)
assert(!returning.channels[0].unread && returning.channels[0].changes.count == 2)
let previousSummary = returning.channels[0].changes
returning.channels[0].setReply("Resume after reading", for: revision.id)
let resumed = returning.channels[0].revise(revision.id)!
assert(returning.channels[0].changes.map(\.id) == [other.id])
returning.open(travel.id)
assert(returning.channels[0].unread && returning.channels[0].changes.map(\.id) == [other.id])
assert(
    returning.update(resumed.id, generation: resumed.generation) {
        $0.note = "Check access"
        $0.phase = .blocked
    })
assert(returning.channels[0].preview == "Check access")
returning.open(home.id)
let attention = returning.channels[0].changes.first!
assert(attention.route.resolve(in: returning.channels[0])?.id == resumed.id)
assert(attention.needsAttention && attention.summary == "Check access")
assert(returning.channels[0].changes.map(\.id) == [resumed.id, other.id])
returning.channels[0].acknowledge(previousSummary)
assert(returning.channels[0].changes.map(\.id) == [resumed.id])
returning.channels[0].acknowledge([attention])
assert(returning.channels[0].changes.isEmpty && returning.channels[0].blocked?.id == resumed.id)
print("Channel return summaries, revision cleanup, paused tasks and independent decisions passed")

let pacific = TimeZone(identifier: "America/Los_Angeles")!
let regular = ISO8601DateFormatter().date(from: "2026-03-06T17:00:00Z")!
let once = ReminderSchedule(date: regular, frequency: .once, zone: pacific).components
assert(once.date == regular && once.weekday == nil)
let weekly = ReminderSchedule(date: regular, frequency: .weekly, zone: pacific).components
let dailyAlert = ReminderSchedule(date: regular, frequency: .daily, zone: pacific).components
assert(
    dailyAlert.weekday == nil && dailyAlert.year == nil && dailyAlert.month == nil && dailyAlert.day == nil)
assert(dailyAlert.hour == weekly.hour && dailyAlert.minute == weekly.minute && dailyAlert.timeZone == pacific)
assert(ReminderSchedule.Frequency(repeats: true, components: dailyAlert) == .daily)
assert(ReminderSchedule.Frequency(repeats: true, components: weekly) == .weekly)
assert(ReminderSchedule.Frequency(repeats: false, components: once) == .once)
assert(weekly.weekday == 6 && weekly.hour == 9 && weekly.minute == 0)
assert(weekly.year == nil && weekly.month == nil && weekly.day == nil)
let following = weekly.calendar!.nextDate(after: regular, matching: weekly, matchingPolicy: .nextTime)
assert(following == ISO8601DateFormatter().date(from: "2026-03-13T16:00:00Z"))
print("Fixed instant and weekly local reminder across daylight saving passed")
var navigation = ReminderNavigation()
let editor = UUID()
let confirmation = UUID()
let reminderID = UUID()
let earlierTap = ReminderTap(identifier: reminderID.uuidString, attempt: UUID().uuidString)!
let latestTap = ReminderTap(identifier: "result." + reminderID.uuidString, attempt: UUID().uuidString)!
assert(earlierTap.attempt == nil && latestTap.attempt != nil)
assert(ReminderTap(identifier: "result.invalid") == nil)
let missingAttempt = ReminderTap(identifier: "result." + reminderID.uuidString, attempt: "bad")!
assert(missingAttempt.id == earlierTap.id && missingAttempt.attempt == nil)
assert(earlierTap.scheduled && !latestTap.scheduled && !missingAttempt.scheduled)
navigation.setPresented(true, for: editor)
navigation.receive(earlierTap)
navigation.setPresented(true, for: confirmation)
navigation.receive(latestTap)
assert(navigation.ready == nil && !navigation.consume(latestTap))
navigation.setPresented(false, for: confirmation)
navigation.setPresented(false, for: confirmation)
assert(navigation.ready == nil)
navigation.setPresented(false, for: editor)
assert(navigation.ready == latestTap && !navigation.consume(earlierTap))
assert(navigation.consume(latestTap) && !navigation.consume(latestTap))
assert(navigation.ready == nil)
print("Nested dialogs defer notification routing and only the latest tap opens once")
var reminderRoom = Channel(name: "Scope")
let requestTarget = Turn(prompt: "Check the draft", workers: [])
reminderRoom.turns = [requestTarget]
let upcomingTarget = BriefItem(kind: .commitment, text: "Check in", due: following)
let closedTarget = BriefItem(kind: .commitment, text: "Closed", due: following, done: true)
reminderRoom.savedItems = [upcomingTarget, closedTarget]
var notifications = Workspace()
notifications.channels[0].draft = "Unfinished"
let oldNote = BriefItem(kind: .fact, text: "Converted")
reminderRoom.savedItems?.append(oldNote)
reminderRoom.archived = true
notifications.channels.append(reminderRoom)
assert(
    notifications.reminderDestination(upcomingTarget.id)
        == .followUp(channel: reminderRoom.id, item: upcomingTarget.id))
assert(notifications.reminderDestination(requestTarget.id) == .request(channel: reminderRoom.id))
assert(notifications.reminderDestination(closedTarget.id) == .completed)
assert(notifications.reminderDestination(oldNote.id) == .unavailable)
assert(Workspace().reminderDestination(requestTarget.id) == .unavailable)
notifications.remove(reminderRoom.id)
assert(notifications.reminderDestination(upcomingTarget.id) == .unavailable)
assert(
    notifications.channels[0].draft == "Unfinished" && notifications.selected == notifications.channels[0].id)
print("Archived reminder routing, completion, converted notes, account isolation and deletion passed")
let oneShot = ReminderSchedule(date: regular, frequency: .once, zone: pacific)
let repeating = ReminderSchedule(date: following!, frequency: .weekly, zone: pacific)
let alerts = [
    PendingReminder(id: UUID(), schedule: oneShot),
    PendingReminder(id: requestTarget.id, schedule: repeating),
    PendingReminder(id: closedTarget.id, schedule: repeating),
    PendingReminder(id: upcomingTarget.id, schedule: oneShot),
]
let upcomingAlerts = reminderRoom.reminders(alerts, now: regular.addingTimeInterval(-1))
assert(upcomingAlerts.map(\.id) == [upcomingTarget.id, requestTarget.id])
assert(reminderRoom.reminders(alerts, now: regular).map(\.id) == [requestTarget.id])
assert(Channel(name: "Other").reminders(alerts, now: .distantPast).isEmpty)
assert(upcomingAlerts.allSatisfy { reminderRoom.reminderTarget($0.id, prompt: $0.prompt, due: $0.due) })
assert(!reminderRoom.reminderTarget(upcomingTarget.id, prompt: "Old", due: following))
assert(!reminderRoom.reminderTarget(upcomingTarget.id, prompt: upcomingTarget.text, due: regular))
assert(!reminderRoom.reminderTarget(closedTarget.id, prompt: closedTarget.text, due: following))
print("Reminder scope, order, one-shot expiry, completion, unknown IDs and stale edits passed")
let supplied = "📦 See 01234567, then 0123456789. Skip abcdefab and x01234567. [Open](https://example.org)"
let cited = report.citations(in: supplied).text
assert(String(cited.characters) == supplied)
assert(cited.runs.compactMap { $0.link } == [evidence[0].url, evidence[0].url])
var collision = report
collision.evidence.append(
    Evidence(
        id: "01234567" + String(repeating: "f", count: 32),
        title: "Other", url: URL(string: "https://github.com")!))
assert(collision.citations(in: "01234567").text.runs.allSatisfy { $0.link == nil })
let ambiguous = collision.citations(in: "Commit 01234567, commit 01234567, SHA 0123456789")
assert(ambiguous.unmatched == ["Commit 01234567"])
assert(ambiguous.text.runs.compactMap(\.link) == [evidence[0].url])
assert(clean.citations(in: "PR #12 and commit 12345678").warning == nil)
assert(report.citations(in: "20261201, deadbeef, xPR #12").warning == nil)
collision.evidence[0].url = URL(string: "https://example.org")!
assert(collision.citations(in: "0123456789").text.runs.allSatisfy { $0.link == nil })
print("Inline citations preserve text and only link unique reviewed GitHub commits")

var room = Channel(name: "Context")
for i in 0..<7 {
    room.draft = "Prompt-\(i)"
    _ = room.submit()
    room.turns[i].workers[0].phase = .finished
    room.turns[i].workers[0].answer = "Answer-\(i)"
}
room.draft = "Next"
let followUp = room.submit()!
let snap = room
let full = room.context(for: followUp)
assert(full.count == 13 && !full.description.contains("Prompt-0"))
room.turns[4].omitFromContext = true
let reduced = room.context(for: followUp)
assert(reduced.count == 11 && !reduced.description.contains("Answer-4"))
assert(!reduced.description.contains("Prompt-0"))
rejects { try Workspace(room).checkContext(for: followUp, from: snap) }
try Workspace(snap).checkContext(for: followUp, from: room)
var steering = snap
let targetID = steering.turns[4].workers[0].id
steering.setReply("Clarify", for: targetID)
let correction = steering.revise(targetID)!
let scoped = steering.context(for: correction).compactMap { $0["content"] }
assert(scoped == ["Prompt-2", "Answer-2", "Prompt-3", "Answer-3", "Prompt-4", "Answer-4", "Clarify"])
let steeringSnapshot = steering
steering.draft = "Another job"
_ = steering.submit()
try Workspace(steering).checkContext(for: correction, from: steeringSnapshot)
steering.turns[2].omitFromContext = true
rejects { try Workspace(steering).checkContext(for: correction, from: steeringSnapshot) }
steering.turns[1].workers[0].phase = .paused
let olderRetry = steering.retry(steering.turns[1].workers[0], in: steering.turns[1].id)!
assert(steering.context(for: olderRetry).compactMap { $0["content"] } == ["Prompt-1"])
print("Steering and retry stay inside the preview without cancelling concurrent requests")
room.recentMessages = false
assert(room.context(for: followUp).count == 1)
let privateRoom = try JSONDecoder().decode(Channel.self, from: JSONEncoder().encode(room))
assert(!privateRoom.usesRecentMessages && privateRoom.turns[4].omitFromContext == true)
room.address(room.turns[4].workers[0].id)
room.draft = "Explain"
let targeted = room.submit()!
let thread = room.context(for: targeted).description
assert(thread.contains("Prompt-4") && thread.contains("Answer-4") && !thread.contains("Prompt-3"))
print("Channel context switches, exclusions, stable preview window and explicit thread replies passed")

var decisionRoom = Channel(name: "Review", draft: "Question")
let ordinaryWorker = decisionRoom.submit()!
decisionRoom.turns[0].workers[0].answer = "Plain answer"
decisionRoom.turns[0].workers[0].phase = .finished
assert(decisionRoom.turns[0].ordinaryAnswer?.id == ordinaryWorker.id)
decisionRoom.turns[0].workers[0].recordTool(Date())
assert(decisionRoom.turns[0].ordinaryAnswer == nil)
decisionRoom.draft = "Compare"
decisionRoom.parallelReview = true
_ = decisionRoom.submit()
let pairID = decisionRoom.turns[1].id
assert(decisionRoom.turns[1].activity == "2 tasks working")
decisionRoom.turns[1].workers[0].phase = .paused
decisionRoom.turns[1].workers[0].answer = "Some findings"
decisionRoom.turns[1].workers[1].phase = .blocked
let waiting = decisionRoom.turns[1].needsDecision!
assert(waiting.title == "Independent review")
assert(decisionRoom.resolve(waiting, in: pairID))
assert(decisionRoom.turns[1].workers[1].phase == .closed)
assert(!decisionRoom.resolve(waiting, in: pairID))
let pausedWorker = decisionRoom.turns[1].needsDecision!
var staleWorker = pausedWorker
staleWorker.generation = UUID()
assert(!decisionRoom.resolve(staleWorker, in: pairID))
assert(decisionRoom.resolve(pausedWorker, in: pairID))
assert(decisionRoom.turns[1].workers[0].phase == .partial && decisionRoom.turns[1].needsDecision == nil)
assert(decisionRoom.turns[1].ordinaryAnswer == nil)
print("Conversation presentation, blocked priority and generation-safe resolution passed")

// Registered suites — one call per line, sorted alphabetically by symbol.
try ArchiveCompatibilityChecks.run()
try await ChannelPageChecks.run()
try await ComposerChecks.run()
try await ConnectorChecks.run()
try await CutChecks.run()
try await DeviceDataChecks.run()
try await DocsChecks.run()
try await EvidenceCardChecks.run()
try await FakeResponsesChecks.run()
try await GitHubChecks.run()
try await GitHubWriteChecks.run()
try await GmailChecks.run()
try await GoogleChecks.run()
try await HandoffChecks.run()
try await HistoryChecks.channelRead()
try await HistoryChecks.checkChangeAlerts()
try await HistoryChecks.checkContinuation()
try await HistoryChecks.checkPause()
try await HistoryChecks.checkProblemAlerts()
try await HistoryChecks.checkPublicRefresh()
try await HistoryChecks.checkPulls()
try await HistoryChecks.checkReturns()
try await HistoryChecks.checkWorkspaceReturns()
try await HistoryChecks.continueQuestion()
try HistoryChecks.formatRequest()
try HistoryChecks.personalReview()
try await HistoryChecks.publicQuestion()
try await HistoryChecks.quietChecks()
try await HistoryChecks.resumeCommits()
try await HistoryChecks.resumePulls()
try HistoryChecks.reviewDates()
try HistoryChecks.revisit()
try HistoryChecks.revisitVersion()
try await HistoryChecks.run()
try HistoryChecks.saveCommitReview()
try await HistoryChecks.splitReview()
try await HistoryChecks.weeklyInstructions()
try await InferenceChecks.checkBrokenResponses()
try await InferenceChecks.checkWeb()
try await InferenceChecks.run()
try await InvestigationChecks.run()
try LiveSurfaceChecks.check()
try LivingDocumentChecks.run()
try LivingDocumentChecks.store()
try await MicrosoftChecks.run()
try await OAuthChecks.run()
try await ProactiveChecks.run()
try await PropertyChecks.run()
try await RecoveryChecks.run()
try RouterChecks.run()
try await RoutineChecks.run()
try await SecondMessageChecks.run()
try await SecurityChecks.run()
try await SessionChecks.checkPlanJourney()
try await SessionChecks.run()
try SessionChecks.verifyObservation()
try await SettingsChecks.run()
try ShareChecks.run()
try StorageChecks.run()
try StorageChecks.runStore()
try await SyncChecks.run()
try await WebPageChecks.run()
try await WorkerChecks.checkAccessRecovery()
try await WorkerChecks.checkAdmissionRecovery()
try await WorkerChecks.checkAnswerEnding()
try await WorkerChecks.checkAssignmentStop()
try await WorkerChecks.checkCalculation()
try await WorkerChecks.checkCombinedAnswers()
try await WorkerChecks.checkComparisonRetry()
WorkerChecks.checkComposerStopAnswer()
try await WorkerChecks.checkConcurrentFailures()
try await WorkerChecks.checkContinuation()
try await WorkerChecks.checkContinuedProcessing()
try WorkerChecks.checkConversationMove()
try await WorkerChecks.checkDeviceData()
try await WorkerChecks.checkDirection()
try await WorkerChecks.checkDirectionScope()
try WorkerChecks.checkDraftCheckpoints()
try await WorkerChecks.checkDraftReview()
try await WorkerChecks.checkErasure()
try await WorkerChecks.checkFormatExample()
try await WorkerChecks.checkGmailReads()
try await WorkerChecks.checkGoogleReads()
try await WorkerChecks.checkImport()
try await WorkerChecks.checkIncompleteResponse()
try await WorkerChecks.checkLiveComparisonReply()
try await WorkerChecks.checkLiveReplyReview()
try await WorkerChecks.checkLocalStop()
try await WorkerChecks.checkMixedCorrection()
try WorkerChecks.checkPreferenceReview()
try await WorkerChecks.checkPrivatePlan()
try await WorkerChecks.checkReadStops()
WorkerChecks.checkReadingPosition()
try await WorkerChecks.checkReplyReview()
try await WorkerChecks.checkResultAlerts()
try await WorkerChecks.checkRetry()
try await WorkerChecks.checkReviewedContext()
try await WorkerChecks.checkRoleWithdrawal()
try await WorkerChecks.checkSavedQuestionRouting()
try await WorkerChecks.checkSpecialists()
try await WorkerChecks.checkStreamingDirection()
try await WorkerChecks.checkStressCases()
try await WorkerChecks.run()
try await WriteChecks.run()
try checkAnswerCapture()
try checkAnswerPair()
try checkAttention()
try checkAttentionActions()
checkAttentionCache()
try checkBrief()
try await checkBriefTransfer()
try checkCalendarBatch()
try checkCalendarDraft()
try checkCatchUp()
try checkChannelPlan()
await checkChannelSuggestions()
try await checkComputer()
try checkConflictMove()
try checkDayPlan()
await checkDictation()
try await checkDocuments()
try await checkDueAlerts()
try checkHomeRequests()
checkInk()
try checkIntents()
try checkMembership()
try await checkMovedAlerts()
try checkPlanning()
try checkPreparedChanges()
try checkRecurringFollowUps()
try checkReminderRevision()
try checkResults()
try checkRoutineTriggers()
try checkSavedDrafts()
try await checkSchedules()
try checkSidebarSearch()
try await checkSnapshotReceipt()
try await checkSnapshots()
try checkSoloPlan()
try await checkSuccessorAlerts()
try checkTextComparison()
checkTranscriptWindow()
try await checkVaults()
try await checkVoiceConversation()

// Optional remote checks run last so a network outage cannot mask local failures.
do {
    if CommandLine.arguments.contains("--live-identity") { try await PublicIdentityCheck.run() }
    if CommandLine.arguments.contains("--live-docs") { try await DocsChecks.live() }
    if CommandLine.arguments.contains("--live-connector") { try await ConnectorChecks.live() }
    if CommandLine.arguments.contains("--live-directory") { try await OAuthChecks.liveDirectory() }
    if let flag = CommandLine.arguments.firstIndex(of: "--live-oauth"), CommandLine.arguments.count > flag + 1
    {
        try await OAuthChecks.live(CommandLine.arguments[flag + 1])
    }
    if CommandLine.arguments.contains("--live") { try await HistoryChecks.run(live: true) }
    if CommandLine.arguments.contains("--live-channel") { try await HistoryChecks.channelRead(live: true) }
    if CommandLine.arguments.contains("--live-resume") { try await HistoryChecks.resumePulls(live: true) }
    if CommandLine.arguments.contains("--live-page") { try await HistoryChecks.resumeCommits(live: true) }
    if CommandLine.arguments.contains("--live-split") { try await HistoryChecks.splitReview(live: true) }
    if CommandLine.arguments.contains("--live-question") {
        try await HistoryChecks.publicQuestion(live: true)
        try await HistoryChecks.continueQuestion(live: true)
        try await HistoryChecks.weeklyInstructions(live: true)
    }
    if CommandLine.arguments.contains("--live-association") { try await HistoryChecks.liveAssociation() }
} catch {
    let message =
        (error as? Problem)?.message
        ?? "Couldn’t reach the public API. Check your network or run scripts/test.sh offline."
    FileHandle.standardError.write(Data("Public source check failed. \(message)\n".utf8))
    exit(EXIT_FAILURE)
}

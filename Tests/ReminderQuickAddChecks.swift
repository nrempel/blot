import Foundation

func checkReminderQuickAdd() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2030, month: 1, day: day, hour: hour, minute: minute))!
    }
    let now = date(7, 12)
    func parse(_ text: String) -> ReminderQuickParser.Draft {
        ReminderQuickParser.parse(text, now: now, calendar: calendar)
    }
    assert(parse("Call the plumber on Friday").title == "Call the plumber")
    assert(parse("Call the plumber on Friday").schedule?.date == date(11, 9))
    assert(parse("Tomorrow 9am, call Sam").title == "call Sam")
    assert(parse("Call Sam tomorrow").schedule?.date == date(8, 9))
    assert(parse("Call Sam tomorrow at 17:00").title == "Call Sam")
    assert(parse("Call Sam tomorrow at 17:00").schedule?.date == date(8, 17))
    assert(parse("Friday 00:05, send the report").schedule?.date == date(11, 0, 5))
    assert(parse("Call Sam tomorrow at 25:00").schedule == nil)
    assert(parse("Review the week every Friday at 4:30 pm").schedule?.date == date(11, 16, 30))
    assert(parse("Review the week every Friday").schedule?.frequency == .weekly)
    assert(parse("Stretch daily").schedule?.frequency == .daily)
    assert(parse("Check the mail weekly").schedule?.date == date(14, 9))
    assert(parse("Put the bins out tonight").schedule?.date == date(7, 19))
    assert(parse("Water plants this weekend").schedule?.date == date(12, 9))
    assert(parse("Friday").title.isEmpty)
    assert(parse("  ").title.isEmpty)
    assert(!parse("Call Sam").hasDate)
    assert(parse("Call Sam tomorrow at 19pm").hasDate && parse("Call Sam tomorrow at 19pm").schedule == nil)

    let today = parse("Put the bins out tonight").schedule!
    let upcoming = parse("Call Sam tomorrow").schedule!
    let weekly = parse("Review the week every Friday").schedule!
    assert(ReminderGroup(schedule: today, now: now, calendar: calendar) == .today)
    assert(ReminderGroup(schedule: today, now: date(8, 1), calendar: calendar) == .today)
    assert(ReminderGroup(schedule: upcoming, now: now, calendar: calendar) == .upcoming)
    assert(ReminderGroup(schedule: weekly, now: now, calendar: calendar) == .repeating)
    assert(weekly.nextDate(after: now) == date(11, 9))
    assert(weekly.nextDate(after: date(11, 10)) == date(18, 9))
    assert(weekly.nextAfterCompletion(at: date(11, 10)) == date(18, 9))
    assert(weekly.nextAfterCompletion(at: date(11, 8)) == date(18, 9))
    assert(upcoming.nextAfterCompletion(at: now) == nil)

    var item = BriefItem(kind: .commitment, text: "Review the week")
    weekly.applyToFollowUp(&item)
    assert(item.valid && item.recurrence?.frequency == .weekly && item.alertOnRepeat == true)
    var repeating = Channel(name: "Repeating")
    assert(repeating.keep(item))
    var completed = item
    completed.done = true
    var successor: BriefItem?
    assert(repeating.recordBrief(completed, now: date(11, 10), successor: &successor))
    assert(repeating.brief.first(where: { $0.id == item.id })?.done == true)
    let record = SavedReminder(what: item.text, schedule: weekly, version: nil, createdInReminders: true)
    assert(successor.flatMap(record.successor(for:))?.schedule.date == date(18, 9))
    assert(successor.flatMap(record.successor(for:))?.schedule.frequency == .weekly)
    let snoozed = SavedReminder(
        what: item.text, schedule: weekly, version: nil, createdInReminders: true, snoozedUntil: date(11, 11))
    let editSchedule = snoozed.editSchedule(after: date(11, 10))
    assert(editSchedule.date == date(18, 9))
    let renamed = snoozed.applyingEdit(title: "Weekly review", schedule: editSchedule, from: editSchedule)
    assert(
        renamed.what == "Weekly review" && renamed.schedule == weekly && renamed.snoozedUntil == date(11, 11))
    let rescheduled = snoozed.applyingEdit(title: snoozed.what, schedule: upcoming, from: editSchedule)
    assert(rescheduled.schedule == upcoming && rescheduled.snoozedUntil == nil)
    let hours = QuietHours()
    assert(
        weekly.canDeliverSnoozeSeparately(
            until: date(11, 11), after: date(11, 10), hours: hours, calendar: calendar))
    assert(
        !weekly.canDeliverSnoozeSeparately(
            until: date(11, 11), after: date(11, 8), hours: hours, calendar: calendar))
    assert(
        !upcoming.canDeliverSnoozeSeparately(until: date(7, 13), after: now, hours: hours, calendar: calendar)
    )
    let snoozeID = ReminderNotificationID.snooze(item.id)
    assert(ReminderNotificationID.isSnooze(snoozeID) && ReminderNotificationID.target(snoozeID) == item.id)
    assert(ReminderNotificationID.target("reminder." + item.id.uuidString) == item.id)
    assert(ReminderNotificationID.target("reminder.snooze.invalid") == nil)
    upcoming.applyToFollowUp(&item)
    assert(item.valid && item.recurrence == nil && item.alertOnRepeat == nil)

    var channel = Channel(name: "Home")
    func suggestions(rows: [ChannelReminder] = []) -> [ReminderSuggestion] {
        ReminderSuggestion.recent(in: channel, rows: rows, now: now, calendar: calendar)
    }
    assert(suggestions().count == 3 && suggestions().allSatisfy { $0.source == nil })
    let turn = Turn(prompt: "Call Sam tomorrow", suggestedDate: date(8, 11), workers: [])
    channel.turns = [
        turn, Turn(prompt: "Private note", suggestedDate: date(8, 12), omitFromContext: true, workers: []),
        Turn(prompt: "Past note", suggestedDate: date(7, 9), workers: []),
        Turn(prompt: "Tomorrow", suggestedDate: date(8, 9), workers: []),
    ]
    assert(suggestions().map(\.title) == ["Call Sam"])
    assert(suggestions().first?.source == turn.id)
    assert(suggestions().first?.schedule.date == date(8, 11))
    assert(channel.keep(BriefItem(kind: .commitment, text: "Call Sam", source: turn.id, due: date(8, 11))))
    let row = ChannelReminder(id: turn.id, prompt: turn.prompt, due: nil, schedule: upcoming)
    assert(suggestions(rows: [row]).isEmpty)
    print("Reminder quick add, date parsing, grouping and channel suggestions passed")
}

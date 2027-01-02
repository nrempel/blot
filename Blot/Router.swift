import Foundation

#if canImport(Combine)
    import Combine
#endif

/// A page pushed from the conversation.
enum Route: Hashable {
    case worker(WorkerRoute)
    case docs(UUID)
    case channelPage(UUID, item: UUID?)
    case channelResults(UUID)

    var worker: WorkerRoute? {
        if case .worker(let route) = self { route } else { nil }
    }
}

struct TaskChoice: Identifiable {
    enum Action {
        case newQuestion, reviewNewAnswers, browserControls
        case task(RunningTask)
        case moveDraft(RunningTask)
        case combine(ThreadDraftPair)
        case savedQuestion(QuestionAddition)
    }
    let id = UUID()
    let direction: UUID?
    let options: [RunningTask]
    let message: String
    var reads: ReadStops? = nil
    var questions: [QuestionAddition] = []
}

struct SavedQuestionChoice: Identifiable {
    let id = UUID()
    let options: [QuestionAddition]
}

struct DocumentChoice: Identifiable {
    let id: UUID
    let url: URL
    let channel: UUID
    let owner: UUID?
}

struct PhotoChoice: Identifiable {
    let id: UUID
    let channel: UUID
    let owner: UUID?
    /// Attaches the picture itself, as Camera does, instead of only its text.
    var image = false
}

/// Everything the conversation presents over itself.
enum FullScreenCover: Identifiable {
    case camera
    case voice(UUID)

    var id: String {
        switch self {
        case .camera: "camera"
        case .voice(let channel): "voice-" + channel.uuidString
        }
    }
}

enum Sheet: Identifiable {
    case camera
    struct Capture {
        let channel: UUID
        let draft: String?
        let item: BriefItem
        var editing = false
    }

    case accounts
    case answerCapture(AnswerCapture)
    case attachment
    case briefEntry(Capture)
    case channels
    case computer(ComputerSetup)
    case computerSchedule(ScheduleDraft)
    case composerActions(ComposerActionGroup)
    case consent(SearchConsent?)
    case docsWatch(DocsWatch)
    case document(DocumentChoice)
    case draftReview(DraftReview)
    case followUpDraft(FollowUpReview)
    case format(FormatRequest)
    case gmail(UUID)
    case google(UUID)
    case home(HomeRequest)
    case microsoft(UUID)
    case newChannel(ChannelDraft)
    case page(PageReview)
    case photo(PhotoChoice)
    case picker(TaskChoice)
    case recurring(RecurringRevisit)
    case reminder(Turn)
    case replyReview(ReplyReview)
    case results
    case returnReview(ReturnReview)
    case revisit(Revisit)
    case role(RoleChange)
    case savedQuestion(SavedQuestionChoice)
    case shared(SharedItem)
    case source(continuing: String? = nil, alert: ReminderTap? = nil)
    case voice(UUID)
    case weekly(WeeklyStart)

    var id: String {
        switch self {
        case .camera: "camera"
        case .accounts: "accounts"
        case .answerCapture(let capture): "answerCapture-" + capture.id.uuidString
        case .attachment: "attachment"
        case .briefEntry(let capture): "briefEntry-" + capture.item.id.uuidString
        case .channels: "channels"
        case .computer(let setup): "computer-" + setup.id.uuidString
        case .computerSchedule(let draft): "computerSchedule-" + draft.id.uuidString
        case .composerActions(let group): "composerActions-" + group.rawValue
        case .consent: "consent"
        case .docsWatch(let watch): "docsWatch-" + watch.id.uuidString
        case .document(let choice): "document-" + choice.id.uuidString
        case .draftReview(let review): "draftReview-" + review.id.uuidString
        case .followUpDraft(let review): "followUpDraft-" + review.id.uuidString
        case .format(let request): "format-" + request.id.uuidString
        case .gmail(let channel): "gmail-" + channel.uuidString
        case .google(let channel): "google-" + channel.uuidString
        case .home(let request): "home-" + request.id.uuidString
        case .microsoft(let channel): "microsoft-" + channel.uuidString
        case .newChannel(let draft): "newChannel-" + draft.id.uuidString
        case .page(let review): "page-" + review.id.uuidString
        case .photo(let choice): "photo-" + choice.id.uuidString
        case .picker(let choice): "picker-" + choice.id.uuidString
        case .recurring(let proposal): "recurring-" + proposal.id.uuidString
        case .reminder(let turn): "reminder-" + turn.id.uuidString
        case .replyReview(let review): "replyReview-" + review.id.uuidString
        case .results: "results"
        case .returnReview(let review): "returnReview-" + review.id.uuidString
        case .revisit(let proposal): "revisit-" + proposal.id.uuidString
        case .role(let change): "role-" + change.id.uuidString
        case .savedQuestion(let choice): "savedQuestion-" + choice.id.uuidString
        case .shared(let item): "shared-" + item.id.uuidString
        case .source: "source"
        case .voice: "voice"
        case .weekly(let proposal): "weekly-" + proposal.id.uuidString
        }
    }

    var fullScreenCover: FullScreenCover? {
        switch self {
        case .camera: .camera
        case .voice(let channel): .voice(channel)
        default: nil
        }
    }

    /// Opening a channel from Siri or Spotlight never interrupts these.
    fileprivate var outlastsRouting: Bool {
        switch self {
        case .accounts, .camera, .computer, .gmail, .google, .microsoft, .voice: true
        default: false
        }
    }
}

enum ComposerActionGroup: String {
    case draft, computer
}

/// Owns where the conversation goes. One modal is up at a time and the next one waits for it to close,
/// so nothing that arrives later can replace what someone is working on.
@MainActor final class Router: ObservableObject {
    @Published var path = [Route]()
    @Published private(set) var sheet: Sheet?
    /// Stays set through the closing animation, after `sheet` is already empty.
    @Published private var onScreen: Sheet?
    @Published private var waiting = [Sheet]()
    private var dismissed: Sheet?

    var cover: FullScreenCover? { sheet?.fullScreenCover }

    var camera: Bool {
        get { if case .camera = cover { true } else { false } }
        set {
            if newValue {
                present(.camera)
            } else {
                dismiss { if case .camera = $0 { true } else { false } }
            }
        }
    }

    /// A notification waits while any of this is unfinished.
    var busy: Bool { sheet != nil || onScreen != nil || !waiting.isEmpty }

    func present(_ next: Sheet) {
        if sheet?.id == next.id {
            sheet = next
        } else if let index = waiting.firstIndex(where: { $0.id == next.id }) {
            waiting[index] = next
        } else if sheet == nil && onScreen == nil {
            sheet = next
        } else {
            waiting.append(next)
        }
    }

    func appeared(_ id: Sheet.ID) {
        if let sheet, sheet.id == id { onScreen = sheet }
    }

    func coverAppeared(_ id: FullScreenCover.ID) {
        if let sheet, sheet.fullScreenCover?.id == id { appeared(sheet.id) }
    }

    func dismiss() {
        guard let sheet else { return }
        dismissed = sheet
        self.sheet = nil
        // A sheet that never reached the screen has no closing animation to wait for.
        if onScreen == nil { advance() }
    }

    /// Withdraw matching sheets, whether they are up or still waiting. Returns the ones that never
    /// reached the screen, because SwiftUI reports no dismissal for those.
    @discardableResult func dismiss(where matches: (Sheet) -> Bool) -> [Sheet] {
        var unseen = waiting.filter(matches)
        waiting.removeAll(where: matches)
        if let sheet, matches(sheet) {
            if onScreen == nil { unseen.append(sheet) }
            dismiss()
        }
        return unseen
    }

    /// Call once the sheet has left the screen. Returns what closed, so its result can be used
    /// before `advance()` shows whatever was waiting.
    func closed() -> Sheet? {
        defer { dismissed = nil }
        // A late callback for an earlier sheet must not release the one that is up now.
        if let sheet, sheet.id == onScreen?.id { return dismissed }
        defer { onScreen = nil }
        return onScreen ?? dismissed
    }

    func advance() {
        guard sheet == nil, onScreen == nil, !waiting.isEmpty else { return }
        sheet = waiting.removeFirst()
    }

    /// Make room for a channel the user asked for outside Blot.
    func clear(keepingChannels: Bool) {
        dismiss { sheet in
            if case .channels = sheet, keepingChannels { return false }
            return !sheet.outlastsRouting
        }
    }
}

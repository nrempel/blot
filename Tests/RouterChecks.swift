import Foundation

/// A notification waits for everything a person could be in the middle of.
enum RouterChecks {
    @MainActor static func run() throws {
        let id = UUID()
        let item = BriefItem(kind: .remit, text: "Look after Studio")
        let page = try Passage(name: "notes.txt", bytes: Data("Fictional notes".utf8))
        let sheets: [Sheet] = [
            .accounts, .attachment, .briefEntry(.init(channel: id, draft: nil, item: item)),
            .channels, .composerActions(.draft), .composerActions(.computer), .results, .voice(id),
            .document(
                DocumentChoice(id: id, url: URL(fileURLWithPath: "/notes.pdf"), channel: id, owner: nil)),
            .newChannel(ChannelDraft(id: id, text: "Plan a trip")),
            .page(PageReview(id: id, owner: nil, job: nil, file: page)),
            .photo(PhotoChoice(id: id, channel: id, owner: nil)),
            .picker(TaskChoice(direction: nil, options: [], message: "Stop")),
            .returnReview(ReturnReview(channel: Channel(name: "Studio"), owner: nil, now: .now)),
            .savedQuestion(SavedQuestionChoice(options: [])), .source(continuing: "example/studio"),
        ]
        assert(Set(sheets.map(\.id)).count == sheets.count)
        for sheet in sheets { notificationWaits(for: sheet) }
        waitsInOrder()
        withdraws()
        closesBeforeAppearing()
        outsideRoutes()
        print("Router keeps one sheet up, in order, and notifications wait for unfinished work")
    }

    @MainActor private static func notificationWaits(for sheet: Sheet) {
        let router = Router()
        var navigation = ReminderNavigation()
        let tap = ReminderTap(identifier: UUID().uuidString)!
        var ready: ReminderTap? { router.busy ? nil : navigation.ready }

        router.present(sheet)
        if case .voice(let channel) = sheet {
            assert(router.cover?.id == FullScreenCover.voice(channel).id)
        } else {
            assert(router.cover == nil)
        }
        navigation.receive(tap)
        assert(ready == nil && router.sheet?.id == sheet.id)
        router.appeared(sheet.id)
        assert(ready == nil)
        router.dismiss()
        assert(router.sheet == nil && ready == nil, "Still closing")
        assert(router.cover == nil)
        assert(router.closed()?.id == sheet.id)
        router.advance()
        assert(ready == tap && navigation.consume(tap) && ready == nil)

        // The handler of a closing sheet can open another before the notification gets a turn.
        navigation.receive(tap)
        router.present(sheet)
        router.appeared(sheet.id)
        router.dismiss()
        _ = router.closed()
        router.present(.results)
        router.advance()
        assert(ready == nil && router.sheet?.id == Sheet.results.id)
    }

    @MainActor private static func waitsInOrder() {
        let router = Router()
        router.present(.composerActions(.draft))
        router.appeared(Sheet.composerActions(.draft).id)
        let earlier = Sheet.source(continuing: "example/first")
        let latest = Sheet.source(continuing: "example/latest")
        router.present(earlier)
        router.present(.attachment)
        router.present(latest)
        assert(
            router.sheet?.id == Sheet.composerActions(.draft).id,
            "A later sheet never replaces the one in use")
        for id in [latest.id, Sheet.attachment.id] {
            router.dismiss()
            _ = router.closed()
            router.advance()
            assert(router.sheet?.id == id)
            if case .source(let repo, _) = router.sheet { assert(repo == "example/latest") }
            router.appeared(id)
        }
        router.dismiss()
        router.present(.results)
        assert(router.sheet == nil, "Wait for the closing animation")
        _ = router.closed()
        router.advance()
        assert(router.sheet?.id == Sheet.results.id)

        let camera = Router()
        camera.camera = true
        assert(camera.busy)
        assert(camera.cover?.id == FullScreenCover.camera.id)
        camera.camera = false
        assert(!camera.busy)
    }

    @MainActor private static func withdraws() {
        let router = Router()
        router.present(.composerActions(.draft))
        router.appeared(Sheet.composerActions(.draft).id)
        let sheet = Sheet.voice(UUID())
        let isVoice: (Sheet) -> Bool = { if case .voice = $0 { true } else { false } }
        router.present(sheet)
        assert(router.dismiss(where: isVoice).map(\.id) == [sheet.id], "Never seen, so never dismissed")
        assert(router.sheet?.id == Sheet.composerActions(.draft).id)
        router.dismiss()
        assert(router.closed()?.id == Sheet.composerActions(.draft).id)
        router.advance()
        assert(router.sheet == nil && !router.busy)

        router.present(sheet)
        assert(router.dismiss(where: isVoice).map(\.id) == [sheet.id] && !router.busy)
        router.present(sheet)
        router.appeared(sheet.id)
        assert(router.dismiss(where: isVoice).isEmpty, "SwiftUI reports this one")
        assert(router.closed()?.id == sheet.id)
    }

    @MainActor private static func closesBeforeAppearing() {
        let router = Router()
        router.present(.composerActions(.draft))
        router.present(.results)
        router.dismiss()
        assert(router.sheet?.id == Sheet.results.id, "Nothing on screen to wait for")
        router.appeared(Sheet.results.id)
        assert(
            router.closed()?.id == Sheet.composerActions(.draft).id,
            "A late callback still reports its own sheet")
        router.advance()
        assert(router.sheet?.id == Sheet.results.id && router.busy)
    }

    @MainActor private static func outsideRoutes() {
        for kept in [Sheet.accounts, .microsoft(UUID()), .voice(UUID())] {
            let router = Router()
            router.present(kept)
            router.appeared(kept.id)
            router.present(.results)
            router.clear(keepingChannels: false)
            router.present(.channels)
            assert(router.sheet?.id == kept.id)
            router.dismiss()
            _ = router.closed()
            router.advance()
            assert(router.sheet?.id == Sheet.channels.id)
            router.appeared(Sheet.channels.id)
            router.clear(keepingChannels: true)
            router.present(.channels)
            assert(router.sheet?.id == Sheet.channels.id)
            router.clear(keepingChannels: false)
            assert(router.sheet == nil)
        }
    }
}

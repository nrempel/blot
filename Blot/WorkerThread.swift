import SwiftUI

/// Resolve the live worker on every render. The navigation stack retains IDs only.
struct WorkerThread: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let route: WorkerRoute
    let connect: () -> Void

    private var draft: Binding<String> {
        Binding(
            get: { store.channel.reply(to: route.worker) },
            set: { text in
                guard route.resolve(in: store.channel) != nil else { return }
                store.channel.setReply(text, for: route.worker)
            })
    }

    var body: some View {
        if let worker = route.resolve(in: store.channel) {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(worker.instructions.enumerated()), id: \.offset) { index, instruction in
                            Text(instruction)
                                .textSelection(.enabled)
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .background(
                                    Color(uiColor: .secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 21)
                                )
                                .padding(.leading, 30)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .id(index)
                            if index == 0 { evidence(worker) }
                            if let previous = worker.answer(beforeRevisionAt: index) {
                                answer(previous, title: "Earlier answer", worker: worker)
                            }
                        }
                        if !worker.answer.isEmpty {
                            answer(worker.answer, title: worker.title, worker: worker)
                        }
                        status(worker)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: worker.instructions.count, initial: true) { _, count in
                    guard count > 1 else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        reader.scrollTo(count - 1, anchor: .top)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(worker.title).font(.headline)
                        Text(store.channel.name + (store.tour ? " · Tour" : "")).font(.caption)
                            .foregroundStyle(.secondary)
                    }.lineLimit(1).accessibilityElement(children: .combine)
                }
                if worker.phase == .running {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Stop", systemImage: "stop.fill") { store.stop(worker) }
                            .accessibilityLabel("Stop " + worker.title)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer(worker) }
        } else {
            ContentUnavailableView("Task unavailable", systemImage: "text.bubble")
        }
    }

    private func answer(_ text: String, title: String, worker: Worker) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Ink()
                Text(title).font(.subheadline.weight(.semibold))
            }.accessibilityAddTraits(.isHeader)
            ResultText(worker: worker, text: text)
        }
    }

    @ViewBuilder private func evidence(_ worker: Worker) -> some View {
        if let file = worker.passage {
            DisclosureGroup(file.name) { Text(file.text).textSelection(.enabled) }.font(.subheadline)
        }
        if let link = worker.reference {
            if let origin = store.state.reviewed(link, in: route.channel) {
                Text("Earlier answer from " + origin.channelName + " · Included in the first request")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Original answer unavailable").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        if !worker.evidence.isEmpty || !worker.coverage.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    Text(worker.coverage).foregroundStyle(.secondary)
                    ForEach(worker.evidence) { item in
                        if store.tour {
                            Label(item.title, systemImage: "doc.text")
                        } else {
                            Link(destination: item.url) {
                                Label(
                                    String(item.id.prefix(8)) + " · " + item.title,
                                    systemImage: "arrow.up.right")
                            }
                        }
                    }
                }.padding(.top, 6)
            } label: {
                Label(worker.repo ?? "Evidence", systemImage: "doc.text")
            }.font(.subheadline)
        }
        if !worker.unplacedAnswers.isEmpty {
            DisclosureGroup("Earlier answers without a matching instruction") {
                ForEach(Array(worker.unplacedAnswers.enumerated()), id: \.offset) { _, text in
                    Text(text).textSelection(.enabled)
                }
            }
        }
    }

    private func status(_ worker: Worker) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if worker.phase == .running { ProgressView().controlSize(.small) }
                if let updated = worker.updated, worker.phase != .running {
                    let time = updated.formatted(
                        date: Calendar.current.isDateInToday(updated) ? .omitted : .abbreviated,
                        time: .shortened)
                    Text(worker.phase.rawValue + " · " + time).bold()
                } else {
                    Text(worker.phase.rawValue).bold()
                }
            }
            if !store.tour || worker.phase != .finished { Text(worker.note) }
        }.font(.subheadline).foregroundStyle(.secondary).accessibilityElement(children: .combine)
    }

    private func composer(_ worker: Worker) -> some View {
        let stop = Channel.isStop(draft.wrappedValue)
        let enabled =
            !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (stop || !store.loading)
        return VStack(alignment: .leading, spacing: 8) {
            if !store.canRequest && !stop {
                if let reason = store.state.planPause, store.label != nil {
                    PlanNotice(reason: reason, resume: connect)
                } else {
                    Button(
                        store.label == nil ? "Continue with ChatGPT" : "Check plan access", action: connect
                    )
                    .font(.subheadline).disabled(store.loading)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message " + worker.title, text: draft, axis: .vertical)
                    .lineLimit(1...6).padding(.vertical, 12).padding(.leading, 14)
                    .accessibilityIdentifier("thread-draft")
                Button {
                    if stop || store.canRequest {
                        store.submitReply(route, generation: worker.generation)
                    } else {
                        connect()
                    }
                } label: {
                    Image(systemName: stop ? "stop.fill" : "arrow.up").font(.headline.bold())
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(width: 36, height: 36)
                        .background(Color(uiColor: .label).opacity(enabled ? 1 : 0.22), in: Circle())
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain).disabled(!enabled)
                    .accessibilityLabel((stop ? "Stop " : "Send to ") + worker.title)
                    .accessibilityIdentifier("thread-send")
            }.padding(5).background(
                Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 27))
        }.padding(.horizontal, 16).padding(.vertical, 8).background(Color(uiColor: .systemBackground))
    }
}

struct ResultText: View {
    let worker: Worker
    let text: String

    var body: some View {
        Group {
            if worker.phase == .running || worker.evidence.isEmpty {
                Text(text)
            } else {
                Text(worker.cited(text))
            }
        }.lineSpacing(3).textSelection(.enabled)
    }
}

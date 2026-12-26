import SwiftUI

/// One agent up close: what it is asking or working on, and a way to answer.
struct AgentDetailView: View {
    static let height: CGFloat = 226

    let session: AgentSession
    let agents: AgentMonitor
    let goBack: () -> Void
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let failure {
                Text(failure).foregroundStyle(.red)
            }
        }
        .font(.system(size: 12))
        .padding(.top, 6)
        .padding(.bottom, 14)
        .frame(height: Self.height)
    }

    private var header: some View {
        HStack(spacing: 6) {
            IconButton(label: "All agents", symbol: "chevron.left", size: 11, action: goBack)
            AgentIcon(kind: session.kind)
            Text(session.displayName)
                .fontWeight(.semibold)
            Text(session.subtitle)
                .foregroundStyle(.white.opacity(0.5))
                .layoutPriority(-1)
            Spacer(minLength: 8)
            Text(session.state.label)
                .fontWeight(.medium)
                .foregroundStyle(session.state.tint)
                .fixedSize()
            IconButton(label: "Go to its window", symbol: "arrow.up.forward.app", size: 12) {
                attempt { try await agents.show(session) }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, -6) // Lines the icons up with the text below, not their hover circles.
    }

    @ViewBuilder private var content: some View {
        if let request = session.request {
            Group {
                if request.questions.isEmpty {
                    PermissionView(request: request) { reply(to: request, with: $0) }
                } else {
                    QuestionView(questions: request.questions) { reply(to: request, with: .replies($0)) }
                }
            }
            .modifier(WaitsBeforeClicks())
            .id(request.id) // A new request starts fresh.
        } else if session.state == .needsApproval {
            VStack(spacing: 10) {
                Text("This one has to be answered in its own window.")
                    .foregroundStyle(.white.opacity(0.6))
                PillButton(label: "Go to its window", isProminent: true) {
                    attempt { try await agents.show(session) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ChatView(session: session) { message in try await agents.send(message, to: session) }
                .id(session.id)
        }
    }

    private func reply(to request: AgentRequest, with answer: AgentRequest.Answer) {
        attempt {
            try agents.answer(request, answer)
            NotchWindow.giveBackKeyboard()
        }
    }

    private func attempt(_ action: @escaping () async throws -> Void) {
        failure = nil
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }
}

extension AgentSession {
    /// The tool and project, leaving out the tool when it is already the name.
    var subtitle: String {
        [title == nil ? nil : kind.name, projectName].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Answering

/// Exactly what the agent wants to do, with a yes and a no.
private struct PermissionView: View {
    let request: AgentRequest
    let answer: (AgentRequest.Answer) -> Void
    /// Formatting can leave things out, such as where a link goes, so the plan can also be read as written.
    @State private var showsSource = false

    var body: some View {
        let formatted = request.plan.flatMap { MarkdownView($0) }
        VStack(alignment: .leading, spacing: 8) {
            Text(request.plan != nil ? "Go ahead with this plan?" : "Allow \(request.tool)?")
                .fontWeight(.semibold)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let plan = request.plan {
                        if let formatted, !showsSource { formatted } else { exact(plan) }
                    }
                    if !request.details.isEmpty { exact(request.details) }
                }
                .padding(8)
            }
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 8))
            HStack(spacing: 8) {
                if formatted != nil {
                    PillButton(label: showsSource ? "Show formatted" : "Show original") { showsSource.toggle() }
                }
                Spacer()
                PillButton(label: "Deny") { answer(.deny) }
                PillButton(label: "Allow", isProminent: true) { answer(.allow) }
            }
        }
    }
}

private extension PermissionView {
    /// Commands and files are shown exactly as they are.
    func exact(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The agent's questions, one at a time, with its suggested answers and room for your own.
private struct QuestionView: View {
    let questions: [AgentRequest.Question]
    let send: ([String: String]) -> Void

    @State private var index = 0
    @State private var replies: [String: String] = [:]
    @State private var picked: Set<String> = []
    @State private var ownAnswer = ""

    private var question: AgentRequest.Question { questions[index] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(question.text)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .help(question.text)
                Spacer()
                if questions.count > 1 {
                    Text("\(index + 1) of \(questions.count)")
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(question.choices, id: \.label) { choice in
                        ChoiceRow(choice: choice, isPicked: picked.contains(choice.label)) { pick(choice.label) }
                    }
                }
            }
            .scrollIndicators(.automatic)
            // The next question's choices appear under the pointer, so a double click must not pick one.
            .modifier(WaitsBeforeClicks())
            .id(index)
            HStack(spacing: 8) {
                MessageField(hint: "Or type your own answer", text: $ownAnswer, submit: next)
                if question.allowsSeveral {
                    PillButton(label: index + 1 < questions.count ? "Next" : "Send", isProminent: true, action: next)
                        .disabled(reply.isEmpty)
                }
            }
        }
    }

    /// Several choices are joined with commas, the way Claude expects them.
    private var reply: String {
        let own = ownAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = question.choices.map(\.label).filter(picked.contains)
        return (chosen + (own.isEmpty ? [] : [own])).joined(separator: ", ")
    }

    private func pick(_ label: String) {
        if question.allowsSeveral {
            picked.formSymmetricDifference([label])
        } else {
            picked = [label]
            ownAnswer = ""
            next()
        }
    }

    private func next() {
        guard !reply.isEmpty else { return }
        replies[question.text] = reply
        if index + 1 < questions.count {
            index += 1
            picked = []
            ownAnswer = ""
        } else {
            send(replies)
        }
    }
}

private struct ChoiceRow: View {
    let choice: AgentRequest.Choice
    let isPicked: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(choice.label).fontWeight(.medium).layoutPriority(1)
                Text(choice.explanation).foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
                if isPicked { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 25)
            .background(.white.opacity(isPicked ? 0.24 : isHovered ? 0.18 : 0.09), in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(choice.explanation)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// The notch can open right under a click meant for something else. So buttons that answer wait a moment.
private struct WaitsBeforeClicks: ViewModifier {
    @State private var isReady = false

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(isReady)
            .task {
                try? await Task.sleep(for: .seconds(0.7))
                isReady = true
            }
    }
}

// MARK: - Chatting

/// The latest exchange with an agent, and a box to say something back.
private struct ChatView: View {
    let session: AgentSession
    let send: (String) async throws -> Void

    @State private var preview: ChatPreview?
    @State private var message = ""
    /// One message at a time, so they can't arrive mixed up.
    @State private var isSending = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let prompt = preview?.prompt { asked(prompt) }
                    if let reply = preview?.reply { said(reply) }
                    if preview?.prompt == nil, preview?.reply == nil {
                        Text(session.kind == .claude ? "Nothing said yet." : "Chat previews only work for Claude so far.")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let failure { Text(failure).foregroundStyle(.red) }
            footer
        }
        .task {
            guard session.kind == .claude else { return }
            while !Task.isCancelled {
                let latest = await ChatPreview.read(pid: session.pid)
                if latest != preview { preview = latest }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if session.place == nil {
            note("Replying from here works for agents in Orca and Terminal.")
        } else if session.isNested {
            note("Replying doesn't work for agents inside tmux or similar tools.")
        } else if let obstacle = session.place?.obstacle(for: session.kind) {
            note(obstacle)
        } else if session.state == .working {
            note(session.detail.map { "Working, using \($0). You can reply when it finishes." } ?? "Working. You can reply when it finishes.")
        } else if !session.canTakeMessages {
            note(session.state == .running
                ? "Replying needs \(session.kind.name)'s hook. Install it in Settings, then restart the agent."
                : "Go to its window to carry on.")
        } else {
            MessageField(hint: "Message \(session.displayName)", text: $message, submit: submit)
                .disabled(isSending)
                .opacity(isSending ? 0.5 : 1)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
    }

    private func asked(_ prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            speaker("You asked")
            Text(prompt).foregroundStyle(.white.opacity(0.9)).lineLimit(3)
        }
    }

    private func said(_ reply: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            speaker("\(session.kind.name) said")
            Group {
                if let formatted = MarkdownView(reply) {
                    formatted
                } else {
                    Text(reply.prefix(20_000))
                    if reply.count > 20_000 { note("Go to its window to read the rest.") }
                }
            }
            .foregroundStyle(.white.opacity(0.9))
        }
    }

    private func speaker(_ name: String) -> some View {
        Text(name).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
    }

    private func submit() {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        failure = nil
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await send(text)
                message = ""
                NotchWindow.giveBackKeyboard()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

/// A one-line text box that sends with Return.
private struct MessageField: View {
    let hint: String
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        TextField(hint, text: $text, prompt: Text(hint).foregroundStyle(.white.opacity(0.4)))
            .textFieldStyle(.plain)
            .onSubmit(submit)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(.white.opacity(0.1), in: .rect(cornerRadius: 8))
    }
}

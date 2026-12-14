import SwiftUI

struct PromptsControlView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedTaskID: UUID?
    @State private var newPromptText: String = ""
    @State private var speechService = SpeechPromptService()
    @State private var editingPrompt: PromptQueueItem?
    @State private var editDraftText: String = ""
    @State private var errorMessage: String?

    private var selectedTask: AgentTask? {
        if let selectedTaskID, let match = environment.taskService.tasks.first(where: { $0.id == selectedTaskID }) {
            return match
        }
        if let navID = environment.selectedTaskIDForNavigation,
           let match = environment.taskService.tasks.first(where: { $0.id == navID }) {
            return match
        }
        return environment.taskService.tasks.first
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 170, opacity: 0.4)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    sessionSelectorCard
                    sendAdditionalPromptCard

                    if let err = errorMessage ?? environment.remoteControlStore.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(AppTheme.danger)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let msg = environment.remoteControlStore.statusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(AppTheme.success)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let task = selectedTask {
                        queuedInstructionsSection(for: task)
                        conversationHistorySection(for: task)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .refreshable {
                await refreshPrompts()
            }
        }
        .navigationTitle("Prompts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingPrompt) { item in
            NavigationStack {
                Form {
                    Section("Edit Queued Prompt") {
                        TextField("Instruction", text: $editDraftText, axis: .vertical)
                            .lineLimit(3...8)
                    }
                }
                .navigationTitle("Edit Queued Prompt")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editingPrompt = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task {
                                do {
                                    try await environment.remoteControlStore.editQueuedPrompt(id: item.id, newText: editDraftText)
                                    editingPrompt = nil
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        }
                        .disabled(editDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .task {
            await refreshPrompts()
        }
    }

    private var sessionSelectorCard: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Target Antigravity Session")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)

                if environment.taskService.tasks.isEmpty {
                    Text("No sessions yet. Start your first task from the Home tab.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    Menu {
                        ForEach(environment.taskService.tasks) { task in
                            Button("#\(task.displayNumber) · \(task.repositoryName) — \(task.title)") {
                                selectedTaskID = task.id
                                Task { _ = try? await environment.taskService.fetchTask(id: task.id) }
                            }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedTask.map { "#\($0.displayNumber) · \($0.title)" } ?? "Select Session")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                if let task = selectedTask {
                                    Text("\(task.repositoryName) · \(task.featureBranch) · \(task.status.displayTitle)")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        .padding(10)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var sendAdditionalPromptCard: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Send Additional Instruction")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Button {
                        Task {
                            await speechService.toggleRecording { text in
                                newPromptText = text
                            }
                        }
                    } label: {
                        Label(speechService.isRecording ? "Stop" : "Voice", systemImage: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(speechService.isRecording ? AppTheme.danger : AppTheme.mutedVermilion)
                    }
                    .buttonStyle(.plain)
                }

                TextField("e.g., Fix the auth bug, improve mobile layout, or re-run tests...", text: $newPromptText, axis: .vertical)
                    .lineLimit(3...6)
                    .padding(12)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                InkPillButton(
                    title: selectedTask?.status.isActiveExecution == true ? "Queue for Active Session" : "Send to Antigravity",
                    trailingSymbol: "arrow.up.circle.fill"
                ) {
                    Task { await sendInstruction() }
                }
                .disabled(selectedTask == nil || environment.remoteControlStore.isMutating || newPromptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func queuedInstructionsSection(for task: AgentTask) -> some View {
        let items = environment.remoteControlStore.prompts(for: task.id)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Instruction Queue (\(items.count))")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if items.isEmpty {
                SectionCard {
                    Text("No queued instructions for this session. Any prompt sent while Antigravity is busy queues here cleanly.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ForEach(items) { item in
                    SectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("#\(item.position)")
                                    .font(.caption2.monospaced().weight(.bold))
                                    .foregroundStyle(AppTheme.textMuted)
                                Spacer()
                                promptStatusBadge(item.status)
                            }
                            Text(item.promptText)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textPrimary)
                            if let err = item.errorMessage, !err.isEmpty {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.danger)
                            }
                            if item.status == .queued {
                                HStack(spacing: 12) {
                                    Button("Edit") {
                                        editingPrompt = item
                                        editDraftText = item.promptText
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)

                                    Button("Cancel Prompt", role: .destructive) {
                                        Task {
                                            try? await environment.remoteControlStore.cancelQueuedPrompt(id: item.id)
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func conversationHistorySection(for task: AgentTask) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Session Conversation")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if task.messages.isEmpty {
                SectionCard {
                    Text("Pull down to refresh or open full details once the worker streams messages.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ForEach(task.messages) { message in
                    SectionCard {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(message.authorLabel)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(message.sender == .user ? AppTheme.mutedVermilion : AppTheme.inkBlack)
                                Spacer()
                                Text(message.timestamp.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                            Text(message.body)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }
                }
            }
        }
    }

    private func promptStatusBadge(_ status: PromptQueueStatus) -> some View {
        let color: Color = switch status {
        case .queued: AppTheme.warning
        case .running: AppTheme.accent
        case .completed: AppTheme.success
        case .cancelled: AppTheme.textMuted
        case .failed: AppTheme.danger
        }
        return Text(status.displayLabel.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func refreshPrompts() async {
        await environment.remoteControlStore.refresh(profileID: environment.workspaceStore.activeProfile?.id)
        if let id = selectedTask?.id {
            _ = try? await environment.taskService.fetchTask(id: id)
        }
    }

    private func sendInstruction() async {
        guard let task = selectedTask else { return }
        speechService.stopRecording()
        errorMessage = nil
        do {
            try await environment.remoteControlStore.enqueuePrompt(taskID: task.id, text: newPromptText)
            newPromptText = ""
            await refreshPrompts()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

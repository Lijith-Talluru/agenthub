import SwiftUI

struct PromptsControlView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedTaskID: UUID?
    @State private var selectedWindowFilterID: UUID?
    @State private var newPromptText: String = ""
    @State private var speechService = SpeechPromptService()
    @State private var editingPrompt: PromptQueueItem?
    @State private var editDraftText: String = ""
    @State private var errorMessage: String?

    private var scopedTasks: [AgentTask] {
        guard let wsID = selectedWindowFilterID,
              let ws = environment.workspaceStore.cloudWorkspaces.first(where: { $0.id == wsID }) else {
            return environment.taskService.tasks
        }
        return environment.taskService.tasks.filter { task in
            if task.localWorkspaceID == ws.id { return true }
            if let tw = task.windowID, !tw.isEmpty, tw == ws.shortWindowID { return true }
            if let tp = task.localWorkspacePath ?? task.acpCwd,
               tp.caseInsensitiveCompare(ws.workspacePath) == .orderedSame {
                return true
            }
            return false
        }
    }

    private var selectedTask: AgentTask? {
        if let selectedTaskID, let match = scopedTasks.first(where: { $0.id == selectedTaskID }) {
            return match
        }
        if let navID = environment.selectedTaskIDForNavigation,
           let match = scopedTasks.first(where: { $0.id == navID }) {
            return match
        }
        return scopedTasks.first
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 170, topOpacity: 0.42, bottomHeight: 135) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sessionSelectorCard
                    sendAdditionalPromptCard

                    if let err = errorMessage ?? environment.remoteControlStore.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(AppTheme.mutedVermilion)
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
                .padding(.top, 10)
                .padding(.bottom, 24)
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
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Target Window & Antigravity Session")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)

                if !environment.workspaceStore.cloudWorkspaces.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button("All Windows") {
                                selectedWindowFilterID = nil
                                selectedTaskID = nil
                            }
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selectedWindowFilterID == nil ? AppTheme.inkButton : AppTheme.subtleSurface, in: Capsule())
                            .foregroundStyle(selectedWindowFilterID == nil ? .white : AppTheme.textPrimary)

                            ForEach(environment.workspaceStore.cloudWorkspaces) { ws in
                                Button("\(ws.displayName) (\(ws.shortWindowID))") {
                                    selectedWindowFilterID = ws.id
                                    environment.selectedWorkspaceID = ws.id
                                    selectedTaskID = nil
                                }
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(selectedWindowFilterID == ws.id ? AppTheme.inkButton : AppTheme.subtleSurface, in: Capsule())
                                .foregroundStyle(selectedWindowFilterID == ws.id ? .white : AppTheme.textPrimary)
                            }
                        }
                    }
                }

                if scopedTasks.isEmpty {
                    Text("No sessions in this window yet. Start a New Task from Home or Live Projects.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    Menu {
                        ForEach(scopedTasks) { task in
                            Button("#\(task.displayNumber) · \(task.repositoryName)\(task.antigravitySessionID.map { " (\($0.prefix(8)))" } ?? "") — \(task.title)") {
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
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Follow-Up Instruction")
                        .font(.subheadline.weight(.bold))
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
                            .foregroundStyle(speechService.isRecording ? AppTheme.mutedVermilion : AppTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }

                TextField("e.g., Fix login edge case, refine mobile layout, or run tests again…", text: $newPromptText, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.subheadline)
                    .padding(12)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                InkPillButton(
                    title: selectedTask?.status.isActiveExecution == true ? "Queue for Active Session" : "Send to Antigravity",
                    trailingSymbol: "arrow.up.circle.fill",
                    isDisabled: selectedTask == nil || environment.remoteControlStore.isMutating || newPromptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    Task { await sendInstruction() }
                }
            }
        }
    }

    private func queuedInstructionsSection(for task: AgentTask) -> some View {
        let items = environment.remoteControlStore.prompts(for: task.id)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Instruction Queue (\(items.count))")
                .font(.headline.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)

            if items.isEmpty {
                SectionCard(padding: 14) {
                    Text("Instructions sent while Antigravity is running appear here cleanly and execute in order without losing context.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ForEach(items) { item in
                    SectionCard(padding: 14) {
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
                                    .foregroundStyle(AppTheme.mutedVermilion)
                            }
                            if item.status == .queued {
                                HStack(spacing: 10) {
                                    Button("Edit") {
                                        editingPrompt = item
                                        editDraftText = item.promptText
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)

                                    Button("Cancel Prompt", role: .destructive) {
                                        Task { try? await environment.remoteControlStore.cancelQueuedPrompt(id: item.id) }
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
                .font(.headline.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)

            if task.messages.isEmpty {
                SectionCard(padding: 14) {
                    Text("Pull down to refresh once Antigravity streams messages.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ForEach(task.messages) { message in
                    let isUser = message.sender == .user
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(message.authorLabel)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isUser ? AppTheme.mutedVermilion : AppTheme.champagneGold)
                            Spacer()
                            Text(message.timestamp.formatted(date: .omitted, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        Text(message.text)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isUser ? AppTheme.softBlush : AppTheme.cardBackground,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder((isUser ? AppTheme.sakuraPink : AppTheme.hairlineBorder).opacity(0.75), lineWidth: 1)
                    )
                }
            }
        }
    }

    private func promptStatusBadge(_ status: PromptQueueStatus) -> some View {
        let color: Color = switch status {
        case .queued: AppTheme.warning
        case .running: AppTheme.fujiBlue
        case .completed: AppTheme.sakuraSuccess
        case .cancelled: AppTheme.textMuted
        case .failed: AppTheme.mutedVermilion
        }
        return Text(status.displayLabel.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func refreshPrompts() async {
        if selectedWindowFilterID == nil {
            selectedWindowFilterID = environment.selectedWorkspaceID
        }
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
            try await environment.remoteControlStore.enqueuePrompt(
                taskID: task.id,
                text: newPromptText,
                localWorkspaceID: task.localWorkspaceID,
                windowID: task.windowID,
                acpSessionID: task.antigravitySessionID
            )
            newPromptText = ""
            await refreshPrompts()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

import SwiftUI

struct VoiceCommandView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedWorkspaceID: UUID?
    @State private var selectedSessionTaskID: UUID?
    @State private var startNewSession = false
    @State private var transcriptDraft: String = ""
    @State private var speechService = SpeechPromptService()
    @State private var isSubmitting = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var workspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var targetWorkspace: CloudWorkspaceRecord? {
        if let selectedWorkspaceID, let match = workspaces.first(where: { $0.id == selectedWorkspaceID }) {
            return match
        }
        if let envID = environment.selectedWorkspaceID, let match = workspaces.first(where: { $0.id == envID }) {
            return match
        }
        return workspaces.first(where: { $0.isFocusedWindow == true }) ?? workspaces.first(where: { $0.isEffectivelyLiveOpen }) ?? workspaces.first
    }

    private var scopedTasks: [AgentTask] {
        guard let ws = targetWorkspace else { return environment.taskService.tasks }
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

    private var selectedSession: AgentTask? {
        if startNewSession { return nil }
        if let selectedSessionTaskID, let match = scopedTasks.first(where: { $0.id == selectedSessionTaskID }) {
            return match
        }
        return scopedTasks.first
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 195, topOpacity: 0.55, bottomHeight: 135) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    voiceHeader
                    targetRoutingCard
                    microphoneStudioCard
                    editableTranscriptCard

                    if let feedbackMessage {
                        statusBanner(feedbackMessage, isError: false)
                    }
                    if let activeError = errorMessage ?? speechService.errorMessage {
                        statusBanner(activeError, isError: true)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if selectedWorkspaceID == nil {
                selectedWorkspaceID = environment.selectedWorkspaceID
            }
            await environment.reloadActiveWorkspaceData()
        }
        .onDisappear {
            speechService.stopRecording()
        }
    }

    private var voiceHeader: some View {
        HStack(spacing: 12) {
            SakuraEnsoEmblem(size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Voice Command")
                    .font(AppTheme.editorialFont(size: 24, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("Speech-to-text routed to Antigravity ACP")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer()
        }
    }

    private var targetRoutingCard: some View {
        SectionCard(padding: 14, goldBorder: targetWorkspace?.isEffectivelyLiveOpen == true) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Target Window & Session", systemImage: "macwindow")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    if let ws = targetWorkspace {
                        Text(ws.shortWindowID)
                            .font(AppTheme.monoFont(size: 11))
                            .foregroundStyle(AppTheme.mutedGold)
                    }
                }

                Menu {
                    if !workspaces.isEmpty {
                        Section("Antigravity Workspaces") {
                            ForEach(workspaces) { ws in
                                Button {
                                    selectedWorkspaceID = ws.id
                                    environment.selectedWorkspaceID = ws.id
                                    selectedSessionTaskID = nil
                                    startNewSession = false
                                } label: {
                                    HStack {
                                        Text("\(ws.displayName) (\(ws.isEffectivelyLiveOpen ? "Open" : "Saved"))")
                                        if ws.id == targetWorkspace?.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(targetWorkspace?.displayName ?? (environment.repositories.first?.fullName ?? "No workspace discovered"))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.textMuted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                if targetWorkspace != nil {
                    Menu {
                        Button("New Antigravity ACP Session") {
                            startNewSession = true
                            selectedSessionTaskID = nil
                        }
                        if !scopedTasks.isEmpty {
                            Section("Continue Session") {
                                ForEach(scopedTasks) { task in
                                    Button("#\(task.displayNumber) · \(task.title)") {
                                        startNewSession = false
                                        selectedSessionTaskID = task.id
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundStyle(AppTheme.sakuraPink)
                            Text(selectedSession.map { "Session #\($0.displayNumber) · \($0.title)" } ?? "Start New ACP Session")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(AppTheme.softBlush, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var microphoneStudioCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppTheme.deepIndigo)
                .overlay(
                    Image("ControlRoomIndigoBg")
                        .resizable()
                        .scaledToFill()
                        .opacity(0.42)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(AppTheme.mutedGold.opacity(speechService.isRecording ? 0.9 : 0.45), lineWidth: 1.2)
                )

            VStack(spacing: 14) {
                Button {
                    Task {
                        await speechService.toggleRecording { liveText in
                            transcriptDraft = liveText
                        }
                    }
                } label: {
                    ZStack {
                        if speechService.isRecording && !reduceMotion {
                            Circle()
                                .stroke(AppTheme.sakuraPink.opacity(0.45), lineWidth: 2)
                                .frame(width: 96, height: 96)
                                .scaleEffect(1.08)
                        }

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: speechService.isRecording
                                        ? [AppTheme.vermilionRed, AppTheme.deepIndigo]
                                        : [AppTheme.nightIndigoCard, AppTheme.deepIndigo],
                                    center: .center,
                                    startRadius: 4,
                                    endRadius: 40
                                )
                            )
                            .frame(width: 78, height: 78)
                            .overlay(
                                Circle()
                                    .strokeBorder(AppTheme.mutedGold, lineWidth: 1.8)
                            )

                        Image(systemName: speechService.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(speechService.isRecording ? AppTheme.softWhite : AppTheme.sakuraPink)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(speechService.isRecording ? "Stop Voice Dictation" : "Start Voice Dictation")

                VStack(spacing: 4) {
                    Text(speechService.isRecording ? "Listening on Device…" : "Tap to Dictate Instruction")
                        .font(AppTheme.editorialFont(size: 18, weight: .bold))
                        .foregroundStyle(AppTheme.softWhite)
                    Text("Uses Apple Speech Recognition on-device. Review & edit text below before dispatching.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.softWhite.opacity(0.75))
                        .multilineTextAlignment(.center)
                }
            }
            .padding(22)
        }
    }

    private var editableTranscriptCard: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Instruction Draft")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    if !transcriptDraft.isEmpty {
                        Button("Clear") {
                            transcriptDraft = ""
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.vermilionRed)
                    }
                }

                TextField("Speak above or type your Antigravity instruction…", text: $transcriptDraft, axis: .vertical)
                    .lineLimit(3...7)
                    .font(.subheadline)
                    .padding(12)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                InkPillButton(
                    title: isSubmitting
                        ? "Dispatching…"
                        : (selectedSession != nil ? "Send to Selected Session" : "Run in Antigravity"),
                    trailingSymbol: "paperplane.fill",
                    isDisabled: (targetWorkspace == nil && environment.repositories.isEmpty)
                        || transcriptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || isSubmitting
                ) {
                    Task { await sendVoicePrompt() }
                }
            }
        }
    }

    private func sendVoicePrompt() async {
        let trimmed = transcriptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speechService.stopRecording()
        isSubmitting = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isSubmitting = false }

        do {
            if let existing = selectedSession, let ws = targetWorkspace {
                try await environment.remoteControlStore.enqueuePrompt(
                    taskID: existing.id,
                    text: trimmed,
                    localWorkspaceID: ws.id,
                    windowID: ws.shortWindowID,
                    acpSessionID: existing.antigravitySessionID
                )
                transcriptDraft = ""
                feedbackMessage = "Queued voice prompt in \(ws.displayName) · Session #\(existing.displayNumber)."
            } else {
                let ws = targetWorkspace
                let repo = ws?.repositoryID.flatMap { id in environment.repositories.first(where: { $0.id == id }) }
                    ?? environment.repositories.first
                let created = try await environment.taskService.submitNewTask(
                    NewTaskSubmission(
                        repository: repo,
                        localWorkspace: ws,
                        providerKind: .antigravitySDK,
                        selectedModel: "agy-pro-default",
                        prompt: trimmed,
                        baseBranch: ws?.currentBranch ?? repo?.defaultBranch ?? "main",
                        autoFallbackEnabled: false,
                        workspaceProfileID: environment.workspaceStore.activeProfile?.id,
                        antigravityAccountID: environment.workspaceStore.activeAntigravityAccount?.id,
                        githubConnectionID: repo?.githubConnectionID ?? environment.workspaceStore.activeGitHubConnection?.id,
                        executionTarget: .containerWorker
                    )
                )
                transcriptDraft = ""
                selectedSessionTaskID = created.id
                feedbackMessage = "Dispatched Task #\(created.displayNumber) to Antigravity ACP."
            }
            await environment.reloadActiveWorkspaceData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func statusBanner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(isError ? AppTheme.vermilionRed : AppTheme.sakuraSuccess)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isError ? AppTheme.dangerSoft : AppTheme.successSoft), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

import SwiftUI

struct NewTaskView: View {
    let environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: NewTaskViewModel
    @State private var createdTask: AgentTask?
    @State private var isAdvancedExpanded = false
    @State private var speechService = SpeechPromptService()
    @FocusState private var isPromptFocused: Bool

    init(environment: AppEnvironment) {
        self.environment = environment
        _viewModel = State(initialValue: NewTaskViewModel(
            taskService: environment.taskService,
            repositoryService: environment.repositoryService,
            defaultProvider: environment.settings.defaultProvider,
            aiUsageStore: environment.aiUsageStore
        ))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.canvasBackground.ignoresSafeArea()

            SakuraTopWatermark(height: 150, opacity: 0.35)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

            FujiAtmosphereView(placement: .bottomFooter, height: 180, opacity: 0.7)
                .ignoresSafeArea(edges: .bottom)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if viewModel.repositories.isEmpty {
                        SakuraEmptyStateView(
                            title: "Connect a GitHub repository to get started.",
                            message: "Sync repositories inside your active workspace profile before submitting a cloud coding task."
                        )
                    } else {
                        projectSelectorCard
                    }
                    if viewModel.selectedProvider == .antigravitySDK,
                       environment.workspaceStore.antigravityAccounts.filter({ $0.authStatus == .connected }).isEmpty {
                        SakuraEmptyStateView(
                            title: "Connect your Antigravity account to begin.",
                            message: "Each workspace requires an authenticated Antigravity account before executing tasks."
                        )
                    }
                    promptEditorCard
                    chooseAgentSection
                    advancedOptionsAccordion
                    submitSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("New Task")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation { isAdvancedExpanded.toggle() }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(AppTheme.textPrimary)
                }
            }
        }
        .navigationDestination(item: $createdTask) { task in
            TaskDetailView(environment: environment, taskID: task.id)
        }
        .task {
            viewModel.activeWorkspaceProfileID = environment.workspaceStore.activeProfile?.id
            viewModel.activeGitHubConnectionID = environment.workspaceStore.activeGitHubConnection?.id
            viewModel.selectedAntigravityAccountID = environment.workspaceStore.activeAntigravityAccount?.id
            await viewModel.load(preselectedRepository: environment.preselectedRepositoryForNewTask)
            environment.preselectedRepositoryForNewTask = nil
        }
        .onDisappear {
            speechService.stopRecording()
        }
    }

    private var projectSelectorCard: some View {
        Menu {
            ForEach(viewModel.repositories) { repo in
                Button {
                    viewModel.selectRepository(repo)
                } label: {
                    Text("\(repo.name) (\(repo.fullName))")
                }
            }
        } label: {
            SectionCard(padding: 14) {
                HStack(spacing: 12) {
                    GitHubMarkBadge(size: 38)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Select Project")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(viewModel.selectedRepository?.name ?? "Choose Repository")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var promptEditorCard: some View {
        SectionCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $viewModel.promptText)
                        .focused($isPromptFocused)
                        .font(.body)
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(minHeight: 155)
                        .scrollContentBackground(.hidden)

                    if viewModel.promptText.isEmpty {
                        Text("Build a beautiful login page with Google authentication and modern UI.")
                            .font(.body)
                            .foregroundStyle(AppTheme.textMuted)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        Task {
                            let existingPrefix = viewModel.promptText.trimmingCharacters(in: .whitespacesAndNewlines)
                            await speechService.toggleRecording { transcript in
                                viewModel.promptText = existingPrefix.isEmpty
                                    ? transcript
                                    : "\(existingPrefix) \(transcript)"
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                            Text(speechService.isRecording ? "Stop Dictation" : "Voice Prompt")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(speechService.isRecording ? .white : AppTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            speechService.isRecording ? AppTheme.mutedVermilion : AppTheme.subtleSurface,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    if let speechError = speechService.errorMessage {
                        Text(speechError)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.danger)
                            .lineLimit(1)
                    } else if speechService.isRecording {
                        Text("Listening… you can edit text anytime.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.mutedVermilion)
                    }

                    Spacer()
                }
            }
        }
    }

    private var chooseAgentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Choose Agent")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(viewModel.selectedProvider == .antigravitySDK ? "Primary Engine" : "Secondary Engine")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(viewModel.selectedProvider == .antigravitySDK ? AppTheme.mutedVermilion : AppTheme.textSecondary)
            }

            HStack(spacing: 12) {
                agentChoiceCard(
                    kind: .antigravitySDK,
                    title: "Antigravity",
                    subtitle: "Primary agent"
                ) {
                    AntigravityBrandMark(size: 26)
                }

                agentChoiceCard(
                    kind: .gemini,
                    title: "Gemini",
                    subtitle: "Secondary API"
                ) {
                    GeminiBrandMark(size: 26)
                }
            }
        }
    }

    private func agentChoiceCard<Icon: View>(
        kind: CodingProviderKind,
        title: String,
        subtitle: String,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isSelected = viewModel.selectedProvider == kind
        return Button {
            viewModel.selectProvider(kind)
        } label: {
            HStack(spacing: 10) {
                icon()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? AppTheme.inkButton : AppTheme.hairlineBorder, lineWidth: isSelected ? 1.8 : 1)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var advancedOptionsAccordion: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isAdvancedExpanded.toggle()
                    }
                } label: {
                    HStack {
                        Text("Advanced Options")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Image(systemName: isAdvancedExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .buttonStyle(.plain)

                if isAdvancedExpanded {
                    Divider()
                    HStack {
                        Text("Model")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Picker("Model", selection: $viewModel.selectedModel) {
                            ForEach(viewModel.selectedProvider.availableModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    if viewModel.selectedProvider == .antigravitySDK,
                       !environment.workspaceStore.antigravityAccounts.isEmpty {
                        HStack {
                            Text("Antigravity Account")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Picker("Account", selection: $viewModel.selectedAntigravityAccountID) {
                                ForEach(environment.workspaceStore.antigravityAccounts) { acct in
                                    Text("\(acct.label) (\(acct.authStatus.displayLabel))")
                                        .tag(Optional(acct.id))
                                }
                            }
                            .pickerStyle(.menu)
                        }
                    }

                    HStack {
                        Text("Cloud Runner")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Picker("Runner", selection: $viewModel.selectedExecutionTarget) {
                            ForEach(WorkerExecutionTarget.allCases) { target in
                                Text(target.displayName).tag(target)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    HStack {
                        Text("Base Branch")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Text(viewModel.baseBranch)
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.textPrimary)
                    }

                    HStack {
                        Text("Auto-Fallback to Gemini")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Text(environment.aiUsageStore.budget.autoFallbackEnabled ? "Enabled" : "Disabled (Manual Only)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AppTheme.textPrimary)
                    }

                    Text("Provider abstraction: \(viewModel.selectedProvider.providerClassName). Antigravity is the primary cloud agent; Gemini serves as secondary engine.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }
            }
        }
    }

    private var submitSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(AppTheme.danger)
            }

            if viewModel.isSubmitting {
                PawLoadingView(size: 42, message: "Submitting task to cloud runner...")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }

            InkPillButton(
                title: viewModel.isSubmitting ? "Sending Task..." : "Send Task",
                trailingEmoji: "✨",
                isDisabled: !viewModel.canSubmit || (viewModel.selectedProvider == .antigravitySDK && environment.workspaceStore.antigravityAccounts.filter({ $0.authStatus == .connected }).isEmpty)
            ) {
                isPromptFocused = false
                Task {
                    if let task = await viewModel.submit() {
                        createdTask = task
                    }
                }
            }
        }
        .padding(.top, 4)
    }
}

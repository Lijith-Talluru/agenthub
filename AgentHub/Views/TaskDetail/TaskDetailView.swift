import SwiftUI

struct TaskDetailView: View {
    enum DetailMode: String, Hashable {
        case progress
        case chat
    }

    let environment: AppEnvironment
    @State private var viewModel: TaskDetailViewModel
    @State private var mode: DetailMode
    @State private var isShowingFullLogs = false
    @State private var speechService = SpeechPromptService()
    @State private var questionReplyDraft: String = ""
    @State private var isConfirmingRollback = false
    @FocusState private var isChatInputFocused: Bool

    init(environment: AppEnvironment, taskID: UUID, initialMode: DetailMode? = nil) {
        self.environment = environment
        let vm = TaskDetailViewModel(taskService: environment.taskService, taskID: taskID)
        _viewModel = State(initialValue: vm)
        if let initialMode {
            _mode = State(initialValue: initialMode)
        } else {
            let isActive = vm.task?.status.isActiveExecution ?? false
            _mode = State(initialValue: isActive ? .progress : .chat)
        }
    }

    var body: some View {
        Group {
            if let task = viewModel.task {
                ZStack {
                    AppTheme.canvasBackground.ignoresSafeArea()

                    if mode == .progress {
                        progressModeView(task)
                    } else {
                        chatModeView(task)
                    }
                }
                .navigationTitle("Task #\(task.displayNumber)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                withAnimation { mode = mode == .progress ? .chat : .progress }
                            } label: {
                                Label(mode == .progress ? "Open Chat & Review" : "View Progress", systemImage: mode == .progress ? "bubble.left.and.bubble.right" : "gauge.with.dots.needle.33percent")
                            }

                            if task.hasReadyPreview {
                                NavigationLink {
                                    PreviewBrowserView(environment: environment, taskID: task.id)
                                } label: {
                                    Label("Open Preview", systemImage: "safari")
                                }
                            }

                            if !task.changedFiles.isEmpty {
                                NavigationLink {
                                    CodeDiffView(task: task)
                                } label: {
                                    Label("Code Changes (\(task.changedFiles.count))", systemImage: "chevron.left.forwardslash.chevron.right")
                                }
                            }

                            if task.status.canCancel {
                                Divider()
                                Button("Cancel Task", role: .destructive) {
                                    Task { await viewModel.cancelTask() }
                                }
                            }
                        } label: {
                            Image(systemName: mode == .progress ? "ellipsis" : "slider.horizontal.3")
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }
                }
                .sheet(isPresented: $isShowingFullLogs) {
                    fullLogsSheet(task)
                }
                .sheet(isPresented: $viewModel.isShowingPRSheet) {
                    pullRequestSheet(task)
                }
                .alert("Rollback Feature Branch?", isPresented: $isConfirmingRollback) {
                    Button("Cancel", role: .cancel) {}
                    Button("Rollback Latest Commit", role: .destructive) {
                        Task { await viewModel.rollbackTask() }
                    }
                } message: {
                    Text("This reverts the latest commit on `\(task.featureBranch)` only. Your base branch `\(task.baseBranch)` remains untouched.")
                }
                .task(id: "\(task.status.rawValue)-\(environment.isLiveSupabaseActive)") {
                    await viewModel.refreshTask()
                    while !Task.isCancelled,
                          environment.isLiveSupabaseActive,
                          viewModel.task?.status.isActiveExecution == true {
                        try? await Task.sleep(for: .seconds(2.5))
                        if Task.isCancelled { break }
                        await viewModel.refreshTask()
                    }
                }
                .onDisappear {
                    speechService.stopRecording()
                }
            } else {
                ContentUnavailableView("Task Not Found", systemImage: "exclamationmark.triangle")
            }
        }
        .onAppear {
            environment.hiddenDockScreens.insert("TaskDetailView")
        }
        .onDisappear {
            environment.hiddenDockScreens.remove("TaskDetailView")
        }
    }

    // MARK: - Screen 4: Task Progress View (1:1 Reference Match)

    private func progressModeView(_ task: AgentTask) -> some View {
        ZStack(alignment: .top) {
            FujiAtmosphereView(placement: .topHeader, height: 190, opacity: 0.45)

            ScrollView {
                VStack(spacing: 20) {
                    // Circular progress ring around Robot Avatar
                    ZStack {
                        Circle()
                            .stroke(AppTheme.hairlineBorder, lineWidth: 7)
                            .frame(width: 132, height: 132)

                        Circle()
                            .trim(from: 0, to: max(0.15, task.progress))
                            .stroke(
                                AngularGradient(
                                    colors: [AppTheme.accent, AppTheme.indigo, Color(red: 0.42, green: 0.65, blue: 0.98)],
                                    center: .center
                                ),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 132, height: 132)

                        RobotAvatarView(size: 102)
                    }
                    .padding(.top, 8)

                    VStack(spacing: 4) {
                        Text(task.status.isActiveExecution ? "In Progress" : task.status.displayTitle)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)

                        Text(task.status.isActiveExecution ? "Agent is working on your request..." : "\(task.repositoryName) · \(task.featureBranch)")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    // 5-stage vertical checklist matching reference
                    progressChecklist(task)

                    if let plan = task.planSummary, !plan.isEmpty {
                        implementationPlanCard(plan)
                    }

                    // Live Logs Card
                    SectionCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Live Logs")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer()
                                Button {
                                    isShowingFullLogs = true
                                } label: {
                                    HStack(spacing: 3) {
                                        Text("View all")
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.bold))
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.textSecondary)
                                }
                            }

                            ForEach(task.logs.suffix(4)) { entry in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(AppTheme.textMuted)
                                        .frame(width: 44, alignment: .leading)
                                    Text(entry.message)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textPrimary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }

                    InkPillButton(title: "View Details", trailingSymbol: "arrow.right") {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            mode = .chat
                        }
                    }

                    if task.status == .failed || task.status == .cancelled {
                        Button {
                            Task { await viewModel.retryTask() }
                        } label: {
                            Label("Retry Task", systemImage: "arrow.clockwise.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AppTheme.sakuraBubble, in: Capsule())
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
        }
    }

    private func progressChecklist(_ task: AgentTask) -> some View {
        let milestones: [(label: String, threshold: Double)] = [
            ("Initializing environment", 0.12),
            ("Running AI agent", 0.32),
            ("Running tests", 0.55),
            ("Preparing changes", 0.72),
            ("Waiting for approval", 0.85)
        ]

        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(milestones.enumerated()), id: \.offset) { idx, item in
                let isDone = task.progress > item.threshold + 0.08 || task.status == .completed || task.status == .approved
                let isCurrent = !isDone && task.progress >= item.threshold - 0.12

                HStack(spacing: 14) {
                    VStack(spacing: 0) {
                        ZStack {
                            Circle()
                                .fill(isDone ? AppTheme.success : (isCurrent ? AppTheme.accent : AppTheme.hairlineBorder))
                                .frame(width: 24, height: 24)
                            if isDone {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            } else if isCurrent {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            } else {
                                Circle()
                                    .fill(AppTheme.textMuted.opacity(0.6))
                                    .frame(width: 6, height: 6)
                            }
                        }

                        if idx < milestones.count - 1 {
                            Rectangle()
                                .fill(AppTheme.hairlineBorder)
                                .frame(width: 2, height: 18)
                        }
                    }

                    Text(item.label)
                        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                        .foregroundStyle(isDone || isCurrent ? AppTheme.textPrimary : AppTheme.textMuted)
                        .padding(.bottom, idx < milestones.count - 1 ? 18 : 0)

                    Spacer()
                }
            }
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Screen 7: Task Chat & Review Mode (1:1 Reference Match)

    private func chatModeView(_ task: AgentTask) -> some View {
        VStack(spacing: 0) {
            // Quick artifact strip for Preview, Code Changes, and Status
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    StatusBadge(status: task.status, compact: true)

                    if task.hasReadyPreview {
                        NavigationLink {
                            PreviewBrowserView(environment: environment, taskID: task.id)
                        } label: {
                            Label("Open Preview", systemImage: "safari.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white, in: Capsule())
                                .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
                                .foregroundStyle(AppTheme.accent)
                        }
                    }

                    if !task.changedFiles.isEmpty {
                        NavigationLink {
                            CodeDiffView(task: task)
                        } label: {
                            Label("Code Changes (\(task.changedFiles.count))", systemImage: "chevron.left.forwardslash.chevron.right")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white, in: Capsule())
                                .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(task.messages) { msg in
                        chatBubbleRow(msg)
                    }

                    if let plan = task.planSummary, !plan.isEmpty {
                        implementationPlanCard(plan)
                    }

                    ForEach(task.pendingQuestions.filter(\.isPending)) { question in
                        agentQuestionCard(question)
                    }

                    if task.status == .reviewRequired {
                        reviewActionCard(task)
                    }

                    if task.status == .failed || task.status == .cancelled {
                        failedRetryCard(task)
                    }

                    if task.status == .approved || task.status == .pushing || task.status == .prCreated || task.status == .completed {
                        approvalAndGitHubCard(task)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            // Floating chat composer matching reference image
            chatComposerBar(task)
        }
    }

    @ViewBuilder
    private func chatBubbleRow(_ msg: ConversationMessage) -> some View {
        if msg.sender == .user {
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(msg.text)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(AppTheme.sakuraBubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text(msg.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                RobotAvatarView(size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(msg.text)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.03), radius: 6, x: 0, y: 2)

                    Text(msg.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }
                Spacer(minLength: 30)
            }
        }
    }

    private func implementationPlanCard(_ plan: String) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Antigravity Implementation Plan", systemImage: "list.bullet.clipboard")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
                Text(plan)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func reviewActionCard(_ task: AgentTask) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text(AgentTask.reviewPromptMessage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)

                HStack(spacing: 8) {
                    if task.hasReadyPreview {
                        NavigationLink {
                            PreviewBrowserView(environment: environment, taskID: task.id)
                        } label: {
                            Text("Open Preview")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(AppTheme.subtleSurface, in: Capsule())
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }

                    Button {
                        isChatInputFocused = true
                    } label: {
                        Text("Request Changes")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(AppTheme.sakuraBubble, in: Capsule())
                            .foregroundStyle(AppTheme.textPrimary)
                    }

                    Button {
                        Task { await viewModel.approveVersion() }
                    } label: {
                        Text("Approve Version")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(AppTheme.inkButton, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    private func approvalAndGitHubCard(_ task: AgentTask) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Final Approval & GitHub", systemImage: "arrow.triangle.pull")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(task.changedFiles.count) modified files")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("+\(task.totalAdditions) / -\(task.totalDeletions)")
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.success)
                    }
                    Spacer()
                    if let tests = task.testSummary {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(tests.passedCount)/\(tests.totalCount) tests")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text(tests.allChecksPassed ? "Lint & Build Passed" : "Checks Failed")
                                .font(.caption)
                                .foregroundStyle(tests.allChecksPassed ? AppTheme.success : AppTheme.danger)
                        }
                    }
                }
                .padding(10)
                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !task.changedFiles.isEmpty {
                    NavigationLink {
                        CodeDiffView(task: task)
                    } label: {
                        HStack {
                            Label("Review Full Git Diff", systemImage: "doc.text.magnifyingglass")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                Text("Main branch protection active: SparkFlow never merges into `\(task.baseBranch)` or deploys to production without explicit approval.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)

                if task.featureBranch != task.baseBranch,
                   task.featureBranch != "main",
                   task.featureBranch != "master",
                   task.commitSHA != nil {
                    Button(role: .destructive) {
                        isConfirmingRollback = true
                    } label: {
                        Label("Safe Rollback on \(task.featureBranch)", systemImage: "arrow.uturn.backward.circle")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(AppTheme.subtleSurface, in: Capsule())
                    }
                }

                if task.status == .approved {
                    InkPillButton(title: "Approve Commit & Push", trailingSymbol: "arrow.up.circle.fill") {
                        Task { await viewModel.approveAndPush() }
                    }
                } else if task.status == .pushing {
                    VStack(alignment: .leading, spacing: 8) {
                        if let sha = task.commitSHA {
                            Label("Pushed commit \(sha) to \(task.featureBranch)", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.success)
                        }
                        InkPillButton(title: "Create GitHub Pull Request", trailingSymbol: "arrow.triangle.pull") {
                            viewModel.isShowingPRSheet = true
                        }
                    }
                } else if let prNumber = task.pullRequestNumber, let prURL = task.pullRequestURL {
                    HStack {
                        Label("Pull Request #\(prNumber) Open", systemImage: "checkmark.seal.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.success)
                        Spacer()
                        Link("GitHub ↗", destination: prURL)
                            .font(.caption.weight(.bold))
                    }
                }
            }
        }
    }

    private func agentQuestionCard(_ question: AgentQuestion) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Agent Needs Your Input", systemImage: "questionmark.bubble.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.mutedVermilion)

                Text(question.questionText)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textPrimary)

                if let context = question.contextSummary {
                    Text(context)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                HStack(spacing: 8) {
                    TextField("Reply to resume task...", text: $questionReplyDraft)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button("Send") {
                        let reply = questionReplyDraft
                        questionReplyDraft = ""
                        Task { await viewModel.answerQuestion(questionID: question.id, reply: reply) }
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppTheme.inkButton, in: Capsule())
                    .foregroundStyle(.white)
                    .disabled(questionReplyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func failedRetryCard(_ task: AgentTask) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Task Recovery & Safe Retry", systemImage: "arrow.clockwise.circle")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.danger)

                if let err = task.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                if let stage = task.lastCheckpointStage {
                    Text("Last checkpoint: \(stage) · Retries: \(task.retryCount)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppTheme.textMuted)
                }

                InkPillButton(title: "Retry From Last Checkpoint", trailingSymbol: "arrow.clockwise") {
                    Task { await viewModel.retryTask() }
                }
            }
        }
    }

    private func chatComposerBar(_ task: AgentTask) -> some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    let prefix = viewModel.revisionInputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    await speechService.toggleRecording { transcript in
                        viewModel.revisionInputText = prefix.isEmpty ? transcript : "\(prefix) \(transcript)"
                    }
                }
            } label: {
                Image(systemName: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(speechService.isRecording ? .white : AppTheme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(speechService.isRecording ? AppTheme.mutedVermilion : Color.white, in: Circle())
                    .overlay(Circle().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
            }

            TextField("Type a message...", text: $viewModel.revisionInputText)
                .focused($isChatInputFocused)
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))

            Button {
                isChatInputFocused = false
                Task { await viewModel.sendRevisionFeedback() }
            } label: {
                ZStack {
                    Circle()
                        .fill(viewModel.revisionInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? AppTheme.textMuted : AppTheme.inkButton)
                        .frame(width: 42, height: 42)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .disabled(viewModel.revisionInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || task.status.isTerminal)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.canvasBackground.opacity(0.96))
    }

    // MARK: - Sheets

    private func fullLogsSheet(_ task: AgentTask) -> some View {
        NavigationStack {
            ScrollView {
                ExecutionLogConsoleView(logs: task.logs)
                    .padding(16)
            }
            .background(AppTheme.canvasBackground)
            .navigationTitle("Execution Logs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isShowingFullLogs = false }
                }
            }
        }
    }

    private func pullRequestSheet(_ task: AgentTask) -> some View {
        NavigationStack {
            Form {
                Section("Target") {
                    LabeledContent("Repository", value: task.repositoryName)
                    LabeledContent("Feature Branch", value: task.featureBranch)
                    LabeledContent("Base Branch", value: task.baseBranch)
                }
                Section("Pull Request Details") {
                    TextField("PR Title", text: $viewModel.prTitleDraft)
                    TextEditor(text: $viewModel.prBodyDraft)
                        .frame(minHeight: 100)
                }
            }
            .navigationTitle("Open Pull Request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { viewModel.isShowingPRSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create PR") {
                        Task { await viewModel.createPullRequest() }
                    }
                }
            }
        }
    }
}

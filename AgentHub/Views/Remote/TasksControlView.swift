import SwiftUI

enum TasksFilterOption: String, CaseIterable, Identifiable {
    case all = "All"
    case active = "Active"
    case completed = "Completed"
    case failed = "Failed"

    var id: String { rawValue }
}

struct TasksControlView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedFilter: TasksFilterOption = .all
    @State private var selectedWorkspaceFilterID: UUID?
    @State private var detailTaskID: UUID?
    @State private var diffTask: AgentTask?
    @State private var previewTaskID: UUID?
    @State private var isShowingPromptsSheet = false
    @State private var isShowingNewTaskSheet = false
    @State private var actionFeedback: String?
    @State private var actionError: String?

    private var tasks: [AgentTask] {
        guard let wsID = selectedWorkspaceFilterID,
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

    private var filteredTasks: [AgentTask] {
        switch selectedFilter {
        case .all:
            return tasks
        case .active:
            return tasks.filter { $0.status.isActiveExecution || $0.status == .queued || $0.status == .paused || $0.status == .reviewRequired }
        case .completed:
            return tasks.filter { $0.status == .completed || $0.status == .approved || $0.status == .prCreated }
        case .failed:
            return tasks.filter { $0.status == .failed || $0.status == .cancelled }
        }
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 170, topOpacity: 0.42, bottomHeight: 135) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    tasksHeaderCard
                    windowScopeChips

                    Picker("Task Filter", selection: $selectedFilter) {
                        ForEach(TasksFilterOption.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let actionFeedback {
                        statusBanner(actionFeedback, isError: false)
                    }
                    if let actionError {
                        statusBanner(actionError, isError: true)
                    }

                    if filteredTasks.isEmpty {
                        emptyTasksCard
                    } else {
                        ForEach(filteredTasks) { task in
                            taskRowCard(task)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .refreshable {
                await environment.reloadActiveWorkspaceData()
            }
        }
        .navigationTitle("Tasks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    isShowingPromptsSheet = true
                } label: {
                    Image(systemName: "text.bubble")
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .accessibilityLabel("Follow-up prompts queue")

                Button {
                    isShowingNewTaskSheet = true
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(AppTheme.champagneGold)
                }
                .accessibilityLabel("New coding task")
            }
        }
        .sheet(isPresented: $isShowingPromptsSheet) {
            NavigationStack {
                PromptsControlView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingNewTaskSheet) {
            NavigationStack {
                NewTaskView(environment: environment)
            }
        }
        .sheet(item: Binding(
            get: { detailTaskID.map { TaskIdentifiableUUID(id: $0) } },
            set: { detailTaskID = $0?.id }
        )) { wrapped in
            NavigationStack {
                TaskDetailView(environment: environment, taskID: wrapped.id)
            }
        }
        .sheet(item: $diffTask) { task in
            NavigationStack {
                CodeDiffView(task: task)
            }
        }
        .sheet(item: Binding(
            get: { previewTaskID.map { TaskIdentifiableUUID(id: $0) } },
            set: { previewTaskID = $0?.id }
        )) { wrapped in
            NavigationStack {
                PreviewBrowserView(environment: environment, taskID: wrapped.id)
            }
        }
        .task {
            if selectedWorkspaceFilterID == nil {
                selectedWorkspaceFilterID = environment.selectedWorkspaceID
            }
            await environment.reloadActiveWorkspaceData()
            if let navID = environment.selectedTaskIDForNavigation {
                detailTaskID = navID
                environment.selectedTaskIDForNavigation = nil
            }
        }
    }

    private var windowScopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("All Windows (\(environment.taskService.tasks.count))") {
                    selectedWorkspaceFilterID = nil
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(selectedWorkspaceFilterID == nil ? .white : AppTheme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selectedWorkspaceFilterID == nil ? AppTheme.inkButton : AppTheme.cardBackground, in: Capsule())

                ForEach(environment.workspaceStore.cloudWorkspaces) { ws in
                    let isSelected = selectedWorkspaceFilterID == ws.id
                    Button(ws.displayName) {
                        selectedWorkspaceFilterID = ws.id
                        environment.selectedWorkspaceID = ws.id
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? .white : AppTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(isSelected ? AppTheme.inkButton : AppTheme.cardBackground, in: Capsule())
                }
            }
        }
    }

    private var tasksHeaderCard: some View {
        let activeCount = tasks.filter { $0.status.isActiveExecution }.count
        let queuedCount = tasks.filter { $0.status == .queued }.count
        let promptQueueCount = environment.remoteControlStore.promptQueue.filter { $0.status == .queued || $0.status == .running }.count

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Antigravity Sessions", systemImage: "checklist")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Button("Prompts Queue (\(promptQueueCount))") {
                        isShowingPromptsSheet = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                }

                HStack(spacing: 10) {
                    metricPill("Running", value: "\(activeCount)")
                    metricPill("Queued", value: "\(queuedCount)")
                    metricPill("Total", value: "\(tasks.count)")
                }
            }
        }
    }

    private var emptyTasksCard: some View {
        SectionCard(padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("No Tasks in \(selectedFilter.rawValue)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Submit a prompt from Home or tap + to launch a new Antigravity session.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                Button("Open New Task Composer") {
                    isShowingNewTaskSheet = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.mutedVermilion)
            }
        }
    }

    private func taskRowCard(_ task: AgentTask) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("#\(task.displayNumber) · \(task.title)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(2)
                        Text("\(task.repositoryName) · \(task.featureBranch)")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    StatusBadge(status: task.status, compact: true)
                }

                if task.status.isActiveExecution {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let elapsed = max(0, Int(ctx.date.timeIntervalSince(task.createdAt)))
                        HStack(spacing: 8) {
                            Text("Started \(task.createdAt.formatted(date: .omitted, time: .shortened))")
                            Text("·")
                            Text("Duration \(formatDuration(elapsed))")
                            if let sid = task.antigravitySessionID {
                                Text("·")
                                Text("ACP \(String(sid.prefix(8)))")
                                    .font(.caption2.monospaced())
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                    }
                    ProgressView(value: min(max(task.progress, 0), 1))
                        .tint(AppTheme.inkButton)
                } else {
                    let duration = max(0, Int(task.updatedAt.timeIntervalSince(task.createdAt)))
                    HStack(spacing: 8) {
                        Text("Started \(task.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        Text("·")
                        Text("Duration \(formatDuration(duration))")
                    }
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textMuted)
                }

                if let latestLog = task.logs.last {
                    Text(latestLog.message)
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(2)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if let err = task.errorMessage, !err.isEmpty {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.mutedVermilion)
                }

                HStack(spacing: 8) {
                    Button("Inspect") {
                        detailTaskID = task.id
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.inkButton)

                    Button("Follow-Up") {
                        environment.selectedTaskIDForNavigation = task.id
                        isShowingPromptsSheet = true
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)

                    if !task.changedFiles.isEmpty {
                        Button("Diffs (\(task.changedFiles.count))") {
                            diffTask = task
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }

                    if task.preview?.url != nil {
                        Button("Preview") {
                            previewTaskID = task.id
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }

                    if task.status.canCancel {
                        Button("Cancel", role: .destructive) {
                            Task {
                                do {
                                    _ = try await environment.taskService.cancelTask(taskID: task.id)
                                    actionFeedback = "Cancelled Task #\(task.displayNumber)."
                                    await environment.reloadActiveWorkspaceData()
                                } catch {
                                    actionError = error.localizedDescription
                                }
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func metricPill(_ label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func formatDuration(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return mins > 0 ? "\(mins)m \(secs)s" : "\(secs)s"
    }

    private func statusBanner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(isError ? AppTheme.mutedVermilion : AppTheme.sakuraSuccess)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isError ? AppTheme.dangerSoft : AppTheme.successSoft), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct TaskIdentifiableUUID: Identifiable {
    let id: UUID
}

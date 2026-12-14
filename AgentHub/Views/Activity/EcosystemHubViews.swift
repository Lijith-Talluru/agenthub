import SwiftUI

// MARK: - 6. Active Live Tasks & Live Activity Previews

struct ActiveLiveTasksView: View {
    let environment: AppEnvironment

    private var activeTasks: [AgentTask] {
        environment.taskService.tasks.filter { !$0.status.isTerminal }
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PhaseBannerView(
                        title: "Phase 1 · ActivityKit Design Previews",
                        message: "Stages use meaningful execution milestones instead of fabricated progress percentages. Native ActivityKit widgets connect in Phase 2."
                    )

                    if activeTasks.isEmpty {
                        ContentUnavailableView("No Active Live Tasks", systemImage: "bolt.slash")
                    } else {
                        ForEach(activeTasks) { task in
                            let snapshot = LiveTaskActivitySnapshot(
                                id: task.id,
                                displayNumber: task.displayNumber,
                                projectName: task.repositoryName.components(separatedBy: "/").last ?? task.repositoryName,
                                taskTitle: task.title,
                                stage: LiveActivityStage.from(taskStatus: task.status),
                                latestUpdate: task.logs.last?.message ?? task.status.displayTitle,
                                startedAt: task.createdAt,
                                estimatedRemainingSeconds: nil,
                                providerKind: task.providerKind
                            )
                            NavigationLink {
                                TaskDetailView(environment: environment, taskID: task.id)
                            } label: {
                                LiveActivityPreviewCard(activity: snapshot)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(18)
            }
        }
        .navigationTitle("Active Live Tasks")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 7. Pending Approvals (Security Confirmation Enforced)

struct PendingApprovalsView: View {
    let environment: AppEnvironment
    @State private var taskToApprove: AgentTask?

    private var pendingTasks: [AgentTask] {
        environment.taskService.tasks.filter { $0.status == .reviewRequired }
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if pendingTasks.isEmpty {
                        ContentUnavailableView(
                            "No Pending Approvals",
                            systemImage: "checkmark.seal",
                            description: Text("Tasks awaiting your code review and preview approval appear here.")
                        )
                    } else {
                        ForEach(pendingTasks) { task in
                            SectionCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text(task.repositoryName)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(AppTheme.mutedVermilion)
                                        Spacer()
                                        Text("Task #\(task.displayNumber)")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(AppTheme.textMuted)
                                    }

                                    Text(task.title)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(AppTheme.inkBlack)

                                    Text(AgentTask.reviewPromptMessage)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)

                                    HStack(spacing: 8) {
                                        NavigationLink("Review & Preview") {
                                            TaskDetailView(environment: environment, taskID: task.id, initialMode: .chat)
                                        }
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(AppTheme.softBlush, in: Capsule())
                                        .foregroundStyle(AppTheme.inkBlack)

                                        Button("Approve Version") {
                                            taskToApprove = task
                                        }
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(AppTheme.inkBlack, in: Capsule())
                                        .foregroundStyle(.white)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .navigationTitle("Pending Approvals")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Confirm Code Approval", isPresented: Binding(
            get: { taskToApprove != nil },
            set: { if !$0 { taskToApprove = nil } }
        )) {
            Button("Confirm Approve") {
                if let id = taskToApprove?.id {
                    Task {
                        _ = try? await environment.taskService.approveVersion(taskID: id)
                        taskToApprove = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) { taskToApprove = nil }
        } message: {
            Text("Approving code changes prepares the feature branch for push/PR. Merging into main and production deploys remain separate explicit actions.")
        }
    }
}

// MARK: - 9. Agent Activity Feed

struct AgentActivityView: View {
    let environment: AppEnvironment

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(environment.taskService.tasks.sorted { $0.updatedAt > $1.updatedAt }) { task in
                        NavigationLink {
                            TaskDetailView(environment: environment, taskID: task.id)
                        } label: {
                            TaskSummaryRowView(task: task)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
        }
        .navigationTitle("Agent Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 10. Widget & Lock Screen Gallery + Setup Guide

struct WidgetSetupGuideView: View {
    let environment: AppEnvironment
    @State private var previewState: WidgetCacheState = .ready

    private var snapshot: AgentHubWidgetSnapshot {
        WidgetSnapshotFactory.buildSnapshot(
            tasks: environment.taskService.tasks,
            usageStore: environment.aiUsageStore,
            state: previewState
        )
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PhaseBannerView(
                        title: "Phase 1 · WidgetKit & Lock Screen UI Gallery",
                        message: "All 9 Home Screen widgets and 4 Lock Screen accessory designs follow the Sakura Edition design system. Native WidgetKit extension + App Group sharing arrive in Phase 2."
                    )

                    Picker("Widget Data State", selection: $previewState) {
                        ForEach(WidgetCacheState.allCases, id: \.rawValue) { state in
                            Text(state.rawValue).tag(state)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Text("Small Widgets (1–4)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        AgentStatusSmallWidgetView(snapshot: snapshot)
                        TaskOverviewSmallWidgetView(snapshot: snapshot)
                        PendingApprovalsSmallWidgetView(snapshot: snapshot) { taskID in
                            environment.openTask(taskID)
                        }
                        AIUsageSmallWidgetView(usage: snapshot.geminiUsage)
                    }

                    Text("Medium Widgets (5–7)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)

                    AIProviderOverviewMediumWidgetView(snapshot: snapshot)
                    TaskSummaryMediumWidgetView(snapshot: snapshot)
                    QuickApprovalMediumWidgetView(snapshot: snapshot) { item in
                        environment.openTask(item.id)
                    } onRejectConfirm: { item in
                        environment.openTask(item.id)
                    }

                    Text("Large Widgets (8–9)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)

                    ProjectActivityLargeWidgetView(snapshot: snapshot) { taskID in
                        environment.openTask(taskID)
                    }
                    AIUsageOverviewLargeWidgetView(snapshot: snapshot)

                    LockScreenWidgetPreviewGrid(snapshot: snapshot)

                    setupStepsCard
                }
                .padding(18)
            }
        }
        .navigationTitle("Widgets & Setup")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var setupStepsCard: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("How to Add Widgets on iPhone (Phase 2 Target)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
                Text("1. Touch and hold an empty area on your Home Screen until icons jiggle.")
                Text("2. Tap the + button in the top-left corner and search for AgentHub.")
                Text("3. Choose Small, Medium, or Large Sakura Edition widgets.")
                Text("4. For Lock Screen widgets, customize your Lock Screen wallpaper and add AgentHub Circular, Rectangular, or Inline accessories.")
            }
            .font(.caption)
            .foregroundStyle(AppTheme.textSecondary)
        }
    }
}

import SwiftUI

struct ActivityLogsHubView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case timeline = "Timeline"
        case terminal = "Terminal"
        case tasks = "Tasks"

        var id: String { rawValue }
    }

    @Bindable var environment: AppEnvironment
    @State private var mode: Mode = .timeline
    @State private var selectedTaskID: UUID?
    @State private var detailTaskID: UUID?
    @State private var diffTask: AgentTask?

    private var tasks: [AgentTask] {
        environment.taskService.tasks
    }

    private var selectedTask: AgentTask? {
        if let selectedTaskID, let match = tasks.first(where: { $0.id == selectedTaskID }) {
            return match
        }
        if let navID = environment.selectedTaskIDForNavigation,
           let match = tasks.first(where: { $0.id == navID }) {
            return match
        }
        return tasks.first(where: { !$0.logs.isEmpty }) ?? tasks.first
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 175, topOpacity: 0.45, bottomHeight: 130) {
            VStack(spacing: 12) {
                SegmentedPillControl(
                    options: [
                        (title: "Timeline", value: Mode.timeline),
                        (title: "Terminal", value: Mode.terminal),
                        (title: "Tasks (\(tasks.count))", value: Mode.tasks)
                    ],
                    selection: $mode
                )
                .padding(.horizontal, 18)

                switch mode {
                case .timeline:
                    timelineScrollView
                case .terminal:
                    terminalPanelView
                case .tasks:
                    tasksScrollView
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("Activity & Logs")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(
            get: { detailTaskID.map { ActivityIdentifiableUUID(id: $0) } },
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
        .task {
            await environment.reloadActiveWorkspaceData()
            if let navID = environment.selectedTaskIDForNavigation {
                selectedTaskID = navID
                detailTaskID = navID
                environment.selectedTaskIDForNavigation = nil
            }
        }
    }

    private struct TimelineEventItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let timestamp: Date
        let tint: Color
        let symbol: String
        let kindLabel: String
        let linkedTaskID: UUID?
    }

    private var realTimelineEvents: [TimelineEventItem] {
        var events: [TimelineEventItem] = []

        for task in tasks.prefix(12) {
            let tint: Color
            let symbol: String
            let label: String
            switch task.status {
            case .completed, .approved, .prCreated:
                tint = AppTheme.success
                symbol = "checkmark.circle.fill"
                label = "Task \(task.status.displayTitle)"
            case .waitingPermission, .reviewRequired:
                tint = AppTheme.mutedGold
                symbol = "clock.fill"
                label = "Approval Required"
            case .failed, .cancelled:
                tint = AppTheme.vermilionRed
                symbol = "exclamationmark.triangle.fill"
                label = task.status.displayTitle
            default:
                tint = AppTheme.purple
                symbol = "bolt.circle.fill"
                label = task.status.displayTitle
            }
            events.append(TimelineEventItem(
                id: "task-\(task.id.uuidString)",
                title: label,
                subtitle: "#\(task.displayNumber) · \(task.repositoryName) — \(task.title)",
                timestamp: task.updatedAt,
                tint: tint,
                symbol: symbol,
                kindLabel: "ACP",
                linkedTaskID: task.id
            ))
        }

        for req in environment.remoteControlStore.permissionRequests.prefix(10) {
            let tint: Color = switch req.status {
            case .pending: AppTheme.mutedGold
            case .accepted: AppTheme.success
            case .rejected, .expired, .cancelled: AppTheme.vermilionRed
            }
            events.append(TimelineEventItem(
                id: "perm-\(req.id.uuidString)",
                title: req.status == .pending ? "Approval Pending" : "Permission \(req.status.displayLabel)",
                subtitle: "\(req.projectName ?? "Workspace") · \(req.toolName) — \(req.actionTitle)",
                timestamp: req.decidedAt ?? req.createdAt,
                tint: tint,
                symbol: "hand.raised.fill",
                kindLabel: "PERM",
                linkedTaskID: req.taskID
            ))
        }

        for ws in environment.workspaceStore.cloudWorkspaces {
            for evt in (ws.recentFileEvents ?? []).prefix(4) {
                events.append(TimelineEventItem(
                    id: "ws-\(ws.id.uuidString)-\(evt.id)",
                    title: "\(ws.displayName) · \(evt.action.uppercased())",
                    subtitle: evt.filePath,
                    timestamp: evt.parsedDate ?? ws.lastActiveAt,
                    tint: evt.source == "acp" ? AppTheme.sakuraPink : AppTheme.fujiBlue,
                    symbol: evt.source == "acp" ? "sparkles" : "doc.text",
                    kindLabel: evt.source.uppercased(),
                    linkedTaskID: nil
                ))
            }
        }

        return events.sorted { $0.timestamp > $1.timestamp }.prefix(30).map { $0 }
    }

    private var timelineScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if realTimelineEvents.isEmpty {
                    SectionCard(padding: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No Activity Yet")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("Real Antigravity session milestones, approvals, and workspace file updates will stream here cleanly.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                } else {
                    SectionCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(realTimelineEvents.enumerated()), id: \.element.id) { index, evt in
                                Button {
                                    if let tid = evt.linkedTaskID {
                                        detailTaskID = tid
                                    }
                                } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        VStack(spacing: 4) {
                                            Image(systemName: evt.symbol)
                                                .font(.system(size: 16))
                                                .foregroundStyle(evt.tint)
                                                .frame(width: 24, height: 24)
                                            if index < realTimelineEvents.count - 1 {
                                                Rectangle()
                                                    .fill(AppTheme.sakuraPink.opacity(0.35))
                                                    .frame(width: 1.5, height: 22)
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack {
                                                Text(evt.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(AppTheme.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(evt.timestamp.formatted(date: .omitted, time: .shortened))
                                                    .font(.caption2)
                                                    .foregroundStyle(AppTheme.textMuted)
                                            }
                                            Text(evt.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(AppTheme.textSecondary)
                                                .lineLimit(2)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .refreshable {
            await environment.reloadActiveWorkspaceData()
        }
    }

    private var terminalPanelView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !tasks.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(tasks.prefix(10)) { task in
                                let isChosen = task.id == selectedTask?.id
                                Button("#\(task.displayNumber) · \(task.repositoryName)") {
                                    selectedTaskID = task.id
                                    Task { _ = try? await environment.taskService.fetchTask(id: task.id) }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isChosen ? AppTheme.softWhite : AppTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(isChosen ? AppTheme.deepIndigo : AppTheme.cardBackground, in: Capsule())
                                .overlay(Capsule().strokeBorder(isChosen ? AppTheme.mutedGold : AppTheme.hairlineBorder, lineWidth: 1))
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 6) {
                            Circle().fill(AppTheme.vermilionRed).frame(width: 8, height: 8)
                            Circle().fill(AppTheme.mutedGold).frame(width: 8, height: 8)
                            Circle().fill(AppTheme.sakuraSuccess).frame(width: 8, height: 8)
                        }
                        Text(selectedTask.map { "ACP Console · #\($0.displayNumber)" } ?? "ACP Console")
                            .font(AppTheme.monoFont(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.softWhite.opacity(0.88))
                        Spacer()
                        if let sid = selectedTask?.antigravitySessionID {
                            Text(String(sid.prefix(8)))
                                .font(AppTheme.monoFont(size: 11))
                                .foregroundStyle(AppTheme.sakuraPink)
                        }
                    }

                    Divider().overlay(AppTheme.softWhite.opacity(0.14))

                    if let task = selectedTask, !task.logs.isEmpty {
                        ForEach(task.logs.suffix(40)) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("[\(entry.timestamp.formatted(date: .omitted, time: .standard))] [\(entry.entryKind.rawValue.uppercased())] \(entry.message)")
                                    .font(AppTheme.monoFont(size: 11.5))
                                    .foregroundStyle(terminalColor(entry.severity))
                                    .textSelection(.enabled)
                            }
                        }
                    } else {
                        Text("// Waiting for Antigravity execution logs or terminal output from your Windows host.")
                            .font(AppTheme.monoFont(size: 12))
                            .foregroundStyle(AppTheme.softWhite.opacity(0.65))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.deepIndigo, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(AppTheme.mutedGold.opacity(0.45), lineWidth: 1)
                )
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
    }

    private var tasksScrollView: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if tasks.isEmpty {
                    SectionCard(padding: 18) {
                        Text("No Antigravity tasks recorded in this profile yet.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                } else {
                    ForEach(tasks) { task in
                        SectionCard(padding: 14, goldBorder: task.status == .waitingPermission || task.status == .reviewRequired) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("#\(task.displayNumber) · \(task.repositoryName)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(AppTheme.vermilionRed)
                                    Spacer()
                                    StatusBadge(status: task.status, compact: true)
                                }
                                Text(task.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(2)
                                HStack(spacing: 8) {
                                    Button("Inspect") {
                                        detailTaskID = task.id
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
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
    }

    private func terminalColor(_ severity: LogSeverity) -> Color {
        switch severity {
        case .success: return Color(red: 0.56, green: 0.90, blue: 0.69)
        case .warning: return AppTheme.champagneGold
        case .error: return Color(red: 0.98, green: 0.55, blue: 0.55)
        case .step: return AppTheme.fujiBlue
        case .info: return AppTheme.softWhite.opacity(0.9)
        }
    }
}

private struct ActivityIdentifiableUUID: Identifiable {
    let id: UUID
}

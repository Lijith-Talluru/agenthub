import SwiftUI

struct WorkspaceWindowControlView: View {
    @Bindable var environment: AppEnvironment
    let workspaceID: UUID

    @State private var activeWorkspaceID: UUID
    @State private var selectedSessionTaskID: UUID?
    @State private var startNewSessionMode = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?
    @State private var detailTaskID: UUID?
    @State private var diffTask: AgentTask?

    init(environment: AppEnvironment, workspaceID: UUID) {
        self.environment = environment
        self.workspaceID = workspaceID
        _activeWorkspaceID = State(initialValue: workspaceID)
    }

    private var allWorkspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var workspace: CloudWorkspaceRecord? {
        allWorkspaces.first(where: { $0.id == activeWorkspaceID })
    }

    private var liveWindows: [CloudWorkspaceRecord] {
        allWorkspaces.filter { $0.isEffectivelyLiveOpen }
    }

    private var windowTasks: [AgentTask] {
        guard let ws = workspace else { return [] }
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

    private var selectedSessionTask: AgentTask? {
        if startNewSessionMode { return nil }
        if let selectedSessionTaskID,
           let match = windowTasks.first(where: { $0.id == selectedSessionTaskID }) {
            return match
        }
        return windowTasks.first
    }

    private var windowPendingApprovals: [PermissionRequestItem] {
        guard let ws = workspace else { return [] }
        return environment.remoteControlStore.pendingPermissions(for: ws, tasks: environment.taskService.tasks)
    }

    private var scopedPromptQueue: [PromptQueueItem] {
        if let session = selectedSessionTask {
            return environment.remoteControlStore.prompts(for: session.id)
        }
        guard let ws = workspace else { return [] }
        return environment.remoteControlStore.prompts(for: ws, tasks: environment.taskService.tasks)
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 165, topOpacity: 0.40, bottomHeight: 130) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if liveWindows.count > 1 {
                        liveWindowSwitcherBar
                    }

                    if let ws = workspace {
                        windowIdentityCard(ws)

                        if let feedbackMessage {
                            statusBanner(feedbackMessage, isError: false)
                        }
                        if let activeError = errorMessage ?? environment.remoteControlStore.errorMessage {
                            statusBanner(activeError, isError: true)
                        }

                        if !windowPendingApprovals.isEmpty {
                            windowApprovalsSection(ws)
                        }

                        sessionAndPromptCard(ws)
                        windowFileActivityCard(ws)
                        windowTasksAndLogsCard(ws)
                    } else {
                        SectionCard(padding: 18) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Workspace Window Closed or Unavailable")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("This Antigravity window was closed or is not currently available in the workspace list.")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .refreshable {
                await refreshWindowContext()
            }
        }
        .navigationTitle(workspace?.displayName ?? "Window Control")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(
            get: { detailTaskID.map { WindowIdentifiableUUID(id: $0) } },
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
            environment.selectedWorkspaceID = activeWorkspaceID
            await environment.reloadIfStale(minInterval: 8)
            if let activeID = selectedSessionTask?.id {
                _ = try? await environment.taskService.fetchTask(id: activeID)
            }
        }
        .onAppear {
            environment.hiddenDockScreens.insert("WorkspaceWindowControlView")
        }
        .onDisappear {
            environment.hiddenDockScreens.remove("WorkspaceWindowControlView")
        }
        .onChange(of: activeWorkspaceID) { _, newID in
            environment.selectedWorkspaceID = newID
            selectedSessionTaskID = nil
            startNewSessionMode = false
            feedbackMessage = nil
            errorMessage = nil
            Task { await refreshWindowContext() }
        }
    }

    private var liveWindowSwitcherBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(liveWindows) { win in
                    let isSelected = win.id == activeWorkspaceID
                    Button {
                        activeWorkspaceID = win.id
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isSelected ? AppTheme.mutedVermilion : AppTheme.sakuraSuccess)
                                .frame(width: 7, height: 7)
                            Text(win.displayName)
                                .font(.caption.weight(.bold))
                            Text(win.shortWindowID)
                                .font(.caption2.monospaced())
                                .opacity(0.75)
                        }
                        .foregroundStyle(isSelected ? .white : AppTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(isSelected ? AppTheme.inkButton : AppTheme.cardBackground, in: Capsule())
                        .overlay(Capsule().strokeBorder(isSelected ? AppTheme.mutedGold : AppTheme.hairlineBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func windowIdentityCard(_ ws: CloudWorkspaceRecord) -> some View {
        let allSessions = Array(Set(ws.sessionIdentifiers + windowTasks.compactMap(\.antigravitySessionID))).sorted()
        return VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 10) {
                    ControlRoomSakuraHalo(size: 46)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(ws.displayName)
                                .font(AppTheme.editorialFont(size: 20, weight: .bold))
                                .foregroundStyle(AppTheme.softWhite)
                            if ws.isFocusedWindow == true {
                                Text("FOCUSED")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(AppTheme.deepIndigo)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.champagneGold, in: Capsule())
                            }
                        }
                        Text("Window \(ws.shortWindowID)\(ws.processID.map { " · PID \($0)" } ?? "")\(ws.osWindowHandle.map { " · \($0)" } ?? "")")
                            .font(AppTheme.monoFont(size: 11))
                            .foregroundStyle(AppTheme.softWhite.opacity(0.76))
                    }
                    Spacer()
                    Text(ws.isEffectivelyLiveOpen ? "Running" : "Offline")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ws.isEffectivelyLiveOpen ? AppTheme.softWhite : AppTheme.softWhite.opacity(0.75))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            (ws.isEffectivelyLiveOpen ? AppTheme.success.opacity(0.85) : AppTheme.softWhite.opacity(0.14)),
                            in: Capsule()
                        )
                }

                Text(ws.workspacePath)
                    .font(AppTheme.monoFont(size: 11))
                    .foregroundStyle(AppTheme.softWhite.opacity(0.82))
                    .textSelection(.enabled)

                HStack(spacing: 10) {
                    Label(ws.currentBranch, systemImage: "arrow.triangle.branch")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.champagneGold)
                    if let fw = ws.framework, !fw.isEmpty {
                        Text(fw)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.softWhite.opacity(0.78))
                    }
                    Text(ws.isDirty == true ? "Modified" : "Clean")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ws.isDirty == true ? AppTheme.champagneGold : Color(red: 0.56, green: 0.90, blue: 0.69))
                }

                if !allSessions.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Opened Antigravity Tabs (\(allSessions.count))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.softWhite.opacity(0.76))
                        ForEach(allSessions.prefix(4), id: \.self) { sessionLabel in
                            HStack(spacing: 6) {
                                Image(systemName: "bubble.left.and.text.bubble.right")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.sakuraPink)
                                Text(sessionLabel.contains(" · ") ? sessionLabel : String(sessionLabel.prefix(12)))
                                    .font(AppTheme.monoFont(size: 11))
                                    .foregroundStyle(AppTheme.softWhite)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(16)
            .background {
                ZStack {
                    AppTheme.deepIndigo

                    Image("ControlRoomIndigoBg")
                        .resizable()
                        .scaledToFill()
                        .opacity(0.45)

                    LinearGradient(
                        colors: [AppTheme.deepIndigo.opacity(0.92), AppTheme.deepIndigo.opacity(0.65)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(AppTheme.mutedGold.opacity(0.68), lineWidth: 1.1)
        )
    }

    private func windowApprovalsSection(_ ws: CloudWorkspaceRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pending Approvals for \(ws.displayName) (\(windowPendingApprovals.count))")
                .font(.headline.weight(.bold))
                .foregroundStyle(AppTheme.mutedVermilion)

            ForEach(windowPendingApprovals) { req in
                SectionCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(req.toolName, systemImage: "hand.raised.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Text(req.riskLevel.displayLabel)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(AppTheme.mutedVermilion)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.dangerSoft, in: Capsule())
                        }

                        Text("Window \(req.windowID ?? ws.shortWindowID) · Session \(req.acpSessionID.map { String($0.prefix(8)) } ?? "active")")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textMuted)

                        Text(req.actionTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textPrimary)

                        if let cmd = req.commandLine, !cmd.isEmpty {
                            Text(cmd)
                                .font(.caption.monospaced())
                                .foregroundStyle(AppTheme.consoleText)
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }

                        if !req.affectedFiles.isEmpty {
                            Text("Files: \(req.affectedFiles.joined(separator: ", "))")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textSecondary)
                        }

                        HStack(spacing: 10) {
                            Button("Reject") {
                                Task {
                                    await environment.remoteControlStore.decidePermission(
                                        id: req.id,
                                        decision: .rejected,
                                        taskID: req.taskID,
                                        windowID: req.windowID ?? ws.shortWindowID,
                                        acpSessionID: req.acpSessionID
                                    )
                                    await refreshWindowContext()
                                }
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(AppTheme.softBlush, in: Capsule())

                            Button("Approve") {
                                Task {
                                    await environment.remoteControlStore.decidePermission(
                                        id: req.id,
                                        decision: .accepted,
                                        taskID: req.taskID,
                                        windowID: req.windowID ?? ws.shortWindowID,
                                        acpSessionID: req.acpSessionID
                                    )
                                    await refreshWindowContext()
                                }
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(AppTheme.inkButton, in: Capsule())
                        }
                        .disabled(environment.remoteControlStore.isMutating)
                    }
                }
            }
        }
    }

    private func sessionAndPromptCard(_ ws: CloudWorkspaceRecord) -> some View {
        WindowPromptComposerCard(
            environment: environment,
            workspace: ws,
            windowTasks: windowTasks,
            selectedSessionTask: selectedSessionTask,
            selectedSessionTaskID: $selectedSessionTaskID,
            startNewSessionMode: $startNewSessionMode,
            scopedPromptQueue: scopedPromptQueue,
            pendingApprovalsCount: windowPendingApprovals.count,
            feedbackMessage: $feedbackMessage,
            errorMessage: $errorMessage,
            onSubmitted: {
                await refreshWindowContext()
            }
        )
    }

    private func windowFileActivityCard(_ ws: CloudWorkspaceRecord) -> some View {
        let events = ws.recentFileEvents ?? []
        let changed = ws.changedFilesSummary ?? []

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Workspace File Activity", systemImage: "doc.text.magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.textSecondary)

                Text("Active Editor Tab: \(ws.activeEditorFile ?? "Unavailable")")
                    .font(.caption2.monospaced())
                    .foregroundStyle(ws.activeEditorFile != nil ? AppTheme.textPrimary : AppTheme.textMuted)
                Text("Last Agent File: \(ws.lastAgentFile.map { "\($0) (\(ws.lastAgentAction ?? "accessed"))" } ?? "None yet")")
                    .font(.caption2.monospaced())
                    .foregroundStyle(ws.lastAgentFile != nil ? AppTheme.textPrimary : AppTheme.textMuted)
                Text("Recently Modified: \(ws.recentlyModifiedFile ?? "None")")
                    .font(.caption2.monospaced())
                    .foregroundStyle(ws.recentlyModifiedFile != nil ? AppTheme.textPrimary : AppTheme.textMuted)

                if !events.isEmpty {
                    Divider()
                    ForEach(events.prefix(6)) { evt in
                        HStack(spacing: 6) {
                            Text(evt.action.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(AppTheme.mutedVermilion)
                            Text(evt.filePath)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(evt.source)
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                    }
                } else if !changed.isEmpty {
                    Divider()
                    ForEach(changed.prefix(6)) { item in
                        HStack(spacing: 6) {
                            Text(item.status)
                                .font(.caption2.monospaced().weight(.bold))
                                .foregroundStyle(AppTheme.mutedVermilion)
                            Text(item.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func windowTasksAndLogsCard(_ ws: CloudWorkspaceRecord) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Tasks, Plans & Logs in \(ws.displayName) (\(windowTasks.count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.textSecondary)

                if windowTasks.isEmpty {
                    Text("No tasks recorded yet for \(ws.displayName). Send an instruction above to launch an Antigravity session in this window.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    ForEach(windowTasks.prefix(8)) { task in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("#\(task.displayNumber) · \(task.title)")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(2)
                                Spacer()
                                StatusBadge(status: task.status, compact: true)
                            }
                            if let sid = task.antigravitySessionID {
                                Text("ACP Session: \(sid)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppTheme.fujiBlue)
                            }
                            if let plan = task.planSummary, !plan.isEmpty {
                                Text("Plan:\n\(plan)")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(4)
                            }
                            if !task.messages.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Session Conversation")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(AppTheme.textSecondary)
                                    ForEach(task.messages.suffix(4)) { msg in
                                        HStack(alignment: .top, spacing: 6) {
                                            Text(msg.sender == .user ? "You:" : "\(msg.authorLabel):")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(msg.sender == .user ? AppTheme.sakuraPink : AppTheme.champagneGold)
                                            Text(msg.text)
                                                .font(.caption2)
                                                .foregroundStyle(AppTheme.textPrimary)
                                                .lineLimit(3)
                                        }
                                    }
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.cardBackground.opacity(0.65), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            if !task.logs.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(task.logs.suffix(5)) { entry in
                                        Text("[\(entry.entryKind.rawValue.uppercased())] \(entry.message)")
                                            .font(AppTheme.monoFont(size: 11))
                                            .foregroundStyle(AppTheme.consoleText.opacity(0.92))
                                            .lineLimit(2)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(AppTheme.mutedGold.opacity(0.32), lineWidth: 0.8)
                                )
                            }
                            HStack(spacing: 8) {
                                Button("Inspect Full Session") {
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
                        .padding(10)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func refreshWindowContext() async {
        await environment.reloadActiveWorkspaceData()
        if let activeID = selectedSessionTask?.id {
            _ = try? await environment.taskService.fetchTask(id: activeID)
        }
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

private struct WindowPromptComposerCard: View {
    @Bindable var environment: AppEnvironment
    let workspace: CloudWorkspaceRecord
    let windowTasks: [AgentTask]
    let selectedSessionTask: AgentTask?
    @Binding var selectedSessionTaskID: UUID?
    @Binding var startNewSessionMode: Bool
    let scopedPromptQueue: [PromptQueueItem]
    let pendingApprovalsCount: Int
    @Binding var feedbackMessage: String?
    @Binding var errorMessage: String?
    let onSubmitted: () async -> Void

    @State private var promptDraft: String = ""
    @State private var speechService = SpeechPromptService()
    @State private var isSubmitting = false

    var body: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Window-Scoped Prompt")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Menu {
                        Button("New ACP Session") {
                            startNewSessionMode = true
                            selectedSessionTaskID = nil
                        }
                        if !windowTasks.isEmpty {
                            Section("Existing Sessions in \(workspace.displayName)") {
                                ForEach(windowTasks) { task in
                                    Button("#\(task.displayNumber) · \(task.antigravitySessionID.map { String($0.prefix(8)) } ?? "ACP") — \(task.title)") {
                                        startNewSessionMode = false
                                        selectedSessionTaskID = task.id
                                        Task { _ = try? await environment.taskService.fetchTask(id: task.id) }
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(selectedSessionTask.map { "Session #\($0.displayNumber)" } ?? "New Session")
                                .font(.caption.weight(.semibold))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(AppTheme.mutedVermilion)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(AppTheme.softBlush, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text("Routed strictly to \(workspace.displayName) (\(workspace.shortWindowID))\(selectedSessionTask?.antigravitySessionID.map { " · ACP \(String($0.prefix(8)))" } ?? "")")
                    .font(.caption2.monospaced())
                    .foregroundStyle(AppTheme.textMuted)

                Text("Executes via Antigravity ACP on this workspace folder — messages and replies stream below (not typed into the desktop IDE sidebar).")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)

                if let selectedSessionTask,
                   selectedSessionTask.status == .waitingPermission || pendingApprovalsCount > 0 {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "hand.raised.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.mutedGold)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Session #\(selectedSessionTask.displayNumber) is paused awaiting approval above. Approve or reject it to run queued prompts, or start a New ACP Session.")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.champagneGold)
                            Button("Switch to New ACP Session") {
                                startNewSessionMode = true
                                selectedSessionTaskID = nil
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.sakuraPink)
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.mutedGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                TextField("Send instruction strictly to \(workspace.displayName)…", text: $promptDraft, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.subheadline)
                    .padding(11)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await speechService.toggleRecording { txt in
                                promptDraft = txt
                            }
                        }
                    } label: {
                        Label(speechService.isRecording ? "Stop" : "Voice", systemImage: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(speechService.isRecording ? AppTheme.mutedVermilion : AppTheme.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(AppTheme.subtleSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    InkPillButton(
                        title: isSubmitting ? "Routing…" : (selectedSessionTask != nil ? "Send to Selected Session" : "Start Session in Window"),
                        trailingSymbol: "arrow.up.circle.fill",
                        isDisabled: promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting
                    ) {
                        Task { await submitWindowPrompt() }
                    }
                }

                if !scopedPromptQueue.isEmpty {
                    Divider()
                    Text("Session Prompt Queue (\(scopedPromptQueue.count))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    ForEach(scopedPromptQueue.prefix(5)) { item in
                        HStack {
                            Text("#\(item.position)")
                                .font(.caption2.monospaced().weight(.bold))
                                .foregroundStyle(AppTheme.textMuted)
                            Text(item.promptText)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(2)
                            Spacer()
                            Text(item.status.displayLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.fujiBlue)
                            if item.status == .queued {
                                Button("Cancel") {
                                    Task { try? await environment.remoteControlStore.cancelQueuedPrompt(id: item.id) }
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.mutedVermilion)
                            }
                        }
                    }
                }
            }
        }
    }

    private func submitWindowPrompt() async {
        let trimmed = promptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speechService.stopRecording()
        isSubmitting = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isSubmitting = false }

        do {
            if let existingSession = selectedSessionTask {
                try await environment.remoteControlStore.enqueuePrompt(
                    taskID: existingSession.id,
                    text: trimmed,
                    localWorkspaceID: workspace.id,
                    windowID: workspace.shortWindowID,
                    acpSessionID: existingSession.antigravitySessionID
                )
                promptDraft = ""
                if existingSession.status == .waitingPermission {
                    feedbackMessage = "Queued on Session #\(existingSession.displayNumber). It will execute once you Approve or Reject the pending request above."
                } else {
                    feedbackMessage = "Prompt routed to \(workspace.displayName) (\(workspace.shortWindowID)) · Session #\(existingSession.displayNumber)."
                }
            } else {
                let linkedRepo = workspace.repositoryID.flatMap { rid in
                    environment.repositories.first(where: { $0.id == rid })
                }
                let created = try await environment.taskService.submitNewTask(
                    NewTaskSubmission(
                        repository: linkedRepo,
                        localWorkspace: workspace,
                        providerKind: .antigravitySDK,
                        selectedModel: "agy-pro-default",
                        prompt: trimmed,
                        baseBranch: workspace.currentBranch,
                        autoFallbackEnabled: false,
                        workspaceProfileID: environment.workspaceStore.activeProfile?.id,
                        antigravityAccountID: environment.workspaceStore.activeAntigravityAccount?.id,
                        githubConnectionID: linkedRepo?.githubConnectionID ?? environment.workspaceStore.activeGitHubConnection?.id,
                        executionTarget: .containerWorker
                    )
                )
                promptDraft = ""
                startNewSessionMode = false
                selectedSessionTaskID = created.id
                feedbackMessage = "Started Session #\(created.displayNumber) strictly in \(workspace.displayName) (\(workspace.shortWindowID))."
            }
            await onSubmitted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct WindowIdentifiableUUID: Identifiable {
    let id: UUID
}

import SwiftUI

struct NotificationCenterView: View {
    enum Mode: String, Hashable {
        case inbox
        case bannerPreviews
    }

    let environment: AppEnvironment
    @State private var mode: Mode = .inbox
    @State private var selectedCategory: AgentHubNotificationCategory? = nil
    @State private var pendingApprovalEvent: NotificationEvent?
    @State private var pendingRejectionEvent: NotificationEvent?
    @State private var rejectionFeedback: String = ""

    private var filteredEvents: [NotificationEvent] {
        let all = environment.notificationStore.events
        guard let selectedCategory else { return all }
        return all.filter { $0.category == selectedCategory }
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            VStack(spacing: 12) {
                SegmentedPillControl(
                    options: [
                        (title: "Inbox (\(environment.notificationStore.unreadCount))", value: Mode.inbox),
                        (title: "Notification Previews", value: Mode.bannerPreviews)
                    ],
                    selection: $mode
                )
                .padding(.horizontal, 18)

                if mode == .inbox {
                    inboxView
                } else {
                    bannerPreviewsView
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    Button("Read All") {
                        environment.notificationStore.markAllRead()
                    }
                    .font(.caption.weight(.semibold))

                    NavigationLink {
                        NotificationPreferencesView(store: environment.notificationStore)
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(AppTheme.inkBlack)
                    }
                }
            }
        }
        .alert("Confirm Code Approval", isPresented: Binding(
            get: { pendingApprovalEvent != nil },
            set: { if !$0 { pendingApprovalEvent = nil } }
        )) {
            Button("Confirm Accept Changes") {
                if let taskID = pendingApprovalEvent?.taskID {
                    Task {
                        _ = try? await environment.taskService.approveVersion(taskID: taskID)
                        if let eventID = pendingApprovalEvent?.id {
                            environment.notificationStore.markRead(eventID)
                        }
                        pendingApprovalEvent = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) { pendingApprovalEvent = nil }
        } message: {
            Text("Approving code changes marks this task APPROVED. It does NOT automatically merge PRs or deploy to production.")
        }
        .sheet(isPresented: Binding(
            get: { pendingRejectionEvent != nil },
            set: { if !$0 { pendingRejectionEvent = nil } }
        )) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Provide feedback before resuming the coding agent.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    TextEditor(text: $rejectionFeedback)
                        .frame(minHeight: 140)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Spacer()
                }
                .padding(16)
                .navigationTitle("Reject & Request Changes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { pendingRejectionEvent = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send Feedback") {
                            let fb = rejectionFeedback
                            let taskID = pendingRejectionEvent?.taskID
                            rejectionFeedback = ""
                            pendingRejectionEvent = nil
                            if let taskID {
                                Task { _ = try? await environment.taskService.requestChanges(taskID: taskID, feedback: fb) }
                            }
                        }
                        .disabled(rejectionFeedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var inboxView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "All", isSelected: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(AgentHubNotificationCategory.allCases) { cat in
                            categoryChip(title: cat.rawValue, isSelected: selectedCategory == cat) {
                                selectedCategory = (selectedCategory == cat) ? nil : cat
                            }
                        }
                    }
                }

                ForEach(filteredEvents) { event in
                    SectionCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(event.category.headerTitle)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AppTheme.mutedVermilion)
                                Spacer()
                                if !event.isRead {
                                    Circle().fill(AppTheme.sakuraPink).frame(width: 8, height: 8)
                                }
                                Text(event.timestamp, style: .relative)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }

                            Text(event.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AppTheme.inkBlack)

                            Text(event.subtitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.textSecondary)

                            Text(event.body)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)

                            HStack(spacing: 8) {
                                if event.category == .taskApproval {
                                    Button("Accept Changes") {
                                        pendingApprovalEvent = event
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.inkBlack, in: Capsule())
                                    .foregroundStyle(.white)

                                    Button("Reject Changes") {
                                        pendingRejectionEvent = event
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.softBlush, in: Capsule())
                                    .foregroundStyle(AppTheme.mutedVermilion)
                                }

                                if let taskID = event.taskID {
                                    NavigationLink("Open Task") {
                                        TaskDetailView(environment: environment, taskID: taskID)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.subtleSurface, in: Capsule())
                                    .foregroundStyle(AppTheme.inkBlack)
                                }
                            }
                        }
                    }
                    .onTapGesture {
                        environment.notificationStore.markRead(event.id)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
    }

    private var bannerPreviewsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PhaseBannerView(
                    title: "Phase 1 · Interactive Notification Previews",
                    message: "Previewing all 7 UNNotificationCategory designs in Sakura Edition. Real APNs delivery is wired in Phase 3."
                )

                ForEach(AgentHubNotificationCategory.allCases) { category in
                    notificationBannerPreviewCard(category)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
    }

    private func notificationBannerPreviewCard(_ category: AgentHubNotificationCategory) -> some View {
        SectionCard(padding: 14, backgroundColor: AppTheme.softWhite) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    AgentHubEnsoLogo(size: 22)
                    Text(category.headerTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text("now")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }

                Text(sampleBody(for: category))
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.inkBlack)

                HStack(spacing: 8) {
                    ForEach(category.actionTitles, id: \.self) { action in
                        Text(action)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.softBlush, in: Capsule())
                            .foregroundStyle(AppTheme.inkBlack)
                    }
                }
            }
        }
    }

    private func sampleBody(for category: AgentHubNotificationCategory) -> String {
        switch category {
        case .taskApproval:
            return "SwaplyOne · Your login page redesign is ready! 12/12 tests passed. Preview available."
        case .agentCompleted:
            return "mobile-landing-react · PR #42 opened on agenthub/hero-waitlist. All 9 tests passed."
        case .agentNeedsInput:
            return "analytics-vite · Should the revenue chart default to 30 days? Tap to reply."
        case .agentFailed:
            return "SwaplyOne · Failed at Preparing Preview: TS2345 in checkoutClient.ts:42."
        case .agentProgress:
            return "SwaplyOne · Running tests on branch agenthub/login-google-auth."
        case .aiUsageWarning:
            return "Gemini reached 80% token quota (200k tokens remaining). Resets in 5h."
        case .budgetWarning:
            return "Estimated monthly AI spend reached \$20.00 / \$25.00 (80%)."
        }
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(isSelected ? .white : AppTheme.textSecondary)
                .background(isSelected ? AppTheme.inkBlack : Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

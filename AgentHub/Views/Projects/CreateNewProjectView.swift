import SwiftUI

struct CreateNewProjectView: View {
    let environment: AppEnvironment
    var onProjectCreated: ((CreateNewProjectResult) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var projectDescription: String = ""
    @State private var organization: String = ""
    @State private var selectedTechnology: String = "Next.js"
    @State private var isPrivate: Bool = true
    @State private var initialPrompt: String = ""
    @State private var selectedGitHubConnectionID: UUID?
    @State private var selectedAntigravityAccountID: UUID?
    @State private var executionTarget: WorkerExecutionTarget = .containerWorker
    @State private var authorizePush: Bool = false
    @State private var queueLocalClone: Bool = true
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var createdResult: CreateNewProjectResult?
    @State private var speechService = SpeechPromptService()

    private let technologies = [
        "Next.js",
        "Vite + React",
        "React",
        "Swift / iOS",
        "Python / FastAPI",
        "Node.js API",
        "Astro",
        "Full-Stack"
    ]

    private var activeProfile: WorkspaceProfile? {
        environment.workspaceStore.activeProfile
    }

    private var githubConnections: [GitHubConnection] {
        environment.workspaceStore.githubConnections
    }

    private var antigravityAccounts: [AntigravityAccount] {
        environment.workspaceStore.antigravityAccounts
    }

    private var selectedGitHub: GitHubConnection? {
        githubConnections.first(where: { $0.id == selectedGitHubConnectionID })
            ?? environment.workspaceStore.activeGitHubConnection
    }

    private var selectedAntigravity: AntigravityAccount? {
        antigravityAccounts.first(where: { $0.id == selectedAntigravityAccountID })
            ?? environment.workspaceStore.activeAntigravityAccount
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 170, opacity: 0.48)
                .ignoresSafeArea(edges: .top)

            if isSubmitting {
                VStack(spacing: 16) {
                    Spacer()
                    PawLoadingView(size: 74, message: "Creating GitHub repo & launching Antigravity...")
                    Text("Provisioning repository, cloud workspace, and pending local clone request.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Spacer()
                }
            } else if let created = createdResult {
                createdSuccessView(created)
            } else {
                formScrollView
            }
        }
        .navigationTitle("Create New Project")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selectedGitHubConnectionID == nil {
                selectedGitHubConnectionID = environment.workspaceStore.activeGitHubConnection?.id
            }
            if selectedAntigravityAccountID == nil {
                selectedAntigravityAccountID = environment.workspaceStore.activeAntigravityAccount?.id
            }
        }
        .onDisappear {
            speechService.stopRecording()
        }
    }

    private var formScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let err = errorMessage {
                    SectionCard(backgroundColor: AppTheme.dangerSoft) {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.danger)
                    }
                }

                if githubConnections.isEmpty || antigravityAccounts.isEmpty {
                    SakuraEmptyStateView(
                        title: "Account Connections Required",
                        message: "Connect both a GitHub account and an Antigravity account in Workspace Accounts before creating a cloud project."
                    )
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Project Details")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)

                        TextField("Repository name (e.g. my-sakura-app)", text: $name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        TextField("Short description (optional)", text: $projectDescription)
                            .padding(12)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Picker("Technology Stack", selection: $selectedTechnology) {
                            ForEach(technologies, id: \.self) { tech in
                                Text(tech).tag(tech)
                            }
                        }
                        .pickerStyle(.menu)

                        Toggle("Private GitHub Repository", isOn: $isPrivate)
                            .tint(AppTheme.sakuraPink)

                        TextField("GitHub Organization (leave blank for personal)", text: $organization)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Accounts & Primary Agent")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)

                        HStack {
                            Text("GitHub Account")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if githubConnections.isEmpty {
                                Text("Not connected")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.danger)
                            } else {
                                Picker("GitHub", selection: Binding(
                                    get: { selectedGitHub?.id ?? githubConnections[0].id },
                                    set: { selectedGitHubConnectionID = $0 }
                                )) {
                                    ForEach(githubConnections) { conn in
                                        Text("@\(conn.githubAccountLogin)").tag(conn.id)
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                        }

                        Divider()

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Antigravity Agent (Primary)")
                                    .font(.subheadline.weight(.semibold))
                                Text("AntigravitySDKProvider · Always default")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                            Spacer()
                            if antigravityAccounts.isEmpty {
                                Text("Not connected")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.danger)
                            } else {
                                Picker("Antigravity", selection: Binding(
                                    get: { selectedAntigravity?.id ?? antigravityAccounts[0].id },
                                    set: { selectedAntigravityAccountID = $0 }
                                )) {
                                    ForEach(antigravityAccounts) { acct in
                                        Text("\(acct.label) (\(acct.authStatus.displayLabel))").tag(acct.id)
                                    }
                                }
                                .pickerStyle(.menu)
                            }
                        }
                    }
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Initial Antigravity Prompt")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Button {
                                Task {
                                    let prefix = initialPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                                    await speechService.toggleRecording { transcript in
                                        initialPrompt = prefix.isEmpty ? transcript : "\(prefix) \(transcript)"
                                    }
                                }
                            } label: {
                                Label(
                                    speechService.isRecording ? "Stop" : "Dictate",
                                    systemImage: speechService.isRecording ? "stop.circle.fill" : "mic.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(speechService.isRecording ? AppTheme.mutedVermilion.opacity(0.16) : AppTheme.softBlush, in: Capsule())
                                .foregroundStyle(speechService.isRecording ? AppTheme.mutedVermilion : AppTheme.inkBlack)
                            }
                        }

                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $initialPrompt)
                                .frame(minHeight: 130)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            if initialPrompt.isEmpty {
                                Text("Describe the app, architecture, pages, and tests Antigravity should build...")
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.textMuted)
                                    .padding(14)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Cloud Workspace & Laptop Sync")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)

                        Picker("Cloud Runner", selection: $executionTarget) {
                            ForEach(WorkerExecutionTarget.allCases) { target in
                                Text(target.displayName).tag(target)
                            }
                        }
                        .pickerStyle(.menu)

                        Toggle("Queue Local Clone for Laptop Companion", isOn: $queueLocalClone)
                            .tint(AppTheme.sakuraPink)

                        Toggle("Authorize Auto-Push to Task Branch", isOn: $authorizePush)
                            .tint(AppTheme.sakuraPink)
                        Text("Main branch stays protected. When off, persistent container workspaces keep changes committed remotely until you approve push.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }

                InkPillButton(title: "Create Repository & Launch Antigravity", trailingEmoji: "✨") {
                    Task { await submitCreateProject() }
                }
                .disabled(!canSubmit)
            }
            .padding(18)
            .padding(.bottom, 32)
        }
    }

    private func createdSuccessView(_ result: CreateNewProjectResult) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image("AppMascotLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 90, height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Text("Project Created in Cloud")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppTheme.textPrimary)

            Text("\(result.repository.fullName) was created on GitHub, initialized in a cloud workspace, and dispatched to Antigravity (\(result.dispatched ? "Dispatched" : "Queued")).")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if result.cloneRequestQueued {
                Text("A pending local clone request was queued for your Desktop Companion when it reconnects.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.warmBrown)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            NavigationLink {
                TaskDetailView(environment: environment, taskID: result.task.id, initialMode: .progress)
            } label: {
                Text("Monitor Antigravity Execution")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AppTheme.inkBlack, in: Capsule())
            }
            .padding(.horizontal, 24)

            Button("Done") { dismiss() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)

            Spacer()
        }
    }

    private var canSubmit: Bool {
        guard !isSubmitting,
              activeProfile != nil,
              selectedGitHub?.authStatus == .connected,
              selectedAntigravity?.authStatus == .connected else {
            return false
        }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !initialPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitCreateProject() async {
        guard let profileID = activeProfile?.id else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            let req = CreateNewProjectRequest(
                workspaceProfileID: profileID,
                githubConnectionID: selectedGitHub?.id,
                antigravityAccountID: selectedAntigravity?.id,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                description: projectDescription.trimmingCharacters(in: .whitespacesAndNewlines),
                organization: organization.trimmingCharacters(in: .whitespacesAndNewlines),
                isPrivate: isPrivate,
                technology: selectedTechnology,
                initialPrompt: initialPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
                executionTarget: executionTarget,
                authorizePush: authorizePush,
                queueLocalClone: queueLocalClone
            )
            let result = try await environment.repositoryService.createProject(req)
            createdResult = result
            await environment.workspaceStore.loadCompanionStateForActiveProfile()
            onProjectCreated?(result)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

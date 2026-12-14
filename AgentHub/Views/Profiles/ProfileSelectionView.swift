import SwiftUI

struct ProfileSelectionView: View {
    @Bindable var environment: AppEnvironment
    var allowDismiss: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var isEditingProfiles = false
    @State private var isShowingCreateSheet = false
    @State private var profileToEdit: WorkspaceProfile?
    @State private var profileToDelete: WorkspaceProfile?

    @State private var draftName: String = ""
    @State private var draftKind: WorkspaceProfileKind = .personal
    @State private var draftAvatarKey: String = "mascot-sakura"
    @State private var actionError: String?
    @State private var isSubmitting = false

    private let avatarOptions: [(key: String, label: String, symbol: String, accent: Color)] = [
        ("mascot-sakura", "Sakura Mascot", "pawprint.fill", AppTheme.sakuraPink),
        ("mascot-fuji", "Fuji Studio", "mountain.2.fill", AppTheme.fujiBlue),
        ("mascot-gold", "Golden Coder", "sparkles", AppTheme.subtleGold),
        ("mascot-torii", "Torii Gate", "building.columns.fill", AppTheme.mutedVermilion),
    ]

    var body: some View {
        ZStack {
            Image("SplashBackdrop")
                .resizable()
                .scaledToFill()
                .opacity(0.28)
                .ignoresSafeArea()

            AppTheme.warmIvory.opacity(0.75)
                .ignoresSafeArea()

            SakuraTopWatermark(height: 170, opacity: 0.45)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 20)
                    .padding(.top, 10)

                ScrollView {
                    VStack(spacing: 22) {
                        brandHeader

                        if let err = actionError ?? environment.workspaceStore.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(AppTheme.danger)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if environment.workspaceStore.isLoadingProfiles || environment.workspaceStore.isSwitchingProfile {
                            PawLoadingView(
                                size: 60,
                                message: environment.workspaceStore.isSwitchingProfile
                                    ? "Verifying workspace & isolated accounts..."
                                    : "Loading workspaces..."
                            )
                            .padding(.vertical, 48)
                        } else if environment.workspaceStore.profiles.isEmpty {
                            SakuraEmptyStateView(
                                title: "Create your first workspace.",
                                message: "Each workspace isolates its own Antigravity accounts, GitHub connections, repositories, and cloud tasks.",
                                actionTitle: "Create Workspace Profile"
                            ) {
                                prepareCreateDraft()
                                isShowingCreateSheet = true
                            }
                        } else {
                            profileGrid
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
                }

                SakuraWorkspaceFooter(
                    workspaceName: environment.workspaceStore.activeProfile?.name,
                    antigravityIdentity: environment.workspaceStore.activeAntigravityAccount?.label,
                    githubLogin: environment.workspaceStore.activeGitHubConnection?.githubAccountLogin
                )
            }
        }
        .sheet(isPresented: $isShowingCreateSheet) {
            profileEditorSheet(isEditing: false)
        }
        .sheet(item: $profileToEdit) { profile in
            profileEditorSheet(isEditing: true, existing: profile)
        }
        .confirmationDialog(
            "Delete Workspace Profile?",
            isPresented: Binding(
                get: { profileToDelete != nil },
                set: { if !$0 { profileToDelete = nil } }
            ),
            presenting: profileToDelete
        ) { profile in
            Button("Delete \"\(profile.name)\"", role: .destructive) {
                Task {
                    do {
                        try await environment.workspaceStore.deleteProfile(profile.id)
                    } catch {
                        actionError = error.localizedDescription
                    }
                    profileToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) { profileToDelete = nil }
        } message: { profile in
            Text("Deletes workspace \"\(profile.name)\", its isolated Antigravity & GitHub account bindings, and its workspace task history.")
        }
        .task {
            await environment.workspaceStore.loadProfiles()
        }
    }

    private var headerBar: some View {
        HStack {
            if allowDismiss {
                Button("Close") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            } else {
                Button("Sign Out") {
                    Task { await environment.signOutAll() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.mutedVermilion)
            }

            Spacer()

            if !environment.workspaceStore.profiles.isEmpty {
                Button(isEditingProfiles ? "Done" : "Manage") {
                    withAnimation(.spring(duration: 0.25)) {
                        isEditingProfiles.toggle()
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.inkBlack)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.9), in: Capsule())
            }
        }
    }

    private var brandHeader: some View {
        VStack(spacing: 10) {
            Image("AppMascotLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 82, height: 82)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AppTheme.subtleGold.opacity(0.65), lineWidth: 1.5)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 5)

            Text("Who's coding today?")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppTheme.textPrimary)

            Text("Select an isolated SparkFlow workspace")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private var profileGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            ForEach(environment.workspaceStore.profiles) { profile in
                profileCard(profile)
            }

            Button {
                prepareCreateDraft()
                isShowingCreateSheet = true
            } label: {
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AppTheme.softWhite.opacity(0.85))
                            .frame(width: 72, height: 72)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                                    .foregroundStyle(AppTheme.sakuraPink)
                            )
                        Image(systemName: "plus")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                    }

                    Text("Add Workspace")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("New isolated profile")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 162)
                .padding(14)
                .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private func profileCard(_ profile: WorkspaceProfile) -> some View {
        let meta = avatarOptions.first(where: { $0.key == profile.avatarKey }) ?? avatarOptions[0]
        let isSelected = environment.workspaceStore.activeProfile?.id == profile.id

        return Button {
            if isEditingProfiles {
                draftName = profile.name
                draftKind = profile.profileKind
                draftAvatarKey = profile.avatarKey
                profileToEdit = profile
            } else {
                Task {
                    await environment.selectWorkspaceProfile(profile)
                    if allowDismiss { dismiss() }
                }
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(meta.accent.opacity(0.22))
                            .frame(width: 72, height: 72)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(isSelected ? AppTheme.subtleGold : AppTheme.hairlineBorder, lineWidth: isSelected ? 2 : 1)
                            )
                        Image(systemName: meta.symbol)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(AppTheme.warmBrown)
                    }

                    Text(profile.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)

                    Text(profile.profileKind.displayName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.softBlush, in: Capsule())
                        .foregroundStyle(AppTheme.mutedVermilion)
                }
                .frame(maxWidth: .infinity, minHeight: 162)
                .padding(14)
                .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(isSelected ? AppTheme.subtleGold : AppTheme.hairlineBorder, lineWidth: isSelected ? 2 : 1)
                )
                .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 4)

                if isEditingProfiles {
                    HStack(spacing: 6) {
                        Button {
                            profileToDelete = profile
                        } label: {
                            Image(systemName: "trash.circle.fill")
                                .font(.title3)
                                .foregroundStyle(AppTheme.danger)
                        }
                        Image(systemName: "pencil.circle.fill")
                            .font(.title3)
                            .foregroundStyle(AppTheme.inkBlack)
                    }
                    .padding(8)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func profileEditorSheet(isEditing: Bool, existing: WorkspaceProfile? = nil) -> some View {
        NavigationStack {
            Form {
                Section("Workspace Identity") {
                    TextField("Workspace Name (e.g. Personal, Work, Client)", text: $draftName)
                    Picker("Type", selection: $draftKind) {
                        ForEach(WorkspaceProfileKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                }

                Section("Avatar Badge") {
                    ForEach(avatarOptions, id: \.key) { opt in
                        Button {
                            draftAvatarKey = opt.key
                        } label: {
                            HStack {
                                Image(systemName: opt.symbol)
                                    .foregroundStyle(AppTheme.warmBrown)
                                    .frame(width: 26)
                                Text(opt.label)
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer()
                                if draftAvatarKey == opt.key {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(AppTheme.mutedVermilion)
                                }
                            }
                        }
                    }
                }

                if let actionError {
                    Section {
                        Text(actionError)
                            .font(.caption)
                            .foregroundStyle(AppTheme.danger)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Workspace" : "New Workspace")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isShowingCreateSheet = false
                        profileToEdit = nil
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Create") {
                        Task {
                            isSubmitting = true
                            actionError = nil
                            defer { isSubmitting = false }
                            do {
                                if isEditing, var updated = existing {
                                    updated.name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    updated.profileKind = draftKind
                                    updated.avatarKey = draftAvatarKey
                                    try await environment.workspaceStore.updateProfile(updated)
                                    profileToEdit = nil
                                } else {
                                    let created = try await environment.workspaceStore.createProfile(
                                        name: draftName.trimmingCharacters(in: .whitespacesAndNewlines),
                                        kind: draftKind,
                                        avatarKey: draftAvatarKey
                                    )
                                    isShowingCreateSheet = false
                                    await environment.selectWorkspaceProfile(created)
                                    if allowDismiss { dismiss() }
                                }
                            } catch {
                                actionError = error.localizedDescription
                            }
                        }
                    }
                    .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                }
            }
        }
    }

    private func prepareCreateDraft() {
        draftName = ""
        draftKind = .personal
        draftAvatarKey = "mascot-sakura"
        actionError = nil
    }
}

import SwiftUI

struct AuthOnboardingView: View {
    @Bindable var environment: AppEnvironment

    @State private var supabaseURLDraft: String = ""
    @State private var publishableKeyDraft: String = ""
    @State private var emailDraft: String = ""
    @State private var passwordDraft: String = ""
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isEditingBackend = false

    var body: some View {
        ZStack {
            Image("SplashBackdrop")
                .resizable()
                .scaledToFill()
                .opacity(0.24)
                .ignoresSafeArea()

            AppTheme.warmIvory.opacity(0.82)
                .ignoresSafeArea()

            SakuraTopWatermark(height: 165, opacity: 0.42)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        Image("AppMascotLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 92, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(AppTheme.subtleGold.opacity(0.7), lineWidth: 1.5)
                            )
                            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 5)

                        Text("SparkFlow")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)

                        Text("Sign in to access your isolated cloud workspaces, Antigravity accounts, and live previews.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 26)

                    if isBusy {
                        PawLoadingView(size: 56, message: "Authenticating with Supabase...")
                            .padding(.vertical, 16)
                    } else {
                        SectionCard {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Account Sign In")
                                    .font(.headline)
                                    .foregroundStyle(AppTheme.textPrimary)

                                TextField("Email address", text: $emailDraft)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.emailAddress)
                                    .padding(12)
                                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                SecureField("Password", text: $passwordDraft)
                                    .padding(12)
                                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                if let err = errorMessage {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.danger)
                                }
                                if let status = statusMessage {
                                    Text(status)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.success)
                                }

                                InkPillButton(title: "Sign In", trailingSymbol: "arrow.right") {
                                    Task { await performSignIn() }
                                }
                                .disabled(!environment.settings.isSupabaseConfigured || emailDraft.isEmpty || passwordDraft.isEmpty)

                                Button("Create New Account") {
                                    Task { await performSignUp() }
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .foregroundStyle(AppTheme.mutedVermilion)
                                .disabled(!environment.settings.isSupabaseConfigured || emailDraft.isEmpty || passwordDraft.isEmpty)
                            }
                        }

                        SectionCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Button {
                                    withAnimation { isEditingBackend.toggle() }
                                } label: {
                                    HStack {
                                        Label("Supabase Backend Configuration", systemImage: "server.rack")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(AppTheme.textPrimary)
                                        Spacer()
                                        Text(environment.settings.isSupabaseConfigured ? "Configured" : "Required")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(environment.settings.isSupabaseConfigured ? AppTheme.success : AppTheme.mutedVermilion)
                                    }
                                }
                                .buttonStyle(.plain)

                                if isEditingBackend || !environment.settings.isSupabaseConfigured {
                                    TextField("https://your-project.supabase.co", text: $supabaseURLDraft)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .keyboardType(.URL)
                                        .font(.caption)
                                        .padding(10)
                                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    TextField("Supabase Publishable Key (sb_publishable_...)", text: $publishableKeyDraft)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .font(.caption)
                                        .padding(10)
                                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    Button("Save Endpoint") {
                                        var updated = environment.settings
                                        updated.supabaseProjectURL = supabaseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                        updated.supabaseAnonKeyPlaceholder = publishableKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                        environment.settings = updated
                                        statusMessage = "Supabase endpoint saved locally."
                                        isEditingBackend = false
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(AppTheme.inkButton)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .onAppear {
            supabaseURLDraft = environment.settings.supabaseProjectURL
            publishableKeyDraft = environment.settings.supabaseAnonKeyPlaceholder
        }
    }

    private func performSignIn() async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }
        do {
            _ = try await environment.supabaseClient.signIn(email: emailDraft, password: passwordDraft)
            passwordDraft = ""
            await environment.workspaceStore.loadProfiles()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performSignUp() async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }
        do {
            _ = try await environment.supabaseClient.signUp(email: emailDraft, password: passwordDraft)
            passwordDraft = ""
            await environment.workspaceStore.loadProfiles()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

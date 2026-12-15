import SwiftUI

struct AuthOnboardingView: View {
    @Bindable var environment: AppEnvironment

    @State private var emailDraft: String = ""
    @State private var passwordDraft: String = ""
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            Image("SplashBackdrop")
                .resizable()
                .scaledToFill()
                .opacity(0.24)
                .ignoresSafeArea()

            AppTheme.canvasBackground.opacity(0.86)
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

                        Text("Remote control center for Google Antigravity — submit prompts, approve permissions, and inspect previews even when your laptop is OFF.")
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

                        if !environment.settings.isSupabaseConfigured {
                            SectionCard {
                                Text("Configure SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in the Xcode app target Info.plist / xcconfig before signing in.")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.mutedVermilion)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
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
            await environment.reloadActiveWorkspaceData()
            await environment.connectRealtime()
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
            await environment.reloadActiveWorkspaceData()
            await environment.connectRealtime()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

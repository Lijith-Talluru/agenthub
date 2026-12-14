import SwiftUI

struct SplashView: View {
    var onFinished: () -> Void
    @State private var logoScale: CGFloat = 0.92
    @State private var opacity: Double = 0.0

    var body: some View {
        ZStack {
            Image("SplashBackdrop")
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 16) {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 124, height: 124)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 6)
                        .scaleEffect(logoScale)

                    Text("SparkFlow")
                        .font(.system(size: 38, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Your AI Coding Agent\nin Your Pocket")
                        .font(.system(size: 17, weight: .regular))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineSpacing(3)
                }
                .opacity(opacity)

                Spacer()
                Spacer()

                Text("Initializing...")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.bottom, 34)
                    .opacity(opacity)
            }
            .padding(.horizontal, 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onFinished()
        }
        .task {
            withAnimation(.easeOut(duration: 0.45)) {
                opacity = 1.0
                logoScale = 1.0
            }
            try? await Task.sleep(for: .milliseconds(1500))
            onFinished()
        }
    }
}

import SwiftUI
import LocalAuthentication

@main
struct MihonIOSApp: App {
    @StateObject private var store = LibraryStore()
    @State private var isUnlocked = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView()
                    .environmentObject(store)

                if store.settings.biometricLockEnabled && !isUnlocked {
                    biometricLockOverlay
                }
            }
            .onAppear {
                if store.settings.biometricLockEnabled {
                    authenticateUser()
                } else {
                    isUnlocked = true
                }
            }
            .onOpenURL { url in
                store.handleIncomingFile(url: url)
            }
        }
    }

    private var biometricLockOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.2))
                        .frame(width: 84, height: 84)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 34))
                        .foregroundColor(.white)
                }
                Text("Mihon Locked")
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)

                Button {
                    authenticateUser()
                } label: {
                    Label("Unlock", systemImage: "faceid")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
        }
    }

    private func authenticateUser() {
        let context = LAContext()
        var authError: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) {
            context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock Mihon"
            ) { success, _ in
                DispatchQueue.main.async {
                    if success {
                        isUnlocked = true
                    }
                }
            }
        } else {
            isUnlocked = true
        }
    }
}

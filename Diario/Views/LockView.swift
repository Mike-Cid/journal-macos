import SwiftUI

struct LockView: View {
    @Environment(Session.self) private var session

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular, in: .circle)
                        .offset(x: 2, y: 2)
                }
            Text("Diario bloqueado")
                .font(.title.bold())
            Text("Usa Touch ID o la contraseña del Mac para ver tus entradas.")
                .foregroundStyle(.secondary)
            Button("Desbloquear", systemImage: "touchid") {
                Task { await session.unlock() }
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            if let message = session.errorMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .task {
            // Los tests arrancan la app como anfitrión: ahí no se pide Touch ID solo.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
                await session.unlock()
            }
        }
    }
}

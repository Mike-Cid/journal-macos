import LocalAuthentication
import Observation

/// Estado de la sesión: si el diario está desbloqueado y qué entrada hay abierta.
@MainActor
@Observable
final class Session {
    private(set) var isUnlocked = false
    private(set) var errorMessage: String?
    /// Entradas abiertas en la navegación (vacío = página principal).
    var path: [UUID] = []

    @ObservationIgnored private var isAuthenticating = false
    /// Entrada recién creada que todavía espera su ubicación actual.
    @ObservationIgnored private var newEntryID: UUID?

    /// Crea una entrada y la abre en el editor.
    func openNewEntry(in store: JournalStore) {
        let entry = store.createEntry()
        newEntryID = entry.id
        path = [entry.id]
    }

    /// `true` una sola vez para la entrada recién creada: el editor le pone entonces la ubicación actual.
    func claimNewEntry(_ id: UUID) -> Bool {
        guard newEntryID == id else { return false }
        newEntryID = nil
        return true
    }

    func lock() {
        isUnlocked = false
    }

    /// Pide Touch ID y, si no está disponible, la contraseña del Mac.
    func unlock() async {
        guard !isUnlocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "Cancelar")
        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "desbloquear tu diario"))
            isUnlocked = true
            errorMessage = nil
        } catch let error as LAError where [.userCancel, .appCancel, .systemCancel].contains(error.code) {
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

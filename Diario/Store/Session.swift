import LocalAuthentication
import Observation

/// Lo que se ve al lado de la barra lateral.
enum SidebarItem: Hashable {
    case stats, places
    /// Las entradas de un diario; `nil` es el principal.
    case journal(UUID?)
}

/// Una pantalla dentro de la navegación: una entrada o las entradas de un sitio.
enum Route: Hashable {
    case entry(UUID)
    /// Las entradas de todos los diarios escritas en ese sitio.
    case place(String)
}

/// Una imagen abierta en el visor y las demás de su entrada, para pasar de una a otra.
struct ImageViewing: Equatable {
    let entryID: UUID
    let files: [String]
    var index: Int
}

/// Estado de la sesión: si el diario está desbloqueado y qué entrada hay abierta.
@MainActor
@Observable
final class Session {
    private(set) var isUnlocked = false
    private(set) var errorMessage: String?
    var sidebar = SidebarItem.journal(nil)
    /// Pantallas abiertas en la navegación (vacío = lo elegido en la barra lateral).
    var path: [Route] = []
    /// La imagen que se ve en grande sobre toda la ventana.
    var viewingImage: ImageViewing?

    @ObservationIgnored private var isAuthenticating = false
    /// Entrada recién creada que todavía espera su ubicación actual.
    @ObservationIgnored private var newEntryID: UUID?

    /// Crea una entrada en el diario que se está viendo (o en el principal) y la abre en el editor.
    func openNewEntry(in store: JournalStore) {
        let journal: UUID? = if case .journal(let id) = sidebar { id } else { nil }
        let entry = store.createEntry(in: journal)
        newEntryID = entry.id
        path = [.entry(entry.id)]
    }

    /// `true` una sola vez para la entrada recién creada: el editor le pone entonces la ubicación actual.
    func claimNewEntry(_ id: UUID) -> Bool {
        guard newEntryID == id else { return false }
        newEntryID = nil
        return true
    }

    func lock() {
        isUnlocked = false
        viewingImage = nil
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

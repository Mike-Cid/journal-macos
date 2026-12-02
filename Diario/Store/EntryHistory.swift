import Foundation
import Observation

/// Deshacer y rehacer en la entrada abierta guardando instantáneas de toda ella,
/// así se deshace igual el texto que las imágenes, los bloques, la fecha o la portada.
@MainActor
@Observable
final class EntryHistory {
    /// Los cambios seguidos con pausas más cortas (escribir, arrastrar un tirador) son un solo paso.
    static let groupingInterval: TimeInterval = 1

    private var undoStack: [Entry] = []
    private var redoStack: [Entry] = []
    @ObservationIgnored private var lastChange: Date?
    /// Instantánea recién restaurada: su cambio no es un paso nuevo.
    @ObservationIgnored private var restored: Entry?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Apunta que la entrada pasa de `old` a `new`.
    func record(_ old: Entry, becoming new: Entry, at now: Date = .now) {
        if new == restored {
            restored = nil
            return
        }
        let startsStep = now.timeIntervalSince(lastChange ?? .distantPast) >= Self.groupingInterval
        lastChange = now
        guard startsStep else { return }
        undoStack.append(old)
        redoStack.removeAll()
    }

    func undo(_ entry: inout Entry) {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(entry)
        restore(previous, into: &entry)
    }

    func redo(_ entry: inout Entry) {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(entry)
        restore(next, into: &entry)
    }

    private func restore(_ snapshot: Entry, into entry: inout Entry) {
        restored = snapshot == entry ? nil : snapshot
        lastChange = nil
        entry = snapshot
    }
}

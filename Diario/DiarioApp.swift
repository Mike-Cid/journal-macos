import SwiftUI

@main
struct DiarioApp: App {
    @State private var store = JournalStore()
    @State private var session = Session()

    var body: some Scene {
        Window("Diario", id: "main") {
            RootView()
                .environment(store)
                .environment(session)
                .frame(minWidth: Page.width + 2 * Page.gutter + 40, minHeight: 560)
        }
        .defaultSize(width: 1100, height: 780)
        .commands {
            CommandGroup(replacing: .undoRedo) { UndoCommands() }
            CommandMenu("Formato") {
                Button("Negrita") { NSApp.sendAction(#selector(RichTextView.toggleBold(_:)), to: nil, from: nil) }
                    .keyboardShortcut("b")
                Button("Cursiva") { NSApp.sendAction(#selector(RichTextView.toggleItalic(_:)), to: nil, from: nil) }
                    .keyboardShortcut("i")
                Button("Subrayado") { NSApp.sendAction(#selector(NSText.underline(_:)), to: nil, from: nil) }
                    .keyboardShortcut("u")
            }
            CommandGroup(replacing: .newItem) {
                Button("Nueva entrada") { session.openNewEntry(in: store) }
                    .keyboardShortcut("n")
                    .disabled(!session.isUnlocked)
                Button("Bloquear diario") {
                    store.flush()
                    session.lock()
                }
                .keyboardShortcut("l")
                .disabled(!session.isUnlocked)
            }
            CommandGroup(replacing: .importExport) {
                TransferButtons(store: store)
                    .disabled(!session.isUnlocked)
            }
        }
    }
}

/// ⌘Z y ⌘Y deshacen y rehacen cualquier cambio de la entrada abierta.
private struct UndoCommands: View {
    @FocusedValue(\.entryUndo) private var entryUndo

    var body: some View {
        Button("Deshacer") { entryUndo?.undo() }
            .keyboardShortcut("z")
            .disabled(entryUndo?.canUndo != true)
        Button("Rehacer") { entryUndo?.redo() }
            .keyboardShortcut("y")
            .disabled(entryUndo?.canRedo != true)
    }
}

struct RootView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Session.self) private var session

    var body: some View {
        Group {
            if session.isUnlocked {
                HomeView()
            } else {
                LockView()
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
            store.flush()
            session.lock()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            store.flush()
        }
        .alert(store.notice?.title ?? "", isPresented: .init(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(store.notice?.text ?? "")
        }
    }
}

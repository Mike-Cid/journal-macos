import MapKit
import SwiftUI

/// Barra lateral: las tarjetas de estadísticas y sitios, y la lista de diarios.
struct JournalSidebar: View {
    @Environment(JournalStore.self) private var store
    @Environment(Session.self) private var session
    @State private var naming: Naming?
    @State private var name = ""
    @State private var pendingDelete: Journal?

    private enum Naming: Equatable {
        case new
        case rename(Journal)
    }

    var body: some View {
        let stats = JournalStats(entries: store.entries)
        List(selection: journalSelection) {
            ForEach(store.journalIDs, id: \.self) { id in
                let journal = store.journals.first { $0.id == id }
                Label(store.name(of: id), systemImage: id == nil ? "book.closed.fill" : "book.closed")
                    .badge(store.entries(in: id).count)
                    .tag(SidebarItem.journal(id))
                    .contextMenu {
                        if let journal {
                            Button("Renombrar…", systemImage: "pencil") { startNaming(.rename(journal)) }
                            Button("Eliminar diario…", systemImage: "trash", role: .destructive) { pendingDelete = journal }
                        }
                    }
                    .popover(isPresented: isNaming(journal.map { .rename($0) }), arrowEdge: .trailing) {
                        nameForm(title: "Renombrar diario", action: "Renombrar")
                    }
            }
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 10) {
                StatsSidebarCard(stats: stats, isSelected: session.sidebar == .stats) { session.sidebar = .stats }
                PlacesSidebarCard(entries: store.entries, count: stats.places.count, isSelected: session.sidebar == .places) {
                    session.sidebar = .places
                }
                // Fuera de la lista para que el «+» acabe justo donde acaban las tarjetas.
                HStack {
                    Text("Diarios")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { startNaming(.new) } label: {
                        Label("Nuevo diario", systemImage: "plus")
                            .labelStyle(.iconOnly)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Nuevo diario")
                    .popover(isPresented: isNaming(.new), arrowEdge: .trailing) {
                        nameForm(title: "Nuevo diario", action: "Crear")
                    }
                }
                .padding(.leading, 8)
                .padding(.top, 8)
            }
            .padding(.horizontal, 10)
        }
        .confirmationDialog(
            "¿Eliminar el diario «\(pendingDelete?.name ?? "")»?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { journal in
            Button("Eliminar diario", role: .destructive) {
                if session.sidebar == .journal(journal.id) { session.sidebar = .journal(nil) }
                store.deleteJournal(journal.id)
            }
        } message: { _ in
            Text("Sus entradas no se borran: pasan a «\(store.name(of: nil))».")
        }
    }

    /// La lista solo elige diarios; las tarjetas de arriba se eligen con su propio botón.
    private var journalSelection: Binding<SidebarItem?> {
        Binding(
            get: { if case .journal = session.sidebar { session.sidebar } else { nil } },
            set: { if let item = $0 { session.sidebar = item } }
        )
    }

    /// Si está abierto el cuadro para poner nombre a `target`; `nil` nunca lo está.
    private func isNaming(_ target: Naming?) -> Binding<Bool> {
        Binding(get: { target != nil && naming == target }, set: { if !$0 { naming = nil } })
    }

    /// El nombre se escribe en un globo junto al botón o al diario, no en un aviso en medio de la ventana.
    private func nameForm(title: LocalizedStringKey, action: LocalizedStringKey) -> some View {
        let isEmpty = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            TextField("Nombre", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { saveName() }
            HStack {
                Spacer()
                Button("Cancelar") { naming = nil }
                    .keyboardShortcut(.cancelAction)
                Button(action) { saveName() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isEmpty)
            }
        }
        .padding(14)
        .frame(width: 250)
    }

    private func startNaming(_ naming: Naming) {
        if case .rename(let journal) = naming { name = journal.name } else { name = "" }
        self.naming = naming
    }

    private func saveName() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let naming else { return }
        self.naming = nil
        switch naming {
        case .new: session.sidebar = .journal(store.createJournal(named: name).id)
        case .rename(let journal): store.renameJournal(journal.id, to: name)
        }
    }
}

/// Palabras escritas en total, y entradas y días de este año.
private struct StatsSidebarCard: View {
    let stats: JournalStats
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Estadísticas").font(.headline)
                HStack(alignment: .bottom, spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(stats.words, format: .number.notation(.compactName))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text("palabras").font(.caption2.weight(.medium)).opacity(0.85)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 4) {
                        figure(stats.entriesThisYear, "entradas este año", systemImage: "book.closed.fill")
                        figure(stats.daysThisYear, "días este año", systemImage: "calendar")
                    }
                }
            }
            .statsCard(StatsPalette.rose, isSelected: isSelected)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func figure(_ value: Int, _ label: LocalizedStringKey, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label { Text(value, format: .number) } icon: { Image(systemName: systemImage) }
                .font(.caption.weight(.bold))
            Text(label).font(.caption2).opacity(0.85)
        }
    }
}

/// Un mapa pequeño con los sitios de las entradas y cuántos son.
private struct PlacesSidebarCard: View {
    let entries: [Entry]
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                Map(initialPosition: .automatic, interactionModes: []) {
                    ForEach(PlacePin.pins(for: entries)) { pin in
                        Annotation(pin.name, coordinate: pin.coordinate) {
                            Circle()
                                .fill(Color.accentColor)
                                .stroke(.white, lineWidth: 1.5)
                                .frame(width: 9, height: 9)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.imagery)
                .allowsHitTesting(false)
                // Más grande que la tarjeta para que el aviso legal quede fuera del recorte; sigue en el mapa grande.
                .padding(.horizontal, -70)
                .padding(.vertical, -40)
                LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sitios").font(.headline)
                    Label { Text(count, format: .number) } icon: { Image(systemName: "mappin.and.ellipse") }
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .frame(height: 96)
            .clipShape(.rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(isSelected ? 0.85 : 0), lineWidth: 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

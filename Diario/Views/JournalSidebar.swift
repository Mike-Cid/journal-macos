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
            Section {
                ForEach(store.journalIDs, id: \.self) { id in
                    Label(store.name(of: id), systemImage: id == nil ? "book.closed.fill" : "book.closed")
                        .badge(store.entries(in: id).count)
                        .tag(SidebarItem.journal(id))
                        .contextMenu {
                            if let journal = store.journals.first(where: { $0.id == id }) {
                                Button("Renombrar…", systemImage: "pencil") { startNaming(.rename(journal)) }
                                Button("Eliminar diario…", systemImage: "trash", role: .destructive) { pendingDelete = journal }
                            }
                        }
                }
            } header: {
                HStack {
                    Text("Diarios")
                    Spacer()
                    Button("Nuevo diario", systemImage: "plus") { startNaming(.new) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Nuevo diario")
                }
            }
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 10) {
                StatsSidebarCard(stats: stats, isSelected: session.sidebar == .stats) { session.sidebar = .stats }
                PlacesSidebarCard(entries: store.entries, count: stats.places.count, isSelected: session.sidebar == .places) {
                    session.sidebar = .places
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
        .alert(naming == .new ? Text("Nuevo diario") : Text("Renombrar diario"), isPresented: isNaming) {
            TextField("Nombre", text: $name)
            Button("Cancelar", role: .cancel) {}
            if naming == .new {
                Button("Crear") { saveName() }
            } else {
                Button("Renombrar") { saveName() }
            }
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

    private var isNaming: Binding<Bool> {
        Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
    }

    private func startNaming(_ naming: Naming) {
        if case .rename(let journal) = naming { name = journal.name } else { name = "" }
        self.naming = naming
    }

    private func saveName() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let naming else { return }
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

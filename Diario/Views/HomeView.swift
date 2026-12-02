import SwiftUI

struct HomeView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Session.self) private var session
    @State private var search = ""
    @State private var pendingDelete: Entry?
    @State private var mode = Mode.entries

    private enum Mode: CaseIterable, Identifiable {
        case entries, map

        var id: Self { self }

        var label: LocalizedStringKey {
            switch self {
            case .entries: "Entradas"
            case .map: "Mapa"
            }
        }
    }

    private struct MonthSection: Identifiable {
        let id: Date
        var entries: [Entry]
    }

    private var filteredEntries: [Entry] {
        search.isEmpty ? store.entries : store.entries.filter { $0.searchableText.localizedStandardContains(search) }
    }

    private var sections: [MonthSection] {
        let calendar = Calendar.current
        var sections: [MonthSection] = []
        for entry in filteredEntries {
            let month = calendar.dateInterval(of: .month, for: entry.date)?.start ?? entry.date
            if sections.last?.id == month {
                sections[sections.count - 1].entries.append(entry)
            } else {
                sections.append(MonthSection(id: month, entries: [entry]))
            }
        }
        return sections
    }

    var body: some View {
        @Bindable var session = session
        NavigationStack(path: $session.path) {
            Group {
                switch mode {
                case .entries: grid
                case .map: JournalMapView(entries: filteredEntries)
                }
            }
            .navigationTitle("Diario")
            .searchable(text: $search, prompt: "Buscar en el diario")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Vista", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                ToolbarItem {
                    Menu("Importar y exportar", systemImage: "arrow.up.arrow.down") {
                        TransferButtons(store: store)
                    }
                }
                ToolbarItem {
                    Button("Bloquear", systemImage: "lock") {
                        store.flush()
                        session.lock()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Nueva entrada", systemImage: "square.and.pencil") {
                        session.openNewEntry(in: store)
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let entry = store.entry(id) {
                    EntryEditorView(entry: entry)
                        .id(id)
                }
            }
            .deleteConfirmation(for: $pendingDelete)
            .overlay {
                if store.isBusy {
                    ProgressView("Trabajando…")
                        .padding(28)
                        .glassEffect(.regular, in: .rect(cornerRadius: 20))
                }
            }
        }
    }

    private var grid: some View {
        let sections = sections
        return ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 22)],
                alignment: .leading,
                spacing: 26
            ) {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.entries) { entry in
                            NavigationLink(value: entry.id) {
                                EntryCard(entry: entry)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Borrar entrada…", systemImage: "trash", role: .destructive) {
                                    pendingDelete = entry
                                }
                            }
                            // La rejilla perezosa no repinta una tarjeta que cambia de mes;
                            // con el mes en su identidad se crea de nuevo en su sección.
                            .id("\(section.id)/\(entry.id)")
                        }
                    } header: {
                        Text(section.id.formatted(.dateTime.month(.wide).year()).capitalizedFirst)
                            .font(.title2.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                }
            }
            .padding(28)
        }
        .overlay {
            if store.entries.isEmpty {
                ContentUnavailableView(
                    "Tu diario está vacío",
                    systemImage: "book.closed",
                    description: Text("Pulsa «Nueva entrada» para empezar a escribir.")
                )
            } else if sections.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }
}

extension View {
    /// Pide confirmación antes de mandar una entrada a la Papelera.
    func deleteConfirmation(for entry: Binding<Entry?>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(DeleteConfirmation(entry: entry, onDelete: onDelete))
    }
}

private struct DeleteConfirmation: ViewModifier {
    @Environment(JournalStore.self) private var store
    @Binding var entry: Entry?
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "¿Borrar «\(entry?.displayTitle ?? "")»?",
            isPresented: .init(get: { entry != nil }, set: { if !$0 { entry = nil } }),
            presenting: entry
        ) { entry in
            Button("Mover a la Papelera", role: .destructive) {
                onDelete()
                store.delete(entry.id)
            }
        } message: { _ in
            Text("La entrada y sus imágenes se moverán a la Papelera.")
        }
    }
}

struct EntryCard: View {
    let entry: Entry
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EntryThumbnail(entry: entry)
                .aspectRatio(Cover.aspectRatio, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 16))
                .shadow(color: .black.opacity(isHovering ? 0.22 : 0.1), radius: isHovering ? 12 : 5, y: 3)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                Text(entry.date.formatted(date: .complete, time: .omitted).capitalizedFirst)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let places = entry.placeSummary {
                    Label(places, systemImage: "mappin.and.ellipse")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)
        }
        .contentShape(.rect)
        .scaleEffect(isHovering ? 1.015 : 1)
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .onHover { isHovering = $0 }
    }
}

/// La portada de una entrada o, si no tiene, su día sobre un degradado.
struct EntryThumbnail: View {
    let entry: Entry

    private static let pixels = 900

    var body: some View {
        if let cover = entry.cover {
            FramedImage(file: cover.file, framing: cover.framing, entryID: entry.id, maxPixel: Self.pixels)
        } else {
            GeometryReader { proxy in
                ZStack {
                    LinearGradient(colors: [.accentColor, .purple.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(spacing: 0) {
                        Text(entry.date.formatted(.dateTime.day()))
                            .font(.system(size: proxy.size.height * 0.36, weight: .bold, design: .rounded))
                        Text(entry.date.formatted(.dateTime.weekday(.wide)).capitalizedFirst)
                            .font(.system(size: proxy.size.height * 0.11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }
}

extension String {
    /// Solo la primera letra en mayúscula: «Diciembre de 2026», no «Diciembre De 2026».
    var capitalizedFirst: String {
        prefix(1).localizedUppercase + dropFirst()
    }
}

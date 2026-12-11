import SwiftUI

/// La ventana desbloqueada: estadísticas, sitios y diarios en la barra lateral, y al lado lo elegido.
struct HomeView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Session.self) private var session

    var body: some View {
        @Bindable var session = session
        NavigationSplitView {
            JournalSidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 320)
        } detail: {
            NavigationStack(path: $session.path) {
                Group {
                    switch session.sidebar {
                    case .stats: StatsView()
                    case .places: JournalMapView(entries: store.entries).navigationTitle("Sitios")
                    case .journal(let id): JournalEntriesView(scope: .journal(id)).id(id)
                    }
                }
                .toolbar {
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
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .entry(let id):
                        if let entry = store.entry(id) {
                            EntryEditorView(entry: entry)
                                .id(id)
                        }
                    case .place(let name):
                        JournalEntriesView(scope: .place(name))
                    }
                }
            }
            .overlay {
                if store.isBusy {
                    ProgressView("Trabajando…")
                        .padding(28)
                        .glassEffect(.regular, in: .rect(cornerRadius: 20))
                }
            }
        }
        .onChange(of: session.sidebar) { session.path = [] }
        .onChange(of: session.path) { session.viewingImage = nil }
        .overlay {
            if let viewing = session.viewingImage {
                ImageViewer(viewing: viewing)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: session.viewingImage)
    }
}

/// Las entradas de un diario o de un sitio, una por fila, por meses y con búsqueda.
struct JournalEntriesView: View {
    enum Scope {
        case journal(UUID?)
        /// Las entradas de todos los diarios escritas en ese sitio.
        case place(String)
    }

    @Environment(JournalStore.self) private var store
    let scope: Scope
    @State private var search = ""
    @State private var pendingDelete: Entry?

    private struct MonthSection: Identifiable {
        let id: Date
        var entries: [Entry]
    }

    private func sections(of entries: [Entry]) -> [MonthSection] {
        let calendar = Calendar.current
        var sections: [MonthSection] = []
        for entry in entries where search.isEmpty || entry.searchableText.localizedStandardContains(search) {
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
        let (title, entries) = switch scope {
        case .journal(let id): (store.name(of: id), store.entries(in: id))
        case .place(let name): (name, store.entries(at: name))
        }
        let sections = sections(of: entries)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.entries) { entry in
                            NavigationLink(value: Route.entry(entry.id)) {
                                EntryCard(entry: entry)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if !store.journals.isEmpty {
                                    Menu("Mover a", systemImage: "book.closed") {
                                        ForEach(store.journalIDs, id: \.self) { id in
                                            Button(store.name(of: id)) { store.move(entry.id, to: id) }
                                                .disabled(id == store.journalID(of: entry))
                                        }
                                    }
                                }
                                Button("Borrar entrada…", systemImage: "trash", role: .destructive) {
                                    pendingDelete = entry
                                }
                            }
                            // La lista perezosa no repinta una tarjeta que cambia de mes;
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
            .frame(maxWidth: 920)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    "Tu diario está vacío",
                    systemImage: "book.closed",
                    description: Text("Pulsa «Nueva entrada» para empezar a escribir.")
                )
            } else if sections.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(Text("^[\(entries.count) entrada](inflect: true)"))
        .searchable(text: $search, prompt: "Buscar en el diario")
        .deleteConfirmation(for: $pendingDelete)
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

/// Una entrada en la lista: su portada y, al lado, el título, las primeras frases, la fecha y los sitios.
struct EntryCard: View {
    let entry: Entry
    @State private var isHovering = false

    private static let thumbnailWidth: CGFloat = 200
    private static let thumbnailHeight = thumbnailWidth / Cover.aspectRatio

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            EntryThumbnail(entry: entry)
                .frame(width: Self.thumbnailWidth, height: Self.thumbnailHeight)
                .clipShape(.rect(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.displayTitle)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                let excerpt = entry.excerpt
                if !excerpt.isEmpty {
                    Text(excerpt)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Spacer(minLength: 4)
                HStack(spacing: 14) {
                    Text(entry.date.formatted(date: .complete, time: .omitted).capitalizedFirst)
                    if let places = entry.placeSummary {
                        Label(places, systemImage: "mappin.and.ellipse")
                            .lineLimit(1)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: Self.thumbnailHeight, alignment: .topLeading)
        }
        .padding(14)
        .background(Color(nsColor: .separatorColor).opacity(0.5), in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18).strokeBorder(Color(nsColor: .separatorColor).opacity(isHovering ? 1.6 : 0.8))
        }
        .contentShape(.rect)
        .shadow(color: .black.opacity(isHovering ? 0.18 : 0), radius: 10, y: 3)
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

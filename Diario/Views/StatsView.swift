import Charts
import SwiftUI

/// Colores de las tarjetas de estadísticas, los del icono: violeta y coral.
enum StatsPalette {
    static let rose = [Color(red: 0.87, green: 0.38, blue: 0.44), Color(red: 0.58, green: 0.22, blue: 0.43)]
    static let violet = [Color(red: 0.49, green: 0.53, blue: 0.96), Color(red: 0.34, green: 0.31, blue: 0.72)]
    static let coral = [Color(red: 0.95, green: 0.47, blue: 0.43), Color(red: 0.78, green: 0.23, blue: 0.31)]
    static let dusk = [Color(red: 0.31, green: 0.33, blue: 0.54), Color(red: 0.19, green: 0.19, blue: 0.35)]
    /// Apagados, para el calendario: fondo de tinta y, en melocotón, los días con entrada.
    static let ink = [Color(red: 0.24, green: 0.23, blue: 0.29), Color(red: 0.17, green: 0.16, blue: 0.21)]
    static let written = Color(red: 0.98, green: 0.72, blue: 0.60)
}

extension View {
    /// Fondo de tarjeta de estadísticas: degradado, texto blanco y borde si está elegida.
    func statsCard(_ colors: [Color], padding: CGFloat = 12, radius: CGFloat = 14, isSelected: Bool = false) -> some View {
        foregroundStyle(.white)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(isSelected ? 0.85 : 0), lineWidth: 2)
            }
    }
}

/// Estadísticas de todos los diarios: entradas por mes, palabras, días escritos, sitios y calendario.
struct StatsView: View {
    @Environment(JournalStore.self) private var store

    var body: some View {
        let stats = JournalStats(entries: store.entries)
        ScrollView {
            Grid(horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    entries(stats).gridCellColumns(2)
                    words(stats)
                }
                GridRow {
                    days(stats)
                    places(stats).gridCellColumns(2)
                }
                GridRow {
                    card(StatsPalette.ink) { WrittenDaysCalendar(days: stats.writtenDays) }
                        .gridCellColumns(3)
                }
            }
            .frame(maxWidth: 980)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Estadísticas")
    }

    private func card(_ colors: [Color], @ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity)
            .statsCard(colors, padding: 20, radius: 22)
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    private func entries(_ stats: JournalStats) -> some View {
        let top = max(stats.entriesPerMonth.max() ?? 0, 1)
        return card(StatsPalette.violet) {
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stats.entriesThisYear, format: .number)
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                    Text("entradas este año")
                        .font(.headline)
                }
                Chart(Array(stats.entriesPerMonth.enumerated()), id: \.offset) { month, count in
                    BarMark(x: .value("Mes", month + 1), y: .value("Entradas", count), width: 7)
                        .clipShape(Capsule())
                        .foregroundStyle(.white.opacity(0.95))
                }
                .chartXScale(domain: 0.5...12.5)
                .chartYScale(domain: 0...top)
                .chartXAxis {
                    AxisMarks(values: Array(1...12)) { value in
                        AxisValueLabel {
                            Text(Calendar.current.veryShortStandaloneMonthSymbols[(value.as(Int.self) ?? 1) - 1])
                        }
                        .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: Set([0, top / 2, top]).sorted()) {
                        AxisGridLine().foregroundStyle(.white.opacity(0.22))
                        AxisValueLabel().foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
        }
    }

    private func words(_ stats: JournalStats) -> some View {
        card(StatsPalette.coral) {
            VStack(spacing: 2) {
                Text("Has escrito").font(.headline)
                Spacer(minLength: 8)
                Text(stats.words, format: .number)
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("palabras").font(.title3.weight(.semibold))
                Spacer(minLength: 8)
                Text("\(stats.wordsThisYear.formatted()) este año")
                    .font(.subheadline.weight(.medium))
                    .opacity(0.85)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func days(_ stats: JournalStats) -> some View {
        card(StatsPalette.rose) {
            VStack(spacing: 2) {
                Text("Has escrito").font(.headline)
                Spacer(minLength: 8)
                Text(stats.daysThisYear, format: .number)
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                Text("días este año").font(.title3.weight(.semibold))
                Spacer(minLength: 8)
                Text("\(stats.daysThisMonth) este mes")
                    .font(.subheadline.weight(.medium))
                    .opacity(0.85)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func places(_ stats: JournalStats) -> some View {
        card(StatsPalette.dusk) {
            HStack(spacing: 28) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Sitios visitados").font(.headline)
                    Spacer(minLength: 8)
                    Text(stats.places.count, format: .number)
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                    Text("sitios distintos").font(.title3.weight(.semibold))
                }
                // Cada sitio abre sus entradas, de todos los diarios.
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(stats.places) { place in
                            NavigationLink(value: Route.place(place.name)) {
                                HStack(spacing: 8) {
                                    Image(systemName: "mappin.and.ellipse").opacity(0.7)
                                    Text(place.name).lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(place.entries, format: .number).monospacedDigit().opacity(0.75)
                                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).opacity(0.5)
                                }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(.white.opacity(0.1), in: .capsule)
                                .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxWidth: .infinity, maxHeight: 200)
            }
        }
    }
}

/// Tres meses seguidos con los días en que hay alguna entrada marcados; las flechas cambian de mes
/// y un día marcado muestra sus entradas.
private struct WrittenDaysCalendar: View {
    let days: Set<Date>
    private let calendar = Calendar.current
    /// El último de los tres meses; al abrir, el actual.
    @State private var lastMonth = Calendar.current.dateInterval(of: .month, for: .now)!.start
    /// El día cuyas entradas se ven en un globo.
    @State private var openDay: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Calendario").font(.headline)
                Spacer()
                arrow("Mes anterior", systemImage: "chevron.left", by: -1)
                arrow("Mes siguiente", systemImage: "chevron.right", by: 1)
            }
            HStack(alignment: .top, spacing: 28) {
                ForEach([-2, -1, 0], id: \.self) { offset in
                    month(calendar.date(byAdding: .month, value: offset, to: lastMonth)!)
                }
            }
        }
    }

    private func arrow(_ title: LocalizedStringKey, systemImage: String, by months: Int) -> some View {
        Button {
            lastMonth = calendar.date(byAdding: .month, value: months, to: lastMonth)!
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.callout.weight(.semibold))
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.15), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(title)
    }

    private func month(_ start: Date) -> some View {
        let length = calendar.range(of: .day, in: .month, for: start)!.count
        let blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let firstIndex = calendar.firstWeekday - 1
        let weekdays = Array(symbols[firstIndex...] + symbols[..<firstIndex])
        // Dos rejillas: en una sola, los números de la cabecera y los días se pisarían como identificadores.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        return VStack(alignment: .leading, spacing: 8) {
            Text(start.formatted(.dateTime.month(.wide).year()).capitalizedFirst)
                .font(.subheadline.weight(.semibold))
            LazyVGrid(columns: columns) {
                ForEach(weekdays.indices, id: \.self) { index in
                    Text(weekdays[index]).font(.caption2.weight(.semibold)).opacity(0.6)
                }
            }
            LazyVGrid(columns: columns, spacing: 6) {
                // Los días antes del 1 son huecos, para que el 1 caiga en su día de la semana.
                ForEach((1 - blanks)...length, id: \.self) { day in
                    if day < 1 {
                        Color.clear
                    } else {
                        dayCell(day, in: start)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dayCell(_ day: Int, in monthStart: Date) -> some View {
        let date = calendar.date(byAdding: .day, value: day - 1, to: monthStart)!
        let number = Text(day, format: .number).monospacedDigit().frame(width: 30, height: 30)
        return Group {
            if days.contains(date) {
                Button { openDay = date } label: {
                    number
                        .font(.callout.weight(.bold))
                        .foregroundStyle(StatsPalette.ink[1])
                        .background(StatsPalette.written, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .popover(isPresented: isOpen(date), arrowEdge: .bottom) {
                    DayEntries(day: date) { openDay = nil }
                }
            } else {
                number.font(.callout).opacity(0.85)
            }
        }
        .overlay {
            if calendar.isDateInToday(date) {
                Circle().stroke(.white, lineWidth: 1.5).padding(-3)
            }
        }
    }

    private func isOpen(_ day: Date) -> Binding<Bool> {
        Binding(get: { openDay == day }, set: { if !$0 { openDay = nil } })
    }
}

/// Las entradas de un día, de todos los diarios; al pulsar una se abre en el editor.
private struct DayEntries: View {
    @Environment(JournalStore.self) private var store
    @Environment(Session.self) private var session
    let day: Date
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.formatted(date: .complete, time: .omitted).capitalizedFirst)
                .font(.headline)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            ForEach(store.entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }) { entry in
                DayEntryRow(entry: entry) {
                    close()
                    session.path.append(.entry(entry.id))
                }
            }
        }
        .padding(10)
        .frame(width: 340)
    }
}

private struct DayEntryRow: View {
    let entry: Entry
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                EntryThumbnail(entry: entry)
                    .frame(width: 72, height: 72 / Cover.aspectRatio)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.displayTitle).font(.headline).lineLimit(1)
                    let excerpt = entry.excerpt
                    if !excerpt.isEmpty {
                        Text(excerpt).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(8)
            .background(.quaternary.opacity(isHovering ? 1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

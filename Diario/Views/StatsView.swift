import Charts
import SwiftUI

/// Colores de las tarjetas de estadísticas, los del icono: violeta y coral.
enum StatsPalette {
    static let rose = [Color(red: 0.87, green: 0.38, blue: 0.44), Color(red: 0.58, green: 0.22, blue: 0.43)]
    static let violet = [Color(red: 0.49, green: 0.53, blue: 0.96), Color(red: 0.34, green: 0.31, blue: 0.72)]
    static let coral = [Color(red: 0.95, green: 0.47, blue: 0.43), Color(red: 0.78, green: 0.23, blue: 0.31)]
    static let dusk = [Color(red: 0.31, green: 0.33, blue: 0.54), Color(red: 0.19, green: 0.19, blue: 0.35)]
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

/// Estadísticas de todos los diarios: entradas por mes, palabras, días escritos y sitios.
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

import Foundation

/// Un diario: un grupo de entradas con nombre propio.
/// Las entradas sin diario (o de uno que ya no existe) van al principal, «Diario».
struct Journal: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
}

/// Cifras de todas las entradas para las estadísticas.
struct JournalStats {
    struct PlaceCount: Identifiable {
        var id: String { name }
        let name: String
        var entries: Int
    }

    /// Entradas de este año por mes, de enero a diciembre.
    let entriesPerMonth: [Int]
    let entriesThisYear: Int
    /// Días distintos con alguna entrada.
    let daysThisYear: Int
    let daysThisMonth: Int
    /// Días con alguna entrada, de cualquier año, para el calendario.
    let writtenDays: Set<Date>
    let words: Int
    let wordsThisYear: Int
    /// Sitios distintos (sin importar mayúsculas), de más a menos entradas.
    let places: [PlaceCount]

    init(entries: [Entry], now: Date = .now, calendar: Calendar = .current) {
        let thisYear = entries.filter { calendar.isDate($0.date, equalTo: now, toGranularity: .year) }
        entriesThisYear = thisYear.count
        entriesPerMonth = (1...12).map { month in thisYear.count(where: { calendar.component(.month, from: $0.date) == month }) }
        let days = Set(thisYear.map { calendar.startOfDay(for: $0.date) })
        daysThisYear = days.count
        daysThisMonth = days.count(where: { calendar.isDate($0, equalTo: now, toGranularity: .month) })
        writtenDays = Set(entries.map { calendar.startOfDay(for: $0.date) })
        words = entries.reduce(0) { $0 + $1.wordCount }
        wordsThisYear = thisYear.reduce(0) { $0 + $1.wordCount }

        var counts: [String: PlaceCount] = [:]
        for entry in entries {
            let names = Dictionary(entry.places.map { ($0.name.lowercased(), $0.name) }) { first, _ in first }
            for (key, name) in names where !name.trimmingCharacters(in: .whitespaces).isEmpty {
                counts[key, default: PlaceCount(name: name, entries: 0)].entries += 1
            }
        }
        places = counts.values.sorted {
            $0.entries != $1.entries ? $0.entries > $1.entries : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

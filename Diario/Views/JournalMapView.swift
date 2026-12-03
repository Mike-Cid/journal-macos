import MapKit
import SwiftUI

/// Mapa con todos los lugares de las entradas. Al tocar un punto se ven sus entradas.
struct JournalMapView: View {
    @Environment(Session.self) private var session
    let entries: [Entry]
    @State private var selection: String?

    var body: some View {
        let pins = PlacePin.pins(for: entries)
        Map(selection: $selection) {
            ForEach(pins) { pin in
                if pin.entries.count > 1 {
                    Marker(pin.name, monogram: Text("\(pin.entries.count)"), coordinate: pin.coordinate)
                        .tint(Color.accentColor)
                        .tag(pin.id)
                } else {
                    Marker(pin.name, systemImage: "book.fill", coordinate: pin.coordinate)
                        .tint(Color.accentColor)
                        .tag(pin.id)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            MapCompass()
            MapZoomStepper()
            MapScaleView()
        }
        .overlay(alignment: .bottom) {
            if let pin = pins.first(where: { $0.id == selection }) {
                card(for: pin)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: selection)
        .overlay {
            if pins.isEmpty {
                ContentUnavailableView(
                    "Aún no hay lugares en el mapa",
                    systemImage: "map",
                    description: Text("Añade un lugar a una entrada y aparecerá aquí.")
                )
                .background(.regularMaterial)
            }
        }
    }

    private func card(for pin: PlacePin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(pin.name, systemImage: "mappin.and.ellipse")
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Button("Cerrar", systemImage: "xmark.circle.fill") { selection = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(pin.entries) { entry in
                        Button {
                            session.path = [.entry(entry.id)]
                        } label: {
                            row(for: entry)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 210)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 380)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(.bottom, 24)
    }

    private func row(for entry: Entry) -> some View {
        HStack(spacing: 12) {
            EntryThumbnail(entry: entry)
                .frame(width: 72, height: 72 / Cover.aspectRatio)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayTitle)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(entry.date.formatted(date: .long, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(.rect)
    }
}

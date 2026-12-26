import ReVisionCore
import SwiftUI

/// Where the screen floats and what's around it.
struct ViewingControls: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 18) {
            if model.playback.layout.shape == .screen {
                screenControls
            } else {
                Text("This video is all around you. Turn the Digital Crown to see more or less of your room.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Bring it in front of me", systemImage: "scope") { model.recentering += 1 }
        }
    }

    @ViewBuilder private var screenControls: some View {
        @Bindable var preferences = model.preferences

        VStack(spacing: 18) {
            HStack(spacing: 10) {
                ForEach(Seat.allCases, id: \.self) { seat in
                    Button {
                        withAnimation { preferences.viewing.apply(seat) }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: seat.symbol).font(.title3)
                            Text(seat.name).font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonBorderShape(.roundedRectangle)
                    .tint(preferences.viewing.matches(seat) ? .accentColor : nil)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                row("Size", $preferences.viewing.width, in: ViewingSettings.widths, value: length(preferences.viewing.width))
                row("Distance", $preferences.viewing.distance, in: ViewingSettings.distances, value: length(preferences.viewing.distance))
                row("Height", $preferences.viewing.elevation, in: ViewingSettings.elevations, value: "\(Int(preferences.viewing.elevation))°")
                row("Curve", $preferences.viewing.curve, in: 0...1, value: percent(preferences.viewing.curve))
                    .disabled(!model.playback.canCurve)
                row("Glow", $preferences.viewing.glow, in: 0...1, value: percent(preferences.viewing.glow))
                    .disabled(!model.playback.canGlow)
            }

            Picker("Surroundings", selection: $preferences.viewing.surroundings) {
                ForEach(ViewingSettings.Surroundings.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)

            Grid(alignment: .leading, horizontalSpacing: 16) {
                row("Dim room", $preferences.viewing.dimming, in: 0...1, value: percent(preferences.viewing.dimming))
                    .disabled(preferences.viewing.surroundings != .room)
            }
        }
    }

    private func row(_ name: String, _ value: Binding<Float>, in range: ClosedRange<Float>, value text: String) -> some View {
        GridRow {
            Text(name)
            Slider(value: value, in: range) { Text(name) }
            Text(text)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
        }
    }

    private func length(_ metres: Float) -> String {
        Measurement(value: Double(metres), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }

    private func percent(_ value: Float) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }
}

/// Changes what's behind the main window, for browsing or for watching without the theater.
struct SurroundingsMenu: View {
    @Environment(AppModel.self) private var model
    private var actions = SceneActions()
    /// How often something was picked that needs the space.
    @State private var choices = 0

    var body: some View {
        Menu("Surroundings", systemImage: "moon.stars") {
            Picker("Surroundings", selection: selection) {
                Text("Off").tag(ViewingSettings.Surroundings?.none)
                Text("Dimmed room").tag(ViewingSettings.Surroundings?.some(.room))
                ForEach([.void, .stars, .dusk] as [ViewingSettings.Surroundings], id: \.self) {
                    Text($0.name).tag(ViewingSettings.Surroundings?.some($0))
                }
            }
        }
        // Not right away: the space keeps the style that it's opened with, and until its next update SwiftUI has the old one.
        .onChange(of: choices) { Task { await model.stage.openBackdrop(with: actions) } }
    }

    private var selection: Binding<ViewingSettings.Surroundings?> {
        Binding {
            model.stage.space == .closed ? nil : model.preferences.viewing.surroundings
        } set: { choice in
            if let choice {
                model.preferences.viewing.surroundings = choice
                choices += 1
            } else {
                Task { await model.stage.closeBackdrop(with: actions) }
            }
        }
    }
}

extension ViewingSettings.Surroundings {
    var name: String {
        switch self {
        case .room: "Room"
        case .void: "Void"
        case .stars: "Stars"
        case .dusk: "Dusk"
        }
    }
}

extension Seat {
    var name: String {
        switch self {
        case .livingRoom: "Living room"
        case .cinema: "Cinema"
        case .frontRow: "Front row"
        case .lyingDown: "Lying down"
        case .planeSeat: "Plane seat"
        }
    }

    var symbol: String {
        switch self {
        case .livingRoom: "sofa.fill"
        case .cinema: "popcorn.fill"
        case .frontRow: "rectangle.expand.vertical"
        case .lyingDown: "bed.double.fill"
        case .planeSeat: "airplane"
        }
    }
}

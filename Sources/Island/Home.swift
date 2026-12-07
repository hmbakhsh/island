import AppKit
import SwiftUI

/// What hovering the notch shows: one tile each for the next event, the inbox
/// and Spotify. Clicking a tile grows the island into that panel, except
/// Spotify's, which has its controls and progress on the tile.
enum HomeLayout {
    static let tileHeight: CGFloat = 89
    static let controlHeight: CGFloat = 50
    static let gearHeight: CGFloat = 20
    static let spacing: CGFloat = 8
    /// Spotify's tile holds a whole player, so it takes more of its row than
    /// the tile beside it.
    static let spotifyWidth: CGFloat = 220
    /// The cover, title and artist on Spotify's tile; its controls take the rest.
    static let trackWidth: CGFloat = 70
    /// The settings gear sits beside the notch. A screen without a notch has
    /// no room up there, so the gear gets a row under the widgets instead.
    /// Set as the overview opens, from the screen it opens on.
    static var gearInFooter = false

    /// Tiles two to a row, then cards two to a row.
    static var height: CGFloat {
        let widgets = Widget.shown
        let tiles = rows(widgets.filter(\.isTile)).count, cards = rows(widgets.filter { !$0.isTile }).count
        let rows = CGFloat(tiles) * (tileHeight + spacing) + CGFloat(cards) * (controlHeight + spacing)
        // With every widget off, still tall enough to say so.
        return 6 + max(rows + (gearInFooter ? gearHeight + spacing : 0), gearHeight + spacing) - spacing + 14
    }

    static func rows(_ widgets: [Widget]) -> [[Widget]] {
        stride(from: 0, to: widgets.count, by: 2).map { Array(widgets[$0..<min($0 + 2, widgets.count)]) }
    }
}

/// What the overview can show. Each keeps its number key whichever others are on.
enum Widget: String, CaseIterable {
    case calendar, notifications, spotify, agents, appearance, focus, sound, bluetooth

    /// Its key while the overview has the keyboard.
    var key: Int { Self.allCases.firstIndex(of: self)! + 1 }

    /// A tall tile that shows something, rather than a short card that switches something.
    var isTile: Bool {
        switch self {
        case .calendar, .notifications, .spotify, .agents: return true
        case .appearance, .focus, .sound, .bluetooth: return false
        }
    }

    var title: String {
        switch self {
        case .calendar: return "Calendar"
        case .notifications: return "Notifications"
        case .spotify: return "Spotify"
        case .agents: return "Agents"
        case .appearance: return "Light and dark"
        case .focus: return "Focus"
        case .sound: return "Sound"
        case .bluetooth: return "Bluetooth"
        }
    }

    var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .notifications: return "bell.fill"
        case .spotify: return "music.note"
        case .agents: return "sparkles"
        case .appearance: return "moon.fill"
        case .focus: return "moon.circle"
        case .sound: return "speaker.wave.2.fill"
        case .bluetooth: return Glyph.bluetooth
        }
    }

    var shown: Bool { Config.shared.hiddenWidgets?.contains(rawValue) != true }

    static var shown: [Widget] { allCases.filter(\.shown) }
}

struct HomeView: View {
    @ObservedObject var agenda: Agenda
    @ObservedObject var player: Player
    @ObservedObject var watcher: T3Watcher
    @ObservedObject var history: History
    @ObservedObject var appearance: Appearance
    @ObservedObject var focus: Focus
    @ObservedObject var sound: Sound
    @ObservedObject var bluetooth: Bluetooth
    /// Show 1/2/3 keycaps on the tiles.
    let keyboard: Bool
    /// The widgets switched on in settings, in order.
    let widgets: [Widget]
    let open: (Island.Panel) -> Void
    let join: (URL) -> Void
    let settings: () -> Void

    var body: some View {
        VStack(spacing: HomeLayout.spacing) {
            ForEach(HomeLayout.rows(widgets.filter(\.isTile)), id: \.self) { row in
                HStack(spacing: HomeLayout.spacing) {
                    ForEach(row, id: \.self) { widget in
                        tile(widget).frame(width: widget == .spotify && row.count == 2 ? HomeLayout.spotifyWidth : nil)
                    }
                }
                .frame(height: HomeLayout.tileHeight)
            }
            ForEach(HomeLayout.rows(widgets.filter { !$0.isTile }), id: \.self) { row in
                HStack(spacing: HomeLayout.spacing) {
                    ForEach(row, id: \.self) { card($0) }
                }
                .frame(height: HomeLayout.controlHeight)
            }
            if widgets.isEmpty || HomeLayout.gearInFooter {
                HStack(spacing: 6) {
                    if widgets.isEmpty {
                        Text("Every widget is off").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                    }
                    Spacer(minLength: 0)
                    if HomeLayout.gearInFooter { SettingsGear(keyboard: keyboard, action: settings) }
                }
                .padding(.horizontal, 4)
                .frame(height: HomeLayout.gearHeight)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    private func key(_ widget: Widget) -> Int? { keyboard ? widget.key : nil }

    @ViewBuilder private func tile(_ widget: Widget) -> some View {
        switch widget {
        case .calendar:
            Tile(icon: widget.symbol, label: nextEvent?.isNow == true ? "Now" : "Next", key: key(widget)) { open(.calendar) } content: {
                calendar
            }
        case .notifications:
            Tile(icon: widget.symbol, label: "Notifications", key: key(widget)) { open(.inbox) } content: {
                notifications
            }
        case .spotify:
            // Everything the player does is on the tile, so there's nothing to open.
            Tile(
                icon: widget.symbol, label: "Spotify", key: key(widget),
                bare: hasTrack, action: nil
            ) {
                spotify
            }
        case .agents:
            Tile(icon: widget.symbol, label: "Agents", key: key(widget)) { open(.agents) } content: {
                agents
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func card(_ widget: Widget) -> some View {
        switch widget {
        case .appearance:
            ControlCard(
                symbol: appearance.dark ? "moon.fill" : "sun.max.fill",
                tint: appearance.dark ? Color(nsColor: .systemIndigo) : Color(nsColor: .systemOrange), on: true,
                title: appearance.dark ? "Dark mode" : "Light mode", detail: nil,
                key: key(widget), action: appearance.toggle)
        case .focus:
            ControlCard(
                symbol: focus.activeMode?.symbol ?? "moon.circle", tint: focus.activeMode?.tint ?? .white,
                on: focus.activeMode != nil,
                title: focus.activeMode?.name ?? "Focus",
                detail: !focus.readable ? "Needs disk access" : focus.activeMode == nil ? "Off" : "On",
                key: key(widget)) { open(.focus) }
        case .sound:
            ControlCard(
                symbol: sound.muted ? "speaker.slash.fill" : sound.current?.symbol ?? "speaker.wave.2.fill",
                tint: Color(nsColor: .systemPink), on: !sound.muted,
                title: sound.current?.name ?? "Sound",
                detail: sound.muted ? "Muted" : sound.adjustable ? "\(Int((sound.volume * 100).rounded()))%" : nil,
                key: key(widget)) { open(.sound) }
        case .bluetooth:
            ControlCard(
                symbol: Glyph.bluetooth, tint: Color(nsColor: .systemBlue), on: bluetooth.powered,
                title: "Bluetooth", detail: bluetoothDetail,
                key: key(widget)) { open(.bluetooth) }
        default:
            EmptyView()
        }
    }

    private var nextEvent: AgendaEvent? { agenda.events.first }

    /// Off, On, the one connected device, or how many there are.
    private var bluetoothDetail: String {
        guard bluetooth.powered else { return "Off" }
        let connected = bluetooth.connected
        return connected.isEmpty ? "On" : connected.count == 1 ? connected[0].name : "\(connected.count) connected"
    }

    @ViewBuilder private var calendar: some View {
        if agenda.access != .granted {
            primary("Set up calendar")
        } else if let event = nextEvent {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    primary(event.title)
                    HStack(spacing: 5) {
                        if let tag = event.tag { TagChip(text: tag, color: event.color) }
                        secondary(when(event), color: event.isNow ? .green : nil)
                    }
                }
                if let url = event.joinURL {
                    Spacer(minLength: 2)
                    CircleButton(symbol: "video.fill", tint: .green) { join(url) }
                }
            }
        } else {
            primary("No more events")
        }
    }

    @ViewBuilder private var agents: some View {
        let needs = watcher.waiting.filter { $0.needsInput || $0.reason == "failed" }.count
        if watcher.running.isEmpty && watcher.waiting.isEmpty {
            primary("No agents running")
        } else {
            VStack(alignment: .leading, spacing: 3) {
                if !watcher.running.isEmpty {
                    HStack(spacing: 6) {
                        Spinner(size: 12)
                        primary("\(watcher.running.count) working", lines: 1)
                    }
                }
                if needs > 0 {
                    secondary("\(needs) need\(needs == 1 ? "s" : "") you", color: .orange)
                } else if !watcher.waiting.isEmpty {
                    secondary("\(watcher.waiting.count) done", color: .green)
                }
            }
        }
    }

    /// Unread count, and the latest notification (channel and message for Slack).
    @ViewBuilder private var notifications: some View {
        if let latest = history.entries.first(where: { !$0.message.fromAgent }) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    primary(latest.message.title, lines: 1)
                    secondary(latest.message.body ?? latest.message.source ?? "")
                }
                if history.unread > 0 {
                    Spacer(minLength: 2)
                    Text("\(history.unread)")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(.black)
                        .frame(minWidth: 20, minHeight: 20)
                        .padding(.horizontal, 2)
                        .background(Capsule().fill(Color.white))
                }
            }
        } else {
            primary("All clear")
        }
    }

    private var hasTrack: Bool { player.running && !player.title.isEmpty }

    /// The whole player, on a tile with no header: cover and track on the
    /// left; the three controls over a seekable bar and its times on the right.
    @ViewBuilder private var spotify: some View {
        if hasTrack {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        Group {
                            if let art = player.artwork {
                                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                            } else {
                                Color.white.opacity(0.1)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        Spacer(minLength: 0)
                        if let key = key(.spotify) { Keycap(text: "\(key)") }
                    }
                    Spacer(minLength: 3)
                    // One line each: a long title cuts off rather than wrapping.
                    primary(player.title, lines: 1)
                    secondary(player.artist)
                }
                .frame(width: HomeLayout.trackWidth, alignment: .leading)
                // The controls get whatever the track leaves.
                VStack(spacing: 4) {
                    HStack(spacing: 0) {
                        transport("shuffle", size: 10.5, tint: mode(player.shuffling), action: player.toggleShuffle)
                        transport("backward.fill", size: 13) { player.send("previous track") }
                        transport(player.playing ? "pause.fill" : "play.fill", size: 19) { player.send("playpause") }
                        transport("forward.fill", size: 13) { player.send("next track") }
                        transport("repeat", size: 10.5, tint: mode(player.repeating), action: player.toggleRepeat)
                    }
                    Progress(player: player, compact: true)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            primary("Not playing")
        }
    }

    /// Shuffle and repeat: the cover's colour while on, dim while off.
    private func mode(_ on: Bool) -> Color { on ? player.tint : .white.opacity(0.4) }

    private func transport(
        _ symbol: String, size: CGFloat, tint: Color = .white, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func primary(_ text: String, lines: Int = 2) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func secondary(_ text: String, color: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color ?? .white.opacity(0.5))
            .lineLimit(1)
    }

    private func when(_ e: AgendaEvent) -> String {
        let now = Date()
        if e.start <= now { return "\(span(e.end.timeIntervalSince(now))) left" }
        if !Calendar.current.isDate(e.start, inSameDayAs: now) {
            return "Tomorrow " + e.start.formatted(date: .omitted, time: .shortened)
        }
        return "in \(span(e.start.timeIntervalSince(now)))"
    }

    private func span(_ seconds: TimeInterval) -> String {
        let m = Int((seconds + 59) / 60)
        if m < 60 { return "\(m)m" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }
}

private struct Tile<Content: View>: View {
    let icon: String
    let label: String
    let key: Int?
    /// No header: the content has the whole tile.
    var bare = false
    /// Opens the tile's panel. Nil for a tile that does everything itself:
    /// it doesn't light up under the pointer or take clicks.
    let action: (() -> Void)?
    @ViewBuilder let content: Content
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !bare {
                HStack(spacing: 5) {
                    Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                    Text(label.uppercased()).font(.system(size: 9.5, weight: .semibold)).kerning(0.5)
                    Spacer(minLength: 0)
                    if let key {
                        Text("\(key)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 17, height: 17)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.12)))
                    }
                }
                .foregroundStyle(.white.opacity(0.4))
                Spacer(minLength: 6)
            }
            content
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(hovered && action != nil ? 0.12 : 0.07)))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovered = $0 }
        .onTapGesture { action?() }
        .animation(.easeOut(duration: 0.15), value: hovered)
    }
}

/// A short card in the row under the tiles: one tap does it.
private struct ControlCard: View {
    let symbol: String
    let tint: Color
    let on: Bool
    let title: String
    let detail: String?
    let key: Int?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 9) {
            Glyph(symbol: symbol, size: 12)
                .foregroundStyle(on ? .white : .white.opacity(0.6))
                .frame(width: 28, height: 28)
                .background(Circle().fill(on ? tint : Color.white.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let key {
                Text("\(key)")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 17, height: 17)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.12)))
            }
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(hovered ? 0.12 : 0.07)))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovered = $0 }
        .onTapGesture(perform: action)
        .animation(.easeOut(duration: 0.15), value: hovered)
    }
}

/// In a panel opened from the overview: back to the overview. Left of the
/// notch, or under the panel on a screen without one.
struct BackButton: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white.opacity(hovered ? 0.9 : 0.45))
                .frame(width: 24, height: HomeLayout.gearHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovered = $0 }
        .help("Back to the overview")
    }
}

/// The overview's gear: opens settings, where widgets are switched on and
/// off. With the keyboard, its "," keycap sits beside it.
struct SettingsGear: View {
    let keyboard: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 4) {
            if keyboard { Keycap(text: ",") }
            Button(action: action) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(hovered ? 0.9 : 0.45))
                    .frame(width: 24, height: HomeLayout.gearHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .onHover { hovered = $0 }
            .help("Island settings")
        }
    }
}

private struct Keycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
            .frame(width: 17, height: 17)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.12)))
    }
}

private struct CircleButton: View {
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 24, height: 24)
                .background(Circle().fill(tint))
        }
        .buttonStyle(PressStyle())
    }
}

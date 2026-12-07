import AppKit
import SwiftUI

enum Content {
    case player
    case message(Message)
    case stack(MessageStack)
    case inbox(height: CGFloat)
    case calendar(height: CGFloat)
    case agents(height: CGFloat)
    case home
    case composer(height: CGFloat)
    case focus(height: CGFloat)
    case sound(height: CGFloat)
    case bluetooth(height: CGFloat)

    /// Identity for cross-fading between kinds of content.
    var key: String {
        switch self {
        case .player: return "player"
        case .message(let m): return "message:" + m.title + (m.body ?? "")
        // Constant, so a stack changes in place instead of cross-fading.
        case .stack(let s): return "stack:" + s.app
        case .inbox: return "inbox"
        case .calendar: return "calendar"
        case .agents: return "agents"
        case .home: return "home"
        case .composer: return "composer"
        case .focus: return "focus"
        case .sound: return "sound"
        case .bluetooth: return "bluetooth"
        }
    }

    var height: CGFloat {
        switch self {
        case .player: return 168
        case .message(let m):
            if m.quiet == true { return QuietLayout.height }
            if m.countdown != nil { return 70 }
            if m.copies == true { return 60 }
            if m.plain == true { return m.body == nil ? 42 : 56 }
            return m.body == nil ? 50 : 70
        case .stack(let s): return StackLayout.height(s)
        case .inbox(let height), .calendar(let height), .agents(let height), .focus(let height),
             .sound(let height), .bluetooth(let height):
            return height
        case .home: return HomeLayout.height
        case .composer(let height): return height
        }
    }

    var width: CGFloat {
        if case .message(let m) = self, m.quiet == true { return QuietLayout.width }
        if case .composer = self { return ComposerLayout.width }
        return islandWidth
    }

    /// Cards to show peeking under the banner.
    var peeks: Int {
        guard case .stack(let s) = self, !s.expanded else { return 0 }
        return min(s.count - 1, 2)
    }
}

final class IslandState: ObservableObject {
    /// Drives the container. Content follows separately, after the container
    /// has mostly grown, so nothing pops in over a half-drawn shape.
    @Published var open = false
    @Published var showContent = false
    @Published var content = Content.player
    /// Opened from the keyboard: number keys act on the overview's tiles.
    @Published var keyboard = false
    /// The row highlighted with the arrow keys (a thread or an event id).
    @Published var selected: String?
    /// The panel was opened from the overview: a back button returns to it.
    @Published var back = false
    /// A screen without a notch has no room beside it, so the back button
    /// gets a row under the panel instead, like the overview's gear.
    var footer: CGFloat { back && HomeLayout.gearInFooter ? HomeLayout.gearHeight + HomeLayout.spacing : 0 }
    /// Caps Lock was pressed on a banner: it stays up and ⏎ opens it.
    @Published var armed = false
    /// Agents working or waiting: shown as wings beside the notch while closed.
    @Published var live: LiveCounts?
    /// Headphones that just connected: take over the wings for a few seconds.
    @Published var device: ConnectedDevice?
    /// Spotify is playing: its cover sits in the left wing, the artist and a wave in the right.
    @Published var music = false
    /// How much wider the right wing is, for the artist's name. 0 without music.
    @Published var artistRoom: CGFloat = 0

    var liveHeight: CGFloat { max(notch.height, LiveLayout.minHeight) }
    /// Headphones connecting take the wings over, both narrow.
    private var extra: CGFloat { device == nil ? artistRoom : 0 }
    var liveWidth: CGFloat { notch.width + LiveLayout.wing * 2 + extra }
    /// The wings are centred on the notch; a wider right wing moves the middle of the shape.
    var liveShift: CGFloat { extra / 2 }
    /// The notch (or, on screens without one, a sliver at the top centre).
    @Published var notch = CGSize(width: 200, height: 0)
}

let islandWidth: CGFloat = 380

/// The small banner shown while something is full screen.
enum QuietLayout {
    static let width: CGFloat = 300
    static let height: CGFloat = 28
}
let shadowRoom: CGFloat = 24

struct IslandView: View {
    @ObservedObject var state: IslandState
    let player: Player
    let history: History
    let watcher: T3Watcher
    let agenda: Agenda
    let composer: ComposerModel
    let appearance: Appearance
    let focus: Focus
    let sound: Sound
    let bluetooth: Bluetooth
    let onMessageTap: () -> Void
    let onMessageHover: (Bool) -> Void
    let onOpenThread: (String) -> Void
    let onOpenEntry: (Entry) -> Void
    let onOpenURL: (URL) -> Void
    let onOpenPanel: (Island.Panel) -> Void
    let onOpenAgent: (String) -> Void
    let onOpenStackGroup: (String) -> Void
    let onClearStack: () -> Void
    let onClearInbox: () -> Void
    let onPickFocus: (String?) -> Void
    let onPickSound: (String) -> Void
    let onPickBluetooth: (String) -> Void
    let onOpenSettings: () -> Void
    let onBack: () -> Void

    var body: some View {
        let quiet = state.content.width < islandWidth
        let composing = if case .composer = state.content { true } else { false }
        let radius: CGFloat = state.open ? quiet ? 16 : composing ? ComposerLayout.radius + ComposerLayout.inset : 30 : 10
        let shape = UnevenRoundedRectangle(
            bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
        let compact = !state.open && (state.live != nil || state.device != nil || state.music)
        let width = state.open ? state.content.width : compact ? state.liveWidth : state.notch.width
        let height = state.open ? state.notch.height + state.content.height + state.footer
            : compact ? state.liveHeight : state.notch.height
        let shift = compact ? state.liveShift : 0
        ZStack(alignment: .top) {
            StackPeeks(count: state.open ? state.content.peeks : 0, width: width, height: height, radius: radius)
            shape
                .fill(Color.black)
                .overlay(FrontEdge(radius: radius, shown: state.open && state.content.peeks > 0))
                .frame(width: width, height: height)
                .offset(x: shift)
                .shadow(color: .black.opacity(state.open ? quiet ? 0.2 : 0.45 : 0), radius: 14, y: 6)
            // Content is clipped to the shape, so the island reveals it as it
            // grows and old/new content cross-fade inside it when it changes.
            ZStack(alignment: .top) {
                content
                    // The command bar resizes as you type; pin it to the top while it does.
                    .frame(width: state.content.width, height: state.content.height, alignment: composing ? .top : .center)
                    .padding(.top, state.notch.height)
                    .id(state.content.key)
                    // Old content leaves quickly so the two barely overlap.
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
                            .animation(.easeOut(duration: 0.2 * slowmo).delay(0.05 * slowmo)),
                        removal: .opacity.animation(.easeOut(duration: 0.08 * slowmo))))
            }
            .frame(width: width, height: height, alignment: .top)
            .clipShape(shape)
            .offset(x: shift)
            .opacity(state.showContent ? 1 : 0)

            // The overview's gear, in the strip to the right of the notch.
            if state.open, case .home = state.content, !HomeLayout.gearInFooter {
                SettingsGear(keyboard: state.keyboard, action: onOpenSettings)
                    .padding(.trailing, 14)
                    .frame(width: width, height: state.notch.height, alignment: .trailing)
                    .opacity(state.showContent ? 1 : 0)
            }

            // In a panel opened from the overview, the way back: left of the
            // notch, or in a row under the panel on a screen without one.
            if state.open, state.back {
                let footer = HomeLayout.gearInFooter
                BackButton(action: onBack)
                    .padding(.leading, footer ? 16 : 14)
                    .padding(.bottom, footer ? HomeLayout.spacing : 0)
                    .frame(
                        width: width, height: footer ? height : state.notch.height,
                        alignment: footer ? .bottomLeading : .leading)
                    .opacity(state.showContent ? 1 : 0)
                    .transition(.opacity)
            }

            if compact, let device = state.device {
                DeviceWings(device: device, notchWidth: state.notch.width)
                    .frame(width: width, height: height)
                    .transition(.opacity)
            } else if compact, state.music {
                MusicWings(
                    player: player, live: state.live, notchWidth: state.notch.width,
                    openPlayer: { onOpenPanel(.player) }, openAgents: { onOpenPanel(.agents) })
                    .frame(width: width, height: height)
                    .offset(x: shift)
                    .transition(.opacity)
            } else if compact, let live = state.live {
                LiveWings(counts: live, notchWidth: state.notch.width)
                    .frame(width: width, height: height)
                    .contentShape(Rectangle())
                    .onTapGesture { onOpenPanel(.agents) }
                    .transition(.opacity)
            }
        }
        // Pinned to the top so resizing the window never moves anything.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        switch state.content {
        case .player:
            PlayerView(player: player)
        case .message(let message):
            MessageView(message: message, armed: state.armed)
                .contentShape(Rectangle())
                .onTapGesture(perform: onMessageTap)
                .onHover(perform: onMessageHover)
        case .stack(let stack):
            StackView(
                stack: stack, selected: state.selected, keyboard: state.armed,
                onOpen: onOpenStackGroup, onClear: onClearStack)
                .contentShape(Rectangle())
                .onTapGesture(perform: onMessageTap)
                .onHover(perform: onMessageHover)
        case .inbox:
            InboxView(history: history, selected: state.selected, onOpenEntry: onOpenEntry, onClear: onClearInbox)
        case .calendar:
            AgendaView(agenda: agenda, selected: state.selected, onOpen: onOpenURL)
        case .agents:
            AgentsView(watcher: watcher, selected: state.selected, onOpen: onOpenAgent)
        case .home:
            HomeView(
                agenda: agenda, player: player, watcher: watcher, history: history,
                appearance: appearance, focus: focus, sound: sound, bluetooth: bluetooth,
                keyboard: state.keyboard, widgets: Widget.shown, open: onOpenPanel, join: onOpenURL,
                settings: onOpenSettings)
        case .composer:
            ComposerView(model: composer)
        case .focus:
            FocusView(focus: focus, selected: state.selected, onPick: onPickFocus)
        case .sound:
            SoundView(sound: sound, bluetooth: bluetooth, selected: state.selected, onPick: onPickSound)
        case .bluetooth:
            BluetoothView(bluetooth: bluetooth, selected: state.selected, onPick: onPickBluetooth)
        }
    }
}

struct MessageView: View {
    let message: Message
    var armed = false

    var body: some View {
        if message.quiet == true {
            quietBody
        } else if message.copies == true, let code = message.pill {
            codeBody(code)
        } else if let repo = message.repo {
            agentBody(repo: repo)
        } else {
            standardBody
        }
    }

    /// Pinned with Caps Lock: a faint ↩ on the right says ⏎ will open it.
    @ViewBuilder private var returnHint: some View {
        if armed {
            Image(systemName: "return")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
                .transition(.opacity)
        }
    }

    /// An agent, on one line: status symbol, thread name, then its repo.
    private func agentBody(repo: String) -> some View {
        HStack(spacing: 8) {
            if let url = T3.appURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().interpolation(.high).frame(width: 20, height: 20)
            }
            Image(systemName: message.icon ?? "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(message.tint)
            Text(message.title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 10)
            if repo.isEmpty {
                Text("No repo")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.3))
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 10, weight: .semibold))
                    Text(repo).font(.system(size: 12)).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize()
            }
            returnHint
        }
        .padding(.horizontal, 22)
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

    /// While something is full screen: a small icon, the title, and the body
    /// dimmed after it, on one line.
    private var quietBody: some View {
        HStack(spacing: 7) {
            if message.picture != nil {
                MessageIcon(message: message, size: 16)
            } else if message.plain != true || message.icon != nil {
                Image(systemName: message.icon ?? "bell.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(message.tint)
            }
            Text(message.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .layoutPriority(1)
            if let body = message.body?.split(separator: "\n").first {
                Text(body)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    /// A verification code, AutoFill-style: the code centred, "From Fountain" under it.
    private func codeBody(_ code: String) -> some View {
        VStack(spacing: 2) {
            Text(code)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .tracking(4)
                .foregroundStyle(.white)
                .lineLimit(1)
            Text("From \(message.title)")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

    private var standardBody: some View {
        HStack(spacing: 12) {
            if message.plain != true { MessageIcon(message: message) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(message.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let source = message.source, message.mirroredFrom == nil, !armed {
                        // Mirrored banners skip it: the app's icon already says
                        // where it's from, and the channel is the title.
                        Text(source)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                            .lineLimit(1)
                    }
                }
                if let start = message.countdown {
                    Countdown(start: Date(timeIntervalSince1970: start), tint: message.tint)
                    if let body = message.body {
                        Text(body)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                } else if let body = message.body {
                    // A newline splits a one-line status from a one-line detail.
                    let lines = body.split(separator: "\n", maxSplits: 1).map(String.init)
                    if lines.count == 2 {
                        Text(lines[0])
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                        Text(lines[1])
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    } else if message.plain == true {
                        Text(body)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(message.color == nil ? .white.opacity(0.6) : message.tint)
                            .lineLimit(1)
                    } else {
                        Text(body)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
            returnHint
        }
        .padding(.horizontal, 22)
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

}

/// "Starts in 1:45", ticking; "Started 0:20 ago" once it has.
struct Countdown: View {
    let start: Date
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = Int(start.timeIntervalSince(context.date).rounded())
            Text(left > 0 ? "Starts in \(clock(left))" : left > -60 ? "Starting now" : "Started \(clock(-left)) ago")
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }

    private func clock(_ s: Int) -> String {
        s >= 3600 ? "\(s / 3600)h \(s % 3600 / 60)m" : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct MessageIcon: View {
    let message: Message
    var size: CGFloat = 34

    var body: some View {
        if let picture = message.picture, message.avatar {
            Image(nsImage: picture)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size * 1.5, height: size * 1.5)
                .frame(width: size, height: size)
        } else if let picture = message.picture {
            Image(nsImage: picture)
                .resizable()
                .aspectRatio(contentMode: message.image == nil ? .fit : .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        } else {
            Image(systemName: message.icon ?? "bell.fill")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(message.tint)
                .frame(width: size, height: size)
                .background(Circle().fill(message.tint.opacity(0.18)))
        }
    }
}

struct PlayerView: View {
    @ObservedObject var player: Player

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                artwork
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(player.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Equalizer(playing: player.playing, tint: player.tint)
            }
            Progress(player: player)
            HStack(spacing: 44) {
                control("backward.fill", size: 18) { player.send("previous track") }
                control(player.playing ? "pause.fill" : "play.fill", size: 26) { player.send("playpause") }
                control("forward.fill", size: 18) { player.send("next track") }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 18)
    }

    private var artwork: some View {
        Group {
            if let image = player.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.1)
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Spotify.app")) }
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.85 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct Progress: View {
    @ObservedObject var player: Player
    /// On the overview's tile: a thinner bar with the times under it.
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = player.position(at: context.date)
            let fraction = player.duration > 0 ? position / player.duration : 0
            Group {
                if compact {
                    VStack(spacing: 0) {
                        SeekBar(player: player, fraction: fraction, thickness: 3, height: 10)
                        HStack {
                            Text(format(position))
                            Spacer(minLength: 0)
                            Text("-" + format(player.duration - position))
                        }
                    }
                } else {
                    HStack(spacing: 10) {
                        Text(format(position))
                        SeekBar(player: player, fraction: fraction)
                        Text("-" + format(player.duration - position))
                    }
                }
            }
            .font(.system(size: compact ? 9.5 : 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func format(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The track's progress; a click anywhere along it seeks there.
struct SeekBar: View {
    let player: Player
    let fraction: Double
    var thickness: CGFloat = 5
    var height: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(Color.white).frame(width: geo.size.width * fraction)
            }
            .frame(height: thickness)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { location in
                player.seek(to: location.x / geo.size.width * player.duration)
            }
        }
        .frame(height: height)
    }
}

struct Equalizer: View {
    var playing: Bool
    var tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule()
                        .fill(tint)
                        .frame(width: 3, height: playing ? 5 + 14 * abs(sin(t * (2.1 + Double(i) * 0.8) + Double(i))) : 4)
                }
            }
            .frame(height: 20)
            .animation(.easeInOut(duration: 0.12), value: t)
        }
    }
}


/// The wings while Spotify plays: the cover left, the artist and agents
/// right. Agents matter more than the wave, so the right end shows the most
/// urgent of: threads needing you, threads working, threads finished unread;
/// the music's wave only when no agent is active.
struct MusicWings: View {
    @ObservedObject var player: Player
    let live: LiveCounts?
    let notchWidth: CGFloat
    let openPlayer: () -> Void
    let openAgents: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let image = player.artwork {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.15)
                }
            }
            .frame(width: 22, height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .frame(width: LiveLayout.wing)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(perform: openPlayer)
            Color.clear.frame(width: notchWidth)
            // Whatever the artist's name was given, then the usual wing.
            HStack(spacing: 0) {
                Marquee(text: player.artist, weight: .medium, color: .white.opacity(0.55), alignment: .trailing)
                    .padding(.leading, LiveLayout.artistGap)
                agents.frame(width: LiveLayout.wing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { live == nil ? openPlayer() : openAgents() }
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white)
    }

    @ViewBuilder private var agents: some View {
        if let live, live.needs > 0 {
            Text("\(live.needs)")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(.black)
                .frame(minWidth: 18, minHeight: 18)
                .padding(.horizontal, 2)
                .background(Capsule().fill(Color.orange))
        } else if let live, live.running > 0 {
            HStack(spacing: 4) {
                Spinner()
                Text("\(live.running)")
            }
        } else if let live, live.done > 0 {
            HStack(spacing: 3) {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                Text("\(live.done)")
            }
            .foregroundStyle(Color.green)
        } else {
            Equalizer(playing: player.playing, tint: player.tint)
                .scaleEffect(0.8)
        }
    }
}

/// One line of text in whatever width it's given. Too long to fit, it rests,
/// scrolls round to its start and rests again, fading at the edges.
struct Marquee: View {
    let text: String
    let weight: NSFont.Weight
    let color: Color
    /// Where text that fits sits.
    let alignment: Alignment
    private static let size: CGFloat = 11
    private static let gap: CGFloat = 28

    static func width(of text: String, weight: NSFont.Weight) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    var body: some View {
        let textWidth = Self.width(of: text, weight: weight)
        GeometryReader { geo in
            if textWidth <= geo.size.width {
                label.frame(width: geo.size.width, height: geo.size.height, alignment: alignment)
            } else {
                Scroller(distance: textWidth + Self.gap) {
                    HStack(spacing: Self.gap) {
                        label
                        label
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .mask(LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.9), .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing))
                // A new song starts from its beginning.
                .id(text)
            }
        }
    }

    private var label: some View {
        Text(text)
            .font(.system(size: Self.size, weight: Font.Weight(weight)))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    /// Slides its content left by `distance`, over and over, pausing between.
    private struct Scroller<Content: View>: View {
        let distance: CGFloat
        @ViewBuilder let content: Content
        @State private var offset: CGFloat = 0

        var body: some View {
            content
                .offset(x: offset)
                .onAppear {
                    withAnimation(.linear(duration: distance / 24).delay(2).repeatForever(autoreverses: false)) {
                        offset = -distance
                    }
                }
        }
    }
}

private extension Font.Weight {
    init(_ weight: NSFont.Weight) {
        self = weight == .semibold ? .semibold : weight == .medium ? .medium : .regular
    }
}

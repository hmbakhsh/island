import AppKit
import IslandCore
import SwiftUI

/// `Island --shots DIR`: draws the island's own views with made-up data, for
/// the README. Nothing reads your calendar, threads, messages or Spotify, and
/// the running Island isn't touched. `just screenshots` puts the results on
/// their backgrounds.
@MainActor
enum Shots {
    /// ImageRenderer can't draw AppKit views, so the spinner and the command
    /// bar's text field draw a SwiftUI stand-in while this is on.
    nonisolated(unsafe) static var on = false

    private static let scale: CGFloat = 5
    private static let notch = CGSize(width: 190, height: 32)

    static func run(into directory: String) {
        on = true
        Config.shared = Config()
        let out = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let d = Demo()
        func shot(_ name: String, _ content: Content) {
            // A fresh state each time: a reused one draws mid-fade from the last panel.
            let state = IslandState()
            state.notch = notch
            d.state = state
            d.state.open = true
            d.state.showContent = true
            d.state.content = content
            save(d, width: content.width + 2 * shadowRoom, height: notch.height + content.height + shadowRoom, to: out, name)
        }

        shot("home", .home)
        shot("agents", .agents(height: AgentsView.height(d.watcher)))
        shot("calendar", .calendar(height: AgendaLayout.height(events: d.agenda.events, access: .granted)))
        shot("notifications", .inbox(height: InboxView.height(d.history)))
        shot("sound", .sound(height: SoundLayout.height(d.sound)))
        shot("focus", .focus(height: FocusLayout.height(d.focus)))
        shot("spotify", .player)
        shot("composer", .composer(height: ComposerLayout.height(d.composer.composer)))

        var passed = Message(title: "Tests passed")
        passed.body = "412 passed in 2m 14s"
        passed.source = "Claude"
        passed.icon = "checkmark.circle.fill"
        passed.color = "green"
        shot("message", .message(passed))

        var meeting = Message(title: "Design review")
        meeting.countdown = Date().timeIntervalSince1970 + 105.4
        meeting.body = "Google Meet"
        meeting.source = "Join"
        meeting.icon = "video.fill"
        meeting.color = "green"
        shot("meeting", .message(meeting))

        d.state = IslandState()
        d.state.notch = notch
        d.state.live = LiveCounts(running: 2, needs: 0, done: 0)
        d.state.music = true
        d.state.artistRoom = LiveLayout.artistRoom(d.player.artist)
        save(d, width: 420, height: 60, to: out, "playing")
        d.state = IslandState()
        d.state.notch = notch
        d.state.live = LiveCounts(running: 3, needs: 1, done: 0)
        save(d, width: 420, height: 60, to: out, "working")
    }

    private static func save(_ d: Demo, width: CGFloat, height: CGFloat, to out: URL, _ name: String) {
        let view = IslandView(
            state: d.state, player: d.player, history: d.history, watcher: d.watcher, agenda: d.agenda,
            composer: d.composer, appearance: d.appearance, focus: d.focus, sound: d.sound, bluetooth: d.bluetooth,
            onMessageTap: {}, onMessageHover: { _ in }, onOpenThread: { _ in }, onOpenEntry: { _ in },
            onOpenURL: { _ in }, onOpenPanel: { _ in }, onOpenAgent: { _ in }, onOpenStackGroup: { _ in },
            onClearStack: {}, onClearInbox: {}, onPickFocus: { _ in }, onPickSound: { _ in },
            onPickBluetooth: { _ in }, onOpenSettings: {}, onBack: {})
            .frame(width: width, height: height)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        // Into a plain sRGB bitmap: newer app icons are HDR, and in the
        // renderer's own image one of them dims everything around it.
        let pixels = CGSize(width: width * scale, height: height * scale)
        let context = CGContext(
            data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: scale, y: scale)
        renderer.render(rasterizationScale: scale) { _, draw in draw(context) }
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              (try? png.write(to: out.appendingPathComponent("\(name).png"))) != nil
        else {
            FileHandle.standardError.write(Data("couldn't draw \(name)\n".utf8))
            exit(1)
        }
        print("\(name) \(image.width)x\(image.height)")
    }
}

/// The models the views read, filled with invented data.
@MainActor
private final class Demo {
    var state = IslandState()
    /// One clock for everything, so durations come out whole.
    private let now = Date()
    let player = Player()
    let history = History()
    let watcher = T3Watcher()
    let agenda = Agenda()
    let composer = ComposerModel()
    let appearance = Appearance()
    let focus = Focus()
    let sound = Sound()
    let bluetooth = Bluetooth()

    init() {
        agenda.access = .granted
        agenda.events = [
            event("Design review", at: 0, for: 30, .blue, "Work", "Google Meet", join: true),
            event("Lunch with Sam", at: 90, for: 60, .green, "Home", "Dishoom, Shoreditch"),
            event("Release planning", at: 210, for: 45, .blue, "Work", "Zoom", join: true),
            event("Five-a-side", at: 480, for: 60, .green, "Home", "Mabley Green"),
        ]

        watcher.waiting = [
            thread("Migrate auth to passkeys", "web-app", "question", ended: 1, ran: 6),
        ]
        watcher.running = [
            thread("Fix flaky checkout test", "api", "running", ended: 4, ran: 0),
            thread("Speed up image uploads", "web-app", "running", ended: 11, ran: 0, "claude-sonnet-5-6"),
        ]
        watcher.completed = [
            thread("Bump dependencies", "api", "finished", ended: 9, ran: 3),
            thread("Write the 2.0 changelog", "docs", "finished", ended: 40, ran: 2, read: true),
        ]

        history.entries = [
            slack("#design", "Maya: New onboarding flow is ready for a look", ago: 3),
            slack("#design", "Maya: Uploading the frames now", ago: 6),
            slack("Tom", "Can you check the staging deploy?", ago: 14),
            note("Deploy finished", "web-app is live", "shippingbox.fill", "blue", ago: 21),
            note("Backup done", "38 GB in 12m", "externaldrive.fill", "teal", ago: 64),
        ]
        history.unread = 3

        player.running = true
        player.playing = true
        player.title = "Night Swim"
        player.artist = "Low Tide"
        player.duration = 214
        player.position = 83
        player.shuffling = true
        let cover = Self.cover()
        player.artwork = cover
        player.tint = accentColor(of: cover)

        appearance.dark = true
        focus.modes = [
            FocusMode(id: "dnd", name: "Do Not Disturb", symbol: "moon.fill", tint: .indigo),
            FocusMode(id: "work", name: "Work", symbol: "briefcase.fill", tint: .teal),
            FocusMode(id: "read", name: "Reading", symbol: "book.closed.fill", tint: .orange),
            FocusMode(id: "sleep", name: "Sleep", symbol: "bed.double.fill", tint: .cyan),
        ]
        focus.active = "work"
        focus.readable = true

        sound.outputs = [
            AudioDevice(id: 1, name: "AirPods Pro", symbol: "airpodspro", address: "airpods"),
            AudioDevice(id: 2, name: "MacBook Pro Speakers", symbol: "laptopcomputer", address: nil),
            AudioDevice(id: 3, name: "Studio Display", symbol: "display", address: nil),
        ]
        sound.inputs = [
            AudioDevice(id: 4, name: "MacBook Pro Microphone", symbol: "laptopcomputer", address: nil),
        ]
        sound.output = 1
        sound.input = 4
        sound.volume = 0.6
        sound.muted = false
        sound.adjustable = true

        bluetooth.powered = true
        bluetooth.devices = [
            BluetoothDevice(
                id: "airpods", name: "AirPods Pro", symbol: "airpodspro", connected: true,
                battery: Battery(left: 86, right: 82)),
        ]

        composer.composer = Composer(
            bots: [], projects: [.init(root: "/code/web-app", name: "web-app")], lastTarget: .t3("/code/web-app"))
        composer.composer.open()
        composer.composer.setText("Add a dark mode toggle to settings")
    }

    private func event(
        _ title: String, at minutes: Double, for length: Double, _ color: Color, _ tag: String, _ detail: String,
        join: Bool = false
    ) -> AgendaEvent {
        // Counted from the next quarter hour that's at least 12 minutes away.
        let first = ((now.timeIntervalSince1970 + 720) / 900).rounded(.up) * 900
        let start = Date(timeIntervalSince1970: first + minutes * 60)
        return AgendaEvent(
            id: title, title: title, start: start, end: start.addingTimeInterval(length * 60), color: color,
            tag: tag, detail: detail, joinURL: join ? URL(string: "https://example.com") : nil, calendarURL: nil)
    }

    /// `ended` and `ran` in minutes; for a running thread `ended` is how long it has been going.
    private func thread(
        _ title: String, _ project: String, _ reason: String, ended: Double, ran: Double,
        _ model: String = "claude-opus-5-6", read: Bool = false
    ) -> WaitingThread {
        func iso(_ ago: Double) -> String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.string(from: now.addingTimeInterval(-ago * 60 - 12))
        }
        return WaitingThread(
            id: title, title: title, project: project, reason: reason, since: iso(ended),
            visited: read ? iso(0) : "", model: model, started: iso(ended + ran), root: nil)
    }

    private func slack(_ channel: String, _ text: String, ago: Double) -> Entry {
        var m = Message(title: channel)
        m.body = text
        m.source = "Slack"
        m.app = "Slack"
        m.mirroredFrom = "com.tinyspeck.slackmacgap"
        return Entry(date: now.addingTimeInterval(-ago * 60), message: m)
    }

    private func note(_ title: String, _ text: String, _ icon: String, _ color: String, ago: Double) -> Entry {
        var m = Message(title: title)
        m.body = text
        m.icon = icon
        m.color = color
        return Entry(date: now.addingTimeInterval(-ago * 60), message: m)
    }

    /// An invented record sleeve: a moon over water.
    private static func cover() -> NSImage {
        let art = ZStack {
            LinearGradient(colors: [Color(red: 0.12, green: 0.10, blue: 0.35), Color(red: 0.95, green: 0.45, blue: 0.42)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(red: 1, green: 0.88, blue: 0.72)).frame(width: 110).offset(y: -20)
            VStack(spacing: 9) {
                ForEach(0..<6, id: \.self) { i in
                    Capsule().fill(Color(red: 0.13, green: 0.09, blue: 0.3)).frame(height: CGFloat(5 + i * 3))
                }
            }
            .offset(y: 74)
        }
        .frame(width: 256, height: 256)
        .clipped()
        let renderer = ImageRenderer(content: art)
        renderer.scale = 2
        return renderer.nsImage ?? NSImage()
    }
}

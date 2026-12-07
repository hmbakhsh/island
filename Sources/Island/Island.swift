import AppKit
import Combine
import IslandCore
import SwiftUI

let slowmo = Double(ProcessInfo.processInfo.environment["ISLAND_SLOWMO"] ?? "") ?? 1

final class FirstClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless windows are normally kept below the menu bar; the island has
/// to sit in it, over the notch.
final class IslandPanel: NSPanel {
    /// Only the command bar takes the keyboard; the panel never activates Island.
    var takesKeyboard = false {
        didSet { if takesKeyboard, !oldValue { keyboardSince = Date() } }
    }
    private var keyboardSince = Date.distantPast
    override var canBecomeKey: Bool { takesKeyboard }

    /// The key that opened the command bar may still be held: its repeats
    /// would type into the field ("aaaa"), so drop them.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.isARepeat, Date().timeIntervalSince(keyboardSince) < 1.5,
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            return
        }
        super.sendEvent(event)
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Owns the panel and decides what it shows: the Spotify player on request,
/// otherwise queued messages one at a time. Mirrored notifications from one
/// app share a banner (see MessageStack).
final class Island: NSObject, NSApplicationDelegate {
    let player = Player()
    let history = History()
    let watcher = T3Watcher()
    let agenda = Agenda()
    let mirror = NotificationMirror(apps: Config.shared.mirrorNotifications ?? [])
    let devices = DeviceWatcher()
    let codes = EmailCodes()
    let fullScreen = FullScreenWatcher()
    let state = IslandState()
    let composer = ComposerModel()
    let appearance = Appearance()
    let focus = Focus()
    let sound = Sound()
    let bluetooth = Bluetooth()
    let grok = GrokWatch()
    private let grokQueue = DispatchQueue(label: "island.grok")
    private var grokTimer: Timer?
    let panel: IslandPanel
    /// Banners waiting their turn: single messages, or a stack per mirrored app.
    private var queue: [Content] = []
    /// From the start of opening until the panel is ordered out.
    private var busy = false
    /// A panel asked for while a message was up; shown once it has gone.
    private var requested: Panel?
    private var outsideClickMonitor: Any?
    private var closedByOutsideClickAt = Date.distantPast
    private var dismissTimer: DispatchWorkItem?
    private var expandTimer: DispatchWorkItem?
    private var bannerHovered = false
    private var hoverTimer: Timer?
    private var hoverSince: Date?
    private var hoverLeftAt: Date?
    private var lastHoverTick: HoverTick?
    /// Opened from the keyboard, so moving the mouse doesn't close it.
    private var homePinned = false
    /// The next panel was opened from the keyboard and should take ↑ ↓ ⏎.
    private var pendingListKeys = false
    /// The open list takes 1–9 to pick its rows.
    private var listNumbers = false
    private var meetingTimer: Timer?
    /// Meetings already announced, so each gets one reminder.
    private var remindedMeetings = Set<String>()
    private lazy var settings = SettingsWindow(
        agenda: agenda, grokBots: { [weak self] in self?.composer.grokBots ?? [] }
    ) { [weak self] in self?.applyConfig() }
    private var capsInstalled = false
    private var updateTimer: Timer?
    private var updating = false
    private var subscriptions = Set<AnyCancellable>()

    override init() {
        panel = IslandPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = FirstClickHost(rootView: IslandView(
            state: state, player: player, history: history, watcher: watcher, agenda: agenda, composer: composer,
            appearance: appearance, focus: focus, sound: sound, bluetooth: bluetooth,
            onMessageTap: { [weak self] in self?.tapMessage() },
            onMessageHover: { [weak self] inside in self?.hoverMessage(inside) },
            onOpenThread: { [weak self] id in
                T3.open(thread: id)
                self?.close()
            },
            onOpenEntry: { [weak self] entry in
                entry.open()
                self?.close()
            },
            onOpenURL: { [weak self] url in
                NSWorkspace.shared.open(url)
                self?.close()
            },
            onOpenPanel: { [weak self] panel in self?.toggle(panel) },
            onOpenAgent: { [weak self] id in
                T3.open(thread: id)
                self?.close()
            },
            onOpenStackGroup: { [weak self] key in self?.openStackGroup(key) },
            onClearStack: { [weak self] in self?.close() },
            onClearInbox: { [weak self] in self?.clearInbox() },
            onPickFocus: { [weak self] id in self?.pickFocus(id) },
            onPickSound: { [weak self] id in self?.pickSound(id) },
            onPickBluetooth: { [weak self] id in self?.pickBluetooth(id) },
            onOpenSettings: { [weak self] in self?.openSettings() },
            onBack: { [weak self] in self?.goBack() }))
        // The island sizes the window itself; don't let SwiftUI resize it too.
        host.sizingOptions = []
        panel.contentView = host

        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: spotifyName, object: nil, queue: .main) { [weak self] _ in
            self?.player.refresh()
        }
        center.addObserver(forName: spotifyToggleName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.player)
        }
        center.addObserver(forName: inboxName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.inbox, keyboard: true)
        }
        center.addObserver(forName: calendarName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.calendar, keyboard: true)
        }
        center.addObserver(forName: messageName, object: nil, queue: .main) { [weak self] note in
            guard let json = note.userInfo?["json"] as? String,
                  let message = try? JSONDecoder().decode(Message.self, from: Data(json.utf8))
            else { return }
            self?.deliver(message)
        }
        center.addObserver(forName: dismissName, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.bannerUp else { return }
            self.close()
        }
        watcher.onNew = { [weak self] thread in self?.deliver(thread.message) }
        watcher.onChange = { [weak self] in
            self?.updateBar()
            self?.updateLive()
        }
        Screens.watch()
        watcher.start()
        fullScreen.onChange = { [weak self] in self?.updateLive() }
        fullScreen.start()
        mirror.onMessage = { [weak self] message in self?.deliver(message) }
        mirror.tracked = { [weak self] in self?.heldMirrorIDs ?? [] }
        mirror.onRemoved = { [weak self] ids in self?.mirroredRemoved(ids) }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier { self?.appActivated(id) }
            if app?.bundleIdentifier == ChatGPTDestination.heliumID { self?.heliumActivated() }
        }
        codes.onCode = { [weak self] message in self?.deliver(message) }
        mirror.start()
        devices.onConnect = { [weak self] device in
            guard Config.shared.deviceAlerts != false else { return }
            self?.showDevice(device)
        }
        devices.onBattery = { [weak self] name, level in
            guard self?.state.device?.name == name else { return }
            self?.state.device?.battery = level
        }
        devices.start()
        center.addObserver(forName: mirrorReplayName, object: nil, queue: .main) { [weak self] _ in
            self?.mirror.replayLatest()
        }
        center.addObserver(forName: devicePreviewName, object: nil, queue: .main) { [weak self] note in
            self?.devices.preview(note.userInfo?["json"] as? String ?? "AirPods Pro")
        }
        center.addObserver(forName: homeName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.home)
        }
        center.addObserver(forName: agentsName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.agents, keyboard: true)
        }
        center.addObserver(forName: settingsName, object: nil, queue: .main) { [weak self] _ in
            self?.openSettings()
        }
        center.addObserver(forName: appearanceName, object: nil, queue: .main) { [weak self] _ in
            self?.appearance.toggle()
        }
        center.addObserver(forName: focusName, object: nil, queue: .main) { [weak self] note in
            guard let self, let arg = note.userInfo?["json"] as? String else { return }
            switch arg.lowercased() {
            case "list": self.toggle(.focus, keyboard: true)
            case "off": self.focus.set(nil)
            default:
                self.focus.reload { [weak self] in
                    guard let self else { return }
                    if let mode = self.focus.modes.first(where: { $0.id == arg || $0.name.lowercased() == arg.lowercased() }) {
                        self.focus.set(mode.id)
                    } else {
                        log("focus: no mode called \(arg)")
                    }
                }
            }
        }
        center.addObserver(forName: soundName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.sound, keyboard: true)
        }
        center.addObserver(forName: volumeName, object: nil, queue: .main) { [weak self] note in
            guard let self, let arg = note.userInfo?["json"] as? String else { return }
            switch arg {
            case "up": self.sound.step(1)
            case "down": self.sound.step(-1)
            case "mute": self.sound.setMuted(!self.sound.muted)
            default: if let level = Double(arg) { self.sound.setVolume(level / 100) }
            }
        }
        center.addObserver(forName: outputName, object: nil, queue: .main) { [weak self] note in
            guard let self, let arg = note.userInfo?["json"] as? String else { return }
            self.sound.reload()
            if let device = Self.named(arg, in: self.sound.outputs, \.name) {
                self.sound.setOutput(device.id)
            } else {
                log("sound: no output called \(arg)")
            }
        }
        center.addObserver(forName: bluetoothName, object: nil, queue: .main) { [weak self] note in
            guard let self, let arg = note.userInfo?["json"] as? String else { return }
            switch arg.lowercased() {
            case "list": self.toggle(.bluetooth, keyboard: true)
            case "on": self.bluetooth.setPower(true)
            case "off": self.bluetooth.setPower(false)
            default:
                self.bluetooth.reload()
                if let device = self.bluetooth.device(address: arg.lowercased())
                    ?? Self.named(arg, in: self.bluetooth.devices, \.name) {
                    self.bluetooth.toggle(device.id)
                } else {
                    log("bluetooth: no paired device called \(arg)")
                }
            }
        }
        sound.onLayout = { [weak self] in self?.resizeControls() }
        bluetooth.onLayout = { [weak self] in self?.resizeControls() }
        bluetooth.onFailure = { [weak self] name in
            self?.deliver(Message(title: "Couldn't connect to \(name)", body: "Check that it's on and in range.",
                                  icon: "exclamationmark.triangle.fill", color: "orange"))
        }
        center.addObserver(forName: composerName, object: nil, queue: .main) { [weak self] _ in
            self?.toggle(.composer)
        }
        center.addObserver(forName: composerSendName, object: nil, queue: .main) { [weak self] note in
            guard let json = (note.userInfo?["json"] as? String).flatMap({ try? JSONSerialization.jsonObject(with: Data($0.utf8)) }) as? [String: String],
                  let target = json["target"].flatMap(Target.init(stored:)), let text = json["text"], !text.isEmpty
            else { return }
            self?.send(text, to: target)
        }
        composer.onEffects = { [weak self] effects in self?.composerDid(effects) }
        composer.onResize = { [weak self] in self?.resizeComposer() }
        pollGrok()
        grokTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.pollGrok() }
        applyConfig()
        meetingTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.checkMeetings()
        }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.checkHover()
        }
        hoverTimer?.tolerance = 0.01
        // Closing or opening the lid, or plugging a display, moves the notch
        // screen and the whole coordinate space: re-park the island on it.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }
        player.$playing.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateLive() }
            .store(in: &subscriptions)
        // A new artist is a new width for the right wing.
        player.$artist.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateLive() }
            .store(in: &subscriptions)
        player.refresh()
        updateBar()
    }

    // MARK: Settings

    /// Opening Island.app again (Finder, Spotlight) while it runs shows settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        checkForUpdate()
        return false
    }

    private func openSettings() {
        if state.open { close() }
        settings.show()
    }

    /// Applies the config to what's running; called at launch and on every
    /// change in the settings window.
    private func applyConfig() {
        let config = Config.shared
        watcher.announces = config.t3Banners != false
        let banners = config.grokBanners != false
        grokQueue.async { self.grok.announces = banners }
        updateComposerBots()
        mirror.setApps(config.mirrorNotifications ?? [])
        codes.setEnabled(config.emailCodes != false)
        if config.capsLockTrigger == true, !capsInstalled {
            capsInstalled = true
            Trigger.install { [weak self] in self?.capsPressed() }
        } else if config.capsLockTrigger != true, capsInstalled {
            capsInstalled = false
            Trigger.uninstall()
        }
        agenda.reloadIfAllowed()
    }

    // MARK: Meetings

    /// A few minutes before each meeting: a banner counting down to it, which
    /// joins the call (or opens the event) on click, or Caps then ⏎.
    private func checkMeetings() {
        let config = Config.shared
        guard config.meetingReminders != false, !Screens.away else { return }
        agenda.reloadIfAllowed()
        let now = Date()
        for event in agenda.events where !remindedMeetings.contains(event.id) {
            let left = event.start.timeIntervalSince(now)
            guard left <= Double(config.meetingLead * 60) else { continue }
            remindedMeetings.insert(event.id)
            // Already well under way (e.g. Island just started): skip it.
            guard left > -60 else { continue }
            deliver(meetingMessage(event))
        }
    }

    private func meetingMessage(_ event: AgendaEvent) -> Message {
        var m = Message(title: event.title)
        m.countdown = event.start.timeIntervalSince1970
        m.body = [event.tag, event.detail].compactMap { $0 }.joined(separator: separator)
        if m.body?.isEmpty == true { m.body = nil }
        m.icon = event.joinURL == nil ? "calendar" : "video.fill"
        m.color = "green"
        m.source = event.joinURL == nil ? "Calendar" : "Join"
        m.open = event.openURL.absoluteString
        m.seconds = Config.shared.meetingBanner
        m.sound = "Glass"
        return m
    }

    // MARK: Panels opened from the bar

    enum Panel { case player, inbox, calendar, agents, home, composer, focus, sound, bluetooth }

    /// Panels that are lists: opened by a key, they take ↑ ↓ ⏎ and 1–9.
    private static let lists: Set<Panel> = [.agents, .calendar, .inbox, .focus, .sound, .bluetooth]

    private var openPanel: Panel? {
        guard state.open else { return nil }
        switch state.content {
        case .player: return .player
        case .inbox: return .inbox
        case .calendar: return .calendar
        case .agents: return .agents
        case .home: return .home
        case .composer: return .composer
        case .focus: return .focus
        case .sound: return .sound
        case .bluetooth: return .bluetooth
        case .message, .stack: return nil
        }
    }

    /// keyboard: opened by a key, so the panel takes its list keys (↑ ↓ ⏎).
    private func toggle(_ panel: Panel, keyboard: Bool = false) {
        pendingListKeys = keyboard && Self.lists.contains(panel)
        if openPanel == panel || (panel == .home && openPanel != nil) {
            // The trigger key closes whatever panel is open.
            close()
        } else if case .home = state.content, state.open {
            content(for: panel) { [weak self] content in
                // The command bar is its own shape, with the keyboard: no way back from it.
                self?.morph(to: content, back: panel != .composer)
                self?.watchOutsideClicks()
            }
        } else if Date().timeIntervalSince(closedByOutsideClickAt) < 0.4 {
            // A click on the bar item also counts as an outside click; that
            // click already closed us, so don't reopen.
        } else if busy {
            // Something else is up; swap once it has gone.
            requested = panel
            close()
        } else {
            show(panel)
        }
    }

    /// From a panel opened from the overview, back to the overview.
    private func goBack() {
        guard state.open, state.back else { return }
        content(for: .home) { [weak self] content in self?.morph(to: content, back: false) }
    }

    private func show(_ panel: Panel) {
        content(for: panel) { [weak self] content in
            guard let self, !self.busy else { return }
            self.present(content)
            self.watchOutsideClicks()
        }
    }

    /// Loads what a panel needs, then hands back its content. Calendar waits
    /// for the permission prompt the first time.
    private func content(for panel: Panel, _ done: @escaping (Content) -> Void) {
        if !Self.lists.contains(panel) {
            Trigger.captureList(nil)
            listNumbers = false
            state.selected = nil
        }
        switch panel {
        case .player:
            player.refresh()
            done(.player)
        case .inbox:
            history.markRead()
            updateBar()
            state.selected = takeListKeys() ? InboxView.order(history).first : nil
            done(.inbox(height: InboxView.height(history)))
        case .calendar:
            let keys = takeListKeys()
            agenda.refresh { [weak self] in
                guard let self else { return }
                self.state.selected = keys ? self.agenda.events.first?.id : nil
                done(.calendar(height: AgendaLayout.height(events: self.agenda.events, access: self.agenda.access)))
            }
        case .agents:
            // Start on the thread that finished most recently, not one still working.
            let shown = Set(AgentsView.order(watcher))
            let latestDone = watcher.completed.filter { shown.contains($0.id) }.max { $0.since < $1.since }?.id
            state.selected = takeListKeys() ? latestDone ?? AgentsView.order(watcher).first : nil
            done(.agents(height: AgentsView.height(watcher)))
        case .focus:
            let keys = takeListKeys()
            focus.reload { [weak self] in
                guard let self else { return }
                self.state.selected = keys ? self.focus.active ?? FocusView.off : nil
                done(.focus(height: FocusLayout.height(self.focus)))
            }
        case .sound:
            sound.reload()
            bluetooth.reload()
            state.selected = takeListKeys(sideways: true) ? sound.output.map { "out:\($0)" } : nil
            done(.sound(height: SoundLayout.height(sound)))
        case .bluetooth:
            bluetooth.reload()
            state.selected = takeListKeys() ? BluetoothView.power : nil
            done(.bluetooth(height: BluetoothLayout.height(bluetooth)))
        case .home:
            agenda.reloadIfAllowed()
            player.refresh()
            focus.reload()
            bluetooth.reload()
            homePinned = true
            state.keyboard = Config.shared.capsLockTrigger == true
            if state.keyboard { Trigger.captureNumbers { [weak self] n in self?.pressNumber(n) } }
            done(.home)
        case .composer:
            composer.composer.setProjects(T3Projects.load())
            updateComposerBots()
            composer.composer.open()
            done(.composer(height: ComposerLayout.height(composer.composer)))
        }
    }

    /// Claims ↑ ↓ ⏎ for the panel being opened, if it was opened by a key.
    private func takeListKeys(sideways: Bool = false) -> Bool {
        let keys = pendingListKeys
        pendingListKeys = false
        Trigger.captureList(sideways: sideways, keys ? { [weak self] key in self?.pressListKey(key) } : nil)
        listNumbers = keys
        return keys
    }

    /// The open list's rows, top to bottom; nil when what's open isn't a list.
    private var listOrder: [String]? {
        switch state.content {
        case .agents: return AgentsView.order(watcher)
        case .calendar: return agenda.events.map(\.id)
        case .inbox: return InboxView.order(history)
        case .focus: return FocusView.order(focus)
        case .sound: return SoundView.order(sound)
        case .bluetooth: return BluetoothView.order(bluetooth)
        default: return nil
        }
    }

    /// ↑ ↓ move through the open list; ⏎ opens the highlighted row (the
    /// thread in T3, or the event's call or Calendar entry) or picks it (a
    /// Focus, a sound device, a Bluetooth device). ← → move the volume.
    private func pressListKey(_ key: Trigger.ListKey) {
        guard state.open, let order = listOrder else { return }
        if key == .left || key == .right {
            if case .sound = state.content { sound.step(key == .left ? -1 : 1) }
            return
        }
        guard !order.isEmpty else { return }
        let index = state.selected.flatMap { order.firstIndex(of: $0) }
        switch key {
        case .up: state.selected = order[max((index ?? 0) - 1, 0)]
        case .down: state.selected = order[min((index ?? -1) + 1, order.count - 1)]
        case .left, .right: break
        case .open:
            let id = state.selected ?? order[0]
            if case .calendar = state.content {
                if let event = agenda.events.first(where: { $0.id == id }) { NSWorkspace.shared.open(event.openURL) }
            } else if case .focus = state.content {
                pickFocus(id == FocusView.off ? nil : id)
                return
            } else if case .sound = state.content {
                pickSound(id)
                return
            } else if case .bluetooth = state.content {
                pickBluetooth(id)
                return
            } else if case .inbox = state.content {
                InboxView.entry(id, in: history)?.open()
            } else {
                T3.open(thread: id)
            }
            close()
        }
    }

    /// Caps Lock on a banner pins it and arms ⏎ (open) and Esc (dismiss);
    /// pressed again it opens it. Otherwise it opens or closes the overview.
    private func capsPressed() {
        // Opened by hovering: Caps takes it over for the keyboard rather than
        // closing it, so a quick Caps then 4 doesn't type "4" into the app.
        if case .home = state.content, state.open, !state.keyboard, Config.shared.capsLockTrigger == true {
            homePinned = true
            state.keyboard = true
            Trigger.captureNumbers { [weak self] n in self?.pressNumber(n) }
            return
        }
        guard bannerUp else {
            toggle(.home)
            return
        }
        if case .stack(let stack) = state.content {
            capsOnStack(stack)
            return
        }
        if state.armed {
            tapMessage()
            return
        }
        withAnimation(.easeOut(duration: 0.15)) { state.armed = true }
        Trigger.captureEscape { [weak self] in self?.close() }
        Trigger.captureList { [weak self] key in
            if key == .open { self?.tapMessage() }
        }
        // Pinned, but not forever if it's ignored.
        scheduleDismiss(after: 30)
    }

    /// Caps on a stack lists it and hands it the keyboard: ↑ ↓ pick a
    /// conversation, ⏎ (or Caps again) opens it, Esc dismisses. A stack of one
    /// arms like any banner.
    private func capsOnStack(_ stack: MessageStack) {
        if state.armed {
            if stack.expanded, let id = state.selected { openStackGroup(id) } else { tapMessage() }
            return
        }
        expandTimer?.cancel()
        var stack = stack
        stack.expanded = stack.count > 1
        state.selected = stack.expanded ? stack.groups.first?.id : nil
        withAnimation(.easeOut(duration: 0.15)) { state.armed = true }
        morph(to: .stack(stack), animation: stackSpring)
        Trigger.captureEscape { [weak self] in self?.close() }
        Trigger.captureList { [weak self] key in self?.pressStackKey(key) }
        scheduleDismiss(after: 30)
    }

    private func pressStackKey(_ key: Trigger.ListKey) {
        guard state.open, case .stack(let stack) = state.content else { return }
        guard stack.expanded else {
            if key == .open { tapMessage() }
            return
        }
        let order = stack.groups.prefix(StackLayout.maxRows).map(\.id)
        let index = state.selected.flatMap { order.firstIndex(of: $0) }
        switch key {
        case .up: state.selected = order[max((index ?? 0) - 1, 0)]
        case .down: state.selected = order[min((index ?? -1) + 1, order.count - 1)]
        case .open: openStackGroup(state.selected ?? order[0])
        case .left, .right: break
        }
        // Moving around counts as attention: don't vanish mid-choice.
        scheduleDismiss(after: 30)
    }

    /// 1–9 in a list: open (or, for Focus, pick) that row.
    private func pressListNumber(_ n: Int) {
        guard state.open, n <= 9, let order = listOrder, n <= order.count else { return }
        state.selected = order[n - 1]
        pressListKey(.open)
    }

    private func captureListNumbers() {
        guard listNumbers else { return }
        Trigger.captureNumbers { [weak self] n in self?.pressListNumber(n) }
    }

    /// Sets a Focus mode (nil: off) and closes.
    private func pickFocus(_ id: String?) {
        focus.set(id)
        close()
    }

    /// An output or input ("out:<id>", "in:<id>") picked in the Sound panel,
    /// which stays open: the volume for it is right there.
    private func pickSound(_ id: String) {
        guard let device = id.split(separator: ":").last.flatMap({ UInt32($0) }) else { return }
        if id.hasPrefix("out:") { sound.setOutput(device) } else { sound.setInput(device) }
    }

    /// The power switch, or a device to connect or disconnect. Stays open too,
    /// to show how it went.
    private func pickBluetooth(_ id: String) {
        if id == BluetoothView.power { bluetooth.setPower(!bluetooth.powered) } else { bluetooth.toggle(id) }
    }

    /// Empties the inbox and closes the panel up around "Nothing yet".
    private func clearInbox() {
        history.clear()
        state.selected = nil
        guard state.open, case .inbox = state.content else { return }
        morph(to: .inbox(height: InboxView.height(history)))
    }

    /// Devices came or went while the Sound or Bluetooth panel was open.
    private func resizeControls() {
        guard state.open else { return }
        switch state.content {
        case .sound(let height) where height != SoundLayout.height(sound):
            morph(to: .sound(height: SoundLayout.height(sound)))
        case .bluetooth(let height) where height != BluetoothLayout.height(bluetooth):
            morph(to: .bluetooth(height: BluetoothLayout.height(bluetooth)))
        default: break
        }
    }

    /// The one called `name`, else the first whose name contains it.
    private static func named<T>(_ name: String, in items: [T], _ key: (T) -> String) -> T? {
        let name = name.lowercased()
        return items.first { key($0).lowercased() == name } ?? items.first { key($0).lowercased().contains(name) }
    }

    /// 1: calendar. 2: notifications. 3: play/pause. 4: agents. 5: light/dark.
    /// 6: Focus. 7: sound. 8: Bluetooth. ",": settings. A: the command bar.
    /// Lists open with ↑ ↓ ⏎.
    private func pressNumber(_ n: Int) {
        guard case .home = state.content, state.open else { return }
        // A widget switched off in settings gives up its key too.
        if let widget = Widget.allCases.first(where: { $0.key == n }), !widget.shown { return }
        switch n {
        case 1:
            toggle(.calendar, keyboard: true)
        case 2:
            toggle(.inbox, keyboard: true)
        case 3:
            player.send("playpause")
        case 4:
            toggle(.agents, keyboard: true)
        case 5:
            appearance.toggle()
        case 6:
            toggle(.focus, keyboard: true)
        case 7:
            toggle(.sound, keyboard: true)
        case 8:
            toggle(.bluetooth, keyboard: true)
        case 10:
            openSettings()
        case 11:
            toggle(.composer)
        default:
            break
        }
    }

    // MARK: Hover

    /// Resting on the notch opens the overview; leaving it closes it again.
    private func checkHover() {
        let mouse = NSEvent.mouseLocation
        // Nothing moved, nothing pending: the answer is the same as last tick.
        let tick = HoverTick(mouse: mouse, buttons: NSEvent.pressedMouseButtons, open: state.open,
                             busy: busy, pinned: homePinned, wings: wingsVisible)
        if tick == lastHoverTick, hoverSince == nil, hoverLeftAt == nil { return }
        lastHoverTick = tick
        let now = Date()

        if case .home = state.content, state.open {
            guard !homePinned else { return }
            let inside = NSMouseInRect(mouse, islandFrame, false)
                || panel.screen.map { NSMouseInRect(mouse, hotZone(on: $0), false) } == true
            if inside {
                hoverLeftAt = nil
            } else if let left = hoverLeftAt {
                if now.timeIntervalSince(left) > 0.3 { hoverLeftAt = nil; close() }
            } else {
                hoverLeftAt = now
            }
            return
        }

        guard !busy, NSEvent.pressedMouseButtons == 0,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              NSMouseInRect(mouse, hotZone(on: screen), false)
        else {
            hoverSince = nil
            return
        }
        if let since = hoverSince {
            if now.timeIntervalSince(since) > 0.15 {
                hoverSince = nil
                showHome()
            }
        } else {
            hoverSince = now
        }
    }

    private func showHome() {
        agenda.reloadIfAllowed()
        player.refresh()
        bluetooth.reload()
        hoverLeftAt = nil
        homePinned = false
        state.keyboard = false
        present(.home)
    }

    /// The notch itself, or a strip at the top centre of screens without one.
    private func hotZone(on screen: NSScreen) -> NSRect {
        let notch = notchSize(of: screen)
        var width = notch.height > 0 ? notch.width : 200
        var height = max(notch.height, 4)
        var shift: CGFloat = 0
        if wingsVisible, panel.isVisible, panel.screen == screen {
            width = state.liveWidth
            height = state.liveHeight
            shift = state.liveShift
        }
        return NSRect(
            x: screen.frame.midX - width / 2 + shift, y: screen.frame.maxY - height, width: width, height: height + 1)
    }

    /// The visible island, without the panel's shadow margin.
    private var islandFrame: NSRect {
        let height = state.notch.height + state.content.height + state.footer
        let width = state.content.width
        return NSRect(x: panel.frame.midX - width / 2, y: panel.frame.maxY - height, width: width, height: height + 1)
    }

    private func watchOutsideClicks() {
        // Going back and into another widget gets here again: one monitor, not one per visit.
        if let monitor = outsideClickMonitor { NSEvent.removeMonitor(monitor) }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            self?.closedByOutsideClickAt = Date()
            self?.close()
        }
    }

    // MARK: Updates

    /// After launch: says if an update just landed or a migration failed, then
    /// checks for updates now and every 6 hours.
    func started(migrationError: String?) {
        let updated = Install.justUpdated()
        if let migrationError {
            deliver(Message(title: "Island couldn't finish updating", body: migrationError,
                            icon: "exclamationmark.triangle.fill", color: "orange", seconds: 0))
        } else if let updated {
            deliver(Message(title: "Updated to \(updated)", body: "Nothing to do on your end.",
                            icon: "arrow.down.circle.fill", color: "green"))
        }
        checkForUpdate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: Updater.checkEvery, repeats: true) { [weak self] _ in
            self?.checkForUpdate()
        }
    }

    private func checkForUpdate() {
        guard !updating else { return }
        updating = true
        Task {
            guard let version = await Updater.newer() else {
                DispatchQueue.main.async { self.updating = false }
                return
            }
            if let brew = Updater.brew {
                DispatchQueue.main.async {
                    self.updating = false
                    if let message = Updater.announcement(version, brew: brew) { self.deliver(message) }
                }
                return
            }
            DispatchQueue.main.async {
                self.whenIdle {
                    DispatchQueue.global().async {
                        guard Updater.apply(version) else {
                            DispatchQueue.main.async { self.updating = false }
                            return
                        }
                        DispatchQueue.main.async { self.whenIdle { Install.restart() } }
                    }
                }
            }
        }
    }

    /// Runs `work` once no banner, panel or settings window is up, so an update never lands mid-use.
    private func whenIdle(_ work: @escaping () -> Void) {
        guard !busy, queue.isEmpty, !state.open, !settings.visible else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.whenIdle(work) }
            return
        }
        work()
    }

    // MARK: Messages

    private var bannerUp: Bool {
        guard state.open else { return false }
        switch state.content {
        case .message, .stack: return true
        default: return false
        }
    }

    private func deliver(_ message: Message) {
        history.add(message)
        updateBar()
        // Watching something: codes still show in full, "done" not at all,
        // anything else as one small, silent line (only the latest waits).
        if fullScreen.active, message.copies != true {
            guard message.icon != "checkmark.circle.fill",
                  message.mirroredFrom == nil
                  || NSWorkspace.shared.frontmostApplication?.bundleIdentifier != message.mirroredFrom
            else { return }
            var m = message
            m.quiet = true
            m.sound = nil
            m.seconds = min(m.seconds.flatMap { $0 > 0 ? $0 : nil } ?? 5, 5)
            queue.removeAll { if case .message(let q) = $0 { q.quiet == true } else { false } }
            queue.append(.message(m))
            showNext()
            return
        }
        guard let app = message.mirroredFrom else {
            queue.append(.message(message))
            showNext()
            return
        }
        // Already looking at the app: the inbox has it, no banner.
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == app { return }

        // Same app's banner is up: the message joins it instead of waiting.
        if state.open, case .stack(var stack) = state.content, stack.app == app {
            stack.add(message)
            morph(to: .stack(stack), animation: stackSpring)
            // Keep it up while messages flow, unless others are waiting.
            if !bannerHovered, !state.armed, queue.isEmpty { scheduleDismiss(after: Config.shared.banner) }
            return
        }
        if let i = queue.firstIndex(where: { if case .stack(let s) = $0 { s.app == app } else { false } }),
           case .stack(var stack) = queue[i] {
            stack.add(message)
            queue[i] = .stack(stack)
        } else {
            queue.append(.stack(MessageStack(app: app, first: message)))
        }
        showNext()
    }

    /// Notification rows held in banners, so the mirror can say when one is cleared.
    private var heldMirrorIDs: [Int] {
        var stacks = queue.compactMap { if case .stack(let s) = $0 { s } else { nil } }
        if state.open, case .stack(let s) = state.content { stacks.append(s) }
        return stacks.flatMap(\.mirrorIDs)
    }

    /// Notifications cleared in macOS (read in Slack, here or elsewhere) leave their banner.
    private func mirroredRemoved(_ ids: Set<Int>) {
        let gone: (MessageStack.Item) -> Bool = { $0.message.mirrorID.map(ids.contains) ?? false }
        queue = queue.compactMap { content in
            guard case .stack(var s) = content else { return content }
            s.remove(where: gone)
            return s.count == 0 ? nil : .stack(s)
        }
        if state.open, case .stack(var s) = state.content {
            s.remove(where: gone)
            if s.count == 0 { close() } else { morph(to: .stack(s), animation: stackSpring) }
        }
    }

    /// Switched to a mirrored app: its banners are old news.
    private func appActivated(_ app: String) {
        queue.removeAll { if case .stack(let s) = $0 { s.app == app } else { false } }
        if state.open, case .stack(let s) = state.content, s.app == app { close() }
    }

    /// Publishes counts for status bars: writes status.json next to the
    /// history, and fires sketchybar's `island_update` event (WAITING, UNREAD)
    /// if sketchybar is installed.
    private func updateBar() {
        let waiting = watcher.waiting.count
        let unread = history.unread
        let status = #"{"waiting": \#(waiting), "unread": \#(unread)}"#
        try? status.write(to: history.directory.appendingPathComponent("status.json"), atomically: true, encoding: .utf8)

        guard let sketchybar = ["/opt/homebrew/bin/sketchybar", "/usr/local/bin/sketchybar"]
            .first(where: FileManager.default.isExecutableFile(atPath:))
        else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: sketchybar)
        process.arguments = ["--trigger", "island_update", "WAITING=\(waiting)", "UNREAD=\(unread)"]
        try? process.run()
    }

    private func showNext() {
        guard !busy, !queue.isEmpty else { return }
        let content = queue.removeFirst()
        let message: Message
        switch content {
        case .stack(let s): message = s.latest.message
        case .message(let m): message = m
        default: return
        }
        if let sound = message.sound { NSSound(named: sound == "default" ? "Glass" : sound)?.play() }
        bannerHovered = false
        present(content)
        scheduleDismiss(after: message.seconds ?? Config.shared.banner)
    }

    private func scheduleDismiss(after seconds: Double) {
        dismissTimer?.cancel()
        guard seconds > 0 else { return }
        let work = DispatchWorkItem { [weak self] in self?.close() }
        dismissTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func hoverMessage(_ inside: Bool) {
        guard bannerUp else { return }
        bannerHovered = inside
        expandTimer?.cancel()
        if case .stack(var stack) = state.content {
            if inside, stack.count > 1, !stack.expanded {
                // Resting on a stack lists it by conversation.
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.bannerHovered, self.state.open,
                          case .stack(var current) = self.state.content else { return }
                    current.expanded = true
                    self.morph(to: .stack(current), animation: stackSpring)
                }
                expandTimer = work
                DispatchQueue.main.asyncAfter(deadline: .now() + StackLayout.expandDelay, execute: work)
            } else if !inside, stack.expanded, !state.armed {
                stack.expanded = false
                morph(to: .stack(stack), animation: stackSpring)
            }
        }
        if inside {
            dismissTimer?.cancel()
        } else if case .message(let message) = state.content, message.seconds == 0 {
            // Sticky: stays until clicked.
        } else if !state.armed {
            scheduleDismiss(after: 2)
        }
    }

    private func tapMessage() {
        guard bannerUp else { return }
        switch state.content {
        case .message(let message): message.perform()
        // Listed: a tap between rows does nothing; the rows open themselves.
        case .stack(let stack) where stack.expanded: return
        case .stack(let stack): stack.latest.message.perform()
        default: break
        }
        close()
    }

    /// A conversation picked from a listed stack: open it and drop it from the stack.
    private func openStackGroup(_ key: String) {
        guard state.open, case .stack(var stack) = state.content,
              let group = stack.groups.first(where: { $0.id == key }) else { return }
        group.latest.message.perform()
        stack.remove { MessageStack.conversation($0.message) == key }
        if stack.count == 0 { close(); return }
        if state.armed, stack.count > 1 { stack.expanded = true }
        if state.selected == key { state.selected = stack.expanded ? stack.groups.first?.id : nil }
        morph(to: .stack(stack), animation: stackSpring)
    }

    // MARK: Panel

    private func present(_ content: Content) {
        captureListNumbers()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { return }
        busy = true
        let notch = notchSize(of: screen)
        HomeLayout.gearInFooter = notch.height < HomeLayout.gearHeight
        // Wide enough for the command bar, so morphing into it never clips.
        let width = max(islandWidth, ComposerLayout.width) + shadowRoom * 2
        let height = notch.height + content.height + shadowRoom
        panel.setFrame(
            NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height),
            display: false)

        state.notch = notch
        state.content = content
        state.back = false
        state.armed = false
        // Esc closes panels and the overview. Banners leave it alone: they
        // appear while you're typing, and Esc belongs to that app.
        switch content {
        case .message, .stack, .composer: break
        default: Trigger.captureEscape { [weak self] in self?.close() }
        }
        state.open = false
        state.showContent = false
        panel.orderFrontRegardless()
        withAnimation(.spring(response: 0.32 * slowmo, dampingFraction: 0.82)) { state.open = true }
        withAnimation(.easeOut(duration: 0.18 * slowmo).delay(0.04 * slowmo)) { state.showContent = true }
        if case .composer = content { focusComposer() }
    }

    /// Grows (or shrinks) the open island into other content without closing.
    /// back: whether the new content has a way back to the overview; nil keeps it as it is.
    private func morph(
        to content: Content, back: Bool? = nil,
        animation: Animation = .spring(response: 0.34 * slowmo, dampingFraction: 0.86)
    ) {
        releaseNumbers()
        captureListNumbers()
        // Grow the window first (it's transparent), shrink it only once the
        // shape has finished, so the window edge never cuts the animation.
        let back = back ?? state.back
        let footer = back && HomeLayout.gearInFooter ? HomeLayout.gearHeight + HomeLayout.spacing : 0
        setFrame(contentHeight: max(content.height + footer, state.content.height + state.footer))
        withAnimation(animation) {
            state.content = content
            state.back = back
        }
        if case .composer = content {
            // From the overview: its Esc capture would swallow the field's.
            Trigger.captureEscape(nil)
            focusComposer()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 * slowmo) { [weak self] in
            // Whatever is showing by then: a stack may have changed again.
            guard let self, self.state.open, self.state.content.key == content.key else { return }
            self.setFrame(contentHeight: self.state.content.height + self.state.footer)
        }
    }

    /// Resizes the panel in place, keeping it pinned to the top of its screen.
    private func setFrame(contentHeight: CGFloat) {
        let height = state.notch.height + contentHeight + shadowRoom
        var frame = panel.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }

    private func releaseNumbers() {
        guard state.keyboard else { return }
        state.keyboard = false
        Trigger.captureNumbers(nil)
    }

    private func close() {
        guard state.open else { return }
        if listNumbers {
            listNumbers = false
            Trigger.captureNumbers(nil)
        }
        let composing = if case .composer = state.content { true } else { false }
        if composing {
            composer.composer.close()
            panel.takesKeyboard = false
        }
        releaseNumbers()
        state.armed = false
        state.back = false
        expandTimer?.cancel()
        bannerHovered = false
        Trigger.captureEscape(nil)
        Trigger.captureList(nil)
        dismissTimer?.cancel()
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        withAnimation(.easeIn(duration: 0.12 * slowmo)) { state.showContent = false }
        withAnimation(.spring(response: 0.28 * slowmo, dampingFraction: 1)) { state.open = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32 * slowmo) { [weak self] in
            guard let self, !self.state.open else { return }
            self.busy = false
            // Ordering out hands the keyboard back to the app you were in.
            if composing || !self.wingsVisible { self.panel.orderOut(nil) }
            if self.wingsVisible { self.showLive() }
            if let panel = self.requested {
                self.requested = nil
                self.show(panel)
            } else {
                // Leave a beat between messages so each one reads as new.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.showNext() }
            }
        }
    }

    // MARK: Live indicator

    /// Shows, updates or hides the wings beside the notch as agents start,
    /// wait and finish, and as Spotify plays and stops. While a panel or
    /// banner is up, close() settles it.
    private func updateLive() {
        let needs = watcher.waiting.filter { $0.needsInput || $0.reason == "failed" }.count
        let done = watcher.waiting.count - needs
        // Watching something full screen: nothing beside the notch.
        let quiet = fullScreen.active
        let counts = quiet || watcher.running.isEmpty && watcher.waiting.isEmpty
            ? nil : LiveCounts(running: watcher.running.count, needs: needs, done: done)
        let music = !quiet && player.playing
        let room = music ? LiveLayout.artistRoom(player.artist) : 0
        guard counts != state.live || music != state.music || room != state.artistRoom else { return }
        let appearing = !wingsVisible
        // The artist's name widens the right wing: the window grows before
        // it does, and shrinks only once it has closed back up.
        let widening = room > state.artistRoom, narrowing = room < state.artistRoom
        if !busy, appearing || widening, counts != nil || music { showLive(artistRoom: room) }
        withAnimation(.spring(response: 0.34 * slowmo, dampingFraction: 0.82)) {
            state.live = counts
            state.music = music
            state.artistRoom = room
        }
        if !busy, !wingsVisible {
            hideWingsIfIdle()
        } else if narrowing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 * slowmo) { [weak self] in
                guard let self, !self.busy, !self.state.open, self.wingsVisible else { return }
                self.showLive()
            }
        }
    }

    private var wingsVisible: Bool { state.live != nil || state.device != nil || state.music }

    /// Screens changed. An open island closes (close() re-parks the wings);
    /// parked wings move now, and again once the displays have settled.
    private func screensChanged() {
        if state.open { close(); return }
        guard !busy, wingsVisible else { return }
        showLive()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !self.busy, !self.state.open, self.wingsVisible else { return }
            self.showLive()
        }
    }

    private func hideWingsIfIdle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * slowmo) { [weak self] in
            guard let self, !self.busy, !self.wingsVisible else { return }
            self.panel.orderOut(nil)
        }
    }

    // MARK: Devices

    /// Headphones connected: show them in the wings with their battery for a
    /// few seconds, iOS-style, with a sound. Skipped while the island is open.
    private func showDevice(_ device: ConnectedDevice) {
        guard !busy else { return }
        playDeviceSound(for: device)
        if !wingsVisible { showLive() }
        withAnimation(.spring(response: 0.34 * slowmo, dampingFraction: 0.78)) { state.device = device }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.state.device?.name == device.name else { return }
            withAnimation(.spring(response: 0.34 * slowmo, dampingFraction: 0.86)) { self.state.device = nil }
            if !self.busy, !self.wingsVisible { self.hideWingsIfIdle() }
        }
    }

    /// AirPods and Beats play Apple's chime themselves, in your ears, as they
    /// connect; a second sound would land on top of it. Others get "Tink".
    private func playDeviceSound(for device: ConnectedDevice) {
        let apple = device.symbol.hasPrefix("airpods") || device.symbol.hasPrefix("beats")
        guard let sound = Config.shared.deviceSound ?? (apple ? nil : "Tink") else { return }
        let path = (sound as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: path) {
            NSSound(contentsOfFile: path, byReference: true)?.play()
        } else {
            NSSound(named: sound)?.play()
        }
    }

    /// Parks the closed island on the notch screen, sized to the wings.
    private func showLive(artistRoom: CGFloat? = nil) {
        guard let screen = NSScreen.screens.first(where: { $0.auxiliaryTopLeftArea != nil }) ?? NSScreen.main
        else { return }
        state.notch = notchSize(of: screen)
        // Centred on the notch like every other shape of the island, so as
        // wide on the left as the artist's name makes the right wing; the
        // left of it is empty and lets clicks through.
        let width = state.notch.width + (LiveLayout.wing + (artistRoom ?? state.artistRoom)) * 2
        let height = state.liveHeight
        panel.setFrame(
            NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height),
            display: true)
        panel.orderFrontRegardless()
    }

    /// The notch's size, or a zero-height sliver on screens without one so the
    /// island still grows out of the top edge.
    private func notchSize(of screen: NSScreen) -> CGSize {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            return CGSize(width: 200, height: 0)
        }
        return CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
    }

    // MARK: Command bar

    /// The panel takes the keyboard without activating Island, so the app
    /// you're in stays frontmost and Hex can paste into the field.
    private func focusComposer() {
        if panel.isKeyWindow { return }
        panel.takesKeyboard = true
        panel.makeKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, let host = self.panel.contentView else { return }
            // Already typing: making it first responder again would select all, and the next key would replace it.
            if let field = Self.firstField(in: host), field.currentEditor() == nil {
                self.panel.makeFirstResponder(field)
                (field.currentEditor() as? NSTextView)?.insertionPointColor = .white
            }
            log("composer open: key \(self.panel.isKeyWindow), Island active \(NSApp.isActive), frontmost \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")")
        }
    }

    private static func firstField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for sub in view.subviews { if let f = firstField(in: sub) { return f } }
        return nil
    }

    private func resizeComposer() {
        guard state.open, case .composer = state.content else { return }
        morph(to: .composer(height: ComposerLayout.height(composer.composer)),
              animation: .spring(response: 0.26 * slowmo, dampingFraction: 0.9))
    }

    private func composerDid(_ effects: [Composer.Effect]) {
        for effect in effects {
            switch effect {
            case .send(let target, let text): send(text, to: target)
            case .persistLastTarget(let target):
                Config.shared.composerLastTarget = target.stored
                Config.shared.save()
            case .close: close()
            }
        }
    }

    /// Sends in the background; only a failure (or a ChatGPT reply) comes back as a banner.
    private func send(_ text: String, to target: Target) {
        let name = composer.name(of: target)
        let destination: Destination
        switch target {
        case .t3(let root):
            destination = T3Destination(root: root)
        case .grok(let id):
            // Only bots Grok Bot knows: an unknown id would make it open on nothing.
            guard composer.bot(id) != nil else {
                deliver(failure(name, "Grok Bot has no bot with id \(id.prefix(8))"))
                return
            }
            destination = GrokDestination(agent: id, name: name)
        case .chatgpt:
            let profiles = HeliumProfiles.list()
            guard let profile = Config.shared.chatgptHeliumProfile.flatMap({ dir in profiles.first { $0.directory == dir } })
                ?? HeliumProfiles.defaultProfile(in: profiles)
            else {
                deliver(failure(name, "Choose a Helium profile in Island's settings"))
                return
            }
            // One tab, so one chat at a time: the next send waits for this reply.
            let chat = ChatGPTDestination(profile: profile.directory, profileName: profile.name) { [weak self] pid, tab in
                guard let done = ChatGPTReply.wait(pid: pid, tab: tab) else { return }
                DispatchQueue.main.async { self?.deliver(Self.chatGPTMessage(done.reply, pid: pid, tab: tab, url: done.url)) }
            }
            run(chat, text: text, target: target, name: name, on: chatQueue)
            return
        }
        run(destination, text: text, target: target, name: name, on: .global(qos: .userInitiated))
    }

    private let chatQueue = DispatchQueue(label: "island.chatgpt")

    /// You switched to Helium: if ChatGPT is in use and Island's tab is
    /// missing, add it now, while Helium is in front anyway.
    private func heliumActivated() {
        guard ChatGPTTab.wanted else { return }
        let profiles = HeliumProfiles.list()
        guard let profile = Config.shared.chatgptHeliumProfile.flatMap({ dir in profiles.first { $0.directory == dir } })
            ?? HeliumProfiles.defaultProfile(in: profiles) else { return }
        chatQueue.asyncAfter(deadline: .now() + 0.5) {
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ChatGPTDestination.heliumID,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == Helium.userPID()
            else { return }
            ChatGPTDestination.addTab(profile: profile.directory)
        }
    }

    private func run(_ destination: Destination, text: String, target: Target, name: String, on queue: DispatchQueue) {
        queue.async { [weak self] in
            do {
                try destination.send(text)
            } catch {
                log("send to \(target.stored) failed: \(error.localizedDescription)")
                DispatchQueue.main.async { self?.deliver(Self.failureMessage(name, error.localizedDescription)) }
            }
        }
    }

    private func failure(_ name: String, _ reason: String) -> Message { Self.failureMessage(name, reason) }

    static func failureMessage(_ name: String, _ reason: String) -> Message {
        Message(title: "Couldn't send to \(name)", body: reason,
                icon: "exclamationmark.triangle.fill", color: "orange", seconds: 12)
    }

    static func chatGPTMessage(_ reply: String, pid: pid_t, tab: String, url: String) -> Message {
        var m = Message(title: "ChatGPT")
        m.body = reply.split(whereSeparator: \.isNewline).joined(separator: " ")
        m.source = "Helium"
        if let path = TargetIcon.chatgptPath { m.image = "app:" + path } else { m.icon = "bubble.left.fill" }
        m.heliumTab = "\(pid):\(tab)|\(url)"
        return m
    }

    // MARK: Grok banners

    private func pollGrok() {
        guard !Screens.away else { return }
        grokQueue.async { [weak self] in
            guard let self else { return }
            let events = self.grok.poll()
            let bots = self.grok.bots
            DispatchQueue.main.async {
                if bots != self.composer.grokBots {
                    self.composer.grokBots = bots
                    self.updateComposerBots()
                }
                for event in events { self.deliver(Self.grokMessage(event)) }
            }
        }
    }

    /// The picker's bots: the ones chosen in settings, or the main bot.
    private func updateComposerBots() {
        let bots = composer.grokBots
        let chosen = Config.shared.composerGrokBots ?? GrokWatch.mainBot(in: bots).map { [$0.id] } ?? []
        composer.composer.bots = bots.filter { chosen.contains($0.id) }.map { Composer.Bot(id: $0.id, name: $0.name) }
    }

    static func grokMessage(_ event: GrokEvent) -> Message {
        let bot = event.bot
        var m = Message(title: event.kind == .needsYou ? "\(bot.name) needs you" : bot.name)
        m.body = bot.lastText.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
        m.source = "Grok"
        if let path = TargetIcon.avatarPath(shape: bot.avatarShape, color: bot.avatarColor) { m.image = path }
        m.open = "grokbot://app/v1/agent?id=\(bot.id)"
        if event.kind == .needsYou { m.sound = "Glass" }
        return m
    }
}

/// What checkHover() last looked at.
private struct HoverTick: Equatable {
    var mouse: NSPoint
    var buttons: Int
    var open: Bool
    var busy: Bool
    var pinned: Bool
    var wings: Bool
}

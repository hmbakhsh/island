import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

/// Something sound can come out of or go into.
struct AudioDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let symbol: String
    /// For Bluetooth devices, their address as IOBluetooth writes it
    /// ("70-ae-2a-83-7c-c9"), to find their battery.
    let address: String?
}

/// The Mac's volume and its output and input devices, through CoreAudio.
/// CoreAudio says when any of it changes, so nothing here polls.
final class Sound: ObservableObject {
    @Published private(set) var outputs: [AudioDevice] = []
    @Published private(set) var inputs: [AudioDevice] = []
    @Published private(set) var output: AudioDeviceID?
    @Published private(set) var input: AudioDeviceID?
    /// 0...1, of the current output.
    @Published private(set) var volume: Double = 0
    @Published private(set) var muted = false
    /// False for outputs with no volume of their own (most HDMI displays).
    @Published private(set) var adjustable = false
    /// The number of devices changed: the open panel needs another height.
    var onLayout: (() -> Void)?

    /// The output whose volume and mute are being listened to.
    private var watched: AudioDeviceID?
    private var levelListener: AudioObjectPropertyListenerBlock?
    /// While the slider is dragged, CoreAudio's echoes lag behind it.
    private var lastSet = Date.distantPast
    /// What the system's volume keys move by.
    private static let step = 1.0 / 16

    var current: AudioDevice? { outputs.first { $0.id == output } }

    init() {
        for selector in [
            kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
        ] {
            var address = Audio.address(selector)
            AudioObjectAddPropertyListenerBlock(Audio.system, &address, .main) { [weak self] _, _ in self?.reload() }
        }
        reload()
    }

    func reload() {
        let ids = Audio.devices()
        let outputs = ids.compactMap { Audio.device($0, scope: kAudioObjectPropertyScopeOutput) }
        let inputs = ids.compactMap { Audio.device($0, scope: kAudioObjectPropertyScopeInput) }
        let output = Audio.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        let input = Audio.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        let layout = outputs.count != self.outputs.count || inputs.count != self.inputs.count
        // Only what changed, so an unrelated device coming or going redraws nothing.
        if outputs != self.outputs { self.outputs = outputs }
        if inputs != self.inputs { self.inputs = inputs }
        if output != self.output { self.output = output }
        if input != self.input { self.input = input }
        watch(output)
        readLevel()
        if layout { onLayout?() }
    }

    func setVolume(_ value: Double) {
        guard let output, adjustable else { return }
        let value = min(max(value, 0), 1)
        volume = value
        lastSet = Date()
        Audio.set(output, Audio.virtualVolume, kAudioObjectPropertyScopeOutput, Float32(value))
        // Like the volume keys: turning it up unmutes.
        if muted, value > 0 { setMuted(false) }
    }

    /// One press of a volume key, up (1) or down (-1).
    func step(_ direction: Int) {
        setVolume(((volume / Self.step).rounded() + Double(direction)) * Self.step)
    }

    func setMuted(_ on: Bool) {
        guard let output else { return }
        if Audio.set(output, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, UInt32(on ? 1 : 0)) { muted = on }
    }

    func setOutput(_ id: AudioDeviceID) {
        Audio.set(Audio.system, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, id)
        // Alerts follow, as they do when you pick an output in Control Center.
        Audio.set(Audio.system, kAudioHardwarePropertyDefaultSystemOutputDevice, kAudioObjectPropertyScopeGlobal, id)
        reload()
    }

    func setInput(_ id: AudioDeviceID) {
        Audio.set(Audio.system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, id)
        reload()
    }

    /// Listens to the current output's volume and mute, moving when the output does.
    private func watch(_ device: AudioDeviceID?) {
        guard device != watched else { return }
        let selectors = [(Audio.virtualVolume, kAudioObjectPropertyScopeOutput), (kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)]
        if let watched, let levelListener {
            for (selector, scope) in selectors {
                var address = Audio.address(selector, scope)
                AudioObjectRemovePropertyListenerBlock(watched, &address, .main, levelListener)
            }
        }
        watched = device
        levelListener = nil
        guard let device else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readLevel() }
        levelListener = listener
        for (selector, scope) in selectors {
            var address = Audio.address(selector, scope)
            AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
        }
    }

    private func readLevel() {
        guard let output else {
            if adjustable { adjustable = false }
            return
        }
        let level = Audio.get(output, Audio.virtualVolume, kAudioObjectPropertyScopeOutput, as: Float32(0))
        let adjustable = level != nil && Audio.settable(output, Audio.virtualVolume, kAudioObjectPropertyScopeOutput)
        if adjustable != self.adjustable { self.adjustable = adjustable }
        if let level, Date().timeIntervalSince(lastSet) > 0.3, abs(Double(level) - volume) > 0.001 { volume = Double(level) }
        let muted = Audio.get(output, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, as: UInt32(0)) == 1
        if muted != self.muted { self.muted = muted }
    }
}

/// CoreAudio's property calls, typed.
private enum Audio {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    /// The volume the menu bar slider moves: one value however many channels the device has.
    static let virtualVolume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    static func address(
        _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func get<T>(
        _ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, as initial: T
    ) -> T? {
        var address = address(selector, scope)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    static func set<T>(
        _ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: T
    ) -> Bool {
        var address = address(selector, scope)
        var value = value
        let status = AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
        if status != noErr { log("sound: setting \(selector) on \(id) failed: \(status)") }
        return status == noErr
    }

    static func settable(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> Bool {
        var address = address(selector, scope)
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        get(id, selector, as: nil as Unmanaged<CFString>?)??.takeRetainedValue() as String?
    }

    static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        get(system, selector, as: AudioDeviceID(0)).flatMap { $0 == 0 ? nil : $0 }
    }

    static func devices() -> [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    /// The device as an output or an input, nil when it isn't one you can pick.
    static func device(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> AudioDevice? {
        var streams = address(kAudioDevicePropertyStreams, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == noErr, size > 0,
              get(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope, as: UInt32(1)) != 0,
              let name = string(id, kAudioObjectPropertyName)
        else { return nil }
        let transport = get(id, kAudioDevicePropertyTransportType, as: UInt32(0)) ?? 0
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        // A Bluetooth device's UID starts with its address: "70-AE-2A-83-7C-C9:output".
        let address = bluetooth
            ? string(id, kAudioDevicePropertyDeviceUID)?.split(separator: ":").first.map { $0.lowercased() } : nil
        return AudioDevice(
            id: id, name: name, symbol: symbol(id, name: name, transport: transport, scope: scope), address: address)
    }

    private static func symbol(
        _ id: AudioDeviceID, name: String, transport: UInt32, scope: AudioObjectPropertyScope
    ) -> String {
        let input = scope == kAudioObjectPropertyScopeInput
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return DeviceWatcher.symbol(for: name)
        case kAudioDeviceTransportTypeBuiltIn:
            if input { return "mic.fill" }
            // The headphone jack is the built-in device with another source selected.
            let source = get(id, kAudioDevicePropertyDataSource, scope, as: UInt32(0))
            return source == 0x6864_706E /* 'hdpn' */ ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeThunderbolt:
            return "display"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless:
            return "iphone"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate:
            return "waveform"
        default:
            return input ? "mic.fill" : "hifispeaker.fill"
        }
    }
}

// MARK: - Sound panel

enum SoundLayout {
    static let rowHeight: CGFloat = 36
    static let sliderHeight: CGFloat = 40
    /// Most devices listed each way; a Mac rarely has more.
    static let maxRows = 5

    static func height(_ sound: Sound) -> CGFloat {
        let outputs = min(sound.outputs.count, maxRows), inputs = min(sound.inputs.count, maxRows)
        return 8 + SectionHeader.height + sliderHeight
            + (outputs > 0 ? SectionHeader.height + CGFloat(outputs) * rowHeight : 0)
            + (inputs > 0 ? SectionHeader.height + CGFloat(inputs) * rowHeight : 0) + 14
    }
}

/// The volume, then where sound goes and where it comes from. Tap or ⏎ picks
/// a device; ← → move the volume while the list has the keyboard.
struct SoundView: View {
    @ObservedObject var sound: Sound
    @ObservedObject var bluetooth: Bluetooth
    let selected: String?
    /// "out:<id>" or "in:<id>".
    let onPick: (String) -> Void

    static func order(_ sound: Sound) -> [String] {
        sound.outputs.prefix(SoundLayout.maxRows).map { "out:\($0.id)" }
            + sound.inputs.prefix(SoundLayout.maxRows).map { "in:\($0.id)" }
    }

    var body: some View {
        let outputs = Array(sound.outputs.prefix(SoundLayout.maxRows))
        let inputs = Array(sound.inputs.prefix(SoundLayout.maxRows))
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(text: "Sound")
            VolumeSlider(sound: sound)
                .padding(.horizontal, 8)
                .frame(height: SoundLayout.sliderHeight)
            if !outputs.isEmpty { SectionHeader(text: "Output") }
            ForEach(Array(outputs.enumerated()), id: \.element.id) { i, device in
                row(device, id: "out:\(device.id)", index: i, on: device.id == sound.output)
            }
            if !inputs.isEmpty { SectionHeader(text: "Input") }
            ForEach(Array(inputs.enumerated()), id: \.element.id) { i, device in
                row(device, id: "in:\(device.id)", index: outputs.count + i, on: device.id == sound.input)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func row(_ device: AudioDevice, id: String, index: Int, on: Bool) -> some View {
        PickRow(
            symbol: device.symbol, tint: Color(nsColor: .systemPink), name: device.name,
            detail: bluetooth.device(address: device.address)?.battery?.text,
            key: selected != nil && index < 9 ? index + 1 : nil,
            on: on, selected: selected == id, accessory: on ? .check : .none
        ) { onPick(id) }
        .frame(height: SoundLayout.rowHeight)
    }
}

/// Mute button, a track to drag, and the level as a number.
private struct VolumeSlider: View {
    @ObservedObject var sound: Sound

    var body: some View {
        let level = sound.muted ? 0 : sound.volume
        HStack(spacing: 10) {
            Button { sound.setMuted(!sound.muted) } label: {
                Image(systemName: symbol(level))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(sound.muted ? 0.5 : 1))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(Color.white.opacity(sound.adjustable ? 1 : 0.3))
                        .frame(width: max(geo.size.width * level, level > 0 ? 8 : 0))
                }
                .frame(height: 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    sound.setVolume(drag.location.x / geo.size.width)
                })
            }
            .frame(height: 24)
            Text(sound.adjustable ? sound.muted ? "Muted" : "\(Int((sound.volume * 100).rounded()))%" : "Fixed")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func symbol(_ level: Double) -> String {
        if sound.muted || level == 0 { return "speaker.slash.fill" }
        return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}

// MARK: - Shared rows

/// An SF Symbol, or the Bluetooth rune, which SF Symbols doesn't have.
struct Glyph: View {
    static let bluetooth = "bluetooth"
    let symbol: String
    var size: CGFloat = 11

    var body: some View {
        if symbol == Self.bluetooth {
            BluetoothRune()
                .stroke(style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.62, height: size * 1.1)
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
        }
    }
}

private struct BluetoothRune: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: point(0, 0.27))
        path.addLine(to: point(1, 0.73))
        path.addLine(to: point(0.5, 1))
        path.addLine(to: point(0.5, 0))
        path.addLine(to: point(1, 0.27))
        path.addLine(to: point(0, 0.73))
        return path
    }
}

/// A row in the Sound and Bluetooth panels: icon, name, a dim detail, and
/// what it's doing on the right.
struct PickRow: View {
    enum Accessory: Equatable { case none, check, working, toggle(Bool) }

    let symbol: String
    let tint: Color
    let name: String
    var detail: String? = nil
    let key: Int?
    /// Lit: the device in use, or one that's connected.
    let on: Bool
    let selected: Bool
    var accessory = Accessory.none
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Glyph(symbol: symbol)
                .foregroundStyle(on ? .white : .white.opacity(0.6))
                .frame(width: 24, height: 24)
                .background(Circle().fill(on ? tint : Color.white.opacity(0.08)))
            Text(name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let detail {
                Text(detail)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .fixedSize()
            }
            switch accessory {
            case .none: EmptyView()
            case .check:
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.7))
            case .working: Spinner(size: 12)
            case .toggle(let isOn): Switch(on: isOn, tint: tint)
            }
            if let key {
                Text("\(key)")
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 17, height: 17)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.12)))
            }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(selected ? 0.12 : hovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture(perform: action)
    }
}

private struct Switch: View {
    let on: Bool
    let tint: Color

    var body: some View {
        Capsule()
            .fill(on ? tint : Color.white.opacity(0.18))
            .frame(width: 30, height: 18)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(Color.white).frame(width: 14, height: 14).padding(2)
            }
            .animation(.easeOut(duration: 0.15), value: on)
    }
}

import AppKit
import IOBluetooth
import SwiftUI

// What System Settings' Bluetooth switch calls. Not in IOBluetooth's headers,
// but exported, and the usual way to do this (blueutil uses the same pair).
@_silgen_name("IOBluetoothPreferenceGetControllerPowerState")
private func bluetoothPowerState() -> Int32
@_silgen_name("IOBluetoothPreferenceSetControllerPowerState")
private func setBluetoothPowerState(_ state: Int32)

/// Charge in percent, as far as the device reports it.
struct Battery: Equatable {
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var single: Int?

    /// "L 66%  R 48%" for buds, "82%" for anything with one battery.
    var text: String? {
        let buds = [left.map { "L \($0)%" }, right.map { "R \($0)%" }, caseLevel.map { "Case \($0)%" }].compactMap { $0 }
        if !buds.isEmpty { return buds.joined(separator: "  ") }
        return single.map { "\($0)%" }
    }
}

struct BluetoothDevice: Identifiable, Equatable {
    /// Its address, "70-ae-2a-83-7c-c9".
    let id: String
    let name: String
    let symbol: String
    var connected: Bool
    var battery: Battery?
}

/// Bluetooth's power switch and the paired devices, through IOBluetooth:
/// connect and disconnect them, and read the battery of the ones that say.
final class Bluetooth: ObservableObject {
    @Published private(set) var powered = false
    /// Paired devices, connected ones first.
    @Published private(set) var devices: [BluetoothDevice] = []
    /// Addresses being connected or disconnected.
    @Published private(set) var busy = Set<String>()
    /// The number of rows changed: the open panel needs another height.
    var onLayout: (() -> Void)?
    /// A device that wouldn't connect, by name.
    var onFailure: ((String) -> Void)?

    /// The switch was just flipped: show that until the controller catches up.
    private var wanted: (on: Bool, until: Date)?
    /// openConnection() blocks until the device answers or gives up.
    private let queue = DispatchQueue(label: "dev.notchisland.bluetooth")

    var connected: [BluetoothDevice] { devices.filter(\.connected) }

    func device(address: String?) -> BluetoothDevice? {
        address.flatMap { address in devices.first { $0.id == address } }
    }

    /// Call on the main thread, like everything in IOBluetooth.
    func reload() {
        var powered = bluetoothPowerState() == 1
        if let wanted {
            if powered == wanted.on || Date() > wanted.until { self.wanted = nil } else { powered = wanted.on }
        }
        let paired = powered ? IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] : []
        let devices = paired.compactMap(Self.describe).sorted {
            ($0.connected ? 0 : 1, $0.name.lowercased()) < ($1.connected ? 0 : 1, $1.name.lowercased())
        }
        let layout = powered != self.powered || devices.count != self.devices.count
        if powered != self.powered { self.powered = powered }
        if devices != self.devices { self.devices = devices }
        if layout { onLayout?() }
    }

    func setPower(_ on: Bool) {
        setBluetoothPowerState(on ? 1 : 0)
        log("bluetooth: \(on ? "on" : "off")")
        wanted = (on, Date().addingTimeInterval(3))
        reload()
        // The controller takes a moment, and devices reconnect after that.
        for delay in [0.4, 1.5, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.reload() }
        }
    }

    /// Connects a device that isn't, disconnects one that is.
    func toggle(_ id: String) {
        guard let device = device(address: id) else { return }
        setConnected(!device.connected, id)
    }

    func setConnected(_ connect: Bool, _ id: String) {
        guard let device = device(address: id), device.connected != connect, !busy.contains(id) else { return }
        busy.insert(id)
        queue.async { [weak self] in
            let status = IOBluetoothDevice(addressString: id).map { connect ? $0.openConnection() : $0.closeConnection() }
            log("bluetooth: \(connect ? "connect" : "disconnect") \(device.name): \(status.map { String($0, radix: 16) } ?? "no device")")
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy.remove(id)
                self.reload()
                if connect, status != kIOReturnSuccess { self.onFailure?(device.name) }
                // Audio devices finish connecting, and report battery, a little later.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.reload() }
            }
        }
    }

    private static func describe(_ device: IOBluetoothDevice) -> BluetoothDevice? {
        guard let id = device.addressString, let name = device.name, !name.isEmpty else { return nil }
        let connected = device.isConnected()
        return BluetoothDevice(
            id: id.lowercased(), name: name, symbol: symbol(for: device, name: name), connected: connected,
            battery: connected ? battery(of: device) : nil)
    }

    /// IOBluetooth keeps these for Apple's headphones, keyboards and mice but
    /// doesn't declare them, so they're read by name and skipped if they go.
    private static func battery(of device: IOBluetoothDevice) -> Battery? {
        func percent(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)), let value = device.value(forKey: key) as? Int,
                  (1...100).contains(value) else { return nil }
            return value
        }
        let battery = Battery(
            left: percent("batteryPercentLeft"), right: percent("batteryPercentRight"),
            caseLevel: percent("batteryPercentCase"),
            single: percent("batteryPercentSingle") ?? percent("batteryPercentCombined"))
        return battery.text == nil ? nil : battery
    }

    private static func symbol(for device: IOBluetoothDevice, name: String) -> String {
        let n = name.lowercased()
        let major = device.deviceClassMajor
        if major == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) || n.contains("airpods") || n.contains("beats") {
            return n.contains("speaker") || n.contains("homepod") ? "hifispeaker.fill" : DeviceWatcher.symbol(for: name)
        }
        if n.contains("keyboard") { return "keyboard.fill" }
        if n.contains("mouse") { return "computermouse.fill" }
        if n.contains("trackpad") { return "hand.point.up.left.fill" }
        if n.contains("watch") { return "applewatch" }
        if n.contains("ipad") { return "ipad" }
        if n.contains("iphone") || major == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorPhone) { return "iphone" }
        if n.contains("controller") || n.contains("dualsense") || n.contains("dualshock") || n.contains("xbox")
            || n.contains("joy-con") || n.contains("gamepad") {
            return "gamecontroller.fill"
        }
        if major == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorComputer) { return "laptopcomputer" }
        if major == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorPeripheral) {
            // Bit 4 of the minor class: a keyboard. Bit 5: something that points.
            let minor = device.deviceClassMinor
            if minor & 0x10 != 0 { return "keyboard.fill" }
            if minor & 0x20 != 0 { return "computermouse.fill" }
        }
        return Glyph.bluetooth
    }
}

// MARK: - Bluetooth panel

enum BluetoothLayout {
    static let rowHeight: CGFloat = 36
    static let maxRows = 8

    static func height(_ bluetooth: Bluetooth) -> CGFloat {
        let devices = bluetooth.powered ? min(bluetooth.devices.count, maxRows) : 0
        return 8 + SectionHeader.height + rowHeight
            + (devices > 0 ? SectionHeader.height + CGFloat(devices) * rowHeight : 0) + 14
    }
}

/// The power switch, then every paired device. Tap or ⏎ flips the switch, or
/// connects or disconnects the device.
struct BluetoothView: View {
    @ObservedObject var bluetooth: Bluetooth
    let selected: String?
    /// `power`, or a device's address.
    let onPick: (String) -> Void

    static let power = "power"
    private static let tint = Color(nsColor: .systemBlue)

    static func order(_ bluetooth: Bluetooth) -> [String] {
        [power] + (bluetooth.powered ? bluetooth.devices.prefix(BluetoothLayout.maxRows).map(\.id) : [])
    }

    var body: some View {
        let devices = bluetooth.powered ? Array(bluetooth.devices.prefix(BluetoothLayout.maxRows)) : []
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(text: "Bluetooth")
            PickRow(
                symbol: Glyph.bluetooth, tint: Self.tint, name: "Bluetooth", key: key(0),
                on: bluetooth.powered, selected: selected == Self.power, accessory: .toggle(bluetooth.powered)
            ) { onPick(Self.power) }
            .frame(height: BluetoothLayout.rowHeight)
            if !devices.isEmpty { SectionHeader(text: "Devices") }
            ForEach(Array(devices.enumerated()), id: \.element.id) { i, device in
                let working = bluetooth.busy.contains(device.id)
                PickRow(
                    symbol: device.symbol, tint: Self.tint, name: device.name,
                    detail: working ? nil : device.connected ? device.battery?.text ?? "Connected" : nil,
                    key: key(i + 1), on: device.connected, selected: selected == device.id,
                    accessory: working ? .working : .none
                ) { onPick(device.id) }
                .frame(height: BluetoothLayout.rowHeight)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        // Devices come and go on their own while this is open.
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in bluetooth.reload() }
    }

    /// 1–9 beside the rows while the list has the keyboard.
    private func key(_ index: Int) -> Int? {
        selected != nil && index < 9 ? index + 1 : nil
    }
}

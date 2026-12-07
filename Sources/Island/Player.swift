import AppKit
import SwiftUI

let spotifyName = Notification.Name("com.spotify.client.PlaybackStateChanged")

final class Player: ObservableObject {
    @Published var title = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var running = false
    @Published var duration: Double = 0
    @Published var shuffling = false
    @Published var repeating = false
    @Published var artwork: NSImage?
    @Published var tint = Color.white
    private var position: Double = 0
    private var positionAt = Date()
    private var artURL = ""

    func position(at date: Date) -> Double {
        let p = playing ? position + date.timeIntervalSince(positionAt) : position
        return min(max(p, 0), duration)
    }

    /// Asks Spotify for its state off the main thread (it takes ~0.1s), so
    /// panels can open straight away and fill in when the answer arrives.
    func refresh() {
        running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
        guard running else {
            playing = false
            return
        }
        scripts.async {
            let output = Self.run("""
                tell application "Spotify"
                  if player state is stopped then return "stopped"
                  set t to current track
                  return (player state as text) & tab & name of t & tab & artist of t & tab & artwork url of t ¬
                    & tab & (duration of t as text) & tab & (player position as text) ¬
                    & tab & (shuffling as text) & tab & (repeating as text)
                end tell
                """)
            DispatchQueue.main.async { self.apply(output.components(separatedBy: "\t")) }
        }
    }

    private func apply(_ fields: [String]) {
        guard fields.count == 8 else {
            playing = false
            return
        }
        playing = fields[0] == "playing"
        title = fields[1]
        artist = fields[2]
        duration = (Double(fields[4]) ?? 0) / 1000
        position = Double(fields[5].replacingOccurrences(of: ",", with: ".")) ?? 0
        positionAt = Date()
        shuffling = fields[6] == "true"
        repeating = fields[7] == "true"
        if fields[3] != artURL {
            artURL = fields[3]
            loadArtwork(fields[3])
        }
    }

    func send(_ command: String) {
        // Flip the button now rather than after Spotify answers.
        if command == "playpause" { playing.toggle() }
        scripts.async {
            Self.run("tell application \"Spotify\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.refresh() }
        }
    }

    // Both flip now rather than after Spotify answers, like play/pause.
    func toggleShuffle() {
        shuffling.toggle()
        send("set shuffling to \(shuffling)")
    }

    func toggleRepeat() {
        repeating.toggle()
        send("set repeating to \(repeating)")
    }

    func seek(to seconds: Double) {
        send("set player position to \(Int(seconds))")
    }

    /// One script at a time, off the main thread. NSAppleScript is main-thread
    /// only, so this shells out to osascript instead.
    private let scripts = DispatchQueue(label: "dev.notchisland.spotify")

    @discardableResult
    private static func run(_ source: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    private func loadArtwork(_ string: String) {
        guard let url = URL(string: string) else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let image = NSImage(data: data) else { return }
            let tint = accentColor(of: image)
            DispatchQueue.main.async {
                self.artwork = image
                self.tint = tint
            }
        }.resume()
    }
}

/// The cover's average colour, lifted so it reads on black.
func accentColor(of image: NSImage) -> Color {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
    var pixel = [UInt8](repeating: 0, count: 4)
    pixel.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(
            data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    let avg = NSColor(
        red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    return Color(nsColor: NSColor(
        hue: avg.hueComponent,
        saturation: min(1, avg.saturationComponent * 1.4 + 0.1),
        brightness: max(0.8, avg.brightnessComponent),
        alpha: 1))
}

import AppKit
import SwiftUI

/// What the live indicator beside the notch shows.
struct LiveCounts: Equatable {
    var running: Int
    /// Questions, approvals and failures.
    var needs: Int
    /// Finished since you last looked.
    var done: Int
}

enum LiveLayout {
    /// Width of each wing beside the notch.
    static let wing: CGFloat = 42
    /// The most room the artist's name gets in the right wing; longer names scroll.
    static let maxArtist: CGFloat = 64
    /// Between the artist's name and what's either side of it.
    static let artistGap: CGFloat = 6

    /// How much wider the right wing is for this artist's name.
    static func artistRoom(_ artist: String) -> CGFloat {
        artist.isEmpty ? 0 : min(Marquee.width(of: artist, weight: .medium), maxArtist) + artistGap * 2
    }
    /// Height on screens without a notch.
    static let minHeight: CGFloat = 26
}

/// The wings either side of the notch while agents are active: a spinner with
/// how many are working on the left, how many need you (or are done) on the right.
struct LiveWings: View {
    let counts: LiveCounts
    let notchWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                if counts.running > 0 {
                    Spinner()
                    Text("\(counts.running)")
                }
            }
            .frame(width: LiveLayout.wing)
            Spacer(minLength: notchWidth)
            Group {
                if counts.needs > 0 {
                    badge("\(counts.needs)", color: .orange)
                } else if counts.done > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                        Text("\(counts.done)")
                    }
                    .foregroundStyle(Color.green)
                }
            }
            .frame(width: LiveLayout.wing)
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold).monospacedDigit())
            .foregroundStyle(.black)
            .frame(minWidth: 18, minHeight: 18)
            .padding(.horizontal, 2)
            .background(Capsule().fill(color))
    }
}

/// A turning arc. Core Animation turns it in the render server, so a spinner
/// in the wings costs Island no work per frame (a SwiftUI TimelineView here
/// re-rendered the whole island 30 times a second for as long as agents ran).
struct Spinner: View {
    var size: CGFloat = 11

    var body: some View {
        if Shots.on {
            Circle().trim(from: 0, to: 0.7)
                .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .padding(0.9).frame(width: size, height: size)
        } else {
            TurningArc(size: size)
        }
    }
}

private struct TurningArc: NSViewRepresentable {
    let size: CGFloat

    func makeNSView(context: Context) -> SpinnerView { SpinnerView(size: size) }
    func updateNSView(_ view: SpinnerView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinnerView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class SpinnerView: NSView {
    private let arc = CAShapeLayer()

    init(size: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        let line: CGFloat = 1.8
        arc.frame = bounds
        arc.path = CGPath(ellipseIn: bounds.insetBy(dx: line / 2, dy: line / 2), transform: nil)
        arc.strokeEnd = 0.7
        arc.fillColor = nil
        arc.strokeColor = NSColor.white.withAlphaComponent(0.85).cgColor
        arc.lineWidth = line
        arc.lineCap = .round
        layer?.addSublayer(arc)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        arc.frame = bounds
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, arc.animation(forKey: "turn") == nil else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -2 * Double.pi  // clockwise
        turn.duration = 0.9
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        // Every frame the overlay changes is a WindowServer composite; left
        // alone this runs at 120 Hz on ProMotion screens. 30 is what it had.
        turn.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
        arc.add(turn, forKey: "turn")
    }
}

// MARK: - Agents panel

enum AgentsLayout {
    static let rowHeight: CGFloat = 46
    static let maxRows = 7

    static func height(sections: Int, rows: Int) -> CGFloat {
        guard rows > 0 else { return 8 + SectionHeader.height + rowHeight + 14 }
        return 8 + CGFloat(sections) * SectionHeader.height + CGFloat(min(rows, maxRows)) * rowHeight + 14
    }
}

/// Live list of T3 threads that need you, are working, or finished unread.
struct AgentsView: View {
    @ObservedObject var watcher: T3Watcher
    /// Highlighted with the arrow keys.
    let selected: String?
    let onOpen: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let groups = Self.groups(watcher)
            if groups.isEmpty {
                SectionHeader(text: "Agents")
                Text("No agents running")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.horizontal, 8)
                    .frame(height: AgentsLayout.rowHeight)
            }
            ForEach(groups, id: \.title) { group in
                SectionHeader(text: group.title, count: group.title == "Needs you" ? group.threads.count : nil)
                ForEach(group.threads) { thread in
                    AgentRow(thread: thread, selected: thread.id == selected) { onOpen(thread.id) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    /// Needs you, then working, then done; capped at maxRows overall.
    static func groups(_ watcher: T3Watcher) -> [(title: String, threads: [WaitingThread])] {
        let needs = watcher.waiting.filter { $0.needsInput || $0.reason == "failed" }
        // Everything that finished recently, unread first, as a checklist.
        let done = watcher.completed
            .filter { !needs.contains($0) }
            .sorted { ($0.unread ? 1 : 0, $0.since) > ($1.unread ? 1 : 0, $1.since) }
        var left = AgentsLayout.maxRows
        var out: [(String, [WaitingThread])] = []
        for (title, list) in [("Needs you", needs), ("Working", watcher.running), ("Done", done)] where !list.isEmpty && left > 0 {
            out.append((title, Array(list.prefix(left))))
            left -= min(list.count, left)
        }
        return out.map { (title: $0.0, threads: $0.1) }
    }

    /// Rows top to bottom, as the arrow keys walk them.
    static func order(_ watcher: T3Watcher) -> [String] {
        groups(watcher).flatMap { $0.threads.map(\.id) }
    }

    static func height(_ watcher: T3Watcher) -> CGFloat {
        let groups = groups(watcher)
        return AgentsLayout.height(sections: groups.count, rows: groups.reduce(0) { $0 + $1.threads.count })
    }
}

private struct AgentRow: View {
    let thread: WaitingThread
    let selected: Bool
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 10) {
                glyph.frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(thread.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(seen ? 0.55 : 1))
                    Text(detail(at: context.date))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: AgentsLayout.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(selected ? 0.12 : hovered ? 0.08 : 0)))
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .onTapGesture(perform: onOpen)
        }
    }

    /// A finished thread you've already opened: shown checked off.
    private var seen: Bool { thread.reason == "finished" && !thread.unread }

    @ViewBuilder private var glyph: some View {
        switch thread.reason {
        case "running": Spinner(size: 13)
        case "question": icon("questionmark.bubble.fill", .orange)
        case "approval": icon("hand.raised.fill", .orange)
        case "failed": icon("xmark.octagon.fill", .red)
        default:
            if thread.unread {
                icon("checkmark.circle.fill", .green)
            } else {
                icon("checkmark.circle", .white.opacity(0.35))
            }
        }
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
    }

    /// "pulse  Opus 5.5  4m 12s" while working; the status line otherwise.
    private func detail(at now: Date) -> String {
        let project = thread.project.isEmpty || thread.project == "No project" ? nil : thread.project
        guard thread.running else { return [project, thread.status].compactMap { $0 }.joined(separator: separator) }
        let elapsed = Int(now.timeIntervalSince(isoDate(thread.since)))
        let time = elapsed < 3600 ? String(format: "%dm %02ds", elapsed / 60, elapsed % 60)
            : "\(elapsed / 3600)h \(elapsed % 3600 / 60)m"
        return [project, prettyModel(thread.model), time].compactMap { $0 }.joined(separator: separator)
    }
}

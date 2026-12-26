// Island: a Dynamic Island-style panel that grows out of the notch.
//
//   Island                  run the background agent (started at login)
//   island TITLE [BODY] …   show a message (island is a symlink to Island;
//                           `notch`, its old name, still works)
//   island --inbox          open/close the inbox
//   island --spotify        open/close the Spotify player
//   island --calendar       open/close upcoming calendar events

import AppKit

let usage = """
    usage: island TITLE [BODY] [options]
           island --json '{"title": "…", "body": "…", …}'   (or --json - to read stdin)
           island --dismiss                                 hide the message on screen now
           island --inbox                                   open/close the inbox (history + waiting T3 threads)
           island --spotify                                 open/close the Spotify player
           island --calendar                                open/close upcoming calendar events
           island --home                                    open/close the overview (bind it to any key)
           island --agents                                  open/close the live list of T3 agents
           island --settings                                open the settings window
           island --focus list|off|NAME                     open the Focus list, turn Focus off, or turn a mode on
           island --appearance                              switch macOS light/dark
           island --audio                                   open/close volume, output and input
           island --volume 0-100|up|down|mute               set the volume
           island --output NAME                             send sound to that device
           island --bluetooth list|on|off|NAME              open the Bluetooth list, switch Bluetooth, or connect/disconnect a device
           island --composer                                open/close the command bar (Caps Lock then A)
           island --send chatgpt|t3:ROOT|grok:ID TEXT       send as the command bar would, without opening it
           island --preview-device "AirPods Pro"            preview the headphones-connected animation
           island --replay-notification                     show the latest mirrored (e.g. Slack) notification again
           island --version                                 print the installed version

    `notch` is the same command under its old name.

    History is kept in ~/.local/state/notch/history.jsonl (one JSON entry per line).

    Shows a message that drops out of the notch. Messages queue; each hides
    after a few seconds, pauses while hovered, and is dismissed on click.
    With the Caps Lock trigger on, Caps pins the banner on screen: ⏎ opens it,
    Esc dismisses it.

      -b, --body TEXT       second line, wraps to two lines
      -s, --source TEXT     small label top-right, e.g. "Claude api"
      -i, --icon NAME       SF Symbol, e.g. checkmark.circle.fill, exclamationmark.triangle.fill
      -a, --app NAME        use an app's icon instead, e.g. Claude, Slack
          --image PATH      use an image file instead
      -c, --color COLOR     icon tint: red orange yellow green mint teal blue indigo purple pink gray, or #RRGGBB
      -t, --time SECONDS    how long it stays (default 8, set in settings)
          --sticky          stay until clicked
          --plain           no icon; the body is tinted with --color instead
      -o, --open URL|PATH   open this on click
      -r, --run COMMAND     run this shell command on click
          --sound NAME      play a system sound, e.g. Glass, Ping, Submarine

    JSON keys match the long option names: title body source icon app image
    color seconds open run sound.
    """

let arguments = Array(CommandLine.arguments.dropFirst())

if ["island", "notch"].contains(URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent) {
    Notify.run(arguments)
}
switch arguments.first {
case nil:
    break
case "notify":
    Notify.run(Array(arguments.dropFirst()))
case "spotify":
    Agent.post(spotifyToggleName)
    exit(0)
case "inbox":
    Agent.post(inboxName)
    exit(0)
case "--migrate":
    // install.sh runs this after copying the app in.
    if let error = Install.migrate() { FileHandle.standardError.write(Data("\(error)\n".utf8)) }
    exit(0)
case "--version":
    print(Install.version)
    exit(0)
case "--shots":
    MainActor.assumeIsolated { Shots.run(into: arguments.dropFirst().first ?? "shots") }
    exit(0)
case "-h", "--help":
    print(usage)
    exit(0)
default:
    FileHandle.standardError.write(Data("unknown command \(arguments[0])\n\n\(usage)\n".utf8))
    exit(64)
}

// One agent per user: the login item and `notch` may both try to start one.
let lockPath = (ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    ?? (NSHomeDirectory() as NSString).appendingPathComponent(".local/state/notch"))
try? FileManager.default.createDirectory(atPath: lockPath, withIntermediateDirectories: true)
let lock = open((lockPath as NSString).appendingPathComponent("island.lock"), O_CREAT | O_RDWR, 0o644)
if flock(lock, LOCK_EX | LOCK_NB) != 0 { exit(0) }
let migrationError = Install.migrate()

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let island = Island()
app.delegate = island
island.started(migrationError: migrationError)
app.run()

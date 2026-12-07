# Island

![A "Tests passed" banner dropping out of a MacBook's notch](docs/screenshots/hero.png)

A Dynamic Island for the Mac. Messages, agent status, your calendar and Spotify drop out of
the notch as a black island, and anything that can run a shell command can
send one:

```sh
island "Tests passed" -b "412 passed in 2m 14s" -s "Claude · api" -i checkmark.circle.fill -c green
```

It was built for coding agents: they finish, fail or get stuck while you're in
another window, and a banner from the notch is hard to miss without being a
full macOS notification. Every message is kept, so you can catch up from the
inbox later.

## What it does

**Messages from any program.** `island` shows a banner with an icon, title, an
optional second line and a small source label. Banners queue, hide after 8
seconds (change it in settings), pause while hovered, and can open a URL or run
a command when clicked. With the Caps Lock trigger on, pressing Caps Lock on a
banner pins it: **⏎** opens it, **Esc** dismisses it.

**Meeting countdown.** A couple of minutes before each calendar event, a banner
counts down to it ("Starts in 1:45"). Click it, or press Caps Lock then ⏎, to
join the call (Meet, Zoom, Teams…) or open the event.

**Settings.** `island --settings`, Caps Lock then **,**, or opening Island.app
again shows a settings window: banner time, meeting reminders, which apps'
notifications to show, calendar labels and colours, and the Caps Lock trigger.
Changes apply straight away and are saved to the config file.

**Live agent status.** If T3 Code is installed, Island shows what your agents
are doing as it happens. While any thread is working or waiting on you, the
notch grows small wings: a spinner with how many are working on the left, and
how many need you (orange) or have finished unread (green) on the right. Click
or hover them for the full list, with each thread's state, project, model and
running time; click a thread to open it in T3. When a thread finishes, fails or asks you something, a banner drops
out of the notch too (title, model and how long it took; click to open the
thread), unless you're already looking at it in T3. Finished threads stay in
the list's **Done** checklist for 12 hours: green until you've opened them,
then checked off. (`island --agents` opens the list directly; `"t3Banners":
false` turns the banners off.)

<p align="center">
  <img src="docs/screenshots/t3-finished.png" width="428" alt="T3 thread finished banner">
  <img src="docs/screenshots/t3-question.png" width="428" alt="T3 thread asking a question">
  <img src="docs/screenshots/t3-failed.png" width="428" alt="T3 thread failed">
</p>

**Slack (or any app's) notifications.** List apps in the config and their
macOS notifications drop out of the notch instead, with bursts merged into one
"3 new Slack messages" banner:

```json
{ "mirrorNotifications": ["com.tinyspeck.slackmacgap"] }
```

Island reads them from macOS's notification database, so it sees exactly what
the app would notify you about, with no tokens. That file is protected: give
Island **Full Disk Access** in System Settings → Privacy & Security. To avoid
seeing each one twice, set the app's alert style to *None* in System Settings
→ Notifications (keep "Show in Notification Center" on).

**AirPods.** When AirPods or other Bluetooth headphones connect, the notch
shows them with a battery ring for a few seconds, like on iPhone. AirPods and
Beats play Apple's connect chime themselves, so Island stays quiet for those;
other headphones get a soft "Tink". Set `"deviceSound"` to a system sound name
or an audio file to play one anyway, or
`"deviceAlerts": false` to turn it off. `island --preview-device "AirPods Pro"`
shows it without connecting anything.

**Full screen.** While a video (or anything else) is full screen, Island keeps
out of the way: nothing sits beside the notch, "done" banners are skipped
(they're still in the notifications list), and other banners shrink to one
silent line that goes after 5 seconds. Verification codes still show in full.
Turn it off with `"quietInFullScreen": false` or in settings.

**Light/dark and Focus.** The overview's bottom row has two cards. The first
switches macOS between light and dark (`island --appearance`), and every app set
to follow the system follows. The second lists your Focus modes; pick one, or
Off (`island --focus list|off|NAME`). Leave modes out of the list with `"hiddenFocusModes": ["Driving", "Work"]` in the config. Focus is set by writing macOS's Focus
database in `~/Library/DoNotDisturb/DB` and restarting its daemon, which is
unofficial and needs Full Disk Access, but takes effect in about a second with
no Shortcuts round trip. Build with `SIGN_IDENTITY="<your code-signing identity>" just install`
so Full Disk Access survives rebuilds.

**Sound and Bluetooth.** Two more cards sit under those. Sound opens the
volume, with every output and input to pick from (`island --audio`); AirPods
show each bud's battery beside their name. `island --volume 0-100|up|down|mute`
and `island --output NAME` do the same from a script. Bluetooth has the power
switch and your paired devices: click one to connect or disconnect it
(`island --bluetooth list|on|off|NAME`). Both stay open after a pick. The power
switch and the battery levels come from parts of IOBluetooth that Apple doesn't
document. AirPods' noise control isn't here: macOS only lets Apple's own apps
set it.

**Widgets.** The gear beside the notch (under the overview on screens without one) opens settings on Widgets, where each
tile and card can be switched off; the overview closes up around what's left.
In the config that's `"hiddenWidgets": ["spotify", "agents"]` (`calendar`,
`notifications`, `spotify`, `agents`, `appearance`, `focus`, `sound`,
`bluetooth`).

**Command bar.** Caps Lock then **A** (or `island --composer`) opens a field in
the notch, aimed at wherever you last sent. Type, or hold right ⌥ to dictate
with Hex, and press ⏎: it goes out in the background and the bar closes.
Nothing comes to the front. ⌫ on an empty field picks another target: your
Grok bots, ChatGPT, or T3 Code (⏎ or ⇥ on it lists projects, "No project"
first). Type to filter, ↑ ↓ to move, Esc to back out.

- **T3 Code** starts a new thread in the project with its default model, through `~/.t3/bin/t3 thread start`.
- **Grok bots** get the message in their chat over Accessibility, so Island needs Accessibility permission and Grok Bot needs its window open.
- **ChatGPT** starts a new chat on chatgpt.com in a background tab of your Helium, in a window of the profile chosen in settings (default "36 Labs"). That profile needs View › Developer › Allow JavaScript from Apple Events. When ChatGPT finishes, the reply drops as a banner; click it to open the tab.

Any Grok bot that replies or needs you drops a banner with its avatar (turn
them off with `"grokBanners": false` or in settings). Settings → Composer
chooses the bots in the picker and the Helium profile. ChatGPT is driven
through its web page, so it breaks when OpenAI changes the page.

**Notifications.** Everything that reached the island, grouped: a section per
mirrored app (Slack) with one row per channel or DM from the last day, showing
the latest message and how many came in, then everything else. Click a row to
open it (Slack opens on the right workspace; Slack doesn't store which channel
a notification came from). **Clear all** at the top empties the list for good.

<p align="center">
  <img src="docs/screenshots/inbox.png" width="428" alt="Inbox with waiting threads and recent messages">
</p>

**Spotify.** Cover art, a seekable progress bar and playback controls.

<p align="center">
  <img src="docs/screenshots/spotify.png" width="428" alt="Spotify now-playing panel">
</p>

**Calendar.** The rest of today and tomorrow from the calendars in
Calendar.app, with time left for the current event and a Join button for
Meet, Zoom, Teams, Whereby and Webex links; clicking a call joins it too. Declined, cancelled, all-day and
out-of-office events are hidden. Open it with `island --calendar`, e.g. from a
status bar item.

**Hover the notch** (or press Caps Lock, see below) for an overview: your next
event (with Join), your agents, Spotify and your latest notification. Click a tile to open
it; move away to close. The Spotify tile is the player itself: shuffle, previous,
play/pause, next, repeat and a progress bar you can click to seek, with nothing to open.

On a Mac with a notch the island grows out of it; on other screens it grows out
of the top edge. It appears on whichever screen the mouse is on.

## Install

Needs macOS 14 or later. Install with the script or with Homebrew; both add a
login item so Island runs in the background.

**Script:**

```sh
curl -fsSL https://github.com/hmbakhsh/island/releases/latest/download/install.sh | bash
```

This puts `Island.app` in `~/Applications` and links the `island` CLI into
`~/.local/bin` (put that on your `PATH`). `notch`, its old name, is linked too
and works the same.

**Homebrew:**

```sh
brew trust --cask hmbakhsh/tap/island   # once; Homebrew asks before loading third-party casks
brew install --cask hmbakhsh/tap/island
open -a Island                          # first start adds the login item
```

This puts `Island.app` in `/Applications` and links `island` and `notch` into Homebrew's `bin`.
Switching from the script install is safe: on first start Island moves the old
copy to the Trash and points the login item and `~/.local/bin/island` at the new one.

**Update:** Island checks every 6 hours. Installed with the install line, it
updates itself while the island is closed. Installed with Homebrew, it shows a
banner once per release instead; click it to run the upgrade in Terminal, where
brew can ask for your password if it needs to. To update by hand, run the
install line again (`VERSION=0.1.0` in front of `bash` installs a specific
release), or `brew upgrade --cask island`.

**Uninstall:** run the install line with `bash -s -- --uninstall` instead of
`bash`, or `brew uninstall --cask island`. Either way, history and
settings stay in `~/.local/state/notch` and `~/.config/notch-island`;
`brew uninstall --zap --cask island` deletes them too.

Built it from source before 0.1.0? Run the install line once; from then on it
updates itself.

To build from source instead, with Swift 5.9+ (Xcode or the Command Line Tools)
and [just](https://github.com/casey/just): `git clone https://github.com/hmbakhsh/island`,
then `just install` in it (`just uninstall` removes it). Source builds don't
update themselves; pull and run `just install` again, or switch to releases with
the install line.

The first time the Spotify or calendar panel is used, macOS asks for
permission to control Spotify or read your calendars.

To show only some calendars, list their names (as shown in Calendar.app) in
`~/.config/notch-island/config.json`:

```json
{
  "calendars": [
    { "name": "me@work.com", "label": "Work", "color": "#4C8DFF" },
    { "name": "Personal", "label": "Personal", "color": "#34C759" }
  ]
}
```

A plain name (`"Personal"`) works too. With a `label`, each event gets a small
chip in that colour saying which calendar it's from, so work and personal are
easy to tell apart. Without `calendars`, every calendar except birthdays and
subscribed ones is shown.

To open the overview with **Caps Lock**, add `"capsLockTrigger": true` to the
same file and restart Island (or turn it on in settings). Island remaps Caps Lock to F18
(a key Mac keyboards don't have) with `hidutil` and listens for that, so it
needs no Accessibility permission; other key remaps are kept. If you've set
Caps Lock to another key in System Settings → Keyboard → Modifier Keys, Island
follows that too when it's a right-side modifier (built-in keyboards don't
have those); otherwise set Caps Lock back to "⇪ Caps Lock" there. While it's open
from Caps Lock, **1** opens your calendar, **2** opens notifications, **3** plays or
pauses Spotify, **4** opens the agents list, **5** switches light/dark, **6** opens the Focus list, **7** opens sound, **8** opens Bluetooth, **A** opens the command bar, and **,** opens settings; hold Caps Lock and press the number, or tap one then the other.
Both lists open with the first row highlighted: ↑ ↓ move, ⏎ opens it (the
thread in T3, or the event's call, else the event in Calendar), so joining your
next call is Caps Lock, 1, ⏎. In sound, ← → move the volume. The number and arrow keys are only taken while
the island is open from the keyboard. **Esc** closes the
overview or any panel (banners leave Esc to the app you're typing in, unless
you've pinned one with Caps Lock). To use a different
key, bind `island --home` in Raycast, skhd or similar instead.

## Sending messages

```sh
island TITLE [BODY] [options]
```

| Option | |
|---|---|
| `-b, --body TEXT` | Second line, wraps to two lines |
| `-s, --source TEXT` | Small label top-right, e.g. `Claude · api` |
| `-i, --icon NAME` | [SF Symbol](https://developer.apple.com/sf-symbols/) name |
| `-a, --app NAME` | Use an app's icon, e.g. `Slack` |
| `--image PATH` | Use an image file |
| `-c, --color COLOR` | `red orange yellow green mint teal blue indigo purple pink gray` or `#RRGGBB` |
| `-t, --time SECONDS` | How long it stays (default 5) |
| `--sticky` | Stay until clicked or dismissed |
| `--plain` | No icon; the body is tinted with `--color` instead |
| `-o, --open URL\|PATH` | Open on click |
| `-r, --run COMMAND` | Run a shell command on click |
| `--sound NAME` | System sound: `Glass`, `Ping`, `Submarine`, … |
| `--json JSON` | All of the above as JSON; `--json -` reads stdin |
| `--dismiss` | Hide the banner on screen now |
| `--inbox` | Open or close notifications |
| `--spotify` | Open or close the Spotify panel |
| `--calendar` | Open or close upcoming calendar events |
| `--home` | Open or close the overview |
| `--agents` | Open or close the live list of T3 agents |
| `--audio` | Open or close volume, output and input |
| `--volume LEVEL` | `0`–`100`, `up`, `down` or `mute` |
| `--output NAME` | Send sound to that device |
| `--bluetooth ARG` | `list` opens the panel, `on`/`off` switch Bluetooth, a device's name connects or disconnects it |

From a program, `--json` is easiest:

```sh
echo '{"title": "Backup done", "body": "38 GB in 12m", "icon": "externaldrive.fill", "color": "teal"}' | island --json -
```

History is kept in `~/.local/state/notch/history.jsonl`, one JSON object per
line.

## Coding agents

`integrations/agents/notch/SKILL.md` is an [agent skill](https://docs.claude.com/en/docs/claude-code/skills)
that tells an agent when to notify you and how. Link it into your skills folder:

```sh
ln -s "$PWD/integrations/agents/notch" ~/.claude/skills/notch
```

## Status bars

Island keeps two counts: threads waiting on you, and messages you haven't seen
in the inbox. On every change it writes them to
`~/.local/state/notch/status.json` and, if [SketchyBar](https://github.com/FelixKratz/SketchyBar)
is installed, fires its `island_update` event with `WAITING` and `UNREAD`.

For SketchyBar there's a ready-made bell and Spotify item. Source it from your
`sketchybarrc` after your other right-side items:

```sh
ISLAND_DIR="/path/to/island/integrations/sketchybar"
source "$ISLAND_DIR/island.sh"
```

The bell is orange with a count while threads wait on you and white when there
are unseen messages; clicking it opens the inbox. The Spotify items show the
track while it plays and open the player when clicked. The icons need a
[Nerd Font](https://www.nerdfonts.com); see the top of `island.sh` to change
them.

## How the T3 integration works

T3 Code has no public API for thread status, so Island reads its local state
database (`~/.t3/userdata/statev2.sqlite`) read-only every 4 seconds. It skips
archived, settled, snoozed and subagent threads. Because these are T3's
internal tables, a T3 update can change them; if that happens Island stops
reporting T3 threads rather than failing.

## Development

```sh
just run                          # debug build in the foreground
ISLAND_SLOWMO=8 just run          # slow animations down 8x
just screenshots                  # regenerate docs/screenshots from demo data
just hero                         # re-render the README hero from docs/hero/hero.html
```

| Variable | |
|---|---|
| `ISLAND_STATE_DIR` | Where history and status live (default `~/.local/state/notch`) |
| `ISLAND_T3_DB` | T3 database to watch |
| `ISLAND_ANNOUNCE_EXISTING=1` | Announce threads already waiting at startup |
| `ISLAND_SLOWMO` | Multiply animation durations |
| `ISLAND_CONFIG` | Config file to use (default `~/.config/notch-island/config.json`) |
| `ISLAND_GROK_DIR` | Grok Bot state folder to watch |
| `ISLAND_HELIUM_DIR` | Helium data folder (profiles and sessions) |

`island --send chatgpt|t3:ROOT|grok:ID TEXT` sends as the command bar would, without opening it.

`swift test` runs the command bar's state machine, the Grok roster watcher and
the Helium profile matching against fixtures.

## License

MIT

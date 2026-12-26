# Island

A Dynamic Island for the Mac. Messages from your scripts, coding agents, calendar, Slack and Spotify drop out of the notch.

<p align="center">
  <img src="docs/images/home.webp" alt="Island open at the notch, showing the next meeting, notifications, Spotify, agents, dark mode, Focus, sound and Bluetooth">
</p>

Anything that can run a shell command can send a message:

```sh
island "Tests passed" -b "412 passed in 2m 14s" -i checkmark.circle.fill -c green
```

Hover the notch for everything else. On a screen without a notch, Island drops from the top edge.

## Install

You need macOS 14 or later.

```sh
brew trust --cask hmbakhsh/tap/island
brew install --cask hmbakhsh/tap/island
open -a Island
```

Without Homebrew:

```sh
curl -fsSL https://github.com/hmbakhsh/island/releases/latest/download/install.sh | bash
```

It starts at login from then on. The script puts the `island` command in `~/.local/bin`, so add that to your `PATH`.

## What it shows

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/message.webp" alt="A banner reading Tests passed, 412 passed in 2m 14s">
      <p><b>Messages</b><br>From any script or program. They queue, wait while you hover, and can open a link or run a command when clicked.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/agents.webp" alt="A list of agent threads that need you, are working, or are done">
      <p><b>Agents</b><br>Your <a href="docs/integrations.md#t3-code">T3 Code</a> threads, live. A banner drops when one finishes, fails or asks you something.</p>
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="docs/images/calendar.webp" alt="Four events today, two with a Join button">
      <p><b>Calendar</b><br>Today and tomorrow, with a Join button for calls. A banner counts down to each meeting.</p>
    </td>
    <td valign="top">
      <img src="docs/images/notifications.webp" alt="Slack messages grouped by channel above other notifications">
      <p><b>Notifications</b><br>Slack or any other app's, grouped by channel, along with every message Island has shown.</p>
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="docs/images/spotify.webp" alt="Spotify player with cover art, a progress bar and controls">
      <p><b>Spotify</b><br>Cover art, controls and a progress bar you can click. The cover and artist sit beside the notch while it plays.</p>
    </td>
    <td valign="top">
      <img src="docs/images/composer.webp" alt="A text field in the notch, addressed to a project called web-app">
      <p><b>Command bar</b><br>Start a T3 Code thread, message a Grok bot or ask ChatGPT without leaving the app you're in.</p>
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="docs/images/sound.webp" alt="Volume slider above a list of sound outputs and inputs">
      <p><b>Sound and Bluetooth</b><br>Volume, outputs, inputs and paired devices, with the battery of each AirPod.</p>
    </td>
    <td valign="top">
      <img src="docs/images/focus.webp" alt="A list of Focus modes with Work switched on">
      <p><b>Focus and dark mode</b><br>Switch either one from the notch.</p>
    </td>
  </tr>
</table>

While a video or anything else is full screen, Island hides. What arrives is in the notifications list afterwards.

## Send a message

```sh
island TITLE [BODY] [options]
```

| Option | |
| --- | --- |
| `-b`, `--body TEXT` | Second line, wraps to two lines |
| `-s`, `--source TEXT` | Small label on the right, e.g. `Claude` |
| `-i`, `--icon NAME` | [SF Symbol](https://developer.apple.com/sf-symbols/) name |
| `-a`, `--app NAME` | Use an app's icon, e.g. `Slack` |
| `-c`, `--color COLOR` | `green`, `red`, `orange` and so on, or `#RRGGBB` |
| `-t`, `--time SECONDS` | How long it stays (default 8) |
| `--sticky` | Stay until clicked |
| `-o`, `--open URL` | Open a link or file on click |
| `-r`, `--run COMMAND` | Run a shell command on click |
| `--sound NAME` | Play a system sound, e.g. `Glass` |

From a program, pipe JSON:

```sh
echo '{"title": "Backup done", "body": "38 GB in 12m", "icon": "externaldrive.fill", "color": "teal"}' | island --json -
```

[Every command and option](docs/cli.md)

### From a coding agent

Island comes with an [agent skill](integrations/agents/notch/SKILL.md) that tells an agent when to notify you and how. In a clone of this repo:

```sh
ln -s "$PWD/integrations/agents/notch" ~/.claude/skills/notch
```

## Keys

Turn on **Caps Lock opens the island** in settings, then:

| Key | Action |
| --- | --- |
| `Caps Lock` | Open or close the overview |
| `Caps Lock`, then `1` to `8` | Calendar, notifications, play or pause, agents, dark mode, Focus, sound, Bluetooth |
| `Caps Lock`, then `A` | Command bar |
| `Caps Lock`, then `,` | Settings |
| `↑` `↓` `Return` | Move through a list and open a row |
| `Caps Lock` on a banner | Keep it on screen. `Return` opens it, `Esc` dismisses it |

To use another key, bind `island --home` in Raycast or skhd.

## Settings

Open Island again from Spotlight, or run `island --settings`. You can switch off any widget or banner, choose which calendars and apps show, and change how long banners stay.

Settings live in `~/.config/notch-island/config.json`. [Every key](docs/configuration.md)

## Permissions

macOS asks for some of these the first time you use the feature. The rest you add in **System Settings → Privacy & Security**. Messages need none of them.

| Permission | Needed for |
| --- | --- |
| Calendar | Calendar and meeting countdowns |
| Automation | Controlling Spotify, dark mode, and ChatGPT in the command bar |
| Full Disk Access | Other apps' notifications, and Focus |
| Accessibility | Sending to Grok bots from the command bar |

## Update

Island checks every 6 hours. The script install updates itself. The Homebrew install shows a banner, and clicking it runs the upgrade in Terminal.

To update now, run `brew upgrade --cask island`, or the `curl` line again.

## Uninstall

```sh
brew uninstall --zap --cask island
```

`--zap` also deletes your history and settings. Without Homebrew:

```sh
curl -fsSL https://github.com/hmbakhsh/island/releases/latest/download/install.sh | bash -s -- --uninstall
```

This keeps them, in `~/.local/state/notch` and `~/.config/notch-island`.

## More

- [Commands](docs/cli.md)
- [Configuration](docs/configuration.md)
- [Integrations](docs/integrations.md): T3 Code, Slack, the command bar, SketchyBar
- [Development](docs/development.md)

Island is signed ad hoc and isn't notarized by Apple. An independent project, not affiliated with Apple, Spotify, Slack or T3. [MIT licence](LICENSE).

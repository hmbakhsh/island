# Commands

`notch`, the command's old name, works the same as `island`.

## Messages

```sh
island TITLE [BODY] [options]
```

| Option | |
| --- | --- |
| `-b`, `--body TEXT` | Second line, wraps to two lines |
| `-s`, `--source TEXT` | Small label on the right |
| `-i`, `--icon NAME` | [SF Symbol](https://developer.apple.com/sf-symbols/) name |
| `-a`, `--app NAME` | Use an app's icon, e.g. `Slack` |
| `--image PATH` | Use an image file |
| `-c`, `--color COLOR` | `red orange yellow green mint teal blue indigo purple pink gray` or `#RRGGBB` |
| `-t`, `--time SECONDS` | How long it stays (default 8, or what you chose in settings) |
| `--sticky` | Stay until clicked or dismissed |
| `--plain` | No icon. `--color` tints the body instead |
| `-o`, `--open URL\|PATH` | Open on click |
| `-r`, `--run COMMAND` | Run a shell command on click |
| `--sound NAME` | System sound: `Glass`, `Ping`, `Submarine` and so on |
| `--json JSON` | All of the above as JSON. `--json -` reads stdin |
| `--dismiss` | Hide the banner on screen now |

JSON keys are the long option names: `title body source icon app image color seconds open run sound`.

Every message is kept in `~/.local/state/notch/history.jsonl`, one JSON object per line.

## Panels

Each opens its panel, or closes it if it's open.

| Command | |
| --- | --- |
| `island --home` | Overview |
| `island --inbox` | Notifications |
| `island --calendar` | Calendar |
| `island --agents` | T3 Code threads |
| `island --spotify` | Spotify |
| `island --audio` | Volume, outputs and inputs |
| `island --bluetooth list` | Bluetooth devices |
| `island --focus list` | Focus modes |
| `island --composer` | Command bar |
| `island --settings` | Settings window |

## Controls

These act without opening anything.

| Command | |
| --- | --- |
| `island --volume LEVEL` | `0` to `100`, `up`, `down` or `mute` |
| `island --output NAME` | Send sound to that device |
| `island --bluetooth on\|off\|NAME` | Switch Bluetooth, or connect or disconnect a device |
| `island --focus off\|NAME` | Turn Focus off, or turn a mode on |
| `island --appearance` | Switch between light and dark |
| `island --send TARGET TEXT` | Send as the command bar would. `TARGET` is `chatgpt`, `t3:ROOT` (a project's folder) or `grok:ID` |

## Testing

| Command | |
| --- | --- |
| `island --preview-device "AirPods Pro"` | Show the headphones-connected animation |
| `island --replay-notification` | Show the latest mirrored notification again |
| `island --version` | Print the installed version |

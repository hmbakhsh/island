# Development

You need Swift 5.9 or later (Xcode or the Command Line Tools) and [just](https://github.com/casey/just).

```sh
just run                 # debug build in the foreground
just install             # build, install and start at login
just uninstall           # undo that, keeping history and settings
just screenshots         # redraw the README's images
swift test               # command bar, Grok watcher and Helium profiles
ISLAND_SLOWMO=8 just run # slow animations down 8x
```

Source builds don't update themselves. Pull and run `just install` again.

macOS forgets Full Disk Access after each ad-hoc build. To keep it, sign with your own certificate: `SIGN_IDENTITY="<your code-signing identity>" just install`.

## Images

`just screenshots` needs a Chromium browser and `cwebp` (`brew install webp`). Island draws its own views with the invented data in [`Shots.swift`](../Sources/Island/Shots.swift), and [`compose.html`](art/compose.html) puts each one on a gradient. It never reads your calendar, messages or threads.

## Environment variables

| Variable | |
| --- | --- |
| `ISLAND_CONFIG` | Config file to use |
| `ISLAND_STATE_DIR` | Where history and status live |
| `ISLAND_T3_DB` | T3 Code database to watch |
| `ISLAND_ANNOUNCE_EXISTING=1` | Announce threads already waiting at startup |
| `ISLAND_SLOWMO` | Multiply animation durations |
| `ISLAND_GROK_DIR` | Grok Bot state folder to watch |
| `ISLAND_HELIUM_DIR` | Helium data folder |

## Release

`./release.sh 0.5.0` tags the version, waits for CI to build and publish it, then updates the cask in [hmbakhsh/homebrew-tap](https://github.com/hmbakhsh/homebrew-tap).

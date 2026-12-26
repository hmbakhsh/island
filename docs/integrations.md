# Integrations

## T3 Code

If [T3 Code](https://t3.codes) is installed, Island follows your threads with nothing to set up. The counts beside the notch show how many are working, need you (orange) or have finished unread (green). Click them for the list, and click a thread to open it.

There's no banner for a thread you're already looking at. Finished threads stay in the list for 12 hours.

T3 Code has no public API for this, so Island reads its local database, `~/.t3/userdata/statev2.sqlite`, and never writes to it. A T3 update can change that database. If one does, Island stops showing threads until it catches up.

## Slack and other apps

Choose apps in settings, or list their bundle ids in [`mirrorNotifications`](configuration.md). Their notifications then drop out of the notch, and a burst from one app shares a banner.

1. Give Island **Full Disk Access** in **System Settings → Privacy & Security**. Island reads the notifications from macOS's own database, so it needs no tokens.
2. To avoid seeing each one twice, set the app's alert style to **None** in **System Settings → Notifications**. Leave **Show in Notification Center** on.

Clicking a Slack message opens the right workspace. Slack doesn't record which channel a notification came from.

## Command bar

Open it with `Caps Lock` then `A`, or `island --composer`. It sends to wherever you last sent. Press `⌫` on an empty field to choose somewhere else.

| Target | What it does | Needs |
| --- | --- | --- |
| T3 Code | Starts a thread in the project, with its default model | T3 Code |
| Grok bots | Sends the message in the bot's chat | Accessibility permission, and Grok Bot's window open |
| ChatGPT | Starts a chat in a background tab, and shows the reply as a banner | [Helium](https://helium.computer), with **View → Developer → Allow JavaScript from Apple Events** on |

ChatGPT is driven through its web page, so a change to the page can break it.

## SketchyBar

A bell and a Spotify item are included. In your `sketchybarrc`, after your other right-side items:

```sh
ISLAND_DIR="/path/to/island/integrations/sketchybar"
source "$ISLAND_DIR/island.sh"
```

The bell is orange with a count while threads wait on you, and white when there are unseen messages. Its icons need a [Nerd Font](https://www.nerdfonts.com).

For any other bar, read `~/.local/state/notch/status.json`, which holds both counts. In SketchyBar, the `island_update` event fires when they change, with `WAITING` and `UNREAD`.

## Focus, Bluetooth and battery levels

These use parts of macOS that Apple doesn't document, so a macOS update can break them. Focus is set by writing to macOS's Focus database, which needs Full Disk Access.

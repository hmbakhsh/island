# Configuration

Most of this is in the settings window (`island --settings`), which applies changes straight away. Both write to `~/.config/notch-island/config.json`. After editing the file by hand, restart Island.

```json
{
  "capsLockTrigger": true,
  "mirrorNotifications": ["com.tinyspeck.slackmacgap"],
  "calendars": [
    { "name": "me@work.com", "label": "Work", "color": "#4C8DFF" },
    { "name": "Personal", "label": "Home", "color": "#34C759" }
  ]
}
```

| Key | Default | |
| --- | --- | --- |
| `bannerSeconds` | `8` | How long a banner stays |
| `quietInFullScreen` | `true` | Hide while something is full screen |
| `hiddenWidgets` | none | Widgets to leave out: `calendar notifications spotify agents appearance focus sound bluetooth` |
| `capsLockTrigger` | `false` | Caps Lock opens the overview |
| `calendars` | all | Calendars to show, by their name in Calendar.app |
| `meetingReminders` | `true` | Banner that counts down to each meeting |
| `meetingLeadMinutes` | `2` | How long before a meeting it appears |
| `meetingBannerSeconds` | `30` | How long it stays |
| `mirrorNotifications` | none | Bundle ids of apps whose notifications show in Island |
| `notificationRows` | `6` | Most rows in the notifications list |
| `t3Banners` | `true` | Banners when T3 Code threads finish, fail or need you |
| `grokBanners` | `true` | Banners when a Grok bot replies or needs you |
| `emailCodes` | `true` | Verification codes from Gmail, if the [Composio](https://composio.dev) CLI is installed |
| `deviceAlerts` | `true` | Show headphones when they connect |
| `deviceSound` | see below | System sound name or audio file to play when they do |
| `hiddenFocusModes` | none | Focus modes to leave out of the list, by name |
| `composerGrokBots` | main bot | Ids of the Grok bots the command bar offers |
| `chatgptHeliumProfile` | `36 Labs` | Folder of the Helium profile that ChatGPT chats open in, e.g. `Profile 3` |

## Calendars

A plain name (`"Personal"`) works too. A `label` puts a small chip in that colour on each event. Without `calendars`, every calendar shows except birthdays and subscribed ones.

Declined, cancelled, all-day and out-of-office events are always hidden.

## Caps Lock

Island remaps Caps Lock to F18, a key Mac keyboards don't have, and listens for that. It needs no Accessibility permission, and your other key remaps are kept.

If you've set Caps Lock to another key in **System Settings → Keyboard → Modifier Keys**, Island follows it when that's a right-side modifier. Otherwise set it back to **⇪ Caps Lock**.

## Headphones

AirPods and Beats play Apple's connect chime themselves, so Island stays quiet for those. Other headphones get a soft `Tink`. Set `deviceSound` to play something for all of them.

# Work Modes

One click sets up your desktop for a kind of work. Each mode is a list of apps
with a workspace and a screen: apps that are already open are moved there, the
rest are launched there.

Plugin id: `techspawn.workmodes`

## What it does

- **Bar:** one icon, showing the mode you used last. Click it for the panel.
- **Panel:** a card per mode with its apps and workspaces. Click a card, or
  select it with the arrow keys and press `Enter`.
- Running a mode, for every app in order:
  - if a window matches `match`, it is moved to `workspace`;
  - otherwise `exec` is launched there, and up to 10 seconds are spent waiting
    for its window;
  - the workspace is moved to the requested `monitor`.

  Then the `focus` workspace is shown and a notification says how many apps were
  opened.

Windows are only moved when you run a mode. Nothing is closed.

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-workmodes
omarchy bar put techspawn.workmodes
```

Open the panel and click **Edit modes**.

## Settings

Modes live in `~/.config/omarchy/workmodes.json`. If there is no such file,
**Edit modes** creates a starter one (a terminal and a browser) and opens it in
your Omarchy editor. An existing file is never overwritten. The panel reloads it
when you save.

```json
{
  "modes": [
    {
      "id": "development",
      "name": "Development",
      "icon": "",
      "description": "Editor, terminal and browser",
      "focus": "1",
      "apps": [
        { "name": "Editor", "exec": "code", "match": "^code$", "workspace": "1", "monitor": "external" },
        { "name": "Terminal", "exec": "xdg-terminal-exec", "match": "(?i)(foot|ghostty|alacritty|kitty)", "workspace": "2" },
        { "name": "Browser", "exec": "omarchy-launch-browser", "match": "(?i)(chromium|brave|firefox)", "workspace": "3", "monitor": "internal" }
      ]
    }
  ]
}
```

**The `exec` entries are commands that run as you.** Only paste modes you have
read.

| Mode key | Meaning |
| --- | --- |
| `id` | Required, unique. |
| `name`, `description`, `icon` | What the card shows. `icon` is a Nerd Font glyph; it is also used on the bar. |
| `focus` | Workspace to show at the end. Defaults to the first app's workspace. |
| `apps` | The apps, handled in order. |

| App key | Meaning |
| --- | --- |
| `name` | Label on the card. |
| `exec` | Command to launch, run through `uwsm-app --`. Without it the app is only moved when it is already open. |
| `match` | Regular expression tested against the window class and initial class (`hyprctl clients`). The first matching window is reused. Without it the app is launched every time. |
| `workspace` | Where the window goes. |
| `monitor` | Screen for that workspace: `external`, `internal`, a connector name such as `DP-1`, or part of the monitor description. Empty or `any` leaves it. |

## Run a mode from a key or script

```bash
omarchy-shell techspawn.workmodes run development
omarchy-shell techspawn.workmodes toggle
```

## Remove

```bash
omarchy plugin remove techspawn.workmodes
```

To delete your modes and the saved state too:

```bash
rm -f ~/.config/omarchy/workmodes.json ~/.local/state/omarchy/workmode-current
```

## Files it reads and writes

| Path | Access |
| --- | --- |
| `~/.config/omarchy/workmodes.json` | Read. Created only by **Edit modes** when missing. Group and other permissions are removed from it every time the plugin loads or runs. |
| `~/.local/state/omarchy/workmode-current` | The id of the last mode used, owner-only (0600). |

## Dependencies and limits

- Omarchy 4 with Hyprland's Lua dispatchers (`hl.dsp…`), `hyprctl`, `uwsm-app`,
  `jq`, `bash`, `omarchy-notification-send` and `omarchy-launch-editor`, all
  part of a standard Omarchy install. No network access.
- Mode and app names are kept out of notifications. The commands in `exec` are
  passed to `hyprctl` and then run, so other users of the machine could see them
  in the process list: do not put passwords or tokens in them.

## License

MIT. See [LICENSE](LICENSE).

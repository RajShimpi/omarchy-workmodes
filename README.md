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

A step that does not work is not passed over: when Hyprland refuses a launch or
a move, when a launched app shows no matching window within 10 seconds, or when
a `match` is not a valid regular expression (that app is skipped, not launched),
the notification says "Work mode set up with problems" with the number of steps,
and the panel stays open with the same message. The details go to the shell log.
Only one mode is set up at a time: a second run while the first is still waiting
for windows is refused, so no app is launched twice.

A run is bounded, however it is started (panel, key or script):

- It sets up the first 12 apps of a mode, every question to Hyprland has 5
  seconds, and nothing new is started once 90 seconds have passed. What was
  left out is counted as a step that did not work.
- The settings are read before the lock is taken, by a child that has 5 seconds
  for it. A file that can't be read in time ends the run with nothing locked.
- The helper puts itself under a hard limit of 150 seconds. When that is
  reached it is stopped together with everything it started, the lock is free
  again, and a notification says the mode was stopped (exit status 124).
- Only the helper itself holds the lock. The run happens in a subshell that has
  closed the lock descriptor, so no process it starts can keep the lock.

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-workmodes --enable
```

That is the whole install: the widget appears in the bar (left side by default;
`omarchy bar move techspawn.workmodes --section right` moves it). Open the panel
and click **Edit modes**.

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
| `id` | Required, at most 100 characters. If two modes share an id, the first one is used. |
| `name`, `description`, `icon` | What the card shows. `icon` is a Nerd Font glyph (one or two characters); it is also used on the bar. |
| `focus` | Workspace to show at the end. Defaults to the first app's workspace. |
| `apps` | The apps, handled in order. |

| App key | Meaning |
| --- | --- |
| `name` | Label on the card. |
| `exec` | Command to launch, run through `uwsm-app --`. Without it the app is only moved when it is already open. |
| `match` | Regular expression (as `jq` understands it) tested against the window class and initial class (`hyprctl clients`). The first matching window is reused. Without it the app is launched every time. |
| `workspace` | Where the window goes. |
| `monitor` | Screen for that workspace: `external`, `internal`, a connector name such as `DP-1`, or part of the monitor description. Empty or `any` leaves it, and so does a screen that is not connected. |

### Limits

The panel runs inside the desktop shell, so the amount it takes in is fixed:

| Limit | Value | Past it |
| --- | --- | --- |
| Size of `workmodes.json` | 256 KiB | The file is not read and no mode runs; the panel and the notification say so. |
| Modes | 50 | The first 50 are shown; the panel says so. |
| Apps in a mode | 12 | The first 12 are set up; the card and the run say so. |
| Mode `id` | 100 characters | The mode is left out. |
| `exec` / `match` / `workspace` / `monitor` | 4096 / 1024 / 100 / 200 characters | That app is skipped and counted. |
| Names and descriptions on a card | 100 and 300 characters | Cut. |

The panel never reads the settings or the state file itself.
`scripts/workmode-run --list` checks the size, applies the limits with `jq` and
hands the panel the result; the panel checks the same limits again before it
keeps anything. A read that takes longer than eight seconds is stopped.

## Run a mode from a key or script

```bash
omarchy-shell techspawn.workmodes run development
omarchy-shell techspawn.workmodes toggle
```

Those go through the panel. The helper can also be run by itself, and holds to
the same limits there:

```bash
~/.config/omarchy/plugins/techspawn.workmodes/scripts/workmode-run development
```

Its exit status is `0` when the mode is set up, `3` when it is set up but some
steps did not work, `1` when the mode or the settings can't be used, `4` when
another mode is still being set up, and `124` when it was stopped by its time
limit.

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
| `~/.config/omarchy/workmodes.json` | Read, up to 256 KiB. Created only by **Edit modes** when missing. Group and other permissions are removed from it every time the plugin loads or runs, unless it is a symlink, which is read and left as it is. |
| `~/.local/state/omarchy/workmode-current` | The id of the last mode used, owner-only (0600). Written to a new file and renamed into place, so an existing entry is replaced and never written through; not read when it is a symlink. It is written before a run gives up its lock, with 5 seconds for it, so the mode that ran last is the one remembered. |
| `$XDG_RUNTIME_DIR/omarchy-workmodes/` | An empty folder (0700) that is locked while a mode is being set up. No file is created or written for the lock. It goes away when you log out. Versions before 1.2.0 used the file `$XDG_RUNTIME_DIR/omarchy-workmodes.lock`, which is no longer touched. |

## Dependencies and limits

- Omarchy 4 with Hyprland's Lua dispatchers (`hl.dsp…`), `hyprctl`, `uwsm-app`,
  `jq`, `bash`, `omarchy-notification-send` and `omarchy-launch-editor`, all
  part of a standard Omarchy install. No network access.
- Mode and app names are kept out of notifications. The commands in `exec` are
  passed to `hyprctl` and then run, so other users of the machine could see them
  in the process list: do not put passwords or tokens in them.

## License

MIT. See [LICENSE](LICENSE).

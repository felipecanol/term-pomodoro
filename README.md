# term-pomodoro

[![License: AGPL v3](https://img.shields.io/badge/License-AGPL_v3-blue.svg)](LICENSE)
![Language](https://img.shields.io/badge/language-Bash-4EAA25?logo=gnubash&logoColor=white)

A lightweight, configurable Pomodoro timer for the terminal, written in Bash. Stay focused with timed work sessions, short and long breaks, task tracking, interruption notes, and a structured JSON activity history.

## Features

- Interactive terminal user interface with a countdown and progress bar.
- Configurable work sessions, short breaks, and long breaks.
- Automatic long breaks after a configurable number of work cycles.
- Pause and resume sessions, with optional interruption notes.
- Change the active task, skip a phase, or reset the timer.
- Optional desktop notifications and sound alerts.
- Manual or automatic progression between phases.
- Persistent JSON event history for productivity analysis.
- No mandatory third-party packages.

## Requirements

- Bash and standard command-line utilities such as `date`, `sed`, `grep`, `mktemp`, and `clear`.
- An interactive terminal with ANSI color and Unicode support.
- Optional: `jq` for JSON history management (recommended).

The script includes notification support for Linux, macOS, and Android through Termux. Notification and sound availability depend on your environment and installed utilities.

## Installation

Clone this repository or download its Bash script.

```bash
git clone https://github.com/felipecanol/term-pomodoro.git
cd term-pomodoro
chmod +x pomodoro.sh
./pomodoro.sh
```

You can also run the script directly with Bash:

```bash
bash pomodoro.sh
```

## Usage

By default, the timer starts with a 25-minute work session, followed by a 5-minute short break. After every four work cycles, a 15-minute long break replaces the short break.

With automatic advancement disabled (the default), the next phase is prepared but remains paused until you resume it.

The terminal interface displays the current phase, status, cycle, task, remaining time, pause count, and progress bar. The current interface labels and notifications are in Spanish.

### Keyboard controls

| Key | Action |
| --- | --- |
| `p` | Pause the current phase and optionally record an interruption note. |
| `r` | Resume the timer or start the next prepared phase. |
| `s` | Skip the current phase and start the next one. |
| `t` | Change the active task. |
| `x` | Reset the current phase timer and resume it. |
| `q` | Exit and record the final state in the event history. |

## Configuration

On the first run, the script creates its default configuration file at:

```text
~/.config/pomodoro-tui/config.conf
```

Edit it to customize your workflow:

```bash
WORK_MIN=25
SHORT_BREAK_MIN=5
LONG_BREAK_MIN=15
CYCLES_BEFORE_LONG_BREAK=4
ENABLE_DESKTOP_NOTIFY=true
ENABLE_SOUND=true
AUTO_ADVANCE=false
```

| Setting | Default | Description |
| --- | --- | --- |
| `WORK_MIN` | `25` | Length of a work session in minutes. |
| `SHORT_BREAK_MIN` | `5` | Length of a short break in minutes. |
| `LONG_BREAK_MIN` | `15` | Length of a long break in minutes. |
| `CYCLES_BEFORE_LONG_BREAK` | `4` | Number of work cycles before a long break. |
| `ENABLE_DESKTOP_NOTIFY` | `true` | Enable desktop notifications when supported. |
| `ENABLE_SOUND` | `true` | Enable terminal bell and supported sound alerts. |
| `AUTO_ADVANCE` | `false` | Automatically start the next phase after completion. |
| `DATA_DIR` | `$HOME/.config/pomodoro-tui` | Optional data directory setting. |
| `LOG_FILE` | `$HOME/.config/pomodoro-tui/history.json` | Path to the JSON event history. |

Use positive integers for durations and cycle counts, and lowercase `true` or `false` for Boolean settings.

To use an alternative configuration file:

```bash
POMODORO_CONFIG="$HOME/my-pomodoro.conf" ./pomodoro.sh
```

Make sure the parent directory of your custom configuration file exists. If you want to relocate the history, set `LOG_FILE` explicitly; changing `DATA_DIR` alone does not update the default history path.

## Notifications and sounds

The script automatically checks for available notification utilities:

| Platform | Desktop notification | Optional sound playback |
| --- | --- | --- |
| Linux | `notify-send` | `paplay` |
| macOS | `osascript` | `afplay` |
| Android (Termux) | `termux-notification` | Terminal bell, where supported |

A terminal bell is also emitted when sound is enabled. If a utility or its expected sound file is unavailable, the script continues without that notification or sound playback.

## Session history

The event history is stored locally in JSON format:

```text
~/.config/pomodoro-tui/history.json
```

Events include timestamps, session identifiers, phase names, cycle numbers, task names, remaining time, and optional notes.

Example event:

```json
{
  "timestamp": "2026-12-29T15:30:00Z",
  "epoch": 1798558200,
  "session_id": "1798557900-12345",
  "event": "paused",
  "phase": "work",
  "cycle": 1,
  "task": "Implement a new feature",
  "remaining_sec": 1200,
  "note": "Unexpected meeting"
}
```

Recorded event types:

- `app_start`, `app_exit`
- `phase_start`, `phase_completed`, `phase_skipped`, `phase_reset`
- `paused`, `resumed`, `task_changed`

### Analyze your productivity

With the optional `jq` utility, you can filter the history without changing the application.

**List completed work sessions:**

```bash
jq '.[] | select(.event == "phase_completed" and .phase == "work")' \
  ~/.config/pomodoro-tui/history.json
```

**Count completed work sessions:**

```bash
jq '[.[] | select(.event == "phase_completed" and .phase == "work")] | length' \
  ~/.config/pomodoro-tui/history.json
```

**List recorded interruption notes:**

```bash
jq -r '.[] | select(.event == "paused" and .note != "" and .note != "waiting_user_confirmation") | [.timestamp, .task, .note] | @tsv' \
  ~/.config/pomodoro-tui/history.json
```

The JSON history may contain personal task names and interruption details. Keep it private or review it before sharing.

## Contributing

Contributions, bug reports, and feature requests are welcome.

1. Fork the repository.
2. Create a feature branch.
3. Make and test your changes.
4. Commit your changes using a descriptive commit message.
5. Open a pull request.

## License

This project is licensed under the GNU Affero General Public License v3.0 (AGPL-3.0). See the [LICENSE](LICENSE) file for details.

## Author

[Luis Felipe Cano Lopez](https://github.com/felipecanol)

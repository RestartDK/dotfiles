---
name: automations
description: "Create, change, or remove Daniel's automations: reminders, scheduled jobs, and event-driven jobs (file changes, Rex events) on his Mac, titan, or titan-2. Use for 'remind me', 'every day at', 'when X happens', 'schedule', 'automation', or the Rex Automations picker."
---

# Automations

Daniel sees every automation in the Rex app: **Automations…** in the command palette, or `ctrl+x f u`. The picker finds them only by name, so follow these rules exactly. It lists the Mac and every host in `REX_HOSTS` (`config/rex/init.lua` in the dotfiles), and offers Run now, Pause/Resume, Logs, and Show definition.

Automations are created by hand, not in Nix. Don't add them to the dotfiles.

## Where it runs

- **Reminders and anything Daniel should notice:** the Mac, so the notification reaches him. Notify with `osascript -e 'display notification "TEXT" with title "Reminder"'`.
- **Jobs that need a machine's files, services, or network:** that machine (titan, titan-2).
- **Unsure where, or how Daniel wants to be told:** ask.

## Naming

- Name: short kebab-case, such as `standup-reminder` or `rebuild-on-flake-change`.
- Description: one line of plain text saying what it does and why. The picker shows it next to the name.
- Linux units: `auto-<name>.service`, plus `auto-<name>.timer` or `auto-<name>.path`.
- macOS agent: label `auto.<name>`, file `~/Library/LaunchAgents/auto.<name>.plist`.

## Linux (titan, titan-2): systemd user units

Write the units to `~/.config/systemd/user/` on the host. Lingering is on, so they run while Daniel is logged out.

Schedule, `auto-<name>.timer` plus `auto-<name>.service`:

```ini
# auto-<name>.service
[Unit]
Description=<what and why>

[Service]
Type=oneshot
ExecStart=/run/current-system/sw/bin/bash -lc '<command>'

# auto-<name>.timer
[Unit]
Description=<what and why>

[Timer]
OnCalendar=Mon..Fri *-*-* 09:00:00
Persistent=true

[Install]
WantedBy=timers.target
```

File event: an `auto-<name>.path` unit with `PathChanged=`, `PathModified=`, `PathExists=` or `DirectoryNotEmpty=`, `WantedBy=default.target`, and a matching oneshot service.

Always on, such as a `rex do` script reacting to `rex.on` events: `auto-<name>.service` alone, with `Restart=on-failure` and `WantedBy=default.target`.

Then:

```sh
systemctl --user daemon-reload
systemctl --user enable --now auto-<name>.timer   # or .path, or .service
```

Check: `systemctl --user list-timers 'auto-*'`, and `journalctl --user -u auto-<name>.service` after a test run with `systemctl --user start auto-<name>.service`. One-off reminders: still use a timer (`OnCalendar=2026-12-24 09:00:00`), not `systemd-run`, which the picker can't see after a reboot.

## macOS: launchd agents

`~/Library/LaunchAgents/auto.<name>.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>auto.<name></string>
  <key>Comment</key><string><what and why></string>
  <key>ProgramArguments</key>
  <array><string>/bin/zsh</string><string>-lc</string><string><command></string></array>
  <key>StartCalendarInterval</key>
  <dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>9</integer><key>Minute</key><integer>0</integer></dict>
  <key>StandardOutPath</key><string>/Users/danielkumlin/Library/Logs/auto/<name>.log</string>
  <key>StandardErrorPath</key><string>/Users/danielkumlin/Library/Logs/auto/<name>.log</string>
</dict>
</plist>
```

- The picker shows `Comment` as the description, and Logs tails `~/Library/Logs/auto/<name>.log`. Create `~/Library/Logs/auto/` first.
- Triggers: `StartCalendarInterval` (a dict, or an array of dicts), `StartInterval` (seconds), `WatchPaths` (file events), or `KeepAlive` (always on).
- Load: `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/auto.<name>.plist`. Test: `launchctl kickstart -p gui/$(id -u)/auto.<name>`.

## Changing or removing

- Change: edit the files, then `systemctl --user daemon-reload` and restart the trigger unit, or `launchctl bootout gui/$(id -u)/auto.<name>` and bootstrap again.
- Remove: `systemctl --user disable --now auto-<name>.timer` (or `.path`/`.service`), delete the unit files, `systemctl --user daemon-reload`. On macOS: `launchctl bootout gui/$(id -u)/auto.<name>`, delete the plist, `launchctl enable gui/$(id -u)/auto.<name>` to clear any pause.
- List everything as JSON from the Mac: `rex do automations list=true`.

Tell Daniel the name, the host, and when it next runs.

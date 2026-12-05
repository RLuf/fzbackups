# Changelog

Every change to fzbackups, newest first.
Português: [CHANGELOG.pt-BR.md](CHANGELOG.pt-BR.md)

## [1.0.0] - 2026-12-04

- First release: a single script that installs, configures, schedules, backs up, verifies, restores and updates itself.
- Line-by-line conf (`/etc/fzbackups.conf` or `~/.fzbackups.conf`): one path per line, a leading `-` excludes, a folder holding `.fzbackup.ignore` is skipped.
- Schedule at 07:00, 12:00 and 19:00: monthly full on day 15, weekly full on Friday, incremental every other time. A missed run is made up on the next one.
- Backups as `.tar.zst` (GNU tar incremental), read back from the destination and checked by sha256 and entry count.
- Destinations: local folder, Google Drive (log in once, or reuse an existing rclone login), sshfs, cifs and a hand-mounted folder, with a permanent systemd mount.
- Restore by ID, by date and by path, always into an empty folder.
- Manual `prune` with `RETER_MENSAIS`, `RETER_SEMANAIS` and `RETER_DIAS`; nothing is ever deleted on its own.
- A notice at the end of every backup through `wall`, or on the open terminals; log at `/var/log/fzbackups.log` and in the journal.
- Updates: looks for a new version on every run, asks permission, checks the sha256, runs the new version's self-test, replaces itself and shows what changed.
- `fzbackups test`: 19 checks with real backups and restores.
- Bash completion, `--help` in English and Portuguese.

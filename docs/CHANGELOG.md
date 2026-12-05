# Changelog

Every change to fzbackups, newest first.
Português: [CHANGELOG.pt-BR.md](CHANGELOG.pt-BR.md)

## [1.0.7] - 2026-12-05

- Google Drive: a login that uses a service account, or any login that already has a credential, is always kept when `fzbackups dest` runs again. Only a browser login abandoned half-way is redone.
- On a machine without systemd, the destination mount made by fzbackups itself no longer holds the backup lock: the following backups run normally.
- Google Drive: the temporary copy is also deleted when the upload is interrupted with Ctrl-\\.
- The cleanup of leftovers from interrupted runs only removes what is more than one hour old.

## [1.0.6] - 2026-12-05

- Google Drive: if a backup is interrupted during the upload (Ctrl-C, shutdown, service stop), the temporary copy is deleted right away. Anything left by an interrupted run is cleaned at the start of the next run.
- Google Drive: a login abandoned half-way no longer blocks the next login; fzbackups notices the incomplete login and asks for the authorization again.

## [1.0.5] - 2026-12-05

- Check after writing: reading the backup back now works on any filesystem. Before, on disks that accept opening the file in direct mode but refuse the read, the backup was written correctly and reported as failed.
- When reading back fails, the reason given by the system is recorded in the log.

## [1.0.4] - 2026-12-05

- Google Drive: a new login no longer shows on screen the login data that was just saved. Only the notice and the address to authorize in the browser appear.
- New login checked end to end: authorization in the browser, folder mounted, full and incremental backups written and verified, restore identical to the source.

## [1.0.3] - 2026-12-05

- Google Drive: each backup now goes up as one whole file in a single request, from a local temporary copy, instead of a stream in blocks. Measured on a real 1.3 GB backup: written, read back and verified by sha256.

## [1.0.2] - 2026-12-05

- Google Drive: large backups go up in 128 MB blocks and each request is retried up to 40 times, so a backup of several gigabytes gets through when Google answers "quota exceeded".

## [1.0.1] - 2026-12-05

- Safer restores and safer runs, after a full code review.
- Restore and `verify` follow the chain link by link: when a backup of the chain is missing at the destination, the restore stops and says so, with nothing written.
- A destination that is not there (disk unplugged, share not mounted) is never replaced by a local folder: the run ends with the ERRORS notice. `fzbackups dest` leaves a small marker file at the destination for that.
- A file that cannot be read (no permission) is left out and reported in the log and in the notice; the rest of the backup goes on.
- `/folder/*` takes hidden files and folders too. An exclusion with no slash, such as `-*.iso`, applies in every folder.
- A line that points to a link to a folder backs up the folder it points to.
- When the list of paths in the conf changes, the next backup is a full one, so nothing waits for the weekly.
- The success notice tells how many warnings the run had.
- A scheduled run that finds another one stuck for more than 12 hours sends the ERRORS notice.
- Conf values are checked as data: numbers, times and destination addresses are validated before use.
- The one-line installer checks the sha256 of what it downloaded.
- `fzbackups verify --id ID` works as `--help` shows.
- The self-test runs with gzip when zstd is not installed, and now has 22 checks.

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

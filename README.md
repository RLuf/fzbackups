<p align="center">
  <img src="assets/banner.svg" alt="fzbackups: smart portable backup for Linux" width="100%">
</p>

<p align="center">
  <b>English</b> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<p align="center">
  <a href="https://github.com/RLuf/fzbackups/releases/latest"><img src="https://img.shields.io/github/v/release/RLuf/fzbackups?label=release&color=3fb950" alt="Latest release"></a>
  <a href="https://github.com/RLuf/fzbackups/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/RLuf/fzbackups/ci.yml?branch=main&label=CI" alt="CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-CC%20BY%204.0-lightgrey" alt="License: CC BY 4.0"></a>
  <img src="https://img.shields.io/badge/bash-4%2B-4EAA25?logo=gnubash&logoColor=white" alt="bash 4+">
</p>

# fzbackups

Smart portable backup for Linux. One file. One command to install.

```bash
curl -fsSL https://rluf.github.io/fzbackups/fzbackups.sh | bash
```

Website: <https://rluf.github.io/fzbackups/>

## Contents

- [What it is](#what-it-is)
- [Install](#install)
- [First steps (5 minutes)](#first-steps-5-minutes)
- [The conf](#the-conf)
- [Schedule](#schedule)
- [Destinations](#destinations)
- [Restore](#restore)
- [Verify](#verify)
- [Clean up (prune)](#clean-up-prune)
- [Notices and log](#notices-and-log)
- [Updates](#updates)
- [Self-test](#self-test)
- [Commands](#commands)
- [Files and folders](#files-and-folders)
- [Uninstall](#uninstall)
- [License](#license)

## What it is

fzbackups is a single bash script that takes care of your backups from start to finish.

- **Installs itself.** One command. It also installs the tools it needs.
- **Creates the conf.** A plain text file where you list the folders you want to keep safe.
- **Prepares the destination.** A local folder or external disk, Google Drive, another Linux over SSH, a Windows/Samba share, or a folder you mount yourself.
- **Keeps the destination mounted.** Network destinations get a systemd unit that mounts them at every boot.
- **Runs on a schedule.** Every day at 07:00, 12:00 and 19:00.
- **Is smart about size.** A full backup once a month and once a week. Every other run stores only what changed (incremental).
- **Checks every backup.** After writing, it reads the backup back from the destination and compares the sha256 and the number of entries.
- **Tells you how it went.** A notice on your terminal at the end of each backup, plus a log.
- **Never deletes by itself.** Old backups leave only when you run `fzbackups prune`.
- **Updates itself with care.** It asks first, checks the download, tests the new version on your machine, and only then replaces the old one.
- **Tests itself.** `fzbackups test` runs 22 checks with real backups and real restores.

Each backup is one `.tar.zst` file (GNU tar + zstd). You can open it with standard Linux tools on any machine.

## Install

Open a terminal. Paste this line. Press Enter.

```bash
curl -fsSL https://rluf.github.io/fzbackups/fzbackups.sh | bash
```

The same installer by its full address:

```bash
curl -fsSL https://raw.githubusercontent.com/RLuf/fzbackups/main/fzbackups.sh | bash
```

The installer asks two things.

**1. Install for whom?**

| Answer | What it means | Conf file |
|---|---|---|
| `1` The whole computer | Backs up any folder of the machine. Asks for your `sudo` password. | `/etc/fzbackups.conf` |
| `2` Only my user | Backs up your own files. No `sudo`. | `~/.fzbackups.conf` |

**2. Where should backups be stored?** Pick a number from the list. See [Destinations](#destinations).

When it finishes, the schedule is already on and a summary appears on screen.

> **Whole computer or only my user?**
> If you chose *the whole computer*, type `sudo` before every command: `sudo fzbackups run`.
> If you chose *only my user*, type the commands without `sudo`: `fzbackups run`.
> The examples below use `sudo`. Drop it if you installed for your user only.

**Requirements:** Linux with bash 4 or newer and GNU tar. The installer adds `zstd`, `curl` and `flock` when the system does not have them, using `apt`, `dnf`, `yum`, `pacman`, `zypper` or `apk`. On systems without `zstd`, backups are compressed with `gzip`.

## First steps (5 minutes)

### 1. Install

```bash
curl -fsSL https://rluf.github.io/fzbackups/fzbackups.sh | bash
```

Answer the two questions. Done.

### 2. Edit the conf

Open the conf in a text editor:

```bash
sudo nano /etc/fzbackups.conf
```

(For a user install: `nano ~/.fzbackups.conf`.)

Go to the end of the file. Write one line for each folder or file you want in the backup:

```
/home/*
-/home/rluft
/etc
```

Save with `Ctrl+O`, Enter. Leave with `Ctrl+X`.

### 3. Choose the destination

The installer already asked. To choose now, or to change it later:

```bash
sudo fzbackups dest
```

Pick a number and answer the questions. At the end fzbackups writes a small file to the destination and reads it back, so you know it works.

### 4. Run

```bash
sudo fzbackups run
```

The first backup is a full one. It ends with a line like this:

```
Backup done and verified: mensal 20261204-190000, 48213 entries, 4.2 GB
```

From now on it runs by itself at 07:00, 12:00 and 19:00.

### 5. See

```bash
sudo fzbackups list
```

One line per backup: the ID (date and time), the type, the size and when it ended.

```bash
sudo fzbackups status
```

Shows the version, the destination, the next scheduled run and the last backup.

### 6. Restore

```bash
sudo fzbackups restore
```

This brings back the newest backup into a new empty folder: `/var/lib/fzbackups/restore/ID`. Your current files stay untouched. Open that folder and copy what you need.

## The conf

The conf is a plain text file. One line per folder or file.

| You write | What happens |
|---|---|
| `/etc` | The folder goes in whole, with everything inside. |
| `/home/*` | The `*` works: each folder inside `/home` goes in. |
| `-/home/rluft` | A line starting with `-` stays **out** of the backup. |
| `~/Documents` | `~` means your home folder. |
| `# note` | A line starting with `#` is a comment. |

Example:

```
/home/*
-/home/rluft
```

This backs up all of `/home` and skips `/home/rluft`.

**Skip by name:** a `-` line with no slash applies in every folder. `-*.iso` leaves every `.iso` file out; `-node_modules` leaves every folder with that name out.

**Another way to skip a folder:** create an empty file named `.fzbackup.ignore` inside it. The whole folder stays out, with everything inside.

```bash
touch /home/maria/Downloads/.fzbackup.ignore
```

Good to know:

- Write full paths, starting with `/`.
- Keep comments on their own lines. A path line holds only the path.
- `/proc`, `/sys`, `/dev`, `/run` and `/tmp` contents, the backup destination and fzbackups' own working folders are left out automatically.

### Settings

The same file holds the settings, as `KEY=value` lines. The names are in Portuguese.

| Key | Default | Meaning |
|---|---|---|
| `DESTINO_TIPO`, `DESTINO`, `DESTINO_REMOTO` | | The destination. Filled in by `fzbackups dest`. |
| `HORARIOS` | `07:00,12:00,19:00` | Times of the daily runs. |
| `HORA_COMPLETO` | `19:00` | Time of day of the full backups. |
| `DIA_MENSAL` | `15` | Day of the month of the monthly full (1 to 28). |
| `DIA_SEMANAL` | `5` | Weekday of the weekly full: 1 = Monday … 5 = Friday … 7 = Sunday. Names work too (`fri`, `sex`). |
| `RETER_MENSAIS` | `12` | Monthly fulls kept by `prune`. |
| `RETER_SEMANAIS` | `8` | Weekly fulls kept by `prune`. |
| `RETER_DIAS` | `14` | Days of incrementals kept by `prune`. |
| `COMPRESSAO` | `zstd` | `zstd` or `gzip`. |
| `CONFERIR` | `completo` | `completo` reads the backup back and compares. `rapido` checks only the size. |
| `AVISAR` | `sim` | Notice at the end of each backup: `sim` (yes) or `nao` (no). |
| `ATUALIZAR` | `perguntar` | On a new version: `perguntar` (ask) or `nao` (do not look). |
| `IDIOMA` | system language | Language of the messages: `pt` or `en`. |

After changing `HORARIOS`, run:

```bash
sudo fzbackups schedule
```

## Schedule

| When | What runs |
|---|---|
| Every day at 07:00, 12:00 and 19:00 | A backup |
| Day 15 at 19:00 | **Monthly full** |
| Every Friday at 19:00 | **Weekly full** |
| Every other run | **Incremental**: only what changed since the previous backup |

- The very first backup is always a full one.
- If the computer was off at a scheduled time, the backup runs when it is back on. A full that was due is made on the next run.
- Only one backup runs at a time.
- The schedule uses a systemd timer (`fzbackups.timer`). On systems without systemd it uses cron.

Run a backup right now, without waiting:

```bash
sudo fzbackups run            # decides by the calendar
sudo fzbackups run full       # a full backup now
sudo fzbackups run incremental
sudo fzbackups run weekly
sudo fzbackups run monthly
```

### What a backup looks like at the destination

Backups go into a folder with the name of the computer. Each backup has four files:

| File | What it is |
|---|---|
| `fzbackups-HOST-20261204-190000-semanal.tar.zst` | The backup itself |
| `fzbackups-HOST-20261204-190000-semanal.info` | Its record: type, size, sha256, number of entries, start and end |
| `fzbackups-HOST-20261204-190000-semanal.lista.zst` | The list of everything inside |
| `fzbackups-HOST-20261204-190000-semanal.snar.zst` | The state the next incremental starts from |

The ID is the date and time: `20261204-190000` is 4 December 2026 at 19:00:00. The type is `mensal` (monthly full), `semanal` (weekly full), `manual` (a full you asked for) or `incr` (incremental).

## Destinations

Run `sudo fzbackups dest` and pick a number, or give everything on one line as shown below. Network destinations get a permanent mount: a systemd unit (`fzbackups-mount.service`) mounts them at every boot. Each setup ends with a real write-and-read test.

### Local folder or external disk

```bash
sudo fzbackups dest --type local --path /mnt/external-disk/backups
```

### Google Drive

```bash
sudo fzbackups dest --type gdrive
```

- The Google login opens in your browser. Authorize once. It stays saved.
- The access asked for covers only the files fzbackups itself creates.
- Backups go to a Drive folder named `fzbackups`. Choose another name with `--drive-folder NAME`.
- The Drive folder is also mounted on your computer (read-only) so you can look at the backups.
- `rclone` is installed automatically.

**Already use rclone with Google Drive?** fzbackups finds the login and offers to reuse it. You can also point to it directly:

```bash
sudo fzbackups dest --type gdrive --reuse /home/maria/.config/rclone/rclone.conf:gdrive
```

**Computer without a browser (a server)?** On another machine with rclone, run `rclone authorize "drive"`, save the token it prints into a file, then:

```bash
sudo fzbackups dest --type gdrive --token /root/token.txt
```

> **Speed tip (measured):** with rclone's default login, Google limits the upload rate. With your own Google credential, Drive gets much faster:
>
> ```bash
> sudo fzbackups dest --type gdrive --client-id YOUR_ID --client-secret YOUR_SECRET
> ```
>
> How to create one: <https://rclone.org/drive/#making-your-own-client-id>

### Another Linux over SSH (sshfs)

```bash
sudo fzbackups dest --type sshfs --remote maria@192.168.0.10:/srv/backups
```

- fzbackups creates its own SSH key and copies it to the server. You type the server password once.
- If the server only accepts passwords, fzbackups asks for it and stores it protected (mode 600).
- SSH on another port: add `--port 2222`.
- Password from a file: add `--password-file /root/ssh-pass.txt`.

### Windows / Samba share (cifs)

```bash
sudo fzbackups dest --type cifs --remote //192.168.0.20/backups --user maria
```

- It asks for the share password once and stores it protected (mode 600).
- Password from a file: add `--password-file /root/share-pass.txt`.
- Extra mount options: add `--options OPTIONS`.
- This type uses the whole-computer install (`sudo`).

### A folder you mount yourself (manual)

For a NAS or any folder you already mount your own way:

```bash
sudo fzbackups dest --type manual --path /mnt/my-nas
```

### Mount and unmount

```bash
sudo fzbackups mount
sudo fzbackups umount
```

## Restore

Restoring always goes into an **empty folder**. Nothing on your computer is overwritten. You look, then copy what you want.

```bash
sudo fzbackups restore
```

Restores the newest backup into `/var/lib/fzbackups/restore/ID`. (User install: `~/.local/state/fzbackups/restore/ID`.)

| I want | Command |
|---|---|
| The newest backup | `sudo fzbackups restore` |
| A specific backup, by ID | `sudo fzbackups restore --id 20261201-070000` |
| How things were on a date | `sudo fzbackups restore --date 2026-12-01` |
| To choose the folder | `sudo fzbackups restore --to /tmp/back` |
| Only one folder or file | `sudo fzbackups restore /home/maria/Documents` |
| All together | `sudo fzbackups restore --date 2026-12-01 --to /tmp/back /home/maria/Documents` |

- See the IDs with `sudo fzbackups list`.
- `--date` picks the last backup made up to that date.
- Inside the restore folder, files keep their full original path: `/tmp/back/home/maria/Documents/...`.
- fzbackups fetches the full backup and every incremental needed, in the right order. Files deleted along the way come out deleted, exactly as they were at that moment.
- The `--to` folder must be empty or new.

## Verify

Every backup is verified right after it is written: fzbackups reads it back from the destination and compares the sha256 and the number of entries. A backup that does not match is set aside with the name ending in `.falhou` and reported as an error.

Check again whenever you want:

```bash
sudo fzbackups verify                    # the newest backup and the ones it depends on
sudo fzbackups verify --all              # every backup at the destination
sudo fzbackups verify 20261201-070000    # one backup, by ID
```

Each file gets a line: `ok` or `MISMATCH`.

## Clean up (prune)

**Nothing is deleted by itself.** Backups pile up until you decide.

See what would go, without deleting anything:

```bash
sudo fzbackups prune --dry-run
```

Delete:

```bash
sudo fzbackups prune
```

It shows the list and asks for confirmation before deleting.

What stays, with the default numbers:

- The 12 newest monthly fulls (`RETER_MENSAIS`).
- The 8 newest weekly fulls (`RETER_SEMANAIS`).
- Incrementals of the last 14 days (`RETER_DIAS`), together with the full they depend on.
- The newest full and everything after it, always.

Incrementals leave together with their group, so every backup that stays can be restored.

## Notices and log

At the end of each backup a notice appears on the open terminals (via `wall`):

```
fzbackups: success - incr 20261204-120000, 312 entries, 38.5 MB
```

When something goes wrong:

```
fzbackups: ERRORS in the backup of myhost. See the log: /var/log/fzbackups.log
```

Turn the notice off with `AVISAR=nao` in the conf.

Where to read what happened:

| Where | Command |
|---|---|
| Log file | `sudo less /var/log/fzbackups.log` |
| System journal | `journalctl -t fzbackups` |
| Scheduled runs | `journalctl -u fzbackups.service` |

In a user install the log is at `~/.local/state/fzbackups/fzbackups.log`, and the scheduled runs are in `journalctl --user -u fzbackups.service`.

## Updates

Each time you run a command, fzbackups looks for a new version. When there is one, it asks:

```
A new fzbackups version is available: X.Y.Z (yours is A.B.C).
Update now? (y/n)
```

If you say yes, it:

1. Downloads the new version.
2. Compares it with the published sha256.
3. Runs the new version's self-test on your machine.
4. Replaces the program. The previous one is kept beside it as `fzbackups.prev`.
5. Shows the changelog: what changed.

If any step does not pass, nothing is replaced.

Scheduled backups never stop to ask: they write a line in the log telling you a new version exists.

```bash
sudo fzbackups update       # look for a new version now
fzbackups changelog         # version history
```

To turn the check off, set `ATUALIZAR=nao` in the conf.

## Self-test

```bash
fzbackups test
```

Runs 22 checks with real backups and real restores, inside a temporary folder. Your conf and your backups are not touched. It covers:

- reading the conf: includes, excludes and settings;
- the first backup becoming a monthly full;
- incrementals holding only what changed;
- `-` lines and `.fzbackup.ignore` staying out;
- restoring a chain identical to the source, deletions included;
- restoring an earlier point by ID, and a single path;
- the Friday 19:00 weekly full and the day 15 monthly full;
- a run that was due on Friday being made up later;
- sha256 verification, and a corrupted file being caught;
- the success notice and the error notice;
- prune in simulation, and prune keeping whole chains;
- bash completion and `--help`.

The same self-test runs before every update.

## Commands

```
fzbackups [--yes] COMMAND [options]
```

| Command | What it does |
|---|---|
| `install [--system\|--user]` | Installs, creates the conf, sets the destination, enables the schedule |
| `dest [options]` | Chooses and prepares the destination (asks whatever you did not give) |
| `run [auto\|incremental\|weekly\|monthly\|full]` | Backs up now (`auto` decides by the calendar) |
| `list` | Shows the backups at the destination |
| `restore [--id ID\|--date DATE] [--to FOLDER] [PATH...]` | Restores into an empty folder |
| `verify [--all\|--id ID]` | Reads from the destination and checks the sha256 |
| `prune [--dry-run]` | Deletes old backups per `RETER_*`, only when you ask |
| `status` | Shows version, destination, schedule and last backup |
| `schedule` | Rebuilds the schedule after changing `HORARIOS` |
| `mount` / `umount` | Mounts or unmounts the destination |
| `update` | Looks for a new version, tests it, replaces and shows what changed |
| `changelog` | Shows the version history |
| `test` | Self-test: real backups and restores in a temporary folder |
| `completion [--install]` | TAB completion for bash |
| `uninstall` | Removes the program (conf and backups stay) |
| `--help` | Help |
| `--version` | Version |

Options of `dest`:

| Option | Used with | Meaning |
|---|---|---|
| `--type local\|gdrive\|sshfs\|cifs\|manual` | all | Kind of destination |
| `--path FOLDER` | all | Destination folder or mount point |
| `--remote TARGET` | sshfs, cifs | `user@server:/folder` or `//server/folder` |
| `--user NAME` | cifs | Share user |
| `--password-file FILE` | sshfs, cifs | File holding the password |
| `--port N` | sshfs | SSH port |
| `--options OPTIONS` | cifs | Extra mount options |
| `--drive-folder NAME` | gdrive | Folder in Drive (default: `fzbackups`) |
| `--reuse FILE:REMOTE` | gdrive | Reuse an existing rclone login |
| `--token FILE` | gdrive | Token made by `rclone authorize "drive"` |
| `--client-id ID --client-secret S` | gdrive | Your own Google credential (much faster transfers) |

- `--yes` answers yes to every question: `sudo fzbackups --yes prune`.
- Typing `fzbackups` alone shows the status.
- Press TAB to complete commands and options in bash.
- The program speaks English or Portuguese, following the language of your system.
- Commands also answer in Portuguese: `instalar`, `destino`, `rodar`, `listar`, `restaurar`, `conferir`, `limpar`, `estado`, `agenda`, `montar`, `desmontar`, `atualizar`, `teste`, `desinstalar`, `ajuda`.

## Files and folders

| What | Whole computer (`sudo`) | Only my user |
|---|---|---|
| Program | `/usr/local/bin/fzbackups` | `~/.local/bin/fzbackups` |
| Conf | `/etc/fzbackups.conf` | `~/.fzbackups.conf` |
| Log | `/var/log/fzbackups.log` | `~/.local/state/fzbackups/fzbackups.log` |
| Working folder (catalogue, restores) | `/var/lib/fzbackups/` | `~/.local/state/fzbackups/` |
| Saved logins and keys | `/etc/fzbackups/` | `~/.config/fzbackups/` |
| Schedule and mount units | `/etc/systemd/system/` | `~/.config/systemd/user/` |
| Default mount point | `/mnt/fzbackups` | `~/fzbackups-destino` |
| Bash completion | `/usr/share/bash-completion/completions/fzbackups` | `~/.local/share/bash-completion/completions/fzbackups` |

At the destination, backups are in a folder named after the computer: `DESTINATION/HOST/`.

## Uninstall

```bash
sudo fzbackups uninstall
```

It asks for confirmation. It removes the program, the schedule, the mount unit and the bash completion.

**Your conf, your saved logins, the log and all your backups stay where they are.**

## License

[CC BY 4.0](LICENSE) © 2026 Roger Luft

Repository: <https://github.com/RLuf/fzbackups>

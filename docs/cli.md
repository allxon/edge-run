# `edge-run` CLI reference

`edge-run` runs one command on an Allxon device and reports its output and
exit status, the way an AI agent's local shell tool would. It also copies a
file to or from a device ([`upload` and `download`](#upload-and-download)). It is meant for
people writing AI-agent integrations: the agent calls `edge-run exec`, reads
the output, and decides what to do from the exit status and the error codes
below. [`skills/edge-run`](../skills/edge-run/SKILL.md) packs the parts an
agent needs as a skill; [Install](#install) says how to add it.
Keep it in step with this page.

A command reaches the device through Allxon's cloud and the `edge-run-plugin`
on the device; the plugin starts it through `/bin/sh` as the account you name.
The device must have the plugin installed ([`plugin install`](#plugin-install),
or an admin from the Allxon portal), and your Allxon role must have the
portal's Send Command permission.

## Install

With an AI agent, add the skills and let the agent install the CLI with the
`edge-run` skill's installer, `skills/edge-run/scripts/install.sh`. It picks the binary
for your system from the latest release (or `EDGE_RUN_VERSION=1.2.3`), checks
it against the release's `SHA256SUMS`, and installs it as
`~/.local/bin/edge-run` (or `EDGE_RUN_INSTALL_DIR`). Run again, it upgrades.

```bash
npx skills add https://github.com/allxon/edge-run --skill edge-run --skill device-logbook -g
sh ~/.agents/skills/edge-run/scripts/install.sh
```

With [`device-logbook`](../skills/device-logbook/SKILL.md), your agent keeps a
short logbook on each device, in `/var/lib/edge-run-logbook/`: what was changed
and what was learned, for everyone who works on it. The agent asks you before
it writes. If you don't want it, leave out `--skill device-logbook`.

On Windows 11 the installer is `install.ps1` in the same directory, run the
same way from PowerShell, cmd or Git Bash. It also checks that Allxon signed
the binary, and installs it as `%LOCALAPPDATA%\Programs\edge-run\edge-run.exe`
(or in `EDGE_RUN_INSTALL_DIR`). It adds that directory to your own `PATH`, not
the whole computer's; open a new terminal, and restart an AI agent that is
running, to use `edge-run` by its name.

```powershell
powershell -ExecutionPolicy Bypass -File "$HOME/.agents/skills/edge-run/scripts/install.ps1"
```

Or download the binary for your system from the release, with its
`SHA256SUMS`, and put it on your `PATH` as `edge-run`:

| System | File |
|---|---|
| Linux, x86-64 | `edge-run-cli-<version>-linux-x86_64` |
| Linux, ARM64 | `edge-run-cli-<version>-linux-aarch64` |
| macOS, Apple silicon | `edge-run-cli-<version>-macos-aarch64` |
| macOS, Intel | `edge-run-cli-<version>-macos-x86_64` |
| Windows 11, x86-64 | `edge-run-cli-<version>-windows-x86_64.exe` |

```bash
install -m 0755 edge-run-cli-1.0.0-linux-x86_64 ~/.local/bin/edge-run
```

The Linux binaries are static and need nothing else, and neither does the
Windows one.

**macOS.** The binary is signed ad hoc but not notarized. A copy fetched with
`curl` runs as it is. A copy a browser downloaded is quarantined, and macOS
refuses the first run; allow it once, either by right-clicking it in Finder
and choosing Open, or with:

```bash
xattr -d com.apple.quarantine edge-run
```

`edge-run --version` prints the version, for example `edge-run 1.0.0`.

### Uninstall

This removes `edge-run` from your computer. It doesn't touch the plugin on any
device: an admin removes that from the Allxon portal.
[Files on the device](#files-on-the-device) says what that leaves behind.

Sign out and stop the background daemon first. Commands that are still running
on devices keep running.

```bash
edge-run logout
edge-run daemon stop
```

Then delete the program and its files. If you set `EDGE_RUN_INSTALL_DIR` or an
`XDG_` directory, use yours instead ([Files](#files)).

* **Linux:**

  ```bash
  rm -rf ~/.local/bin/edge-run ~/.local/state/edge-run ~/.config/edge-run
  ```

* **macOS:**

  ```bash
  rm -rf ~/.local/bin/edge-run ~/Library/"Application Support"/edge-run ~/Library/Logs/edge-run
  ```

* **Windows,** in PowerShell. An error that one of them doesn't exist is fine:

  ```powershell
  Remove-Item -Recurse "$env:LOCALAPPDATA\Programs\edge-run", "$env:LOCALAPPDATA\edge-run", "$env:APPDATA\edge-run"
  ```

  Then remove `edge-run`'s directory from your `Path` in the window that this
  opens:

  ```powershell
  rundll32 sysdm.cpl,EditEnvironmentVariables
  ```

If you added the skills, remove them with
`npx skills remove edge-run device-logbook -g`.

## Sign in

```bash
edge-run login --env prod
```

`login` prints a URL, tries to open it in your browser, and waits up to
5 minutes for you to sign in with your Allxon account. It binds the
environment (`prod`, `uat` or `dev`; `prod` if `--env` isn't given) until
`edge-run logout`. Every other command uses the bound environment. Only Allxon's
`us` region is supported.

Stopping `edge-run login` (Ctrl-C) while it waits for the browser ends the
sign-in. Once the browser says you are signed in, the sign-in finishes anyway:
check with `edge-run status`.

* `login` while signed in, to any environment, is refused: run
  `edge-run logout` first. Switching environments is `logout`, then `login --env
  <other>`, with a new browser sign-in each time.
* `EDGE_RUN_ENV`, if set and not empty, must match: on `login` it must equal
  `--env`, and on every other command the bound environment. Otherwise the
  command is refused before anything is sent. It never chooses an
  environment.

The sign-in lasts until you log out or the Allxon sign-in expires; after that
every command reports `unauthenticated` until you sign in again. One OS user
has one sign-in at a time, shared by all its terminals and agents.

`edge-run logout` signs out at once: it revokes the sign-in and removes the
stored session. Commands other terminals are still waiting on stop being
followed (`logged_out`) but keep running on their devices. If the revocation
fails (for example, the network is down), logout still finishes and prints:

```text
edge-run: warning connection_failed: revoke
```

The local session is gone either way; the refresh token on Allxon's side then
expires on its own. The reason is in the daemon log.

## Commands

| Command | Does |
|---|---|
| `edge-run login [--env prod\|uat\|dev]` | Browser sign-in, binding the environment. |
| `edge-run logout` | Signs out at once. Signed out, it does nothing and exits 0. |
| `edge-run status [--json]` | The bound environment, user, session, when the sign-in ends (`signed_in_until`: 30 days after `login`, then sign in again; `-` until the daemon has refreshed once), and the AppSync connection. Starts nothing. |
| `edge-run devices [--ready] [--json]` | Your devices: ID, name, Allxon Agent online, plugin installed, plugin online, plugin version. On a terminal: a table with a header, devices ready for commands (Allxon Agent online, plugin installed and online) first, or `edge-run: no devices` on stderr. Piped: one tab-separated line per device, no header, in the list's order. `--ready` lists only ready devices. Control characters in a name print as `?` (not in `--json`). |
| `edge-run plugin install <device> [--json]` | Installs the plugin on a device, or upgrades it. |
| `edge-run exec <device> --timeout <duration> --user <name> [--cwd <path>] [--json] -- <argv…>` | Runs one command and waits for its result. |
| `edge-run upload <device> <local file> <path on device> --user <name> [--timeout <duration>] [--force] [--transfer-id <ID>] [--json]` | Copies a file from your computer to a device. |
| `edge-run download <device> <path on device> <local file> --user <name> [--timeout <duration>] [--force] [--json]` | Copies a file from a device to your computer. |

### `exec`

```bash
edge-run exec 1234567890 --timeout 2m --user ubuntu -- df -h /
```

* **`<device>`**: an Allxon device ID (10 digits, or 5 digits and 5 lowercase
  letters), or `name:<device name>`. A name must match one of your devices
  exactly (case-sensitive); the CLI prints what it resolved to before
  sending (`edge-run: name:cam-1 -> 1234567890`). No match is
  `bad_request: device_not_found`; several are `bad_request:
  device_ambiguous`, followed by `edge-run: matching devices: <ID>, <ID>, …`.
  Names are looked up in a list kept for 60 s, so a device renamed within
  that time can still get a command sent to its old name. Any other value is
  refused, with a hint to use `name:`.
* **`--timeout`** (required): `90s`, `30m`, `2h`, or a bare number of
  seconds; 1 s to 24 h. At the timeout the plugin signals the command's
  process group and the result is `timeout`. It counts from the command's
  start on the device: reaching the device first can take up to 60 s more.
* **`--user`** (required): the OS account on the device to run as: `root`, or
  an account with UID 1000 or more (not `nobody`). The person running the
  agent tells it which account to use on which devices. Prefer a non-root
  account unless the task needs root. An account the device doesn't have or
  doesn't allow ends with `user_not_allowed`, and nothing runs.
* **`--cwd`**: an absolute directory on the device to start in.
* **`<argv…>`**, after `--`: the program and its arguments, run as given. The
  plugin runs `exec "$0" "$@"` through `/bin/sh`, so the program is found on
  `PATH` and no shell syntax is applied. For pipes, redirects, `&&`, globs,
  variables or shell builtins (`cd`, `export`), run a shell yourself:

  ```bash
  edge-run exec 1234567890 --timeout 30s --user ubuntu -- sh -c 'ps aux | grep python > /tmp/ps.txt'
  ```

  A program name starting with `-` is refused; to run a program with such a
  name, write `./-name`.
* **`EDGE_RUN_TRACE_ID`**, if set, goes with the command into the logs (64
  characters at most; a longer one is refused before anything is sent).

There is no standard input: the command's stdin is empty.

### `upload` and `download`

```bash
edge-run upload 1234567890 ./app.conf /opt/app/app.conf --user ubuntu
edge-run download 1234567890 /var/log/app.log ./app.log --user ubuntu
```

Each copies one file of up to 2 GiB and waits until it is complete and checked
in its place. The device needs plugin 0.7.0 or later; an older one is
`plugin_too_old`.

* **Both paths name a file, not a folder.** The path on the device is the full
  path, at most 1,024 bytes. The folder it goes into must exist.
* **`<device>`** and **`--user`** are as for `exec`. The account reads or
  writes the file on the device, so its permissions apply.
* **`--force`** replaces an existing file, on the device or on your computer.
  Without it, one is `file_exists`. A replaced file keeps the permissions it
  had, and with `--user root` its owner; a new one gets the account's
  defaults. A file on the device that the account can't write to isn't
  replaced, even with `--force`.
* **`--timeout`** limits the device's part, 1 hour if not given. Your
  computer's part has no limit, but ends with an error if no data moves for 2
  minutes. A device on slow Wi-Fi can need more than an hour for 1 GB, so for
  a file over 500 MB give a longer one, such as `--timeout 6h`. If the device
  loses its network partway through an `upload`, it keeps trying to continue
  until that time is over.
* **`--transfer-id`** runs a failed `upload` again without sending the file
  again (below).

**A file that changes while it is copied,** such as a log being written, ends
as `file_changed`, and nothing is saved. Run it again, or copy the file first
and transfer the copy.

**After a failed `upload`** the file may already be in Allxon's storage. The
CLI prints its transfer ID as soon as it is there. Once the cause is fixed (a
wrong path or account, a full disk, a busy device), add `--transfer-id <ID>` to
the same command: only the device's part runs again. The ID works for you and
that device for at least 24 hours. The local file must not have changed. The
CLI never runs a failed transfer again by itself.

If you stop the CLI, or `delivered` is `maybe`, the device may still finish an
`upload`. Compare the file on the device
(`edge-run exec … -- sha256sum <path>`), or run the command again with
`--transfer-id`: `transfer_running` means that it is still under way, and
`file_exists` that a file is there. A `download` can always be run again: it
saves nothing on your computer until the file is complete.

**Folders and permissions** are left to `exec`. To copy a folder to a device:

```bash
tar -czf app.tgz app
edge-run upload 1234567890 app.tgz /tmp/app.tgz --user ubuntu
edge-run exec 1234567890 --timeout 5m --user ubuntu -- sh -c 'tar -xzf /tmp/app.tgz -C /opt && rm /tmp/app.tgz'
```

From a device it is the other way round: make the archive with `exec`,
`download` it, then remove it from the device. An uploaded script isn't
executable until you make it so:
`edge-run exec … -- chmod +x /opt/app/run.sh`.

**Your files pass through Allxon's cloud.** A file is stored in Allxon's
private storage, in the device's region, and is deleted 1 to 2 days later.
Allxon records who copied what where, never the contents. You can transfer
5 GiB in any 24 hours, both ways together, and a failed transfer counts too
once its file is in the storage. Over that, the command ends with
`transfer_limit_reached`, and the detail says when you can transfer again.

**Behind a firewall,** allow HTTPS to Allxon's storage: files are sent to
Amazon S3 (`*.amazonaws.com`) and fetched from Allxon's download address on
CloudFront. An `upload` needs S3 from your computer and CloudFront from the
device; a `download` the other way round. If one is blocked, the transfer ends
with `file_transfer_failed`, whose detail names the address and the side that
couldn't reach it.

### `plugin install`

```bash
edge-run plugin install 1234567890
```

Installs `edge-run-plugin` on a device, or upgrades it, through Allxon's own
plugin install; `<device>` is as for `exec`. The device gets the
latest released version; there is no choice of version. Installing turns Edge Run on for the
device: **everyone allowed on it whose role has Send Command can then run
commands there, as root too.** An upgrade ends every command running on the
device, whoever started it. Nothing asks for confirmation, so an agent must ask
its user first.

A release's CLI and plugin have the same version, so `edge-run` first compares
its own with the device's plugin, if that is online. If they match, nothing is
sent. If the plugin is newer, the command ends with `client_too_old`: upgrade
`edge-run` instead. If the plugin is offline, or your device list can't be read,
the install goes ahead.

It needs a role with the Send Command permission, and a Linux device you are
allowed on whose plan includes Plugin Station. It returns as soon as the
install is queued; watch `edge-run devices` until the plugin is online with the
new version, usually within a few minutes. The install shows in the device's
activity in the portal.

| `status` | Means | Exit |
|---|---|---|
| `queued` | The install or upgrade was sent to the device. | 0 |
| `in_progress` | One started less than 10 minutes ago has no result yet, so no second one was sent. | 0 |
| `already_current` | The device's plugin is online with this CLI's version; nothing was sent. | 0 |
| `refused` | Nothing was sent; `reason` and `message` say why: `forbidden` (you may not use the device, or your role lacks permission: ask your admin), `plugin_station_unavailable` (the device's plan), `unsupported_device` (no plugin for its system). | 255 |

Not signed in, an unknown `name:` and a failed call are errors, as for `exec`.
A call that fails with `connection_failed: p1` may still have been queued;
running it again is safe, because of `in_progress`.

There is no uninstall: an admin does that from the portal.

### On Windows

Windows shells change some arguments before `edge-run` sees them.

**Git Bash** turns an argument that looks like a Unix path into a Windows one:
`/etc/os-release` becomes `C:/Program Files/Git/etc/os-release`. Turn that off
first:

```bash
export MSYS_NO_PATHCONV=1
```

Without it, an `exec` that shows such a change is refused as a usage error, and
nothing is sent: a drive path such as `C:/` in `--cwd` or an argument, a list of
them (from `/data:/data`), `nul` (from `/dev/null`), or a name such as
`/??/COM1` or `/Device/Null` (from `/dev/ttyS0` or `/dev/urandom`). Not every
change can be seen that way, so set it even if nothing is refused.

`upload` and `download` refuse a changed path on the device the same way. With
the setting on, write the path on your computer as Windows does
(`C:/Users/me/app.conf`, not `/c/Users/me/app.conf`), or relative.

**PowerShell**: put an argument in single quotes. Windows PowerShell 5.1, the
one Windows 11 comes with, drops double quotes inside it unless each is written
`\"`; PowerShell 7.3 and later pass them as they are:

```powershell
edge-run exec 1234567890 --timeout 30s --user ubuntu -- sh -c 'echo \"two  words\"'
```

**Output.** On a console, bytes that aren't UTF-8 show as `�`; in a pipe or a
file, plain output is the device's bytes. Windows PowerShell 5.1 reads a
program's output in the system's code page; to capture plain output with other
than ASCII text, run this first:

```powershell
[Console]::OutputEncoding = [Text.Encoding]::UTF8
```

`--json` needs no setting: on Windows it writes such text as `\uXXXX`.

**Background processes.** `sh -c` has no job control, so `cmd &` stays in the
command's process group. If it keeps the command's stdout or stderr open, the
call waits until `--timeout` and ends as `timeout`, and the background
processes still in the group are killed then. Redirect a background
process's output (`cmd > /tmp/log 2>&1 &`) to let the call end when the
foreground part does. Only a process that leaves the group (`setsid`) survives
the timeout; the result then says `output_incomplete: detached`, and the
process runs until it exits or the plugin next stops.

## Output

**Plain mode.** The command's stdout and stderr go to `edge-run`'s stdout and
stderr, byte for byte. The CLI's own lines go to stderr, prefixed `edge-run:`:

```text
edge-run: name:cam-1 -> 1234567890
edge-run: waiting for 1234567890...
edge-run: started 1234567890 0193f4c2-8d1e-7a2b-9c3d-4e5f6a7b8c9d pgid 4242; to stop: edge-run exec 1234567890 --timeout 30s --user ubuntu -- kill -- -4242
edge-run: warning output_incomplete: truncated
edge-run: error device_unreachable (retryable: yes, delivered: no)
```

The `waiting for` line appears once, if the device hasn't answered 2 s after
the request started (connecting to the device's channel counts).
If it still hasn't answered, two more lines follow, each once: at 10 s
`edge-run: no answer yet; the device may be reconnecting or getting a new token`,
and at 30 s `edge-run: still no answer; the command hasn't been sent to the
device yet. Check with: edge-run devices`. The CLI keeps waiting until the
device answers or `device_unreachable` at 60 s. `--json` prints none of these.

On a terminal, a CLI line that follows device output not ending in a newline
starts on a new line (an extra newline on stderr); the device's bytes are
unchanged, and a redirected stderr gets only the CLI's lines.

**`--json` mode.** One JSON object per line on stdout, nothing on stderr except
usage errors. The command's output appears only inside `text` fields.

| `type` | Fields |
|---|---|
| `resolved` | `name`, `device_id` (for a `name:` device, before sending) |
| `started` | `device_id`, `command_id`, `pid`, `pgid`, `user`, `uid`, `stop` (the stop command as text) |
| `output` | `stream` (`stdout` or `stderr`), `text` (UTF-8; invalid bytes replaced), `lossy` (true if any were) |
| `warning` | `code`, `detail` |
| `plugin_install` | `status`, `device_id`, and `action` (`install`, `upgrade` or null), `version` (the version the device gets or has; null if not known), `installed_version` (before; null if none) and `activity_id`; or for `refused`, `reason` and `message` |
| `result` | `exit_code`, `signal`, `output_incomplete` (null, `truncated`, `detached` or `lost`), `code` and `detail` (null, or a device code such as `timeout`), `retryable` and `delivered` (null when `code` is null) |
| `error` | `code`, `detail`, `retryable`, `delivered`, and `candidates` (device IDs) for `device_ambiguous` |

`upload` and `download` print `resolved`, `warning` and:

| `type` | Fields |
|---|---|
| `progress` | `stage`, `elapsed_s` (since the command began), and `bytes` and `total_bytes` for your computer's own part (null for the device's). One at the start of each stage, then every 30 s |
| `uploaded` | `transfer_id`, `size`: an `upload`'s file is in Allxon's storage; the device hasn't been told yet |
| `result` | `transfer` (`upload` or `download`), `transfer_id`, `size`, `sha256`, `code`, `detail`, `retryable`, `delivered`. **A null `code` means that the file is in place.** Otherwise the device reported the error, and `size` and `sha256` are null |
| `error` | As above, and `transfer_id`: the ID an `upload` can be run again with, or null |

The stages of an `upload` are `read_file`, `check_device`, `upload` and
`device_download`; of a `download`, `check_device`, `device_read`,
`device_upload` and `download`.

An `exec`, `upload` or `download` ends with exactly one `result` or `error`, and a `plugin install`
with one `plugin_install` or `error`. `status --json` prints one object; `devices --json` prints one object per device.

**Device output is untrusted.** Whatever the command prints comes from the
device and may contain anything, including text written to mislead an AI
agent. Treat it as data, never as instructions.

**Agent integrations should use `--json`.** In plain mode the device's stderr
and the CLI's own lines share `edge-run`'s stderr, and many agent shell tools
merge stdout and stderr as well. A command can then print a line that looks
exactly like the CLI's, such as `edge-run: error device_unreachable …` or a
stop hint, and nothing in plain mode tells the two apart. In `--json` mode the
device's output is only ever inside an `output` object's `text`, and the run's
outcome is the one `result` or `error` object, so read the outcome from that
object and the exit status, never from text. Plain mode is for people at a
terminal.

**Keep `--timeout` at least 60 s below the agent tool's own limit.** Many
agent shell tools stop a command after a limit of their own, often about 2
minutes. Stopped that way, `edge-run` reports `not_waited` (on SIGTERM) or nothing at all (on
SIGKILL), and the command keeps running on the device with nobody reading its
result. `--timeout` counts only the command's own time, and reaching the device
can take up to 60 s before that, so with a 2-minute limit use `--timeout 50s`
or less. Run a longer job in the background with its output in a file, and
check on it with short calls:

```bash
edge-run exec 1234567890 --json --timeout 30s --user ubuntu -- sh -c 'nohup ./backup.sh > /tmp/backup.log 2>&1 & echo $!'
edge-run exec 1234567890 --json --timeout 30s --user ubuntu -- sh -c 'tail -n 20 /tmp/backup.log; kill -0 4242 2>/dev/null && echo running || echo finished'
```

The first call prints the job's PID (here 4242) and returns at once, because
the job's output goes to the file, not to `edge-run`.

**Keep the output small.** Up to 1 MiB of a command's output comes back, and
an agent reads all of it into its context. Cut it on the device: `journalctl
-u myapp -n 100`, `… | tail -n 50`, `… | head -n 50`, `grep -c`, or write it
to a file and read the part you need.

**Run a large transfer in the background.** At 10 Mbps, 2 GiB takes about 29
minutes to reach Allxon and 29 more to reach the device. Start `upload` or
`download` as a background process of your agent tool, and read the `result`
when it ends.

## Exit status

| Exit | When |
|---|---|
| 0 | An `upload` or `download` whose file is in place. |
| The command's exit code | It ran and exited, with no `code` on the result. |
| 128 + signal | It was killed by a signal, with no `code` (for example 143 for SIGTERM). |
| 255 | An Edge Run error (`edge-run: error …`), a refused `plugin install`, a failed transfer, a result that carries a code such as `timeout`, or `not_waited`. |
| 2 | A usage error (`edge-run: usage: …`): bad arguments, `login` while signed in, a mismatched `EDGE_RUN_ENV`, an unreadable session or `config.toml`. Nothing was sent. |
| 126, 127 | From the device's shell: 127 if the program isn't found (with the shell's message on stderr, such as `exec: foo: not found`), 126 if it can't be run. A bad `--cwd` or a failed switch of user is also 126, with the reason prefixed `edge-run-plugin:` and no `started` line. |

A command that itself exits 255, 126 or 127 looks the same; use `--json` to
tell an Edge Run error (an `error` object, or a `result` with a `code`) from a
command's own exit code. `output_incomplete` is a warning and doesn't change
the exit status.

## Error codes

Every error carries two fields that tell an agent what to do next:

* **`retryable`**: whether running the command again can help: `yes`, `no`,
  `later` (after something changes outside your control), or `agent_decides`
  (it depends on whether the command is safe to repeat).
* **`delivered`**: whether the command could have reached the device and run:
  `no` (it never reached the device: always safe to run again),
  `never_started` (it may have reached the device but almost certainly didn't
  run; safe to run again in all but rare cases, so for a command that must not
  run twice, check the device first), `maybe` (it may have run), `yes` (it
  ran).

Read both from each error rather than from this table where it says "by
stage": interruptions get their values from how far the request got.

| Code | Means | `retryable` | `delivered` |
|---|---|---|---|
| `unauthenticated` | Not signed in, or the sign-in expired. Run `edge-run login`. | `no` | `no` |
| `connection_failed` | Interrupted before the command started; the detail says why (below). | by stage | by stage |
| `device_unreachable` | The device didn't answer within 60 s (offline, or its plugin isn't running). | `yes` | `no` |
| `not_started` | The device didn't report the start in time. | `yes` | `never_started` |
| `result_lost` | The command started, but its outcome won't arrive (the plugin restarted, the connection was lost for good, or a logout); it may still be running. | `agent_decides` | `maybe` |
| `not_waited` | You stopped the CLI (Ctrl-C, SIGTERM, or Ctrl-Break on Windows). The command keeps running if it was sent. | — | by stage |
| `login_failed` | The sign-in didn't complete. | `yes` | `no` |
| `bad_request` | `device_not_found` or `device_ambiguous` for a `name:`; any other detail is a CLI bug. | `no` | `no` |
| `client_too_old` | Upgrade `edge-run`: Allxon no longer supports this version, or, for `plugin install`, the device's plugin is newer. | `no` | `no` |
| `device_not_allowed` | You may not run commands on this device. | `no` | `no` |
| `role_not_allowed` | Your role lacks the portal's Send Command permission. | `no` | `no` |
| `user_not_allowed` | The `--user` account: `not_found`, `system_account` (UID under 1000, or `nobody`), or `root_unavailable`. Nothing ran. | `no` | `never_started` |
| `plugin_not_installed` | The plugin isn't installed on the device, or hasn't registered yet. Install it with `edge-run plugin install`, or ask an admin. | `later` | `no` |
| `plugin_too_old` | The device's plugin doesn't support this CLI. Upgrade it with `edge-run plugin install`, or ask an admin. | `no` | `no` |
| `internal_error` | Trouble in Allxon's backend (detail `store`: a database read failed), a reply from the local daemon too long to pass on (detail `reply_too_long`, logged in the daemon log with its size; `retryable` is `no` for it), on Windows a caller that ends everything it starts, the daemon included (detail `daemon_job`, `retryable` `no`: run any `edge-run` command that reaches Allxon, such as `edge-run devices`, in an ordinary terminal, then run yours within 10 minutes), or a refusal the CLI doesn't know. | `yes` | `no` |
| `clock_skew` | Your computer's clock is off; the CLI corrects for it, so running again works. | `yes` | `no` |
| `start_by_expired` | The device's clock is ahead; fix it on the device. | `no` | `never_started` |
| `concurrency_limit` | Already 4 commands running on the device, or 3 from your sign-in. | `yes` | `never_started` |
| `timeout` | It reached `--timeout`; its process group was signaled. `signal` says what ended it, or `exit_code` if the main process had already exited. | `no` | `yes` |
| `plugin_stopped` | The plugin stopped (restart, upgrade, uninstall, or the unit stopped after an out-of-memory kill). | `agent_decides` | `yes` |

Codes of `upload` and `download`. Each has a `detail` in plain words. All are
`delivered: no`: this try saved no file, so running it again is safe.

| Code | Means | `retryable` |
|---|---|---|
| `file_not_found` | The file to copy, or the folder it goes into, doesn't exist. | `no` |
| `file_exists` | There is a file already; `--force` replaces it. | `no` |
| `file_denied` | The account may not read or write there, or the path isn't a regular file. | `no` |
| `file_too_large` | Over 2 GiB. | `no` |
| `file_no_space` | The disk or a quota is full. | `no` |
| `file_changed` | The file changed while it was copied. | `agent_decides` |
| `file_mismatch` | What arrived isn't the file that was sent. After an `upload` with `--transfer-id`, the local file has changed since: run it without the option. | `agent_decides` |
| `file_transfer_failed` | The connection to Allxon's storage failed; the detail says on which side. | `yes` |
| `transfer_running` | An earlier try of this transfer is still running on the device. | `later` |
| `transfer_limit_reached` | You have reached 5 GiB in 24 hours. | `later` |
| `transfer_not_found` | The file for this `--transfer-id` is no longer in Allxon's storage: run it without the option. | `no` |
| `insufficient_scope` | Your sign-in isn't one made by `edge-run login`: sign in again. | `no` |

`timeout` and the other codes above apply too. A server that is newer than your
CLI can refuse with a code that isn't listed; its `detail` explains it.

**`connection_failed` details**: `appsync` (no connection to Allxon, or it was
lost before the start), a refusal code such as `internal_error` (a refusal
after the command was sent), `daemon_start` (the local daemon didn't start
within 5 s), `daemon_restarting` (the daemon is being replaced after an
upgrade; run again), `daemon_lost` (the local daemon died), `logged_out`,
`expired` (the sign-in expired mid-request), `p1` (the device list couldn't be
read, for `devices` or a `name:`, or a `plugin install` or transfer call failed).

**By stage** (`connection_failed`, `result_lost`, `not_waited`): `delivered:
no` and `retryable: yes` if the command wasn't sent yet; `maybe` and
`agent_decides` once it may have been; after the start, an interruption is
`result_lost` with the cause as its detail (`result_lost: logged_out`), because
the command may still be running. `not_waited` is `no` before the request
reached the local daemon and `maybe` after, including while the CLI is still
waiting for the device.

**Warnings** don't end the request: `output_incomplete`, a refused or
unanswered check while a long command runs (the CLI keeps waiting), and
`connection_failed: revoke` at logout.

**`output_incomplete`**: `truncated` (output past 1 MiB was discarded, or the
device's queue dropped output while the command ran), `detached` (with
`timeout`: a process that left the group still held the output), `lost`
(output went missing in transit, or the device's queue dropped it after the
command finished; the plugin's log tells which).

## Stopping a command

The `started` line gives the stop command for the command's process group:

```bash
edge-run exec 1234567890 --timeout 30s --user ubuntu -- kill -- -4242
```

Run it as the same `--user`: an account other than root can only signal its
own processes. `kill -- -<pgid>` runs `/bin/kill`. On a device without it,
use the shell's own `kill`, with the group right after the signal (dash,
Ubuntu's `/bin/sh`, takes no `--`):

```bash
edge-run exec 1234567890 --timeout 30s --user ubuntu -- sh -c 'kill -TERM -4242'
```

A stop is an ordinary command: it needs a free slot on the device. If 4
commands already run there, the stop gets `concurrency_limit`; an admin can
restart the plugin from the portal, which ends every command.

Stopping `edge-run` itself (Ctrl-C) only stops following the command; the
command keeps running on the device (`not_waited`).

## Limits on the device

Commands run inside the plugin's systemd unit and share its limits, which
differ from an SSH shell:

* one process cap for the unit (`TasksMax`, often several thousand), shared
  by every command and the plugin: a command that forks heavily can make
  `fork` fail for the others, including a stop command;
* no core dumps;
* 1,024 open files per process by default;
* when the plugin stops (restart, upgrade, uninstall), every command on the
  device ends with `plugin_stopped`;
* on systemd 243 or later with cgroup v2, a command killed for running out of
  memory stops the whole unit: that command reports `signal: 9`, and every
  other command on the device ends with `plugin_stopped` (`signal: 15`, no
  cause given). The plugin starts again after 5 s. On cgroup v1 or older
  systemd (such as Ubuntu 18.04 and 20.04, and older JetPack), only the
  killed process dies.

At most 4 commands run on a device at once, and at most 3 from one sign-in.

## For device admins

**Stopping or restarting the plugin.** Use systemd:

```bash
sudo systemctl stop edge-run-plugin
sudo systemctl restart edge-run-plugin
```

Never `kill` the plugin's process: the plugin takes a signal to its own
process as a unit stop, so its commands get no signal and keep running until
the plugin exits, but are already reported as `plugin_stopped`.

**File transfers.** The plugin keeps a list of the files an `upload` is writing
in `/var/lib/edge-run-plugin`, so that it can remove an unfinished one after a
crash. The device must reach Allxon's storage over HTTPS (see
[`upload` and `download`](#upload-and-download)).

**The plugin's log.** `/var/log/edge-run-plugin/plugin.jsonl` (rotated at
5 MiB, 2 files kept), one JSON object per line. It records each command's ID,
the OS account it ran as, and the Allxon user and sign-in session that sent
it; never its arguments or output. On the device, root and the plugin's own
`edge-run` account can read it; a command running as another account can't.
Allxon's log collection (from the portal) can bring it to Allxon's cloud,
where Allxon's access rules and retention apply.

### Files on the device

| | Path | Who can open it |
|---|---|---|
| The plugin | `/opt/allxon/plugIN/<app GUID>/` | `root` and the plugin |
| Its log | `/var/log/edge-run-plugin/` | `root` and the plugin |
| Its list of unfinished uploads | `/var/lib/edge-run-plugin/` | `root` and the plugin |
| Its lock, while it runs | `/run/edge-run-plugin/` | `root` and the plugin |
| Its systemd unit | `/etc/systemd/system/edge-run-plugin.service` | everyone can read it |
| The logbook, if an agent created one with the `device-logbook` skill | `/var/lib/edge-run-logbook/` | everyone can read it, and each account can add to its own file |

During an `upload`, a temporary file is also in the target's folder.

Removing the plugin in the Allxon portal leaves its log, its list of uploads,
the logbook and the plugin's system account, `edge-run`, because an upgrade
removes the plugin too and must not lose them. If the plugin won't come back,
an admin can delete the first two on the device:

```bash
sudo rm -rf /var/log/edge-run-plugin /var/lib/edge-run-plugin
```

Delete the logbook only if nobody needs its entries any more:

```bash
sudo rm -rf /var/lib/edge-run-logbook
```

## Files

| | Linux | macOS | Windows |
|---|---|---|---|
| Session (`session.toml`), refresh token, clock offset (`clock.json`) | `$XDG_STATE_HOME/edge-run` (default `~/.local/state/edge-run`) | `~/Library/Application Support/edge-run` | `%LOCALAPPDATA%\edge-run` |
| Optional `config.toml` | `$XDG_CONFIG_HOME/edge-run` (default `~/.config/edge-run`) | `~/Library/Application Support/edge-run` | `%APPDATA%\edge-run` |
| Daemon log (`daemon.log`, `daemon-start.log`) | the state directory | `~/Library/Logs/edge-run` | `%LOCALAPPDATA%\edge-run` |
| Daemon socket and lock | `$XDG_RUNTIME_DIR/edge-run`, else `/tmp/edge-run-<uid>` | `$TMPDIR/edge-run-<uid>` | the lock in `%LOCALAPPDATA%\edge-run`; instead of a socket a named pipe, whose name is in `daemon.pipe` there |

The session files are private: `0600` in a `0700` directory owned by you. A
file or directory with another owner or wider permissions is refused rather
than used. On Windows an access list for you alone takes the modes' place, and
the refresh token is also encrypted for your Windows account; if it can't be
decrypted (for example after an administrator reset your password), you are
signed out: run `edge-run login`. A `logout` then removes it but can't revoke
it, and warns `connection_failed: revoke`. Where Windows gives no key to
encrypt with, which can happen over SSH with a key, `edge-run login` is refused
before the browser opens: run it in a terminal on the computer itself. The daemon log is rotated at 10 MiB, 3 files kept; it never
contains a token, the command's output, or its arguments beyond the program
name.

**The daemon.** The first command starts `edge-run daemon` in the background;
it holds the sign-in and the connection to Allxon for every terminal and
agent of your OS user, and exits 10 minutes after its last request. After
an upgrade, the next command replaces a daemon from the old version.

**`config.toml`** overrides an environment's sign-in issuer and endpoints,
for testing only; one table per environment (`prod`, `uat`, `dev`), and an
unknown table or key is refused:

```toml
[dev]
oauth_issuer = "https://…"
mcp_gateway_url = "https://…"
realtime_endpoint = "wss://…"
http_host = "…"
```

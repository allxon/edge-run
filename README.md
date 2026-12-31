# Allxon Edge Run

Run a shell command on an Allxon-managed device from your own computer, and
get its output and exit status back, like a local terminal. Your AI agent
can do the same through the `edge-run` skill.

Install the skills for your AI agent (Claude Code, Cursor and others):

```bash
npx skills add https://github.com/allxon/edge-run --skill edge-run --skill device-logbook -g
```

With `device-logbook`, your agent keeps a short logbook on each device: what
was changed there and what was learned, for everyone who works on it. The agent
asks you before it writes. If you don't want it, leave out
`--skill device-logbook`.

The agent then offers to install the `edge-run` CLI with the skill's
installer, `install.sh` or on Windows `install.ps1` in
`skills/edge-run/scripts`. It downloads the CLI for your system (Linux or
macOS on x86-64 or ARM64, or Windows 11) from this repository's Releases and
checks it against the release's `SHA256SUMS`.

The device needs Allxon's `edge-run-plugin`, and your Allxon role needs the
Send Command permission. The full reference is [docs/cli.md](docs/cli.md).

This repository is published from Allxon's own: each release replaces its
contents. Report problems to Allxon support.

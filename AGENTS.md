# hwlab

hwlab runs Omarchy as if on another laptop. It follows Omarchy's conventions, so code can move between the two.

# Layout

- `bin/hwlab` routes `hwlab <command>` to `bin/hwlab-<command>`. Every command starts with a `# hwlab:summary=` line, which `hwlab --help` lists.
- `lib/hwlab.sh` holds what every command shares: paths, the recorded commands, the writable directories, the private DMI fields.
- `lib/stage.sh` builds a run's stage from a profile and reports what the run did. `lib/sandbox.sh` runs as root inside the namespace and lays the stage over the machine.
- `lib/stubs/` holds the stand-ins for real commands. `@STAGE@` and other placeholders are filled in per run, never read from the environment: Omarchy's root-side detectors clear it (`env -i PATH=/usr/bin`).
- `profiles/` holds one laptop per JSON file.

# Style

- Bash 5, `#!/bin/bash`, two-space indentation, `set -euo pipefail` in commands.
- `[[ ]]` for string and file tests, `(( ))` for numbers. In `[[ ]]`, don't quote variables, but do quote string literals compared against.
- A full `if`/`else` for two-path control flow.
- `jq` reads and writes profiles. Don't parse JSON with `grep` or `sed`.
- Comments say why, not what.

# Profiles

- Every profile names its source in `source`: `hwlab capture`, a linux-hardware.org probe, a kernel `.dts`, an Omarchy issue. Say what was filled in by hand.
- Never include serial numbers, UUIDs or asset tags (`HWLAB_PRIVATE_DMI`, `soc0/serial_number`); `test/profiles-test.sh` checks this. A profile captured from someone's own machine also leaves out firmware versions and accessories.
- When an Omarchy step doesn't act on a profile, fix the profile if the profile is wrong. If hwlab can't express what the step reads, add that to hwlab or list it under "What it doesn't emulate" in the README. Don't bend a profile to get past a missing feature.

# Sandbox

- Nothing may reach the host. A new place setup writes to becomes a throwaway copy (`HWLAB_WRITABLE`), and a new command that changes the machine joins `HWLAB_RECORDED`.
- A bind over a symlink lands on its target. Multi-call binaries (kmod) go through `lib/stubs/multicall`.

# Tests

- `test/all` runs every `test/*-test.sh`. Run it once, at the end.
- A test must fail without the change it covers. Check that by reverting the change.
- Keep tests proportional, and test behavior, not the implementation's text.
- Write test output to a log file and read it; don't pipe it through `grep` or `head`.

# Git

- Commits are atomic and their messages succinct, describing the change.

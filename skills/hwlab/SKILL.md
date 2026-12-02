---
name: hwlab
description: Check how Omarchy's hardware setup behaves on laptops you don't have, with hwlab. Use when changing anything under install/hardware/, a bin/omarchy-hw-* detector, or a package list a hardware step installs; when asked whether a fix works on a specific laptop (ThinkPad, MacBook, Surface, Framework, XPS, ROG, Snapdragon...); or when reproducing a hardware issue reported on GitHub. Triggers: hardware setup, omarchy-apply-hardware, omarchy-hw-match, DMI, PCI ID, device tree, "does this work on <laptop>".
---

# hwlab

hwlab runs Omarchy's hardware setup as if on another laptop, in an unprivileged sandbox, and reports what it would install, enable and write. Nothing reaches the real machine, so run it freely; it takes about two seconds per laptop.

It fakes the laptop's identity (DMI, PCI devices, power supplies, lid, input devices, device tree, `uname -m`), not its behavior. Loaded modules, `/proc/cpuinfo`, `/proc/meminfo`, ACPI and I2C devices are still this machine's. A step that reads those isn't testable here: say so rather than trust its result.

## Commands

Always pass `--omarchy` with the tree being changed (a checkout or worktree); the default is the installed `/usr/share/omarchy`. Profiles can be named by any unique part of their name.

```sh
hwlab ls                                              # the laptops
hwlab inspect <profile>                               # what a laptop has: DMI, PCI, device tree
hwlab check --omarchy <tree> --json                   # every laptop; exits 1 if any setup fails
hwlab check --omarchy <tree> --json <profile>...      # just these laptops
hwlab apply-hardware <profile> --omarchy <tree> --json
hwlab run <profile> --omarchy <tree> --report -- <command>   # any command, as on that laptop
```

`check --json` prints an array, `apply-hardware --json` one object:

```json
{
  "profile": "lenovo-yoga-slim-7x",
  "title": "Lenovo Yoga Slim 7x (14Q8X9)",
  "exit": 0,
  "steps": ["asus-rog.sh", "...", "lenovo/yoga-slim7x.sh"],
  "failed_step": null,
  "calls": [{"command": "omarchy-pkg-add", "args": "linux-firmware-qcom qcom-firmware-extract"}],
  "changes": [{"kind": "written", "path": "/etc/modules-load.d/yoga-slim7x.conf"}]
}
```

`exit` is the setup's exit status, `-1` when the run couldn't report (then `error` says why). `failed_step` is the step that stopped the setup. `calls` are the commands it would have run (package installs, `systemctl`, boot changes), and `changes` the files it would have written, changed or deleted.

## Checking a change

1. Run `hwlab check --omarchy <tree before the change> --json` and the same on the tree with it. In a git repo, a worktree at the base commit is the before tree.
2. Compare per laptop. A change is right when the laptops it targets gain exactly the intended `calls` and `changes`, and every other laptop's result is unchanged. Any laptop whose `exit` turns nonzero is a regression.
3. When the laptop in question has no profile, find one close to it with `hwlab ls` and `hwlab inspect`, or say that none fits. Don't conclude it works on a laptop hwlab can't represent.

## Reproducing a reported issue

Find the reporter's laptop with `hwlab ls`. If it's missing, a new profile can be built from the issue's `inxi`, `dmidecode` or `lspci -nn` output, in the shape of the existing ones (see the hwlab README), with the issue named in `source` and no serial numbers. Then show the failure with `apply-hardware` on the tree the reporter ran, and its absence on the fixed tree.

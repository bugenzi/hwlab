---
name: hwlab
description: Check how Omarchy's hardware setup behaves on laptops you don't have, with hwlab. Use when changing anything under install/hardware/, a bin/omarchy-hw-* detector, or a package list a hardware step installs; when asked whether a fix works on a specific laptop (ThinkPad, MacBook, Surface, Framework, XPS, ROG, Snapdragon...); or when reproducing a hardware issue reported on GitHub. Triggers: hardware setup, omarchy-apply-hardware, omarchy-hw-match, DMI, PCI ID, device tree, "does this work on <laptop>".
---

# hwlab

hwlab runs Omarchy's hardware setup as if on another laptop, in an unprivileged sandbox, and reports what it would install, enable and write. Nothing reaches the real machine, so run it freely; it takes about two seconds per laptop.

It fakes the laptop's identity (DMI, CPU, memory, PCI, ACPI, I2C, USB and platform devices, power supplies, lid, input devices, display, loaded modules, device tree, `uname -m`), not its behavior, and shows nothing of the machine running it, so results are the same on every machine. Sleep, audio, firmware and `/sys/devices/system/cpu` are still this machine's: a step that reads those isn't testable here, so say so rather than trust its result.

## Commands

Run from the Omarchy checkout being changed, and hwlab runs that tree; elsewhere it runs the installed `/usr/share/omarchy`. `--omarchy <tree>` names one explicitly. Profiles can be named by any unique part of their name.

```sh
hwlab diff <base-ref> --json                          # what the change does on every laptop
hwlab diff <base-ref> --json <profile>...             # just these laptops
hwlab apply-hardware <profile> --json                 # everything setup does on one laptop
hwlab check --json                                    # every laptop; exits 1 if any setup fails
hwlab coverage                                        # which laptops each step acts on; steps none exercises
hwlab ls                                              # the laptops
hwlab inspect <profile>                               # what a laptop has: DMI, PCI, device tree
hwlab run <profile> --report -- <command>             # any command, as on that laptop
```

`apply-hardware --json` prints one laptop's result; `check --json` an array of them:

```json
{
  "profile": "lenovo-yoga-slim-7x",
  "title": "Lenovo Yoga Slim 7x (14Q8X9)",
  "exit": 0,
  "steps": ["asus-rog.sh", "...", "lenovo/yoga-slim7x.sh"],
  "failed_step": null,
  "calls": [{"command": "omarchy-pkg-add", "args": "linux-firmware-qcom qcom-firmware-extract", "step": "qualcomm/firmware.sh", "query": false}],
  "changes": [{"kind": "written", "path": "/etc/modules-load.d/yoga-slim7x.conf", "content": "..."}]
}
```

`exit` is the setup's exit status, `-1` when the run couldn't report (then `error` says why). `failed_step` is the step that stopped the setup. `calls` are the commands it would have run, each with the step that ran it; `query: true` marks those that only ask about the machine. `changes` are the files it would have written, changed or deleted, with the contents of text files. The install user and kernel release read as `$USER` and `$KERNEL`.

`diff --json` prints `{"base": ..., "laptops": [...]}`, one entry per laptop with `before` and `after` (`exit`, `failed_step`, `error`), `calls_added`, `calls_removed`, `files_added`, `files_removed`, `files_changed` (each with `before` and `after` contents), and `differs`, `regressed` and `fixed`. `touched` lists the files the change touches, each with the `steps` that run it (`setup` for the setup's own scripts, none when setup doesn't run it), and the laptops it `runs_on` and `acts_on`.

## Checking a change

1. Run `hwlab diff <base> --json` in the checkout, where `<base>` is the commit the change builds on (usually `quattro`; `HEAD` for uncommitted changes only). It exits 1 when any laptop regressed.
2. A change is right when the laptops it targets gain exactly the intended calls and file contents, and no other laptop `differs`. A laptop that `regressed` is a bug; run `hwlab apply-hardware <profile>` to see its install log.
3. A file in `touched` with steps but an empty `acts_on` isn't tested by the diff, and one with no steps isn't run by hardware setup at all, so "0 differ" says nothing about it. Say so, or add a profile for the hardware it targets.
4. When the laptop in question has no profile, find one close to it with `hwlab ls` and `hwlab inspect`, and if it differs in a part the step reads (memory, CPU model, a PCI ID), run that one with `--set`, e.g. `--set '.memory_kib = 8000000'`. Say that none fits when that isn't enough. Don't conclude it works on a laptop hwlab can't represent.

## Reproducing a reported issue

Find the reporter's laptop with `hwlab ls`. If it's missing, a new profile can be built from the issue's `inxi`, `dmidecode` or `lspci -nn` output, in the shape of the existing ones (see the hwlab README), with the issue named in `source` and no serial numbers. Then show the failure with `apply-hardware` on the tree the reporter ran, and its absence on the fixed tree.

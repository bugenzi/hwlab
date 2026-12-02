# hwlab

Run [Omarchy](https://omarchy.org)'s hardware setup as if it were on a laptop you don't have.

Omarchy configures itself per machine: a Razer gets the NVIDIA drivers and OpenRazer, a T2 MacBook its T2 kernel, a Snapdragon laptop its firmware and kernel parameters. hwlab lets you see what that setup does on 24 laptops without owning any of them. It's useful for checking a change to the hardware setup, or reproducing a bug someone reported from a laptop you've never touched.

```
$ hwlab apply-hardware razer --omarchy ~/omarchy
steps run:
  asus-rog.sh
  framework16.sh
  razer.sh
  ...

== Razer Blade 16 (2024, RZ09-0510, Core i9-14900HX, RTX 4090)
exit status: 0

would run:
  omarchy-pkg-add linux-omarchy-openrazer openrazer-driver
  groupadd -rf openrazer
  usermod -aG openrazer you
  ...
  omarchy-pkg-add linux-omarchy-nvidia-open nvidia-utils libva-nvidia-driver nvidia-container-toolkit
  omarchy-pkg-add sof-firmware

would change:
  written  /etc/mkinitcpio.conf.d/nvidia.conf
  written  /etc/modprobe.d/iwlwifi-disable-eht.conf
  written  /etc/modprobe.d/nvidia.conf
  written  /var/log/omarchy-install.log
```

## How it works

A profile describes a laptop the way software sees it: its DMI strings, PCI devices, power supplies, lid, input devices and, on ARM, its device tree. hwlab runs Omarchy in a sandbox where `/sys`, `/proc` and `uname -m` report that laptop.

Nothing inside reaches the real system. `/etc` and `/usr/lib/systemd/system-sleep` are throwaway copies, `/var/log` starts empty, and commands that change the machine (`pacman`, `systemctl`, `modprobe`, `mkinitcpio`, `omarchy-pkg-add`, the boot loader tools) are recorded instead of run. It needs no root: the sandbox is an unprivileged user and mount namespace. A laptop takes about two seconds.

## Install

hwlab needs Linux with unprivileged user namespaces, `bash`, `jq` and `unshare`. Omarchy has them all.

```sh
git clone https://github.com/bugenzi/hwlab
ln -s "$PWD/hwlab/bin/hwlab" ~/.local/bin/hwlab
```

## Use

```sh
hwlab ls                                    # the laptops
hwlab inspect slim-7x                       # one laptop; any unique part of its name works
hwlab apply-hardware z13 --omarchy ~/omarchy
hwlab check --omarchy ~/omarchy             # every laptop side by side; exits 1 if any fails
hwlab run razer                             # a shell on that laptop
hwlab run arm --report -- some-script       # what a script would run and change there
hwlab capture my-laptop                     # this machine as a profile
```

`--omarchy` points at an Omarchy checkout; the default is the installed `/usr/share/omarchy`.

For example, on a machine with no PCI bus `lspci` fails, and before omacom/omarchy#19603 was fixed that stopped the setup:

```
$ hwlab apply-hardware arm-board-no-pci --omarchy <omarchy before 87ad67b>
end of the install log:
  [..] Starting: .../install/hardware/fix-bcm43xx.sh
  pcilib: Cannot open /proc/bus/pci
  lspci: Cannot find any working access method.
  [..] Failed: .../install/hardware/fix-bcm43xx.sh (exit code: 1)
```

## In CI and for agents

`hwlab check` runs every laptop in parallel, about 25 seconds for all of them, and exits 1 if any laptop's setup fails. `apply-hardware --json` and `check --json` give each laptop's result as JSON: its exit status, the setup steps, the step that failed, the commands it would have run and the files it would have changed. Paths into the Omarchy tree read as `$OMARCHY_PATH`, so results from different machines compare.

`.github/workflows/test.yml` runs the tests, then checks every laptop against Omarchy's `quattro` branch on each push and once a day. GitHub's Ubuntu runners need `kernel.apparmor_restrict_unprivileged_userns=0` for the sandbox; the workflow sets it.

`skills/hwlab/SKILL.md` tells an AI agent when and how to use hwlab. Copy it to `~/.claude/skills/hwlab/` for Claude Code.

## Profiles

Each laptop is `profiles/<name>.json`, in the shape `hwlab capture` writes. Its `source` says where the data came from: a captured machine, a public [linux-hardware.org](https://linux-hardware.org) probe, a kernel device tree, an Omarchy issue. `pci: null` means the laptop has no PCI bus. Every PCI key besides `slot` and `lspci` becomes a sysfs attribute of the device.

ARM laptops are told apart by their device tree:

```json
"arch": "aarch64",
"device_tree": {"compatible": ["lenovo,yoga-slim7x", "qcom,x1e80100"], "model": "Lenovo Yoga Slim 7x"},
"soc0": {"family": "Snapdragon", "machine": "X1E80100", "soc_id": "555"}
```

`compatible` and `model` are the root node's, from the board's `.dts` in the kernel tree (`arch/arm64/boot/dts/`). `soc0` becomes `/sys/devices/soc0`, which the Surface Pro 11 setup reads to tell its LCD model from its OLED one.

To add a laptop, run `hwlab capture` on it, or build the file from a public `dmidecode` and `lspci -nn` dump and name the dump in `source`. `capture` leaves out serial numbers, UUIDs, asset tags and firmware versions. It does record whatever is plugged in, so unplug accessories first or remove them from the file.

## What it doesn't emulate

hwlab emulates a laptop's identity, not its behavior. It shows what Omarchy would set up, not whether the Wi-Fi then works. These still come from the machine running hwlab:

- Drivers, firmware, loaded modules, sleep, audio and displays. `lsmod` lists this machine's modules, so `fix-surface-keyboard.sh` picks this machine's `pinctrl_*`.
- `/proc/cpuinfo`, `/proc/meminfo`, ACPI devices and I2C devices, so `intel/lpmd.sh`, `intel/thermald.sh`, `low-memory.sh`, `intel/ipu7-camera.sh`, `nvidia.sh`'s powerd step and the Dell haptic touchpad follow this machine. Results for these steps differ between machines.
- Binaries. Only `uname` reports the profile's architecture: ARM-only tools such as `qcom-firmware-extract` aren't here, and there's no `/boot/dtbs`.
- `/proc/device-tree`, which procfs won't take. Omarchy falls back to `/sys/firmware/devicetree/base`, which hwlab provides.

`/usr` and `/var/lib` are read-only apart from the copies above, so a step that writes there fails in hwlab even though it would work on the laptop.

## Tests

```sh
test/all
```

## License

MIT

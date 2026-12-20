# hwlab

Run [Omarchy](https://omarchy.org)'s hardware setup as if it were on a laptop you don't have.

Omarchy configures itself per machine: a Razer gets the NVIDIA drivers and OpenRazer, a T2 MacBook its T2 kernel, a Snapdragon laptop its firmware and kernel parameters. hwlab lets you see what that setup does on 25 laptops without owning any of them: what a change to it does on each one, or the bug someone reported from a laptop you've never touched.

Change a hardware step, then see what the change does on every laptop:

```
$ cd ~/omarchy
$ hwlab diff quattro
hwlab: running the Omarchy checkout at /home/you/omarchy
Comparing quattro (9623d416d)
     with /home/you/omarchy

== apple-macbook-pro-16-2019-t2  Apple MacBookPro16,1 (16-inch, 2019, T2)
  REGRESSED
  its install log: hwlab apply-hardware apple-macbook-pro-16-2019-t2 --omarchy /home/you/omarchy
  exit 0 -> exit 1 at apple/fix-mbp16-1-gpu-order.sh
  - helpers/flush-packages.sh  systemctl enable thermald.service

== asus-rog-zephyrus-g14-ga403uv  ASUS ROG Zephyrus G14 (2024, GA403UV, Ryzen 9 8945HS, RTX 4060)
== razer-blade-16-rz09-0510  Razer Blade 16 (2024, RZ09-0510, Core i9-14900HX, RTX 4090)
  ~ nvidia.sh  written  /etc/modprobe.d/nvidia.conf
      @@ -1 +1 @@
      -options nvidia_drm modeset=1
      +options nvidia_drm modeset=1 fbdev=1

3 of 25 laptops differ, 1 regressed.
```

Each command and file is shown after the step that runs or writes it. Laptops a change leaves alone aren't shown, and laptops it treats alike are shown once. Here the MacBook's setup now stops early, so the thermald it would have enabled at the end goes too. After the laptops, diff lists each file the change touches that hardware setup runs, with the laptops it acts on. A step that acts on none, such as one for an MSI laptop when there's no MSI profile, differs on none, and diff says the change isn't tested rather than letting "0 differ" pass for safe. All 25 laptops, before and after, take about half a minute on 8 cores. Or see everything Omarchy sets up on one laptop:

```
$ hwlab apply-hardware razer

== Razer Blade 16 (2024, RZ09-0510, Core i9-14900HX, RTX 4090)
exit status: 0

would run:
  razer.sh                   omarchy-pkg-add linux-omarchy-openrazer openrazer-driver
  razer.sh                   groupadd -rf openrazer
  razer.sh                   usermod -aG openrazer $USER
  network.sh                 systemctl disable iwd.service systemd-networkd.service ...
  network.sh                 systemctl mask systemd-networkd-wait-online.service
  bluetooth.sh               systemctl enable bluetooth.service
  nvidia.sh                  omarchy-pkg-add linux-omarchy-nvidia-open nvidia-utils libva-nvidia-driver nvidia-container-toolkit
  intel/lpmd.sh              omarchy-pkg-add intel-lpmd
  intel/thermald.sh          omarchy-pkg-add thermald
  intel/sof-firmware.sh      omarchy-pkg-add sof-firmware
  helpers/flush-packages.sh  systemctl enable intel_lpmd.service thermald.service

would change:
  nvidia.sh                  written  /etc/mkinitcpio.conf.d/nvidia.conf
  intel/fix-wifi7-eht.sh     written  /etc/modprobe.d/iwlwifi-disable-eht.conf
  nvidia.sh                  written  /etc/modprobe.d/nvidia.conf
  low-memory.sh              written  /etc/sysctl.d/99-omarchy-watermark.conf
```

## How it works

A profile describes a laptop the way software sees it: its DMI strings, CPU, memory, PCI, ACPI, I2C, USB and platform devices, power supplies, lid, input devices, display, loaded modules and, on ARM, its device tree. hwlab runs Omarchy in a sandbox where `/sys`, `/proc` and `uname -m` report that laptop, and nothing of the machine running hwlab: what a profile leaves out reads as absent. So a laptop's result is all but the same on every machine that runs it; what still comes from this machine is listed under [What it doesn't emulate](#what-it-doesnt-emulate).

Nothing inside reaches the real system. `/etc` and `/usr/lib/systemd/system-sleep` are throwaway copies, `/var/log` and `/var/lib/omarchy` start empty, as on a fresh install, and commands that change the machine (`pacman`, `systemctl`, `modprobe`, `mkinitcpio`, `omarchy-pkg-add`, the boot loader tools) are recorded instead of run. It needs no root: the sandbox is an unprivileged user and mount namespace. A laptop takes about two seconds.

The sandbox keeps setup from changing the machine by mistake; it is not a security boundary. Code in it runs as you, can read your files and reach the network, so run only Omarchy trees you'd run anyway. To check a pull request from someone you don't know, run it in CI (below), where the runner is thrown away.

## Install

hwlab needs Linux with unprivileged user namespaces, `bash`, `jq` and `unshare`. Omarchy has them all.

```sh
git clone https://github.com/bugenzi/hwlab
ln -s "$PWD/hwlab/bin/hwlab" ~/.local/bin/hwlab
```

## Use

Run these from an Omarchy checkout and they run it; elsewhere they run the installed `/usr/share/omarchy`. `--omarchy DIR` names a tree explicitly.

```sh
hwlab diff quattro                          # your branch against quattro, on every laptop
hwlab diff HEAD                             # just your uncommitted changes
hwlab diff /usr/share/omarchy               # the checkout against the installed Omarchy
hwlab diff quattro razer z13                # just these laptops

hwlab apply-hardware z13                    # everything the setup does on one laptop
hwlab check                                 # every laptop's setup passes; exits 1 if any fails
hwlab coverage                              # which laptops each step acts on, and which steps none does
hwlab diff quattro --set '.memory_kib = 8000000'   # every laptop, as if it had 8 GB

hwlab ls                                    # the laptops
hwlab inspect slim-7x                       # one laptop; any unique part of its name works
hwlab run razer                             # a shell on that laptop
hwlab run arm --report -- some-script       # what a script would run and change there
hwlab capture my-laptop                     # this machine as a profile
```

`diff` takes the tree before the change as a git ref of the checkout, or a directory, and the checkout as it is now, uncommitted changes included, as the tree after. For each laptop whose result differs it shows the commands added and removed, each after the step that runs it, the files written or no longer written, and a diff of each file's contents. It exits 1 when a laptop whose setup passed before fails after, and 0 otherwise. A laptop that fails both before and after is listed first: its steps after the failure ran on neither side, so the diff says nothing about them. Both trees run on the same machine, so whatever hwlab doesn't emulate is the same on both sides and doesn't show up as a difference.

`coverage` runs every laptop and lists each step under `install/hardware` with the laptops it acts on. The steps that act on no laptop are the hardware hwlab can't yet say anything about, or a profile it gets wrong: a profile for a laptop with that hardware would cover it.

Reports leave out calls that only ask about the machine (`systemctl is-active`, `pacman -Q`, `omarchy-pkg-present`); `--json` keeps them, marked `"query": true`.

For example, on a machine with no PCI bus `lspci` fails, and before omacom/omarchy#19603 was fixed that stopped the setup:

```
$ hwlab apply-hardware arm-board-no-pci --omarchy <omarchy before 87ad67b>
...
end of the install log:
  [..] Starting: .../install/hardware/fix-bcm43xx.sh
  pcilib: Cannot open /proc/bus/pci
  lspci: Cannot find any working access method.
  [..] Failed: .../install/hardware/fix-bcm43xx.sh (exit code: 1)
```

## In CI and for agents

`diff --json`, `check --json` and `apply-hardware --json` give results as JSON: each laptop's exit status, the setup steps, the step that failed, the commands it would have run with the step that ran each, and the files it would have changed with their contents (text files up to 64 KiB). Paths into the Omarchy tree, the install user and the kernel release read as `$OMARCHY_PATH`, `$USER` and `$KERNEL`, so results from different machines compare.

To check every pull request to Omarchy, add a workflow like this to it:

```yaml
name: hardware
on: pull_request
permissions:
  contents: read
jobs:
  hwlab:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v5
        with:
          fetch-depth: 0
      - uses: actions/checkout@v5
        with:
          repository: bugenzi/hwlab
          path: .hwlab
      # Ubuntu's AppArmor blocks unprivileged user namespaces, which the sandbox is made of.
      - run: sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
      - name: What this pull request does on each laptop
        env:
          BASE: origin/${{ github.base_ref }}
        run: |
          status=0
          .hwlab/bin/hwlab diff "$BASE" --omarchy . >hwlab.txt || status=$?
          cat hwlab.txt
          { echo '```'; cat hwlab.txt; echo '```'; } >>"$GITHUB_STEP_SUMMARY"
          exit $status
```

The job shows what the pull request changes on each laptop, and fails when it breaks one. hwlab's own `.github/workflows/test.yml` runs its tests, then checks every laptop against Omarchy's `quattro` branch on each push and once a day.

`skills/hwlab/SKILL.md` tells an AI agent when and how to use hwlab. Copy it to `~/.claude/skills/hwlab/` for Claude Code.

## Profiles

Each laptop is `profiles/<name>.json`, in the shape `hwlab capture` writes. Its `source` says where the data came from: a captured machine, a public [linux-hardware.org](https://linux-hardware.org) probe, a kernel device tree, an Omarchy issue, and what was filled in by hand.

| Field | Becomes | Read by, for example |
|---|---|---|
| `dmi` | `/sys/class/dmi/id/*` | `omarchy-hw-match` |
| `cpu` | `/proc/cpuinfo`: `vendor_id`, `family`, `model`, `model_name`, `cpus` on x86; `implementer`, `part` on ARM | `omarchy-hw-intel`, `intel/lpmd.sh`, `intel/thermald.sh` |
| `memory_kib` | `MemTotal` in `/proc/meminfo`, and `free` | `low-memory.sh` |
| `pci` | `/sys/bus/pci/devices` and `lspci`; `null` for no PCI bus. Every key but `slot`, `lspci`, `driver` and `files` is a sysfs attribute. `driver` is the bound driver's name, `files` the device's deeper files, such as amdgpu's `hwmon/hwmon0/in1_label`, which reads `vddnb` on an APU | `omarchy-hw-pci`, `nvidia.sh`, `gpu-memory.sh` |
| `acpi` | `/sys/bus/acpi/devices/<HID>:<n>` | `nvidia.sh` (`NVDA0820`), `intel/ipu7-camera.sh` |
| `i2c`, `usb` | `/sys/bus/i2c/devices`, `/sys/bus/usb/devices`. Without `i2c`, the I2C devices i2c-hid input names show (`VEN_06CB:00 06CB:D0B9 Touchpad` is `i2c-VEN_06CB:00`) | the Dell haptic touchpad, fingerprint readers |
| `platform` | `/sys/devices/platform`, `/sys/bus/platform/devices` | |
| `power_supply`, `lid` | `/sys/class/power_supply`, `/proc/acpi/button/lid` | `omarchy-battery-present`, `omarchy-hw-laptop` |
| `input` | `/proc/bus/input/devices` and `/sys/class/input`; `sw` is a device's switch capabilities, `"1"` for a lid switch | `fix-synaptic-touchpad.sh`, `omarchy-hw-laptop` |
| `display` | `drivers`: one `/sys/class/drm/card<n>` per GPU driver; `edid`: the internal panel's EDID up to its product code, in hex | `vulkan.sh`, the XPS OLED and Snapdragon panel checks |
| `backlight` | `/sys/class/backlight` | |
| `modules` | `/proc/modules` and `lsmod` | `fix-surface-keyboard.sh` |
| `files` | any single attribute under the paths above, such as `/sys/devices/platform/thinkpad_acpi/dytc_lapmode` | `intel/thermald.sh` |

A variant of a laptop extends its profile: its own fields merge over the other's (objects merge, arrays replace), then its `set`, a jq program, edits what it inherited. `framework-laptop-13-amd-7040` is the owner's WCN7850 Framework with the MediaTek Wi-Fi it ships with:

```json
{
  "extends": "framework-laptop-13-amd-7040-wcn7850",
  "title": "Framework Laptop 13 (AMD Ryzen 7040)",
  "source": "...",
  "set": ".pci |= map(if .class == \"0x028000\" then {slot, class, vendor: \"0x14c3\", device: \"0x0616\"} else . end)"
}
```

For a variant you only need once, `--set` takes the same jq on any command and applies it to every laptop in the run.

ARM laptops are told apart by their device tree:

```json
"arch": "aarch64",
"device_tree": {"compatible": ["lenovo,yoga-slim7x", "qcom,x1e80100"], "model": "Lenovo Yoga Slim 7x"},
"soc0": {"family": "Snapdragon", "machine": "X1E80100", "soc_id": "555"}
```

`compatible` and `model` are the root node's, from the board's `.dts` in the kernel tree (`arch/arm64/boot/dts/`). `soc0` becomes `/sys/devices/soc0`, which the Surface Pro 11 setup reads to tell its LCD model from its OLED one.

To add a laptop, run `hwlab capture` on it, or build the file from a public `dmidecode` and `lspci -nn` dump and name the dump in `source`. `capture` leaves out serial numbers, UUIDs, asset tags, firmware versions and all of the EDID past the panel's product code. It does record whatever is plugged in, so unplug accessories first or remove them from the file. Every profile states `cpu` and `memory_kib`; `test/profiles-test.sh` checks this.

## What it doesn't emulate

hwlab emulates a laptop's identity, not its behavior. It shows what Omarchy would set up, not whether the Wi-Fi then works. These still come from the machine running hwlab:

- Firmware, sleep and audio: `/sys/power`, `/proc/asound`, `/sys/devices/system/cpu`, and every device under `/sys/devices` that isn't a platform device or `soc0`. A PCI device's driver is only the name the profile gives; the shipped profiles leave NVIDIA and Broadcom cards without one, since which driver an install binds to them depends on the ISO.
- Binaries. Only `uname` reports the profile's architecture: ARM-only tools such as `qcom-firmware-extract` aren't here, and there's no `/boot/dtbs`.
- `/sys/firmware/efi`, so every laptop boots with UEFI if this machine does.
- `/etc`, which setup reads from a copy of this machine's. One exception: the time zone, which sets the Wi-Fi country, is UTC on every run, so no country is set. `HWLAB_TIMEZONE=Europe/Berlin hwlab ...` runs in another.
- `/proc/device-tree`, which procfs won't take. Omarchy falls back to `/sys/firmware/devicetree/base`, which hwlab provides; this machine's own device tree never shows.

`/usr` and `/var/lib` are read-only apart from the directories above, and so is `/etc/skel`, which runs share rather than copy. A step that writes there fails in hwlab even though it would work on the laptop.

## Tests

```sh
test/all
```

## License

MIT

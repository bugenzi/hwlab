# Shared by every hwlab command. Sourced, so no shebang.

HWLAB_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
HWLAB_PROFILES=${HWLAB_PROFILES:-$HWLAB_ROOT/profiles}
HWLAB_RUNS=${XDG_CACHE_HOME:-$HOME/.cache}/hwlab/runs
HWLAB_TIMEZONE=${HWLAB_TIMEZONE:-UTC}

# Commands that change the machine. Inside the sandbox they're recorded instead.
HWLAB_RECORDED=(
  pacman yay paru systemctl modprobe rmmod depmod dkms udevadm mkinitcpio
  limine limine-update limine-entry-tool efibootmgr bootctl sbctl fwupdmgr
  reboot poweroff useradd usermod groupadd gpasswd plymouth-set-default-theme rfkill iw
  omarchy-pkg-add omarchy-pkg-aur-add omarchy-pkg-drop omarchy-pkg-present omarchy-pkg-missing
  omarchy-boot-cmdline omarchy-boot-rebuild omarchy-notification-send
  sudo
)

# Directories setup writes to. Each run gets a throwaway copy, and its changes are reported.
HWLAB_WRITABLE=(/etc /usr/lib/systemd/system-sleep /var/lib/omarchy)
# Of those, the ones a fresh install hasn't written yet, so each run's starts empty.
# This machine's /var/lib/omarchy holds its own provisioning state.
HWLAB_FRESH=(/var/lib/omarchy)

# What the sandbox shows of the machine, each replaced by the profile's: what a profile
# leaves out reads as absent, never as the machine running hwlab.
HWLAB_FAKED=(
  /sys/devices/virtual/dmi/id /sys/bus/pci/devices /sys/class/power_supply
  /sys/bus/acpi/devices /sys/bus/i2c/devices /sys/bus/usb/devices /sys/bus/platform/devices
  /sys/class/drm /sys/class/backlight /sys/class/input
  /proc/cpuinfo /proc/meminfo /proc/modules /proc/bus/input/devices /proc/acpi/button
)
# Directories that take the profile's entries beside the machine's, for those that hold
# more than hardware. Their hardware subdirectories (soc0, platform) are the profile's alone.
HWLAB_GRAFTED=(/sys/devices /sys/firmware)

# Single attributes Omarchy's setup reads that no profile field covers. Capture records them.
HWLAB_CAPTURED_FILES=(/sys/devices/platform/thinkpad_acpi/dytc_lapmode)

# DMI fields never captured: those that name one physical unit rather than the model,
# and firmware versions, which tell how out of date a machine is. Only Omarchy's N1x
# setup reads a firmware version; such a profile states it by hand.
HWLAB_PRIVATE_DMI=(
  product_serial product_uuid board_serial chassis_serial board_asset_tag chassis_asset_tag
  bios_version bios_date bios_release ec_firmware_release board_version chassis_version
)

hwlab_die() {
  echo "hwlab: $*" >&2
  exit 1
}

# Resolves a profile name, or any part of one that names a single profile, to its file.
hwlab_profile() {
  local name=$1 matches

  if [[ -f $HWLAB_PROFILES/$name.json ]]; then
    echo "$HWLAB_PROFILES/$name.json"
    return
  fi

  mapfile -t matches < <(find "$HWLAB_PROFILES" -maxdepth 1 -name "*$name*.json" | sort)
  case ${#matches[@]} in
    1) echo "${matches[0]}" ;;
    0) hwlab_die "no profile '$name'; see hwlab ls" ;;
    *) hwlab_die "'$name' matches several profiles: $(basename -a -s .json "${matches[@]}" | paste -sd ' ')" ;;
  esac
}

hwlab_title() {
  jq -r '.title // ([.dmi.sys_vendor, (.dmi.product_version // .dmi.product_name)] | map(select(.)) | join(" "))' "$1"
}

hwlab_omarchy() {
  local dir
  [[ -n $1 ]] || hwlab_die "--omarchy needs an Omarchy tree"
  dir=$(realpath -- "$1")
  [[ -x $dir/bin/omarchy-hw-match ]] || hwlab_die "$dir isn't an Omarchy tree (no bin/omarchy-hw-match)"
  echo "$dir"
}

# The Omarchy tree to run when none is named: the checkout the user is in, else the installed one.
hwlab_default_omarchy() {
  local top
  top=$(git rev-parse --show-toplevel 2>/dev/null) || top=""
  if [[ -n $top && -x $top/bin/omarchy-hw-match ]]; then
    echo "hwlab: running the Omarchy checkout at $top" >&2
    echo "$top"
  else
    echo /usr/share/omarchy
  fi
}

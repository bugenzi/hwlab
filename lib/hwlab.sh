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
# Of those, the parts setup only reads, which runs see as this machine's, read-only, rather
# than copy. /etc/skel is most of /etc's files, and copying it for every laptop at once
# held a whole check up on the filesystem's locks.
HWLAB_SHARED=(/etc/skel)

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

# A profile as runs see it: merged over the profile it extends, if any, with what
# --set changes (HWLAB_SET, a jq program, so it reaches the runs check starts).
hwlab_resolve() {
  local file=$1 json base depth=0
  json=$(<"$file")
  while base=$(jq -r '.extends // empty' <<<"$json") && [[ -n $base ]]; do
    (( ++depth <= 8 )) || hwlab_die "${file##*/}: extends goes more than 8 deep"
    [[ -f $HWLAB_PROFILES/$base.json ]] || hwlab_die "${file##*/}: extends '$base', which isn't a profile"
    # Objects merge and arrays replace; a variant's set, a jq program, edits what's inherited.
    json=$(jq -s '.[1].set as $set | (.[0] * (.[1] | del(.extends, .set))) | if $set then {set: $set} + . else . end' \
      "$HWLAB_PROFILES/$base.json" - <<<"$json")
    if jq -e '.set' <<<"$json" >/dev/null; then
      json=$(jq "del(.set) | $(jq -r '.set' <<<"$json")" <<<"$json") ||
        hwlab_die "${file##*/}: its set isn't a jq program that changes a profile"
    fi
  done
  if [[ -n ${HWLAB_SET:-} ]]; then
    jq "$HWLAB_SET" <<<"$json"
  else
    echo "$json"
  fi
}

# Adds a --set change, failing now if it isn't jq rather than in every run.
hwlab_set() {
  [[ -n ${1:-} ]] || hwlab_die "--set needs a jq expression, such as '.memory_kib = 8000000'"
  jq -n "{} | $1" >/dev/null 2>&1 || hwlab_die "--set: '$1' isn't a jq expression that changes a profile"
  HWLAB_SET+="${HWLAB_SET:+ | }$1"
  export HWLAB_SET
}

hwlab_title() {
  hwlab_resolve "$1" | jq -r '.title // ([.dmi.sys_vendor, (.dmi.product_version // .dmi.product_name)] | map(select(.)) | join(" "))'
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

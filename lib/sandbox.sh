# Runs as root inside the namespace: lays the stage over the machine, then runs the command.
# Arguments: stage, Omarchy tree (may be empty), command.

set -euo pipefail

stage=$1 omarchy=$2
shift 2
source "$(dirname -- "${BASH_SOURCE[0]}")/hwlab.sh"

mount --make-rprivate /

# Sysfs takes no new entries, even from root, so a directory that needs one is
# rebuilt in the stage: the fake entries, with every real one bound back beside them.
graft() {
  local real=$1 new=$2 entry name

  for entry in "$real"/*; do
    name=${entry##*/}
    [[ -e $new/$name || -L $new/$name ]] && continue

    if [[ -L $entry ]]; then
      cp -P "$entry" "$new/$name"
    elif [[ -d $entry ]]; then
      mkdir "$new/$name"
      mount --rbind "$entry" "$new/$name"
    else
      : >"$new/$name"
      mount --bind "$entry" "$new/$name"
    fi
  done

  mount --rbind "$new" "$real"
}

[[ -d $stage/fake/devices ]] && graft /sys/devices "$stage/fake/devices"
[[ -d $stage/fake/firmware ]] && graft /sys/firmware "$stage/fake/firmware"
[[ -f $stage/uname ]] && mount --bind "$stage/uname" /usr/bin/uname

mount --bind "$stage/fake/dmi" /sys/devices/virtual/dmi/id
mount --bind "$stage/fake/pci" /sys/bus/pci/devices
mount --bind "$stage/fake/power_supply" /sys/class/power_supply
mount --bind "$stage/fake/input_devices" /proc/bus/input/devices
[[ -d /proc/acpi/button ]] && mount --bind "$stage/fake/acpi_button" /proc/acpi/button

# Host root isn't mapped into the namespace, so its files stay read-only here:
# setup writes to throwaway copies instead.
for path in "${HWLAB_WRITABLE[@]}"; do
  [[ -d $stage/rw$path ]] && mount --bind "$stage/rw$path" "$path"
done
mount --bind "$stage/varlog" /var/log
# Runtime state such as lock files (omarchy-apply-wifi-country locks /run/omarchy-timezone.lock)
# goes to an empty /run of the run's own. It is gone at reboot anyway, so it is not reported.
mount --bind "$stage/run" /run

# Recorded commands are also bound over the real ones, for callers that use a full path
# or a clean PATH. A bind over a symlink lands on its target, so a multi-call binary
# (kmod behind modprobe) gets a stand-in that still serves its other names.
for stub in "$stage"/bin/*; do
  name=${stub##*/}
  for dir in /usr/bin ${omarchy:+"$omarchy/bin"}; do
    [[ -e $dir/$name ]] || continue
    target=$(readlink -f "$dir/$name")

    if [[ ${target##*/} == "$name" ]]; then
      mount --bind "$stub" "$target"
    elif [[ ! -e $stage/real/${target##*/} ]]; then
      mkdir -p "$stage/real"
      cp "$target" "$stage/real/${target##*/}"
      sed "s|@STAGE@|$stage|g; s|@REAL@|$stage/real/${target##*/}|g" "$HWLAB_ROOT/lib/stubs/multicall" >"$stage/real/${target##*/}.multicall"
      chmod 755 "$stage/real/${target##*/}.multicall"
      mount --bind "$stage/real/${target##*/}.multicall" "$target"
    fi
  done
done

# This shell isn't interactive, so it dropped PS1; the one it was given travels as HWLAB_PS1.
[[ -n ${HWLAB_PS1:-} ]] && export PS1=$HWLAB_PS1
exec "$@"

# Runs as root inside the namespace: lays the stage over the machine, then runs the command.
# Arguments: stage, Omarchy tree (may be empty), command.

set -euo pipefail

stage=$1 omarchy=$2
shift 2
source "$(dirname -- "${BASH_SOURCE[0]}")/hwlab.sh"

mount --make-rprivate /

# Sysfs takes no new entries, even from root, so a directory that needs one is
# rebuilt in the stage: the fake entries, with every real one bound back beside them
# but those named after it, which the profile alone may show.
graft() {
  local real=$1 new=$2 entry name
  shift 2

  for entry in "$real"/*; do
    name=${entry##*/}
    [[ -e $new/$name || -L $new/$name || " $* " == *" $name "* ]] && continue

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

# Lays a stage's version of a path over the machine's. A machine without the path at
# all (a VM has no ACPI buttons) gets it grafted onto its nearest existing directory.
overlay() {
  local fake=$1 path=$2 base new
  if [[ -e $path ]]; then
    mount --bind "$fake" "$path"
    return
  fi

  base=${path%/*}
  while [[ ! -d $base ]]; do
    base=${base%/*}
  done
  new=$stage/fake/parent$base
  mkdir -p "$new"
  if [[ -d $fake ]]; then
    mkdir -p "$new${path#"$base"}"
  else
    mkdir -p "$(dirname "$new${path#"$base"}")"
    : >"$new${path#"$base"}"
  fi
  mount --bind "$fake" "$new${path#"$base"}"
  graft "$base" "$new"
}

# The machine's own device tree never shows: an ARM machine would pass it to x86 laptops.
graft /sys/firmware "$stage/fake/graft/sys/firmware" devicetree
graft /sys/devices "$stage/fake/graft/sys/devices"
[[ -f $stage/uname ]] && mount --bind "$stage/uname" /usr/bin/uname

for path in "${HWLAB_FAKED[@]}"; do
  overlay "$stage/fake/root$path" "$path"
done

# Host root isn't mapped into the namespace, so its files stay read-only here:
# setup writes to throwaway copies instead.
# A shared directory is held aside before the copy covers it, then put back read-only.
for path in "${HWLAB_SHARED[@]}"; do
  if [[ -d $path && -d $stage/rw$path ]]; then
    mkdir -p "$stage/shared$path"
    mount --bind "$path" "$stage/shared$path"
  fi
done
for path in "${HWLAB_WRITABLE[@]}"; do
  [[ -d $stage/rw$path ]] && overlay "$stage/rw$path" "$path"
done
for path in "${HWLAB_SHARED[@]}"; do
  if [[ -d $stage/shared$path ]]; then
    mount --bind "$stage/shared$path" "$path"
    mount -o remount,bind,ro "$path" 2>/dev/null || true
  fi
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

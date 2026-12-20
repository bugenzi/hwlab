# Builds a run's stage from a profile, and reports what the run did. Sourced.

# Writes a stub with this run's paths filled in.
hwlab_stub() {
  local template=$1 dest=$2
  shift 2
  local script="s|@STAGE@|$HWLAB_STAGE|g"
  while (( $# )); do
    script+=";s|@$1@|$2|g"
    shift 2
  done
  sed "$script" "$HWLAB_ROOT/lib/stubs/$template" >"$dest"
  chmod 755 "$dest"
}

# Writes each "<dir>\t<file>\t<value>" line on stdin as <root>/<dir>/<file>.
hwlab_write_tree() {
  local root=$1 dir file value path
  while IFS=$'\t' read -r dir file value; do
    # A file can sit deeper than its directory, like hwmon/hwmon0/in1_label.
    path=$root/$dir/$file
    [[ -d ${path%/*} ]] || mkdir -p "${path%/*}"
    printf '%s\n' "$value" >"$path"
  done
}

# Writes the profile's hardware as the kernel would show it, under <root> for the
# replaced paths and <graft> for the grafted ones.
hwlab_stage_hardware() {
  local profile=$1 root=$2 graft=$3 path content

  jq -r '.dmi // {} | to_entries[] | ".\t\(.key)\t\(.value)"' "$profile" |
    hwlab_write_tree "$root/sys/devices/virtual/dmi/id"

  # Every PCI key but slot, lspci, driver and files is a sysfs attribute. Real devices all
  # have d3cold_allowed. files are the device's deeper files, like amdgpu's hwmon labels.
  jq -r '.pci // [] | .[]
    | (.slot | if test("^[0-9a-f]{4}:") then . else "0000:" + . end) as $slot
    | {d3cold_allowed: "1"} + del(.slot, .lspci, .driver, .files) + (.files // {})
    | to_entries[] | "\($slot)\t\(.key)\t\(.value)"' "$profile" |
    hwlab_write_tree "$root/sys/bus/pci/devices"
  # Linked where the real drivers are, so readlink -f resolves as it would on the laptop.
  jq -r '.pci // [] | .[] | select(.driver)
    | "\(.slot | if test("^[0-9a-f]{4}:") then . else "0000:" + . end)\t\(.driver)"' "$profile" |
    while IFS=$'\t' read -r path name; do
      ln -s "/sys/bus/pci/drivers/$name" "$root/sys/bus/pci/devices/$path/driver"
    done
  if jq -e '.pci | length > 0' "$profile" >/dev/null; then
    jq -r '.pci[] | .lspci // "\(.slot | sub("^[0-9a-f]{4}:"; "")) Device [\(.class[2:6])]: Device [\(.vendor[2:]):\(.device[2:])]"' \
      "$profile" >"$HWLAB_STAGE/lspci"
  fi

  jq -r '.power_supply // {} | to_entries[] | .key as $supply | .value | to_entries[] | "\($supply)\t\(.key)\t\(.value)"' \
    "$profile" | hwlab_write_tree "$root/sys/class/power_supply"

  jq -r '.lid // [] | .[] | "lid/\(.)\tstate\tstate:      open"' "$profile" | hwlab_write_tree "$root/proc/acpi/button"

  jq -r '.input // [] | to_entries
    | map("I: \(.value.id // "Bus=0011 Vendor=0001 Product=0001 Version=0001")\nN: Name=\"\(.value.name)\"\nH: Handlers=event\(.key)\n")
    | join("\n")' "$profile" >"$root/proc/bus/input/devices"
  # sw is the device's switch capabilities as sysfs prints them: "1" for a lid switch.
  jq -r '.input // [] | to_entries[] | "input\(.key)\tname\t\(.value.name)", "input\(.key)/capabilities\tsw\t\(.value.sw // "0")"' \
    "$profile" | hwlab_write_tree "$root/sys/class/input"
  for path in "$root"/sys/class/input/input*; do
    [[ -d $path ]] || continue
    mkdir "$root/sys/class/input/event${path##*/input}"
    ln -s "../${path##*/}" "$root/sys/class/input/event${path##*/input}/device"
  done

  # The device tree as the kernel shows it: strings NUL-terminated, lists NUL-separated.
  if jq -e '.device_tree' "$profile" >/dev/null; then
    mkdir -p "$graft/sys/firmware/devicetree/base"
    jq -j '.device_tree.compatible[] | ., "\u0000"' "$profile" >"$graft/sys/firmware/devicetree/base/compatible"
    jq -j '.device_tree.model // empty | ., "\u0000"' "$profile" >"$graft/sys/firmware/devicetree/base/model"
  fi
  jq -r '.soc0 // {} | to_entries[] | "soc0\t\(.key)\t\(.value)"' "$profile" | hwlab_write_tree "$graft/sys/devices"

  # x86 lists vendor, family and model; ARM its implementer and part. One entry per CPU.
  jq -r '.cpu // empty | . as $c | range(.cpus // 1) as $n
    | if $c.vendor_id then
        "processor\t: \($n)\nvendor_id\t: \($c.vendor_id)\ncpu family\t: \($c.family)\nmodel\t\t: \($c.model)\nmodel name\t: \($c.model_name // "")\nstepping\t: \($c.stepping // 0)\n"
      else
        "processor\t: \($n)\nCPU implementer\t: \($c.implementer)\nCPU architecture: 8\nCPU variant\t: \($c.variant // "0x0")\nCPU part\t: \($c.part)\nCPU revision\t: \($c.revision // 0)\n"
      end' "$profile" >"$root/proc/cpuinfo"

  # What free and the setup's own awk read. A fresh boot: most of it free.
  jq -r '.memory_kib // empty | . as $t
    | ["MemTotal", $t], ["MemFree", ($t * 3 / 4 | floor)], ["MemAvailable", ($t * 7 / 8 | floor)],
      ["Buffers", 0], ["Cached", ($t / 8 | floor)], ["SwapCached", 0], ["Shmem", 0], ["SReclaimable", 0],
      ["SwapTotal", 0], ["SwapFree", 0]
    | "\(.[0]):\(" " * (16 - (.[0] | length)))\(.[1]) kB"' "$profile" >"$root/proc/meminfo"

  jq -r '.modules // [] | .[] | "\(.) 16384 0 - Live 0x0000000000000000"' "$profile" >"$root/proc/modules"

  # An ACPI device is <HID>:<instance>; a bare HID is instance 00. Present and enabled.
  jq -r '.acpi // [] | .[] | (if test(":") then . else . + ":00" end) as $dev
    | "\($dev)\thid\t\($dev | sub(":.*"; ""))", "\($dev)\tstatus\t15"' "$profile" |
    hwlab_write_tree "$root/sys/bus/acpi/devices"

  # i2c-hid names a device's inputs "<I2C client> <VID>:<PID>", so a profile that lists
  # no I2C devices has the ones its input names show.
  jq -r '.i2c // [.input[]?.name | capture("^(?<client>[A-Z0-9_]+:[0-9]{2}) [0-9A-F]{4}:[0-9A-F]{4}") | "i2c-" + .client] | unique[]
    | "\(.)\tname\t\(sub("^i2c-"; ""))"' "$profile" | hwlab_write_tree "$root/sys/bus/i2c/devices"

  jq -r '.usb // [] | to_entries[] | "1-\(.key + 1)" as $dev | .value | to_entries[] | "\($dev)\t\(.key)\t\(.value)"' \
    "$profile" | hwlab_write_tree "$root/sys/bus/usb/devices"

  jq -r '.platform // [] | .[] | "\(.)\tdriver_override\t(null)"' "$profile" | hwlab_write_tree "$graft/sys/devices/platform"
  for path in "$graft"/sys/devices/platform/*; do
    [[ -d $path ]] && ln -s "../../../devices/platform/${path##*/}" "$root/sys/bus/platform/devices/${path##*/}"
  done

  jq -r '.backlight // [] | .[] | "\(.)\tbrightness\t100", "\(.)\tmax_brightness\t100"' "$profile" |
    hwlab_write_tree "$root/sys/class/backlight"

  # One card per GPU driver, the first driving the internal panel. Only the EDID's
  # identifying start is kept; the rest of its 128 bytes are zero.
  jq -r '.display.drivers // [] | to_entries[] | "card\(.key)/device\t\(.value)"' "$profile" |
    while IFS=$'\t' read -r path name; do
      mkdir -p "$root/sys/class/drm/$path"
      ln -s "/sys/bus/pci/drivers/$name" "$root/sys/class/drm/$path/driver"
    done
  if jq -e '.display.edid' "$profile" >/dev/null; then
    mkdir -p "$root/sys/class/drm/card0-eDP-1"
    echo connected >"$root/sys/class/drm/card0-eDP-1/status"
    jq -r '.display.edid' "$profile" | head -c 256 | xxd -r -p >"$root/sys/class/drm/card0-eDP-1/edid"
    truncate -s 128 "$root/sys/class/drm/card0-eDP-1/edid"
  fi

  # Single attributes no field above covers, under any path the sandbox replaces.
  while IFS= read -r -d '' path && IFS= read -r -d '' content; do
    hwlab_faked "$path" || hwlab_die "files: hwlab doesn't replace $path; it can write under ${HWLAB_FAKED[*]} ${HWLAB_GRAFTED[*]/%//platform}"
    if [[ $path == /sys/devices/platform/* ]]; then
      mkdir -p "$(dirname "$graft$path")"
      printf '%s\n' "$content" >"$graft$path"
    else
      mkdir -p "$(dirname "$root$path")"
      printf '%s\n' "$content" >"$root$path"
    fi
  done < <(jq -j '.files // {} | to_entries[] | .key, "\u0000", .value, "\u0000"' "$profile")
}

# Whether a path lies in what the sandbox replaces with the profile's hardware.
hwlab_faked() {
  local path=$1 faked
  for faked in "${HWLAB_FAKED[@]}" /sys/devices/platform; do
    [[ $path == "$faked"/* ]] && return 0
  done
  return 1
}

# Stages a profile for a run. The stage is removed when the command exits, unless kept.
hwlab_stage_begin() {
  local profile=$1 keep=$2

  mkdir -p "$HWLAB_RUNS"
  # Set before staging, so a profile that fails to stage leaves nothing behind either.
  if (( ! keep )); then
    trap '[[ -n ${HWLAB_STAGE:-} ]] && hwlab_stage_remove "$HWLAB_STAGE"' EXIT
  fi
  hwlab_stage_create "$profile"
  if (( keep )); then
    echo "hwlab: the run's files stay in $HWLAB_STAGE" >&2
  fi
}

hwlab_stage_create() {
  local profile=$1 root graft host arch path name shared entries
  HWLAB_STAGE=$(mktemp -d "$HWLAB_RUNS/$(basename "$profile" .json).XXXXXX")
  root=$HWLAB_STAGE/fake/root
  graft=$HWLAB_STAGE/fake/graft
  mkdir -p "$HWLAB_STAGE"/{bin,rw,varlog,run,marks}
  # Under /proc, only /proc/acpi/button is a directory; the rest are single files.
  for path in "${HWLAB_FAKED[@]}"; do
    if [[ $path == /proc/* && $path != /proc/acpi/button ]]; then
      mkdir -p "$(dirname "$root$path")"
    else
      mkdir -p "$root$path"
    fi
  done
  mkdir -p "$graft/sys/devices/platform" "$graft/sys/firmware"

  hwlab_resolve "$profile" >"$HWLAB_STAGE/profile.json"
  profile=$HWLAB_STAGE/profile.json
  hwlab_stage_hardware "$profile" "$root" "$graft"
  host=$(uname -m)
  arch=$(jq -r '.arch // empty' "$profile")
  if [[ -n $arch && $arch != "$host" ]]; then
    cp /usr/bin/uname "$HWLAB_STAGE/uname.real"
    hwlab_stub uname "$HWLAB_STAGE/uname" HOST "$host" ARCH "$arch"
  fi

  hwlab_stub record "$HWLAB_STAGE/record"
  for name in "${HWLAB_RECORDED[@]}"; do
    ln -s ../record "$HWLAB_STAGE/bin/$name"
  done
  hwlab_stub lspci "$HWLAB_STAGE/bin/lspci"
  hwlab_stub lsmod "$HWLAB_STAGE/bin/lsmod"
  hwlab_stub step-hook "$HWLAB_STAGE/step-hook"

  # Reflinks make these copies nearly free on btrfs. Files only root can read are left out.
  for path in "${HWLAB_WRITABLE[@]}"; do
    mkdir -p "$HWLAB_STAGE/rw${path%/*}"
    if [[ -e $path && " ${HWLAB_FRESH[*]} " != *" $path "* ]]; then
      mkdir "$HWLAB_STAGE/rw$path"
      chmod --reference="$path" "$HWLAB_STAGE/rw$path"
      mapfile -t entries < <(find "$path" -mindepth 1 -maxdepth 1 2>/dev/null |
        grep -vxF -f <(printf '%s\n' "${HWLAB_SHARED[@]}") || true)
      (( ${#entries[@]} )) && cp -a --reflink=auto "${entries[@]}" "$HWLAB_STAGE/rw$path/" 2>/dev/null || true
      # Where the sandbox puts this machine's shared directories.
      for shared in "${HWLAB_SHARED[@]}"; do
        [[ $shared == "$path"/* && -d $shared ]] && mkdir -p "$HWLAB_STAGE/rw$shared"
      done
    else
      mkdir "$HWLAB_STAGE/rw$path"
    fi
  done
  # Setup sets the Wi-Fi country from the time zone, which is this machine's, not the
  # laptop's. UTC, which names no country, unless HWLAB_TIMEZONE names one.
  [[ -e /usr/share/zoneinfo/$HWLAB_TIMEZONE ]] || hwlab_die "HWLAB_TIMEZONE: no time zone '$HWLAB_TIMEZONE'"
  ln -sfn "/usr/share/zoneinfo/$HWLAB_TIMEZONE" "$HWLAB_STAGE/rw/etc/localtime"
  # Whatever changes from here on has a later ctime than this. The tick waits keep the
  # copies above before it and setup's writes after it.
  hwlab_tick
  touch "$HWLAB_STAGE/marks/.start"
  hwlab_tick
}

# Waits for the clock file times come from to tick, every few milliseconds.
hwlab_tick() {
  local probe=$HWLAB_STAGE/marks/.tick before
  touch "$probe"
  before=$(stat -c %z "$probe")
  until touch "$probe" && [[ $(stat -c %z "$probe") != "$before" ]]; do
    :
  done
}

# What setup changed in the writable copies: "<kind>\t<path>" lines. A file changed
# if its ctime is past the start and it differs from this machine's; a directory that
# changed may have lost entries. Files only root can read were never copied, so their
# absence isn't a deletion.
hwlab_changes() {
  local rw=$HWLAB_STAGE/rw type path entry
  find "$rw" -mindepth 1 -cnewer "$HWLAB_STAGE/marks/.start" -printf '%y\t/%P\n' |
    while IFS=$'\t' read -r type path; do
      if [[ $type == "d" ]]; then
        hwlab_fresh "$path" && continue
        [[ -d $path && -r $path ]] || continue
        for entry in "$path"/* "$path"/.*; do
          [[ ${entry##*/} == "." || ${entry##*/} == ".." ]] && continue
          [[ -e $entry || -L $entry ]] || continue
          [[ -e $rw$entry || -L $rw$entry ]] && continue
          [[ -r $entry || -L $entry ]] && printf 'deleted\t%s\n' "$entry"
        done
      elif hwlab_fresh "$path" || [[ ! -e $path && ! -L $path ]]; then
        printf 'written\t%s\n' "$path"
      elif [[ -L $path || -L $rw$path ]]; then
        [[ $(readlink "$path") == "$(readlink "$rw$path")" ]] || printf 'changed\t%s\n' "$path"
      elif ! cmp -s "$path" "$rw$path" || [[ $(stat -c %a "$path") != "$(stat -c %a "$rw$path")" ]]; then
        printf 'changed\t%s\n' "$path"
      fi
    done | sort -t$'\t' -k2
}

# Whether a path lies in a directory each run starts empty.
hwlab_fresh() {
  local fresh
  for fresh in "${HWLAB_FRESH[@]}"; do
    [[ $1 == "$fresh" || $1 == "$fresh"/* ]] && return 0
  done
  return 1
}

hwlab_stage_remove() {
  chmod -R u+rwx "$1" 2>/dev/null || true
  rm -rf "$1"
}

# Runs a command in the sandbox for the current stage.
hwlab_sandbox() {
  local omarchy=$1
  shift
  local path=$HWLAB_STAGE/bin:$PATH
  [[ -n $omarchy ]] && path=$HWLAB_STAGE/bin:$omarchy/bin:$PATH

  PATH=$path OMARCHY_PATH=${omarchy:-${OMARCHY_PATH:-}} BASH_ENV=$HWLAB_STAGE/step-hook \
    unshare --user --map-root-user --mount --pid --fork --mount-proc \
    bash "$HWLAB_ROOT/lib/sandbox.sh" "$HWLAB_STAGE" "$omarchy" "$@"
}

# Text files up to this size have their contents in a result, so a diff shows what changed in them.
HWLAB_CONTENT_MAX=65536

# The setup step that last changed a file: the last one to start by the file's ctime.
# A deleted file has none, so its directory's stands in. Logs are written between steps.
hwlab_step_of() {
  local kind=$1 path=$2 file ctime
  [[ $path == /var/log/* ]] && return
  file=$HWLAB_STAGE/rw$path
  [[ $kind == "deleted" ]] && file=$(dirname "$file")
  ctime=$(find "$file" -maxdepth 0 -printf '%C@' 2>/dev/null) || return
  find "$HWLAB_STAGE/marks" -type f ! -name '.*' -printf '%C@\t%p\n' | sort -n |
    awk -F'\t' -v t="$ctime" '$1 <= t { step = $2 } END { if (step != "") print step }' |
    xargs -r cat
}

# What the run did, as JSON: its exit status, the setup steps from Omarchy's install
# log, the commands it would have run, and the files it would have changed.
# The Omarchy tree, the install user and the kernel release read as $OMARCHY_PATH,
# $USER and $KERNEL, so results compare across machines.
hwlab_result() {
  local profile=$1 status=$2 omarchy=${3:-} log=$HWLAB_STAGE/varlog/omarchy-install.log
  local kind path file step changes

  changes=$(
    {
      hwlab_changes
      find "$HWLAB_STAGE/varlog" -type f -printf 'written\t/var/log/%P\n' | sort -t$'\t' -k2
    } | while IFS=$'\t' read -r kind path; do
      file=$HWLAB_STAGE/rw$path
      step=$(hwlab_step_of "$kind" "$path")
      # Logs hold timestamps, so their contents would differ on every run.
      if [[ $kind != "deleted" && $path != /var/log/* && -f $file ]] &&
        (( $(stat -c %s "$file") <= HWLAB_CONTENT_MAX )) && { [[ ! -s $file ]] || grep -Iq . "$file"; }; then
        jq -n --arg kind "$kind" --arg path "$path" --arg step "$step" --rawfile content "$file" \
          '{kind: $kind, path: $path, step: (if $step == "" then null else $step end), content: $content}'
      else
        jq -n --arg kind "$kind" --arg path "$path" --arg step "$step" \
          '{kind: $kind, path: $path, step: (if $step == "" then null else $step end)}'
      fi
    done | jq -s '.'
  )

  jq -n \
    --arg profile "$(basename "$profile" .json)" \
    --arg title "$(hwlab_title "$profile")${HWLAB_SET:+ [--set $HWLAB_SET]}" \
    --argjson exit "$status" \
    --rawfile calls <(cat "$HWLAB_STAGE/calls.log" 2>/dev/null) \
    --argjson changes "$changes" \
    --arg omarchy "$omarchy" \
    --arg user "${USER:-}" \
    --arg kernel "$(uname -r)" \
    --rawfile log <(cat "$log" 2>/dev/null) '
    def lines: split("\n") | map(select(. != ""));
    def step: sub(".*/install/hardware/"; "") | sub(".*/install/"; "") | sub(" .*"; "");
    def replace($from; $to): if $from == "" then . else split($from) | join($to) end;
    def escape: gsub("(?<c>[.*+?^${}()|\\[\\]\\\\])"; "\\\(.c)");
    def normal:
      replace($omarchy; "$OMARCHY_PATH") | replace($kernel; "$KERNEL")
      | if $user == "" then . else gsub("\\b" + ($user | escape) + "\\b"; "$USER") end;
    # A call that only asks about the machine, so changes nothing even when run for real.
    # sudo is one too: what it runs is recorded on its own, or shows up as a changed file.
    def query:
      (.args | split(" ") | map(select(. != "" and (startswith("-") | not)))) as $words
      | ($words[0] // "") as $verb
      | .command as $c
      | ($c | IN("sudo", "omarchy-pkg-present", "omarchy-pkg-missing"))
        or (($c | IN("pacman", "yay", "paru")) and (.args | test("^-([QT]|S[ilsgp]+( |$))")))
        or ($c == "systemctl" and ($verb | IN("is-active", "is-enabled", "is-failed", "status", "show", "cat", "list-units", "list-unit-files")))
        or ($c == "udevadm" and $verb == "info")
        or ($c == "rfkill" and ($verb | IN("", "list")))
        or ($c == "iw" and ($words | index("set") | not))
        or (($c | IN("bootctl", "sbctl", "dkms")) and ($verb | IN("", "status", "list", "verify")))
        or ($c == "fwupdmgr" and ($verb | startswith("get-")));
    {
      profile: $profile, title: $title, exit: $exit,
      steps: [$log | lines[] | select(test("Starting: ")) | step],
      failed_step: ([$log | lines[] | select(test("Failed: ")) | step] | first),
      calls: [$calls | lines[] | split("\t")
        | {command: .[0], args: (.[1] // "" | normal), step: (.[2] // "" | if . == "" then null else . end)}
        | .query = query],
      changes: [$changes[] | .path |= normal | if .content then .content |= normal else . end]
    }'
}

# The calls in a result that change the machine, and the files it changes, one per
# line after the step responsible. Omarchy's own install log is always written.
hwlab_report_lines() {
  jq -r --arg section "$1" '
    [.calls[] | select(.query | not)] as $calls
    | [.changes[] | select(.path != "/var/log/omarchy-install.log")] as $changes
    | ($calls + $changes | map(.step // "" | length) | max // 0) as $width
    | def row($text): "  " + (if $width > 0 then .step // "" | . + " " * ($width - length) + "  " else "" end) + $text;
    if $section == "calls" then
      if $calls == [] then "  (nothing)" else $calls[] | row("\(.command) \(.args)") end
    else
      if $changes == [] then "  (nothing)" else $changes[] | row("\(.kind)  \(.path)") end
    end'
}

hwlab_report() {
  local result
  result=$(cat)
  jq -r '"", "== \(.title)", "exit status: \(.exit)" + (if .failed_step then ", failed at \(.failed_step)" else "" end)' <<<"$result"
  printf '\nwould run:\n'
  hwlab_report_lines calls <<<"$result"
  printf '\nwould change:\n'
  hwlab_report_lines changes <<<"$result"
}

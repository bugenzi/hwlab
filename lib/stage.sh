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
  local root=$1 dir file value
  while IFS=$'\t' read -r dir file value; do
    mkdir -p "$root/$dir"
    printf '%s\n' "$value" >"$root/$dir/$file"
  done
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
  local profile=$1 fake host arch path name
  HWLAB_STAGE=$(mktemp -d "$HWLAB_RUNS/$(basename "$profile" .json).XXXXXX")
  fake=$HWLAB_STAGE/fake
  mkdir -p "$fake"/{dmi,pci,power_supply,acpi_button/lid} "$HWLAB_STAGE"/{bin,rw,varlog,run}

  jq -r '.dmi // {} | to_entries[] | ".\t\(.key)\t\(.value)"' "$profile" | hwlab_write_tree "$fake/dmi"

  # Every PCI key but slot and lspci is a sysfs attribute. Real devices all have d3cold_allowed.
  jq -r '.pci // [] | .[]
    | (.slot | if test("^[0-9a-f]{4}:") then . else "0000:" + . end) as $slot
    | {d3cold_allowed: "1"} + del(.slot, .lspci) | to_entries[] | "\($slot)\t\(.key)\t\(.value)"' "$profile" |
    hwlab_write_tree "$fake/pci"
  if jq -e '.pci | length > 0' "$profile" >/dev/null; then
    jq -r '.pci[] | .lspci // "\(.slot | sub("^[0-9a-f]{4}:"; "")) Device [\(.class[2:6])]: Device [\(.vendor[2:]):\(.device[2:])]"' \
      "$profile" >"$HWLAB_STAGE/lspci"
  fi

  jq -r '.power_supply // {} | to_entries[] | .key as $supply | .value | to_entries[] | "\($supply)\t\(.key)\t\(.value)"' \
    "$profile" | hwlab_write_tree "$fake/power_supply"

  jq -r '.lid // [] | .[] | "\(.)\tstate\tstate:      open"' "$profile" | hwlab_write_tree "$fake/acpi_button/lid"

  jq -r '.input // [] | to_entries
    | map("I: \(.value.id // "Bus=0011 Vendor=0001 Product=0001 Version=0001")\nN: Name=\"\(.value.name)\"\nH: Handlers=event\(.key)\n")
    | join("\n")' "$profile" >"$fake/input_devices"

  # The device tree as the kernel shows it: strings NUL-terminated, lists NUL-separated.
  if jq -e '.device_tree' "$profile" >/dev/null; then
    mkdir -p "$fake/firmware/devicetree/base"
    jq -j '.device_tree.compatible[] | ., "\u0000"' "$profile" >"$fake/firmware/devicetree/base/compatible"
    jq -j '.device_tree.model // empty | ., "\u0000"' "$profile" >"$fake/firmware/devicetree/base/model"
  fi
  jq -r '.soc0 // {} | to_entries[] | "soc0\t\(.key)\t\(.value)"' "$profile" | hwlab_write_tree "$fake/devices"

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

  # Reflinks make these copies nearly free on btrfs. Files only root can read are left out.
  for path in "${HWLAB_WRITABLE[@]}"; do
    mkdir -p "$HWLAB_STAGE/rw${path%/*}"
    cp -a --reflink=auto "$path" "$HWLAB_STAGE/rw$path" 2>/dev/null || true
  done
  hwlab_snapshot >"$HWLAB_STAGE/before"
}

hwlab_snapshot() {
  find "$HWLAB_STAGE/rw" ! -type d -printf '%P\t%s %T@ %m\n' | sort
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

  PATH=$path OMARCHY_PATH=${omarchy:-${OMARCHY_PATH:-}} \
    unshare --user --map-root-user --mount --pid --fork --mount-proc \
    bash "$HWLAB_ROOT/lib/sandbox.sh" "$HWLAB_STAGE" "$omarchy" "$@"
}

# Text files up to this size have their contents in a result, so a diff shows what changed in them.
HWLAB_CONTENT_MAX=65536

# What the run did, as JSON: its exit status, the setup steps from Omarchy's install
# log, the commands it would have run, and the files it would have changed.
# The Omarchy tree, the install user and the kernel release read as $OMARCHY_PATH,
# $USER and $KERNEL, so results compare across machines.
hwlab_result() {
  local profile=$1 status=$2 omarchy=${3:-} log=$HWLAB_STAGE/varlog/omarchy-install.log
  local kind path file changes

  changes=$(
    {
      hwlab_snapshot | awk -F'\t' '
        NR == FNR { before[$1] = $2; next }
        { after[$1] = $2 }
        END {
          for (p in before) if (!(p in after)) print "deleted\t/" p
          for (p in after) if (!(p in before)) print "written\t/" p; else if (after[p] != before[p]) print "changed\t/" p
        }' "$HWLAB_STAGE/before" - | sort -t$'\t' -k2
      find "$HWLAB_STAGE/varlog" -type f -printf 'written\t/var/log/%P\n' | sort -t$'\t' -k2
    } | while IFS=$'\t' read -r kind path; do
      file=$HWLAB_STAGE/rw$path
      # Logs hold timestamps, so their contents would differ on every run.
      if [[ $kind != "deleted" && $path != /var/log/* && -f $file ]] &&
        (( $(stat -c %s "$file") <= HWLAB_CONTENT_MAX )) && { [[ ! -s $file ]] || grep -Iq . "$file"; }; then
        jq -n --arg kind "$kind" --arg path "$path" --rawfile content "$file" '{kind: $kind, path: $path, content: $content}'
      else
        jq -n --arg kind "$kind" --arg path "$path" '{kind: $kind, path: $path}'
      fi
    done | jq -s '.'
  )

  jq -n \
    --arg profile "$(basename "$profile" .json)" \
    --arg title "$(hwlab_title "$profile")" \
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
        or (($c | IN("pacman", "yay", "paru")) and (.args | test("^-[QT]")))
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

# The calls in a result that change the machine, one per line, each after its step.
hwlab_report_calls() {
  jq -r '[.calls[] | select(.query | not)] as $calls
    | ($calls | map(.step // "" | length) | max // 0) as $width
    | if $calls == [] then "  (nothing)" else
        $calls[] | "  " + (if $width > 0 then .step // "" | . + " " * ($width - length) + "  " else "" end) + "\(.command) \(.args)"
      end'
}

# The files in a result that setup changes. Omarchy's own install log is always written.
hwlab_report_changes() {
  jq -r '[.changes[] | select(.path != "/var/log/omarchy-install.log")]
    | if . == [] then "  (nothing)" else .[] | "  \(.kind)  \(.path)" end'
}

hwlab_report() {
  local result
  result=$(cat)
  jq -r '"", "== \(.title)", "exit status: \(.exit)" + (if .failed_step then ", failed at \(.failed_step)" else "" end)' <<<"$result"
  printf '\nwould run:\n'
  hwlab_report_calls <<<"$result"
  printf '\nwould change:\n'
  hwlab_report_changes <<<"$result"
}

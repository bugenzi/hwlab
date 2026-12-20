source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"
source "$ROOT/lib/hwlab.sh"
HWLAB_PROFILES=$ROOT/profiles

# A variant names its own source and inherits the rest, so the checks are of the profile as runs see it.
for profile in "$ROOT"/profiles/*.json; do
  problem=$(
    {
      jq -c '{own_source: (.source // "")}' "$profile"
      hwlab_resolve "$profile"
    } | jq -rs '.[0].own_source as $source | .[1]
      | if $source == "" then "no source of its own"
      elif (.dmi | keys | any(test("serial|uuid|asset_tag"))) then "a serial number, UUID or asset tag"
      elif (.device_tree and (.device_tree.compatible | length) == 0) then "a device tree without compatible strings"
      elif (.cpu | not) or (.memory_kib | not) then "no CPU or memory, so it runs as a machine without them"
      elif ((.usb // []) | any(has("serial"))) then "a USB serial number"
      elif ((.display.edid // "") | length) > 24 then "more of the EDID than its product code, which holds the serial number"
      else empty end' 2>&1
  )
  [[ -z $problem ]] || fail "${profile##*/} names its source, CPU and memory, and holds nothing private" "$problem"
done
pass "every profile names its source, CPU and memory, and holds nothing private"

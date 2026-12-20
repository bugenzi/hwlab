source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

"$HWLAB" capture here >/dev/null
profile=$HWLAB_PROFILES/here.json

leaked=$(jq -r '.dmi | keys[] | select(test("serial|uuid|asset_tag|bios_(version|date|release)|firmware"))' "$profile")
[[ -z $leaked ]] || fail "capture leaves out serial numbers, UUIDs, asset tags and firmware versions" "$leaked"
pass "capture leaves out serial numbers, UUIDs, asset tags and firmware versions"

output=$("$HWLAB" run here -- cat /sys/class/dmi/id/product_name 2>&1)
[[ $output == "$(</sys/class/dmi/id/product_name)" ]] || fail "a captured profile runs as this machine" "$output"
pass "a captured profile runs as this machine"

# A runner or desktop has no ThinkPad files and no display driver, which capture must take as absent.
# Only Lenovo names the model in product_version; FakeCorp puts a revision there.
fake_laptop '{dmi: {product_version: "A7"}}'
output=$("$HWLAB" run fake -- env HWLAB_PROFILES="$HWLAB_PROFILES" "$HWLAB" capture captured 2>&1) ||
  fail "capture records a laptop without ThinkPad files or a display driver, by its product name" "$output"
jq -e '.title == "FakeCorp Fake Laptop 9000" and .files == null and .display.drivers == []' \
  "$HWLAB_PROFILES/captured.json" >/dev/null ||
  fail "capture records a laptop without ThinkPad files or a display driver, by its product name" \
    "$(jq -c '{title, files, display}' "$HWLAB_PROFILES/captured.json")"
pass "capture records a laptop without ThinkPad files or a display driver, by its product name"

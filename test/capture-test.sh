source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

"$HWLAB" capture here >/dev/null
profile=$HWLAB_PROFILES/here.json

leaked=$(jq -r '.dmi | keys[] | select(test("serial|uuid|asset_tag|bios_(version|date|release)|firmware"))' "$profile")
[[ -z $leaked ]] || fail "capture leaves out serial numbers, UUIDs, asset tags and firmware versions" "$leaked"
pass "capture leaves out serial numbers, UUIDs, asset tags and firmware versions"

output=$("$HWLAB" run here -- cat /sys/class/dmi/id/product_name 2>&1)
[[ $output == "$(</sys/class/dmi/id/product_name)" ]] || fail "a captured profile runs as this machine" "$output"
pass "a captured profile runs as this machine"

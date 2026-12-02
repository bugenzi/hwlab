source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

# An Omarchy whose hardware setup fails on one laptop, the way a real step would.
omarchy=$TEST_TMP/omarchy
mkdir -p "$omarchy/bin"
printf '#!/bin/bash\n' >"$omarchy/bin/omarchy-hw-match"
cat >"$omarchy/bin/omarchy-apply-hardware" <<'SETUP'
#!/bin/bash
log=/var/log/omarchy-install.log
echo "[now] Starting: $OMARCHY_PATH/install/hardware/fix-fake.sh" >>"$log"
if [[ $(</sys/class/dmi/id/product_name) == "Broken Laptop" ]]; then
  echo "[now] Failed: $OMARCHY_PATH/install/hardware/fix-fake.sh (exit code: 1)" >>"$log"
  exit 1
fi
SETUP
chmod +x "$omarchy/bin/"*

fake_laptop
fake_laptop '{dmi: {product_name: "Broken Laptop"}}'
mv "$HWLAB_PROFILES/fake.json" "$HWLAB_PROFILES/broken.json"
fake_laptop
echo '{ not json' >"$HWLAB_PROFILES/unreadable.json"

status=0
"$HWLAB" check --omarchy "$omarchy" >"$TEST_TMP/check.log" 2>&1 || status=$?
output=$(<"$TEST_TMP/check.log")
(( status == 1 )) && [[ $output == "FAIL  broken (exit 1, at fix-fake.sh)"$'\n'"ok    fake"$'\n'"FAIL  unreadable ("* ]] ||
  fail "check fails a laptop whose setup fails, or whose run can't report, and names why" "$output"
pass "check fails a laptop whose setup fails, or whose run can't report, and names why"

output=$("$HWLAB" check fake --omarchy "$omarchy" --json 2>&1)
[[ $(jq -c '[.[] | {profile, exit, steps}]' <<<"$output") == '[{"profile":"fake","exit":0,"steps":["fix-fake.sh"]}]' ]] ||
  fail "check --json gives each laptop's result" "$output"
pass "check --json gives each laptop's result"

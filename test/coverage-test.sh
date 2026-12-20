source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

# Three steps: one acts on the Broken Laptop alone, one runs and never acts, one never runs.
omarchy=$TEST_TMP/omarchy
mkdir -p "$omarchy/bin" "$omarchy/install/hardware"
printf '#!/bin/bash\n' >"$omarchy/bin/omarchy-hw-match"
cat >"$omarchy/install/hardware/broken-only.sh" <<'STEP'
if [[ $(</sys/class/dmi/id/product_name) == "Broken Laptop" ]]; then
  omarchy-pkg-add broken-fix
fi
STEP
echo 'true' >"$omarchy/install/hardware/idle.sh"
echo 'true' >"$omarchy/install/hardware/never.sh"
cat >"$omarchy/bin/omarchy-apply-hardware" <<'SETUP'
#!/bin/bash
for step in broken-only.sh idle.sh; do
  echo "[now] Starting: $OMARCHY_PATH/install/hardware/$step" >>/var/log/omarchy-install.log
  bash -eE -c 'source "$1"' bash "$OMARCHY_PATH/install/hardware/$step"
done
SETUP
chmod +x "$omarchy/bin/"*

fake_laptop '{dmi: {product_name: "Broken Laptop"}}'
mv "$HWLAB_PROFILES/fake.json" "$HWLAB_PROFILES/broken.json"
fake_laptop

output=$("$HWLAB" coverage --omarchy "$omarchy" 2>&1)
[[ $output == "Steps that act on a laptop (1):"$'\n'"  broken-only.sh  1/2  broken"$'\n\n'*"act on no laptop (1)"*$'\n'"  idle.sh"$'\n\n'*"Steps no laptop runs (1)"*$'\n'"  never.sh" ]] ||
  fail "coverage names the laptops each step acts on, and the steps none exercises" "$output"
pass "coverage names the laptops each step acts on, and the steps none exercises"

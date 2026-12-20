source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

# An Omarchy tree whose one setup step installs $packages and writes $option,
# and fails on the Broken Laptop when $breaks. Steps run the way Omarchy runs them.
fake_omarchy() {
  local dir=$1 packages=$2 option=$3 breaks=$4
  mkdir -p "$dir/bin" "$dir/install/hardware"
  printf '#!/bin/bash\n' >"$dir/bin/omarchy-hw-match"
  cat >"$dir/install/hardware/fake.sh" <<STEP
omarchy-pkg-add $packages
mkdir -p /etc/modprobe.d
echo "options fake $option" >/etc/modprobe.d/fake.conf
if (( $breaks )) && [[ \$(</sys/class/dmi/id/product_name) == "Broken Laptop" ]]; then
  exit 1
fi
STEP
  cat >"$dir/bin/omarchy-apply-hardware" <<'SETUP'
#!/bin/bash
for step in "$OMARCHY_PATH"/install/hardware/*.sh; do
  echo "[now] Starting: $step" >>/var/log/omarchy-install.log
  if ! bash -eE -c 'source "$1"' bash "$step"; then
    echo "[now] Failed: $step (exit code: 1)" >>/var/log/omarchy-install.log
    exit 1
  fi
done
SETUP
  chmod +x "$dir/bin/"*
}

fake_omarchy "$TEST_TMP/before" "fake-driver" "mode=1" 0
fake_omarchy "$TEST_TMP/after" "fake-driver fake-tools" "mode=2" 1
fake_laptop '{dmi: {product_name: "Broken Laptop"}}'
mv "$HWLAB_PROFILES/fake.json" "$HWLAB_PROFILES/broken.json"
fake_laptop

status=0
"$HWLAB" diff "$TEST_TMP/before" --omarchy "$TEST_TMP/after" >"$TEST_TMP/diff.log" 2>&1 || status=$?
output=$(<"$TEST_TMP/diff.log")
(( status == 1 )) && [[ $output == *"== broken  FakeCorp Broken Laptop"$'\n'"  REGRESSED"*"exit 0 -> exit 1 at fake.sh"* ]] ||
  fail "diff fails on a laptop whose setup stops passing, and names the step" "$output"
pass "diff fails on a laptop whose setup stops passing, and names the step"

[[ $output == *"== fake  FakeCorp Fake Laptop 9000"$'\n'"  - fake.sh  omarchy-pkg-add fake-driver"$'\n'"  + fake.sh  omarchy-pkg-add fake-driver fake-tools"* ]] ||
  fail "diff shows the commands a change adds and removes, each with its step" "$output"
pass "diff shows the commands a change adds and removes, each with its step"

[[ $output == *"  ~ fake.sh  written  /etc/modprobe.d/fake.conf"$'\n'"      @@ -1 +1 @@"$'\n'"      -options fake mode=1"$'\n'"      +options fake mode=2"$'\n'* ]] ||
  fail "diff shows how a written file's contents change, and the step that writes it" "$output"
pass "diff shows how a written file's contents change, and the step that writes it"

output=$("$HWLAB" diff "$TEST_TMP/before" --omarchy "$TEST_TMP/before" --json 2>&1)
[[ $(jq -c '[.laptops[] | {profile, differs, regressed}]' <<<"$output") == '[{"profile":"broken","differs":false,"regressed":false},{"profile":"fake","differs":false,"regressed":false}]' ]] ||
  fail "diff finds no difference between a tree and itself" "$output"
pass "diff finds no difference between a tree and itself"

# A git ref is exported from the checkout, so a branch compares against its base.
git -C "$TEST_TMP/after" init -q
git -C "$TEST_TMP/after" add -A
git -C "$TEST_TMP/after" -c user.name=t -c user.email=t@t commit -qm after
sed -i 's/mode=2/mode=3/' "$TEST_TMP/after/install/hardware/fake.sh"
output=$(cd "$TEST_TMP/after" && "$HWLAB" diff HEAD fake --json 2>"$TEST_TMP/diff.err")
[[ $(jq -c '.laptops[0].files_changed[0] | [.before.content, .after.content]' <<<"$output") == '["options fake mode=2\n","options fake mode=3\n"]' ]] ||
  fail "diff against a git ref compares the checkout you're in with that commit" "$output"
pass "diff against a git ref compares the checkout you're in with that commit"

# A laptop that fails before and after shows no difference, but nothing past its failure was compared.
fake_omarchy "$TEST_TMP/broken-before" "fake-driver" "mode=1" 1
fake_omarchy "$TEST_TMP/broken-after" "fake-driver" "mode=1" 1
status=0
"$HWLAB" diff "$TEST_TMP/broken-before" --omarchy "$TEST_TMP/broken-after" >"$TEST_TMP/diff.log" 2>&1 || status=$?
output=$(<"$TEST_TMP/diff.log")
(( status == 0 )) && [[ $output == *"Failing before and after the change (1), so the steps after the failure aren't compared:"$'\n'"  broken  at fake.sh"* && $output == *"0 of 2 laptops differ, 1 failing before and after."* ]] ||
  fail "diff names the laptops that fail before and after, whose later steps it can't compare" "$output"
pass "diff names the laptops that fail before and after, whose later steps it can't compare"

# A step for a laptop no profile is, whose detector it calls, and a file setup never runs.
cp -r "$TEST_TMP/before" "$TEST_TMP/untested"
printf '#!/bin/bash\n[[ $(</sys/class/dmi/id/sys_vendor) == "OtherCorp" ]]\n' >"$TEST_TMP/untested/bin/omarchy-hw-other"
chmod +x "$TEST_TMP/untested/bin/omarchy-hw-other"
printf 'if omarchy-hw-other; then\n  omarchy-pkg-add other-driver\nfi\n' >"$TEST_TMP/untested/install/hardware/other.sh"
echo "Notes" >"$TEST_TMP/untested/README.md"
output=$("$HWLAB" diff "$TEST_TMP/before" --omarchy "$TEST_TMP/untested" 2>&1)
[[ $output == *"  bin/omarchy-hw-other       runs on 2, acts on none  (via other.sh)"$'\n'"  install/hardware/other.sh  runs on 2, acts on none"$'\n'"  and 1 file hardware setup doesn't run"*"No laptop exercises bin/omarchy-hw-other, install/hardware/other.sh"*"0 of 2 laptops differ."* ]] ||
  fail "diff names the changed files no laptop exercises, and the ones setup doesn't run" "$output"
pass "diff names the changed files no laptop exercises, and the ones setup doesn't run"

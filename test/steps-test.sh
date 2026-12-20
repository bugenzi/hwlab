source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

# An Omarchy tree of two steps, run the way Omarchy runs them. The second copies a
# file keeping its old modification time, which mustn't hide that the step wrote it.
omarchy=$TEST_TMP/omarchy
mkdir -p "$omarchy/bin" "$omarchy/install/hardware/vendor"
printf '#!/bin/bash\n' >"$omarchy/bin/omarchy-hw-match"
cat >"$omarchy/install/hardware/first.sh" <<'STEP'
echo first >/etc/hwlab-first.conf
omarchy-pkg-add first-driver
STEP
cat >"$omarchy/install/hardware/vendor/second.sh" <<'STEP'
cp -p /etc/hwlab-first.conf /etc/hwlab-second.conf
touch -d 2001-01-01 /etc/hwlab-second.conf
systemctl enable second.service
STEP
cat >"$omarchy/bin/omarchy-apply-hardware" <<'SETUP'
#!/bin/bash
for step in first.sh vendor/second.sh; do
  echo "[now] Starting: $OMARCHY_PATH/install/hardware/$step" >>/var/log/omarchy-install.log
  bash -eE -c 'source "$1"' bash "$OMARCHY_PATH/install/hardware/$step"
done
SETUP
chmod +x "$omarchy/bin/"*

fake_laptop
output=$("$HWLAB" apply-hardware fake --omarchy "$omarchy" --json 2>&1)
[[ $(jq -c '[.calls[] | {step, command}], [.changes[] | select(.path | startswith("/etc")) | {step, path}]' <<<"$output") == \
  '[{"step":"first.sh","command":"omarchy-pkg-add"},{"step":"vendor/second.sh","command":"systemctl"}]'$'\n''[{"step":"first.sh","path":"/etc/hwlab-first.conf"},{"step":"vendor/second.sh","path":"/etc/hwlab-second.conf"}]' ]] ||
  fail "each command and file names the step that ran or wrote it" "$output"
pass "each command and file names the step that ran or wrote it"

source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

fake_laptop '{arch: "x86_64", memory_kib: 16000000}'
jq -n '{
  extends: "fake", source: "test", memory_kib: 8000000,
  set: ".pci |= map(select(.slot != \"00:14.3\")) | .dmi.product_name = \"Fake Laptop 9000 Lite\""
}' >"$HWLAB_PROFILES/fake-lite.json"

probe='cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name; grep MemTotal /proc/meminfo; lspci | cut -c1-7'
output=$("$HWLAB" run fake-lite -- bash -c "$probe" 2>&1)
[[ $output == "FakeCorp"$'\n'"Fake Laptop 9000 Lite"$'\n'"MemTotal:        8000000 kB"$'\n'"00:02.0" ]] ||
  fail "a profile that extends another runs as it, with its own fields and set on top" "$output"
pass "a profile that extends another runs as it, with its own fields and set on top"

output=$("$HWLAB" run fake --set '.memory_kib = 4000000' --set '.dmi.sys_vendor = "OtherCorp"' -- bash -c "$probe" 2>&1)
[[ $output == "OtherCorp"$'\n'"Fake Laptop 9000"$'\n'"MemTotal:        4000000 kB"$'\n'* ]] ||
  fail "--set changes the laptop for one run" "$output"
pass "--set changes the laptop for one run"

status=0
output=$("$HWLAB" check --set '.memory_kib =' 2>&1) || status=$?
(( status == 1 )) && [[ $output == "hwlab: --set: '.memory_kib =' isn't a jq expression that changes a profile" ]] ||
  fail "--set that isn't jq fails before anything runs" "$output"
pass "--set that isn't jq fails before anything runs"

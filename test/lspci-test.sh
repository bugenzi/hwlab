source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

fake_laptop

output=$("$HWLAB" run fake -- bash -c 'lspci -s 0000:00:14.3; echo --; lspci -nn -d 8086:9a49' 2>&1)
expected="00:14.3 Network controller: Intel Corporation Wi-Fi 6 AX201
--
00:02.0 VGA compatible controller [0300]: Intel Corporation TigerLake-LP GT2 [8086:9a49]"
[[ $output == "$expected" ]] || fail "lspci picks devices by slot and by ID" "$output"
pass "lspci picks devices by slot and by ID"

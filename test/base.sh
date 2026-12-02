# Sourced by every test.

set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
HWLAB=$ROOT/bin/hwlab

TEST_TMP=$(mktemp -d)
trap 'rm -rf "$TEST_TMP"' EXIT
# A command that fails outside a check still fails the test, and says where.
trap 'echo "FAIL ${BASH_SOURCE[0]##*/}:$LINENO: $BASH_COMMAND" >&2' ERR
export HWLAB_PROFILES=$TEST_TMP/profiles
mkdir -p "$HWLAB_PROFILES"

pass() {
  echo "ok   $1"
}

fail() {
  echo "FAIL $1" >&2
  [[ -n ${2:-} ]] && echo "$2" | sed 's/^/     /' >&2
  exit 1
}

# A small laptop to run tests on. Arguments are jq merged over it.
fake_laptop() {
  jq -n "{
    source: \"test\", arch: \"aarch64\",
    dmi: {sys_vendor: \"FakeCorp\", product_name: \"Fake Laptop 9000\"},
    pci: [{slot: \"00:02.0\", vendor: \"0x8086\", device: \"0x9a49\", class: \"0x030000\",
           lspci: \"00:02.0 VGA compatible controller [0300]: Intel Corporation TigerLake-LP GT2 [8086:9a49]\"},
          {slot: \"00:14.3\", vendor: \"0x8086\", device: \"0xa0f0\", class: \"0x028000\",
           lspci: \"00:14.3 Network controller [0280]: Intel Corporation Wi-Fi 6 AX201 [8086:a0f0]\"}],
    power_supply: {BAT0: {type: \"Battery\", present: \"1\"}},
    lid: [\"LID\"], input: [{name: \"Fake Keyboard\"}],
    device_tree: {compatible: [\"fake,laptop\", \"qcom,x1e80100\"], model: \"Fake Laptop 9000\"}
  } * (${1:-{\}})" >"$HWLAB_PROFILES/fake.json"
}

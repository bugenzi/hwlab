source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

fake_laptop

output=$("$HWLAB" run fake --report -- bash -c '
  cat /sys/class/dmi/id/product_name
  uname -m
  tr "\0" " " </sys/firmware/devicetree/base/compatible; echo
  echo written >/etc/hwlab-test
' 2>&1)

[[ $output == *"Fake Laptop 9000"$'\n'"aarch64"$'\n'"fake,laptop qcom,x1e80100 "* ]] ||
  fail "the sandbox reports the profile's DMI, architecture and device tree" "$output"
pass "the sandbox reports the profile's DMI, architecture and device tree"

[[ ! -e /etc/hwlab-test && $output == *"written  /etc/hwlab-test"* ]] ||
  fail "a write to /etc lands in the run's copy and is reported" "$output"
pass "a write to /etc lands in the run's copy and is reported"

# Omarchy's root-side detectors run commands with a cleared environment.
output=$("$HWLAB" run fake --report -- env -i PATH=/usr/bin systemctl enable fake.service 2>&1)
[[ $output == *"systemctl enable fake.service"* ]] ||
  fail "a command run with a cleared environment is still recorded" "$output"
pass "a command run with a cleared environment is still recorded"

# modprobe is a name of kmod, which also serves lsmod.
if [[ -L /usr/bin/modprobe ]]; then
  output=$("$HWLAB" run fake --report -- bash -c 'modprobe fake_module; lsmod | head -1' 2>&1)
  [[ $output == *"Module"*"modprobe fake_module"* ]] ||
    fail "stubbing modprobe records it and leaves lsmod working" "$output"
  pass "stubbing modprobe records it and leaves lsmod working"
fi

fake_laptop '{pci: null}'
status=0
output=$("$HWLAB" run fake -- lspci 2>&1) || status=$?
(( status == 1 )) && [[ $output == *"Cannot find any working access method"* ]] ||
  fail "lspci fails as on a machine with no PCI bus" "$output"
pass "lspci fails as on a machine with no PCI bus"


# Results compare across machines, so this machine's user and kernel read as names.
output=$("$HWLAB" run fake --report -- bash -c 'systemctl is-active fake.service; omarchy-pkg-present fake; usermod -aG fake "$USER"; mkinitcpio -k "$(uname -r)"' 2>&1)
[[ $output == *"would run:"$'\n'"  usermod -aG fake \$USER"$'\n'"  mkinitcpio -k \$KERNEL"$'\n\n'* ]] ||
  fail "a report leaves out calls that only ask, and names this machine's user and kernel" "$output"
pass "a report leaves out calls that only ask, and names this machine's user and kernel"

# Last, after every run above.
[[ -z $(ls -A "${XDG_CACHE_HOME:-$HOME/.cache}/hwlab/runs") ]] || fail "runs leave no files behind"
pass "runs leave no files behind"

# /etc/skel is most of /etc's files, and setup only reads it, so runs share this machine's.
if [[ -d /etc/skel ]]; then
  fake_laptop
  output=$("$HWLAB" run fake -- bash -c 'ls -A /etc/skel; touch /etc/skel/.hwlab 2>/dev/null && echo writable; true' 2>&1)
  [[ $output == "$(ls -A /etc/skel)" ]] ||
    fail "runs read this machine's /etc/skel, which they can't change" "$output"
  pass "runs read this machine's /etc/skel, which they can't change"
fi

source "$(dirname -- "${BASH_SOURCE[0]}")/base.sh"

# Prints what Omarchy's detectors read of each part of the machine.
probe='
  echo "cpu: $(grep -m1 "^model\s*:" /proc/cpuinfo | cut -d: -f2 | tr -d " ")"
  echo "memory: $(awk "\$1 == \"MemTotal:\" { print \$2 }" /proc/meminfo)"
  echo "modules: $(lsmod | tail -n +2 | cut -d" " -f1 | paste -sd" ")"
  echo "acpi: $(cat /sys/bus/acpi/devices/*/hid 2>/dev/null | paste -sd" ")"
  echo "i2c: $(ls /sys/bus/i2c/devices | paste -sd" ")"
  echo "usb: $(cat /sys/bus/usb/devices/*/product 2>/dev/null | paste -sd" ")"
  echo "platform: $(ls /sys/devices/platform | paste -sd" ") $(cat /sys/devices/platform/thinkpad_acpi/dytc_lapmode 2>/dev/null)"
  echo "backlight: $(ls /sys/class/backlight | paste -sd" ")"
  echo "edid: $(od -An -tx1 -j8 -N2 /sys/class/drm/card*-eDP-*/edid 2>/dev/null | tr -d " \n")"
  echo "driver: $(basename "$(readlink /sys/class/drm/card0/device/driver 2>/dev/null)" 2>/dev/null)"
  echo "lid switch: $(cat /sys/class/input/*/capabilities/sw 2>/dev/null | paste -sd" ")"
'

fake_laptop '{
  arch: "x86_64",
  cpu: {vendor_id: "GenuineIntel", family: 6, model: 183, model_name: "Fake CPU", cpus: 2},
  memory_kib: 8000000, modules: ["pinctrl_fake"], acpi: ["NVDA0820:00", "OVTI08F4"],
  i2c: ["i2c-VEN_06CB:00"], usb: [{idVendor: "27c6", idProduct: "6594", product: "Fake Fingerprint"}],
  platform: ["thinkpad_acpi"], files: {"/sys/devices/platform/thinkpad_acpi/dytc_lapmode": "0"},
  backlight: ["intel_backlight"], display: {drivers: ["i915"], edid: "00ffffffffffff0030e4"},
  input: [{name: "Lid Switch", sw: "1"}]
}'
output=$("$HWLAB" run fake -- bash -c "$probe" 2>&1)
[[ $output == "cpu: 183"$'\n'"memory: 8000000"$'\n'"modules: pinctrl_fake"$'\n'"acpi: NVDA0820 OVTI08F4"$'\n'"i2c: i2c-VEN_06CB:00"$'\n'"usb: Fake Fingerprint"$'\n'"platform: thinkpad_acpi 0"$'\n'"backlight: intel_backlight"$'\n'"edid: 30e4"$'\n'"driver: i915"$'\n'"lid switch: 1" ]] ||
  fail "the sandbox shows the profile's CPU, memory, modules, devices, display and switches" "$output"
pass "the sandbox shows the profile's CPU, memory, modules, devices, display and switches"

# omarchy-apply-gpu-memory tells an APU from a discrete card by amdgpu's hwmon label, and
# hibernation-drivers.sh resolves drivers with readlink -f, so the links must resolve.
fake_laptop '{
  pci: [{slot: "c4:00.0", vendor: "0x1002", device: "0x1586", class: "0x038000", driver: "amdgpu",
         files: {"hwmon/hwmon0/in1_label": "vddnb"}}],
  display: {drivers: ["amdgpu"]}
}'
output=$("$HWLAB" run fake -- bash -c '
  echo "$(basename "$(readlink -f /sys/bus/pci/devices/0000:c4:00.0/driver)") $(cat /sys/bus/pci/devices/0000:c4:00.0/hwmon/hwmon*/in1_label)"
  readlink -f /sys/class/drm/card0/device/driver' 2>&1)
[[ $output == "amdgpu vddnb"$'\n'"/sys/bus/pci/drivers/amdgpu" ]] ||
  fail "a PCI device has the profile's driver and deeper files, and drivers resolve" "$output"
pass "a PCI device has the profile's driver and deeper files, and drivers resolve"

# This machine has a CPU, memory and modules at least, and they mustn't show through.
fake_laptop '{arch: "x86_64", input: []}'
output=$("$HWLAB" run fake -- bash -c "$probe" 2>&1)
[[ $output == "cpu: "$'\n'"memory: "$'\n'"modules: "$'\n'"acpi: "$'\n'"i2c: "$'\n'"usb: "$'\n'"platform:  "$'\n'"backlight: "$'\n'"edid: "$'\n'"driver: "$'\n'"lid switch: " ]] ||
  fail "what a profile leaves out reads as absent, not as this machine's" "$output"
pass "what a profile leaves out reads as absent, not as this machine's"

fake_laptop '{files: {"/etc/fake": "x"}}'
status=0
output=$("$HWLAB" run fake -- true 2>&1) || status=$?
(( status == 1 )) && [[ $output == *"doesn't replace /etc/fake"* ]] ||
  fail "a profile can't write a file outside what the sandbox replaces" "$output"
pass "a profile can't write a file outside what the sandbox replaces"

# The Wi-Fi country follows the time zone, which would otherwise be this machine's.
fake_laptop
output=$("$HWLAB" run fake -- readlink /etc/localtime 2>&1; HWLAB_TIMEZONE=Europe/Berlin "$HWLAB" run fake -- readlink /etc/localtime 2>&1)
[[ $output == "/usr/share/zoneinfo/UTC"$'\n'"/usr/share/zoneinfo/Europe/Berlin" ]] ||
  fail "every run is in UTC unless HWLAB_TIMEZONE names a time zone" "$output"
pass "every run is in UTC unless HWLAB_TIMEZONE names a time zone"

# Omarchy records provisioning state there; a fresh install has none, whatever this machine has.
output=$("$HWLAB" run fake --report -- bash -c 'ls -A /var/lib/omarchy; mkdir -p /var/lib/omarchy/provisioning && echo input >/var/lib/omarchy/provisioning/groups' 2>&1)
[[ $output == $'\n'"== FakeCorp Fake Laptop 9000"*"written  /var/lib/omarchy/provisioning/groups"* ]] ||
  fail "/var/lib/omarchy starts empty, and setup's writes there are reported" "$output"
pass "/var/lib/omarchy starts empty, and setup's writes there are reported"

fake_laptop '{input: [{name: "VEN_06CB:00 06CB:D0B9 Touchpad"}, {name: "Lid Switch"}]}'
output=$("$HWLAB" run fake -- ls /sys/bus/i2c/devices 2>&1)
[[ $output == "i2c-VEN_06CB:00" ]] ||
  fail "a profile without I2C devices has those its i2c-hid input names show" "$output"
pass "a profile without I2C devices has those its i2c-hid input names show"

#!/usr/bin/env bash
set -euo pipefail

radio_id="309eb9d5308aef118ae6c2a3ef8776e9"
radio_path="/dev/serial/by-id/usb-ITead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_${radio_id}-if00-port0"
zigbee_path="/dev/serial/by-id/usb-ITead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_7cfb165fcd8aef11922220ccef8776e9-if00-port0"
firmware_dir="$(dirname "$(readlink -f "$0")")/thread-firmware"
# Patched build, see thread-firmware/README.md. Pass the unpatched
# CC1352P2_CC2652P_launchpad_ot_rcp_2025_3_1.hex to roll back.
firmware_name="${1:-CC1352P2_CC2652P_launchpad_ot_rcp_2025_3_1_srcmatchfix2.hex}"

if [[ ! -c "$radio_path" ]]; then
  echo "The spare Thread radio is not available at $radio_path" >&2
  exit 1
fi

if [[ -e "$zigbee_path" ]] && [[ "$(readlink -f "$radio_path")" == "$(readlink -f "$zigbee_path")" ]]; then
  echo "Refusing to flash: the selected radio resolves to the live Zigbee coordinator." >&2
  exit 1
fi

echo "Spare Thread radio: $radio_path -> $(readlink -f "$radio_path")"
echo "This erases the radio and writes $firmware_name."
read -r -p "Type 309eb9d5 to continue: " confirmation
if [[ "$confirmation" != "309eb9d5" ]]; then
  echo "Confirmation did not match; nothing was changed." >&2
  exit 1
fi

(cd "$firmware_dir" && grep -F "  $firmware_name" SHA256SUMS | sha256sum --check --status)

flasher="$(nix build --no-link --print-out-paths nixpkgs#cc2538-bsl)/bin/cc2538-bsl"
sudo "$flasher" \
  -ewv \
  -p "$radio_path" \
  --bootloader-sonoff-usb \
  "$firmware_dir/$firmware_name"

echo "OpenThread RCP firmware was written and verified on radio $radio_id."
echo "The chip stays in the bootloader: replug the dongle before starting otbr."

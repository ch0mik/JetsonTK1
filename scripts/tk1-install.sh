#!/usr/bin/env bash
set -eu
echo "Jetson TK1 Live SD installer"
echo "1) SATA - erase the entire native SATA disk"
echo "2) eMMC - add /tk1-debian to existing APP (no swap)"
echo "Keep the SD card for boot. Press Enter to cancel."
read -rp "Target [1/2]: " choice
case "$choice" in
  1) installer=/usr/local/sbin/tk1-install-to-sata ;;
  2) installer=/usr/local/sbin/tk1-install-to-emmc ;;
  *) exit 0 ;;
esac
exec sudo "$installer"

#!/usr/bin/env bash
# Only the Live image installs this as tk1-grow-rootfs.
set -Eeuo pipefail

root=$(findmnt -rn -M / -o SOURCE)
[[ $root =~ ^/dev/mmcblk[0-9]+p2$ ]] || { echo "Expected Live SD partition 2" >&2; exit 1; }
card=${root%p2}
sys=/sys/block/${card##*/}
boot=${card}p1
[[ $(cat "$sys/device/type") == SD && $(blockdev --getss "$card") == 512 &&
   $(blkid -p -s PTTYPE -o value "$card") == dos &&
   $(blkid -p -s UUID -o value "$root") == "$(cat /etc/tk1-live-uuid)" &&
   $(findmnt -rn -M /boot/uboot -o SOURCE) == "$boot" &&
   ! -e ${card}p3 && ! -e ${card}p4 ]] ||
  { echo "Unexpected Live SD layout, refusing resize" >&2; exit 1; }
cmp /boot/tk1-build-id /boot/uboot/boot/tk1-build-id
start=$(cat "$sys/${root##*/}/start")
[[ $(cat "$sys/${boot##*/}/start") == 2048 && $start == $((2048 + $(blockdev --getsz "$boot"))) ]]
available=$(( $(blockdev --getsz "$card") - start ))
# Debian growpart reserves the last 33 sectors even on a DOS disk.
if (( $(blockdev --getsz "$root") + 33 < available )); then
  growpart --fudge 0 "$card" 2
  udevadm settle
fi
# Older kernels may need a reboot to see the new end sector. Retry on boot.
remaining=$((available - $(blockdev --getsz "$root")))
(( remaining >= 0 && remaining <= 33 )) ||
  { echo "Reboot to reload the SD partition table" >&2; exit 1; }
resize2fs "$root"
install -d /var/lib/tk1-grow-rootfs
touch /var/lib/tk1-grow-rootfs/done

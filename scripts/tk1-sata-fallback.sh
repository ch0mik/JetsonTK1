#!/bin/busybox sh
# Only the default entry created by tk1-install-to-sata supplies both UUIDs.
[ "${1:-}" != prereqs ] || exit 0
fallback=
ssd=
for arg in $(cat /proc/cmdline); do
  case "$arg" in
    root=UUID=*) ssd=${arg#root=UUID=} ;;
    tk1_fallback=*) fallback=${arg#*=} ;;
  esac
done
[ -n "$fallback" ] && [ -n "$ssd" ] || exit 0
case "$fallback$ssd" in *[!0-9a-fA-F-]*) exit 0 ;; esac

# Give libata and udev time to publish the installed disk before switching.
remaining=10
while [ ! -b "/dev/disk/by-uuid/$ssd" ] && [ "$remaining" -gt 0 ]; do
  sleep 1
  remaining=$((remaining - 1))
done
[ ! -b "/dev/disk/by-uuid/$ssd" ] || exit 0
sd=$(busybox readlink -f "/dev/disk/by-uuid/$fallback") || exit 0
case "$sd" in /dev/mmcblk[0-9]*p2) ;; *) exit 0 ;; esac
disk=${sd##*/}
[ "$(cat "/sys/block/${disk%p2}/device/type")" = SD ] || exit 0
[ -b "$sd" ] || exit 0
echo "TK1: SATA UUID $ssd absent. Booting Live SD from $sd."
# initramfs-tools reads param.conf after init-premount, before mounting /.
printf 'ROOT=%s\n' "$sd" >> /conf/param.conf

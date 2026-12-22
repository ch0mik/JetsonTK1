#!/bin/busybox sh
# initramfs-tools local-bottom runs after mounting APP and before run-init.
[ "${1:-}" != prereqs ] || exit 0
case " $(cat /proc/cmdline) " in *" tk1_emmc=1 "*) ;; *) exit 0 ;; esac
. /scripts/functions
failed() {
  while :; do panic "TK1: cannot switch to /tk1-debian on APP. Reboot and choose Live SD."; done
}
uuid=
fallback=
for arg in $(cat /proc/cmdline); do
  case "$arg" in
    root=UUID=*) uuid=${arg#root=UUID=} ;;
    tk1_fallback=*) fallback=${arg#*=} ;;
  esac
done
dev=$(busybox readlink -f "$ROOT") || failed
disk=${dev##*/}
case "$disk" in
  mmcblk*p2)
    # init-premount may have selected the original Live SD instead.
    [ -n "$fallback" ] && [ "$(cat "$rootmnt/etc/tk1-live-uuid")" = "$fallback" ] || failed
    exit 0 ;;
  mmcblk*p1) [ "$(cat "/sys/block/${disk%p1}/device/type")" = MMC ] || failed ;;
  *) failed ;;
esac
dir=$rootmnt/tk1-debian
[ -n "$uuid" ] && [ ! -L "$dir" ] && [ "$(cat "$dir/etc/tk1-emmc-uuid")" = "$uuid" ] || failed
busybox mount -o bind "$dir" "$rootmnt" || failed

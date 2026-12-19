#!/usr/bin/env bash
# Only an SD-to-SATA install leaves this request on the new SSD.
set -Eeuo pipefail

stop() {
  echo "SD setup stopped: $*" >&2
  exit 1
}

pending=/boot/tk1-sd-pending
[[ -f $pending ]] || exit 0
exec 8>/run/tk1-finalize-sd.lock
flock -n 8 || stop "another setup is running"
read -r mode cid checksum extra < "$pending"
[[ $mode == keep || $mode == convert ]] && [[ -z $extra ]] || stop "invalid mode"
[[ $cid =~ ^[[:xdigit:]]{32}$ && $checksum =~ ^[0-9a-f]{64}$ ]] || stop "invalid installation record"
systemctl is-active --quiet multi-user.target || stop "boot is incomplete"
if systemctl is-failed --quiet tk1-setup-swap.service; then
  stop "swap setup failed"
fi
[[ -f /var/lib/tk1-grow-rootfs/done && $(findmnt -rn -M / -o SOURCE) == /dev/sda1 ]] ||
  stop "expected expanded root on /dev/sda1"
case $(readlink -f /sys/block/sda/device) in
  */usb[0-9]*/*) stop "USB root" ;;
  */ata[0-9]*/host[0-9]*/*) ;;
  *) stop "cannot identify SATA root" ;;
esac

boot=$(findmnt -rn -M /boot/uboot -o SOURCE)
[[ $boot =~ ^/dev/mmcblk[0-9]+p1$ ]] || stop "unexpected BOOT partition"
card=${boot%p1}
sys=/sys/block/${card##*/}
p2=${card}p2
p3=${card}p3
build=$(cat /boot/tk1-build-id)
data_uuid=$(cat /boot/tk1-data-uuid)
[[ $build =~ ^[a-f0-9-]{36}$ && $data_uuid =~ ^[a-f0-9-]{36}$ && $build != "$data_uuid" ]] ||
  stop "invalid build identifiers"

check_card() {
  [[ $(cat "$sys/device/type") == SD && $(cat "$sys/device/cid") == "$cid" ]] ||
    stop "different SD card"
  [[ $(findmnt -rn -M /boot/uboot -o SOURCE) == "$boot" ]] &&
    cmp -s /boot/tk1-build-id /boot/uboot/boot/tk1-build-id || stop "BOOT mismatch"
  [[ $(blkid -p -s PTTYPE -o value "$card") == dos && ! -b ${card}p4 ]] ||
    stop "unexpected partition table"
  [[ $(blockdev --getss "$card") == 512 && $(cat "$sys/${boot##*/}/start") == 2048 ]] ||
    stop "unexpected BOOT geometry"
  [[ $(cat "$sys/${p2##*/}/start") == $((2048 + $(blockdev --getsz "$boot"))) ]] ||
    stop "unexpected second partition"
}

check_unused() {
  local mounts
  mounts=$(lsblk -nr -o MOUNTPOINT "$1") || stop "cannot check $1"
  [[ -z $mounts ]] || stop "$1 is mounted or in use"
  if compgen -G "/sys/class/block/${1##*/}/holders/*" >/dev/null; then
    stop "$1 has active holders"
  fi
}

is_data() {
  [[ -b $1 && $(blkid -p -s UUID -o value "$1") == "$data_uuid" &&
     $(blkid -p -s LABEL -o value "$1") == TK1DATA ]]
}

check_recovery() {
  [[ $(blkid -p -s UUID -o value "$p2") == "$build" &&
     $(blkid -p -s LABEL -o value "$p2") == TK1RECOVERY ]] ||
    stop "unrecognized recovery filesystem"
  check_unused "$p2"
}

check_card
cmp -s /boot/uboot/boot/extlinux/extlinux.conf /boot/uboot/extlinux/extlinux.conf ||
  stop "boot menus differ"
grep -Fq "tk1_sha=$checksum " /boot/uboot/boot/extlinux/extlinux.conf ||
  stop "installer checksum missing from menu"
total=$(blockdev --getsz "$card")
start=$(cat "$sys/${p2##*/}/start")
end=$((start + $(blockdev --getsz "$p2")))
(( end <= total )) || stop "truncated SD image"
mkdir -p /mnt/sdcard
if [[ $mode == keep ]]; then
  data=$p3
  menu=--keep-recovery
  check_recovery
else
  [[ ! -b $p3 ]] || stop "third partition exists, refusing conversion"
  data=$p2
  menu=--remove-recovery
fi

# Existing DATA from a previous installation is reused, never formatted.
if ! is_data "$data"; then
  if [[ $mode == keep ]]; then
    [[ ! -b $p3 ]] || stop "unknown third partition, leaving it untouched"
    if (( total - end < 64 * 2048 )); then
      echo "Less than 64 MiB free, keeping recovery without DATA"
      /usr/local/sbin/tk1-sync-boot "$menu"
      mv "$pending" /boot/tk1-sd-done
      exit 0
    fi
    check_card
    parted -s "$card" unit s mkpart primary ext4 "${end}s" "$((total - 1))s"
    start=$end
  else
    check_recovery
    # Recheck the payload before consuming the explicitly authorized partition.
    dir=$(mktemp -d)
    mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$p2" "$dir"
    trap 'umount "$dir"; rmdir "$dir"' EXIT
    [[ -f $dir/rootfs.ext4.xz && ! -L $dir/rootfs.ext4.xz ]] || stop "missing recovery image"
    echo "$checksum  $dir/rootfs.ext4.xz" | sha256sum -c -
    umount "$dir"
    trap - EXIT
    rmdir "$dir"
    check_card
    check_recovery
    if (( total > end )); then
      parted -s "$card" unit s resizepart 2 "$((total - 1))s"
    fi
  fi
  udevadm settle
  check_card
  [[ -b $data && $(cat "$sys/${data##*/}/start") == "$start" &&
     $(blockdev --getsz "$data") == $((total - start)) ]] ||
    stop "partition geometry not updated, refusing format"
  if [[ $mode == convert ]]; then check_recovery; fi
  check_unused "$data"
  # A single -F permits replacing the verified recovery filesystem without a tty.
  # mke2fs still refuses mounted devices. Never pass a whole disk here.
  mkfs.ext4 -q -F -O ^64bit,^metadata_csum_seed,^metadata_csum,^orphan_file \
    -m 0 -U "$data_uuid" -L TK1DATA "$data"
  udevadm trigger --action=change "/sys/class/block/${data##*/}"
  udevadm settle
fi
is_data "$data" || stop "DATA verification failed"
entry="UUID=$data_uuid /mnt/sdcard ext4 defaults,noatime,nofail,x-systemd.device-timeout=5s 0 2"
if ! grep -Fxq "$entry" /etc/fstab; then
  if grep -Eq '^[^#]+[[:space:]]/mnt/sdcard[[:space:]]' /etc/fstab; then
    stop "conflicting fstab entry"
  fi
  echo "$entry" >> /etc/fstab
fi
systemctl daemon-reload
mountpoint -q /mnt/sdcard || mount /mnt/sdcard
[[ $(findmnt -rn -M /mnt/sdcard -o SOURCE) == "$data" ]] || stop "wrong DATA mount"
/usr/local/sbin/tk1-sync-boot "$menu"
sync
mv "$pending" /boot/tk1-sd-done
echo "SD setup complete: $data on /mnt/sdcard"

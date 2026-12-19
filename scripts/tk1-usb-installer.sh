#!/bin/busybox sh
# Run in initramfs before the root device is mounted. BusyBox ash supports pipefail.
[ "${1:-}" != prereqs ] || exit 0
set -u
variant=
source_type=usb
checksum=
sectors=
for arg in $(cat /proc/cmdline); do
  case "$arg" in
    tk1_usb=*) variant=${arg#*=} ;;
    tk1_sd=*) variant=${arg#*=}; source_type=sd ;;
    tk1_sha=*) checksum=${arg#*=} ;;
    tk1_sectors=*) sectors=${arg#*=} ;;
  esac
done
if [ -z "$variant" ]; then
  case " $(cat /proc/cmdline) " in
    *" tk1_installer=1 "*) exit 0 ;;
    *" root=/dev/sda1 "*)
      echo "Normal boot from /dev/sda1. No installation or partitioning."
      /bin/tk1-disks
      ;;
  esac
  exit 0
fi
exec </dev/console >/dev/console 2>&1
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
set -o pipefail

fail() {
  echo "Offline installer stopped: $*" >&2
  echo "Rescue shell. Use reboot -f to restart." >&2
  exec /bin/busybox sh
}

# libata exposes an ataN port above the SCSI host. Never infer SATA from sdX.
find_sata() {
  for node in /sys/block/sd*; do
    path=$(busybox readlink -f "$node/device") || continue
    case "$path" in
      */usb[0-9]*/*) continue ;;
      */ata[0-9]*/host[0-9]*/*) echo "/dev/${node##*/}" ;;
    esac
  done
}

find_usb() {
  for node in /sys/class/block/sd*; do
    [ -f "$node/partition" ] || continue
    case "$(busybox readlink -f "$node")" in
      */usb[0-9]*/*) ;;
      *) continue ;;
    esac
    dev=/dev/${node##*/}
    [ "$(blkid -p -s LABEL -o value "$dev" 2>/dev/null)" = TK1INSTALL ] || continue
    echo "$dev"
  done
}

find_recovery() {
  for node in /sys/block/mmcblk[0-9]*; do
    [ "$(cat "$node/device/type" 2>/dev/null)" = SD ] || continue
    dev=/dev/${node##*/}p2
    [ -b "$dev" ] || continue
    [ "$(blkid -p -s LABEL -o value "$dev" 2>/dev/null)" = TK1RECOVERY ] || continue
    echo "$dev"
  done
}

check_target() {
  [ "$(find_sata)" = "$disk" ] && [ -b "$disk" ] &&
    [ "$(busybox readlink -f "$sys/device")" = "$identity" ] ||
    fail "SATA disk changed"
  mounts=$(lsblk -nr -o MOUNTPOINT "$disk") || fail "cannot inspect SATA mounts"
  [ -z "$mounts" ] || fail "SATA disk in use"
  for holder in "$sys"/holders/* "$sys"/sd*/holders/*; do
    [ ! -e "$holder" ] || fail "SATA disk in use"
  done
}

case "$variant" in nvidia|mainline) ;; *) fail "invalid variant" ;; esac
echo "$checksum" | grep -Eq '^[0-9a-f]{64}$' || fail "missing or invalid SHA256"
case "$sectors" in ''|*[!0-9]*) fail "invalid image size" ;; esac
[ "$sectors" -gt 0 ] || fail "empty image"
for module in ahci_tegra tegra_ahci sd_mod usb_storage uas usbhid vfat nls_cp437 nls_iso8859_1; do
  modprobe "$module" 2>/dev/null || true
done
echo "Waiting for SATA SSD and $source_type installation media..."
for attempt in $(busybox seq 1 30); do
  disk=$(find_sata)
  if [ "$source_type" = sd ]; then
    source_dev=$(find_recovery)
  else
    source_dev=$(find_usb)
  fi
  [ -n "$disk" ] && [ -n "$source_dev" ] && break
  sleep 1
done
/bin/tk1-disks
[ -n "$disk" ] || fail "no SATA disk identified. Check SATA power, cable and drive. No partition required."
[ -b "$disk" ] || fail "expected exactly one SATA disk"
[ -n "$source_dev" ] && [ -b "$source_dev" ] || fail "expected one TK1RECOVERY SD or TK1INSTALL USB partition for the selected mode"
sys=/sys/block/${disk##*/}
identity=$(busybox readlink -f "$sys/device") || fail "missing SATA path"
part=${disk}1
busybox mkdir -p /media/source /media/ssd || fail "cannot create mount points"
if [ "$source_type" = sd ]; then
  card=${source_dev%p2}
  cid=$(cat "/sys/block/${card##*/}/device/cid") || fail "missing SD identity"
  uuid=$(blkid -p -s UUID -o value "$source_dev") || fail "missing recovery UUID"
  busybox mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$source_dev" /media/source ||
    fail "cannot mount SD recovery"
  image=/media/source/rootfs.ext4.xz
else
  busybox mount -t vfat -o ro,nosuid,nodev,noexec,codepage=437,iocharset=iso8859-1 \
    "$source_dev" /media/source || fail "cannot mount FAT32 USB"
  image=/media/source/jetson-tk1-${variant}-debian12-rootfs.ext4.xz
fi
[ -f "$image" ] || fail "missing $image"
echo "$checksum  $image" | busybox sha256sum -c - || fail "wrong release or corrupt installation file"
size=$(blockdev --getsz "$disk") || fail "cannot read disk size"
[ "$size" -ge $((sectors + 4096)) ] || fail "SATA disk too small"
check_target
echo "Source: $source_dev"
lsblk -o NAME,SIZE,TYPE,MODEL "$disk" || fail "cannot display SATA disk"
if [ "$source_type" = sd ]; then
  mode=keep
  if [ ! -b "${card}p3" ]; then
    echo "After Debian starts, keep SD recovery and use free space for DATA (default)."
    echo "Alternatively, ERASE-RECOVERY will reformat ALL of $source_dev for DATA."
    printf 'Press Enter to keep recovery, or type ERASE-RECOVERY: '
    read -r choice || fail "console disconnected"
    case "$choice" in
      '') ;;
      ERASE-RECOVERY) mode=convert ;;
      *) fail "invalid choice" ;;
    esac
  else
    echo "Third SD partition detected. Keeping recovery and existing data."
  fi
fi
printf 'ALL data on %s will be lost. Type ERASE-SATA to continue: ' "$disk"
read -r answer && [ "$answer" = ERASE-SATA ] || fail "erase cancelled"
check_target
echo "Creating GPT and $part on $disk. The rootfs image supplies ext4."
parted -s "$disk" mklabel gpt mkpart rootfs ext4 1MiB 100% || fail "partitioning failed"
partprobe "$disk" || fail "partition rescan failed"
udevadm settle || fail "device discovery failed"
for attempt in $(busybox seq 1 10); do
  [ -b "$part" ] && break
  sleep 1
done
/bin/tk1-disks
check_target
[ -b "$part" ] || fail "$part did not appear after partitioning $disk"
[ "$(blockdev --getsz "$part")" -ge "$sectors" ] || fail "$part is too small for rootfs"
echo "Installing $image on $part..."
xz -dc "$image" | dd of="$part" bs=4M iflag=fullblock conv=fsync status=progress ||
  fail "decompression or write failed"
busybox umount /media/source || fail "source unmount failed"
e2fsck -fy "$part"
[ "$?" -le 1 ] || fail "filesystem check failed"
resize2fs "$part" || fail "cannot expand rootfs"

# This layout uses only /swapfile on the SSD. Ignore swap labels on other disks.
busybox mount -t ext4 "$part" /media/ssd || fail "cannot mount installed rootfs"
busybox sed -i '/^LABEL=swap /d' /media/ssd/etc/fstab || fail "cannot configure swap"
if [ "$source_type" = sd ]; then
  [ "$(cat /media/ssd/boot/tk1-build-id)" = "$uuid" ] || fail "recovery UUID mismatch"
  printf '%s %s %s\n' "$mode" "$cid" "$checksum" > /media/ssd/boot/tk1-sd-pending ||
    fail "cannot record SD installation"
else
  busybox touch /media/ssd/boot/tk1-usb-installed || fail "cannot record USB installation"
fi
busybox umount /media/ssd || fail "SSD unmount failed"
sync
echo "Installed on $part. Remove any USB storage, leave the SD card inserted."
printf 'Press Enter to reboot: '
read -r answer || fail "console disconnected"
reboot -f
fail "reboot failed"

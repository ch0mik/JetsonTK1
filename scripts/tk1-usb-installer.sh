#!/bin/busybox sh
# Run in initramfs before the root device is mounted. BusyBox ash supports pipefail.
[ "${1:-}" != prereqs ] || exit 0
set -u
variant=
checksum=
sectors=
for arg in $(cat /proc/cmdline); do
  case "$arg" in
    tk1_usb=*) variant=${arg#*=} ;;
    tk1_sha=*) checksum=${arg#*=} ;;
    tk1_sectors=*) sectors=${arg#*=} ;;
  esac
done
[ -n "$variant" ] || exit 0
exec </dev/console >/dev/console 2>&1
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
set -o pipefail

fail() {
  echo "USB installer stopped: $*" >&2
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
echo "Waiting for SATA SSD and FAT32 USB labelled TK1INSTALL..."
for attempt in $(busybox seq 1 30); do
  disk=$(find_sata)
  usb=$(find_usb)
  [ -n "$disk" ] && [ -n "$usb" ] && break
  sleep 1
done
[ -n "$disk" ] && [ -b "$disk" ] || fail "expected exactly one SATA disk"
[ -n "$usb" ] && [ -b "$usb" ] || fail "expected exactly one TK1INSTALL USB partition"
sys=/sys/block/${disk##*/}
identity=$(busybox readlink -f "$sys/device") || fail "missing SATA path"
part=${disk}1
busybox mkdir -p /media/usb /media/ssd || fail "cannot create mount points"
busybox mount -t vfat -o ro,nosuid,nodev,noexec,codepage=437,iocharset=iso8859-1 \
  "$usb" /media/usb || fail "cannot mount FAT32 USB"
image=/media/usb/jetson-tk1-${variant}-debian12-rootfs.ext4.xz
[ -f "$image" ] || fail "missing $image"
echo "$checksum  $image" | busybox sha256sum -c - || fail "wrong release or corrupt USB file"
size=$(blockdev --getsz "$disk") || fail "cannot read disk size"
[ "$size" -ge $((sectors + 4096)) ] || fail "SATA disk too small"
check_target
echo "Source: $usb"
lsblk -o NAME,SIZE,TYPE,MODEL "$disk" || fail "cannot display SATA disk"
printf 'ALL data on %s will be lost. Type ERASE-SATA to continue: ' "$disk"
read -r answer && [ "$answer" = ERASE-SATA ] || fail "erase cancelled"
check_target
parted -s "$disk" mklabel gpt mkpart rootfs ext4 1MiB 100% || fail "partitioning failed"
partprobe "$disk" || fail "partition rescan failed"
udevadm settle || fail "device discovery failed"
check_target
[ -b "$part" ] && [ "$(blockdev --getsz "$part")" -ge "$sectors" ] ||
  fail "missing or undersized root partition"
echo "Installing $image on $part..."
xz -dc "$image" | dd of="$part" bs=4M iflag=fullblock conv=fsync status=progress ||
  fail "decompression or write failed"
busybox umount /media/usb || fail "USB unmount failed"
e2fsck -fy "$part"
[ "$?" -le 1 ] || fail "filesystem check failed"
resize2fs "$part" || fail "cannot expand rootfs"

# This layout uses only /swapfile on the SSD. Ignore swap labels on other disks.
busybox mount -t ext4 "$part" /media/ssd || fail "cannot mount installed rootfs"
busybox sed -i '/^LABEL=swap /d' /media/ssd/etc/fstab || fail "cannot configure swap"
busybox touch /media/ssd/boot/tk1-usb-installed || fail "cannot record USB installation"
busybox umount /media/ssd || fail "SSD unmount failed"
sync
echo "Installed on $part. Remove the USB drive, leave the SD card inserted."
printf 'Press Enter to reboot: '
read -r answer || fail "console disconnected"
reboot -f
fail "reboot failed"

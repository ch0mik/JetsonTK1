#!/usr/bin/env bash
# Copy the running Live SD installation to the TK1's native SATA port.
set -Eeuo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077

stop() { echo "tk1-install-to-sata: $*" >&2; exit 1; }

case "$*" in
  -h|--help) echo "Usage: sudo tk1-install-to-sata [--check]"; exit 0 ;;
  ""|--check) ;;
  *) stop "Usage: sudo tk1-install-to-sata [--check]" ;;
esac
(( EUID == 0 )) || stop "run with sudo"
exec 9>/run/tk1-sync-boot.lock
flock -n 9 || stop "another installation or boot update is running"

card=/boot/uboot
menu=$card/boot/extlinux/extlinux.conf
alternate=$card/extlinux/extlinux.conf
live=$(cat /etc/tk1-live-uuid) || stop "requires Live SD"
root=$(findmnt -rn -M / -o SOURCE)
boot=${root%p2}p1
check_live() {
  [[ $root =~ ^/dev/(mmcblk[0-9]+)p2$ &&
     $(cat "/sys/block/${BASH_REMATCH[1]}/device/type") == SD &&
     $(blkid -p -s UUID -o value "$root") == "$live" &&
     $(findmnt -rn -M "$card" -o SOURCE) == "$boot" ]] ||
    stop "expected Live root and BOOT on the same SD card"
  cmp -s /boot/tk1-build-id "$card/boot/tk1-build-id" || stop "BOOT build mismatch"
  cmp -s "$menu" "$alternate" || stop "BOOT menus differ"
  grep -Eq '^DEFAULT (primary|live)$' "$menu" || stop "custom boot menu"
  findmnt -rn -M "$card" -O rw >/dev/null || stop "BOOT is read-only"
}

find_sata() {
  local node path
  for node in /sys/block/sd*; do
    path=$(readlink -f "$node/device") || continue
    case "$path" in
      */usb[0-9]*/*) continue ;;
      */ata[0-9]*/host[0-9]*/*) echo "/dev/${node##*/}" ;;
    esac
  done
}

check_target() {
  local mounts holder
  [[ $(find_sata) == "$disk" && -b $disk &&
     $(readlink -f "$sys/device") == "$identity" &&
     $(blockdev --getsize64 "$disk") == "$bytes" &&
     $(blockdev --getro "$disk") == 0 ]] || stop "SATA disk changed or read-only"
  mounts=$(lsblk -nr -o MOUNTPOINT "$disk") || stop "cannot inspect SATA mounts"
  [[ -z $mounts ]] || stop "disk has mounted partitions or active swap"
  for holder in "$sys"/holders/* "$sys"/sd*/holders/*; do
    [[ ! -e $holder ]] || stop "SATA disk is in use"
  done
}

# Keep the Live entry on its current kernel. On a repeat migration use that
# entry again, never the old SSD's kernel or its previous boot entries.
make_menu() {
  awk -v src="$source_label" -v live="$live" -v sata="$1" '
    /^LABEL / {active=($2==src)}
    active && $1=="LINUX" {linux=$2}
    active && $1=="INITRD" {initrd=$2}
    active && $1=="FDT" {dtb=$2}
    active && $1=="MENU" {version=$NF; gsub(/[()]/,"",version)}
    active && $1=="APPEND" {
      for (i=2;i<=NF;i++) {
        if ($i=="root=UUID=" live) roots++
        else if ($i=="tk1_live=1") flags++
        else if ($i ~ /^(root=|tk1_)/) exit 1
        else args=args " " $i
      }
      original=$0
    }
    END {
      if (roots!=1 || flags!=1 || !linux || !initrd || !dtb) exit 1
      print "DEFAULT primary\nTIMEOUT 100\nMENU TITLE Jetson TK1 - SATA / Live SD\n"
      files="  LINUX " linux "\n  INITRD " initrd "\n  FDT " dtb
      print "LABEL primary\n  MENU LABEL Debian 12 SATA (" version ")"
      print files
      print "  APPEND root=UUID=" sata " tk1_fallback=" live args
      print "\nLABEL live\n  MENU LABEL Debian 12 Live SD (" version ")"
      print files
      print original
      print "\nLABEL rescue\n  MENU LABEL Live SD - diagnostic shell before run-init"
      print files
      print original " break=bottom"
    }
  ' "$menu"
}

lsblk -e 1,7 -o NAME,SIZE,TYPE,TRAN,FSTYPE,LABEL,MOUNTPOINT,MODEL,SERIAL
check_live
for tool in rsync parted partprobe mkfs.ext4 e2fsck mkswap udevadm; do
  command -v "$tool" >/dev/null || stop "missing $tool"
done
source_label=primary
if grep -qx 'LABEL live' "$menu"; then source_label=live; fi
uuid=$(cat /proc/sys/kernel/random/uuid)
updated=$(make_menu "$uuid") || stop "invalid Live SD menu"
while read -r file; do
  [[ $file =~ ^/boot/(tk1-[abcde]/)?(zImage|initrd.img|tegra124-jetson-tk1.dtb)$ &&
     -s $card$file ]] || stop "missing or unexpected boot file $file"
done < <(awk '$1=="LINUX" || $1=="INITRD" || $1=="FDT" {print $2}' <<<"$updated")
disk=$(find_sata)
[[ $disk =~ ^/dev/sd[a-z]+$ && -b $disk ]] || stop "expected exactly one native SATA disk"
sys=/sys/block/${disk##*/}
identity=$(readlink -f "$sys/device")
bytes=$(blockdev --getsize64 "$disk")
part=${disk}1
check_target
used=$(df -B1 --output=used / | tail -n 1)
(( bytes > used + 1024*1024*1024 )) || stop "need space for Live data and at least 1 GiB spare"
echo "Target disk (all partitions will be erased)"
lsblk -d -o NAME,SIZE,MODEL,SERIAL "$disk"
echo "Live filesystem uses $used bytes. SATA capacity is $bytes bytes."
[[ ${1:-} != --check ]] || exit 0
echo "Stop databases, containers and other writers before copying. Back up the entire target."
echo "The SSD gets a new fstab for root, SD BOOT and optional swap. Other mounts are not copied."
printf 'Type ERASE-SATA %s to erase this disk: ' "$disk"
read -r answer && [[ $answer == "ERASE-SATA $disk" ]] || stop "cancelled"

work=$(mktemp -d /run/tk1-install.XXXXXXXX)
src=$work/source
dst=$work/target
mkdir "$src" "$dst"
cleanup() {
  if mountpoint -q "$dst"; then umount "$dst" || true; fi
  if mountpoint -q "$src"; then umount "$src" || true; fi
  rmdir "$dst" "$src" "$work" 2>/dev/null || true
}
trap cleanup EXIT
# A non-recursive bind omits BOOT, other mounts and the destination itself.
mount --bind / "$src"
check_live
check_target
parted -s "$disk" mklabel gpt mkpart rootfs ext4 1MiB 100%
partprobe "$disk"
udevadm settle
check_target
[[ -b $part && $(cat "$sys/${part##*/}/partition") == 1 &&
   $(blockdev --getsize64 "$part") -gt $((bytes - 4*1024*1024)) ]] ||
  stop "kernel did not load the new partition"
# Use features understood by both the NVIDIA 3.10 and mainline kernels.
mkfs.ext4 -F -m 0 -O ^64bit,^metadata_csum_seed,^metadata_csum,^orphan_file -L rootfs -U "$uuid" "$part"
mount -t ext4 "$part" "$dst"
[[ $(findmnt -rn -M "$dst" -o SOURCE) == "$part" ]] || stop "wrong destination mount"
echo "Copying Live SD to $part..."
copy_root() {
  rsync -aHAXx --numeric-ids --exclude=/swapfile --exclude='/tmp/*' \
    --exclude='/run/*' --exclude='/boot/uboot/*' "$@" "$src/" "$dst/"
}
copy_root --info=progress2 || [[ $? == 24 ]]
copy_root --delete
cmp /boot/tk1-build-id "$dst/boot/tk1-build-id"
test -x "$dst/usr/lib/systemd/systemd"
units=$dst/etc/systemd/system
rm -f "$dst/etc/tk1-live-uuid" "$dst/usr/local/sbin/tk1-install-to-sata" \
  "$units/swap.target" "$units/tk1-setup-swap.service" "$units/multi-user.target.wants/tk1-grow-rootfs.service" \
  "$units/tk1-grow-rootfs.service" "$dst/usr/local/sbin/tk1-grow-rootfs"
echo "$uuid" > "$dst/etc/tk1-sata-uuid"
boot_uuid=$(blkid -p -s UUID -o value "$boot")
cat > "$dst/etc/fstab" <<EOF
UUID=$uuid / ext4 defaults,noatime 0 1
UUID=$boot_uuid /boot/uboot ext2 defaults,noatime,nofail,x-systemd.device-timeout=5s 0 2
EOF
if [[ -r /proc/swaps ]] && (( $(df -k --output=avail "$dst" | tail -1) >= 6*1024*1024 )); then
  echo "Preparing a 4 GiB swapfile on SATA..."
  dd if=/dev/zero of="$dst/swapfile" bs=1M count=4096 conv=fsync status=none
  mkswap "$dst/swapfile"
  echo '/swapfile none swap sw,nofail 0 0' >> "$dst/etc/fstab"
  echo 'vm.swappiness=10' > "$dst/etc/sysctl.d/90-jetson-tk1-swap.conf"
else
  echo "Skipping swapfile (requires kernel swap support and 6 GiB free)"
fi
sync -f "$dst"
umount "$dst"
e2fsck -fn "$part"
check_live
check_target
[[ $(blkid -p -s UUID -o value "$part") == "$uuid" ]] || stop "SSD UUID mismatch"
[[ $(make_menu "$uuid") == "$updated" ]] || stop "boot menu changed"
for path in "$menu" "$alternate"; do
  tmp=$(mktemp "$path.XXXXXX")
  printf '%s\n' "$updated" > "$tmp"
  chmod 0644 "$tmp"
  sync -f "$card"
  mv -fT "$tmp" "$path"
  sync -f "$card"
done
echo "Installed on $part. Leave SD inserted. SATA boots by default, with Live SD fallback if the SSD is missing."

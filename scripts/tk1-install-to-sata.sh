#!/usr/bin/env bash
# Shared by the Live SD SATA and eMMC launchers.
set -Eeuo pipefail
export LC_ALL=C PATH=/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
umask 077

name=${0##*/}
stop() { echo "$name: $*" >&2; exit 1; }
case "$name" in
  tk1-install-to-sata|tk1-install-to-sata.sh) target=SATA ;;
  tk1-install-to-emmc) target=eMMC ;;
  *) stop "unknown installer" ;;
esac

case "$*" in
  -h|--help) echo "Usage: sudo $name [--check]"; exit 0 ;;
  ""|--check) ;;
  *) stop "Usage: sudo $name [--check]" ;;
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

check_sata() {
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

find_app() {
  local node
  for node in /sys/block/mmcblk[0-9]*; do
    [[ ${node##*/} =~ ^mmcblk[0-9]+$ && -r $node/device/type ]] || continue
    [[ $(cat "$node/device/type") == MMC && -d ${node}boot0 ]] || continue
    [[ -b /dev/${node##*/}p1 ]] || continue
    echo "/dev/${node##*/}p1"
  done
}

check_emmc() {
  [[ $(find_app) == "$part" && $(blockdev --getro "$part") == 0 &&
     $(blkid -p -s PART_ENTRY_SCHEME -o value "$part") == gpt &&
     $(blkid -p -s PART_ENTRY_NAME -o value "$part") == APP &&
     $(blkid -p -s TYPE -o value "$part") == ext4 &&
     $(blkid -p -s UUID -o value "$part") == "$uuid" &&
     $(blkid -c /dev/null -t UUID="$uuid" -o device) == "$part" ]] ||
    stop "expected a unique, writable GPT APP ext4 partition on internal eMMC"
  local mounts holder
  mounts=$(lsblk -nr -o MOUNTPOINT "$part") || stop "cannot inspect APP"
  [[ -z $mounts ]] || stop "unmount APP before installation"
  for holder in /sys/class/block/"${part##*/}"/holders/*; do
    [[ ! -e $holder ]] || stop "APP in use"
  done
}

# Keep the Live entry on its current kernel. On a repeat migration use that
# entry again, never the old SSD's kernel or its previous boot entries.
make_menu() {
  awk -v src="$source_label" -v live="$live" -v dest="$1" -v target="$target" '
    /^LABEL / {active=($2==src)}
    /^LABEL / {stock=($2=="stock")}
    stock {recovery=recovery $0 "\n"}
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
      print "DEFAULT primary\nTIMEOUT 100\nMENU TITLE Jetson TK1 - " target " / Live SD\n"
      files="  LINUX " linux "\n  INITRD " initrd "\n  FDT " dtb
      print "LABEL primary\n  MENU LABEL Debian 12 " target " (" version ")"
      print files
      print "  APPEND root=UUID=" dest " tk1_fallback=" live (target=="eMMC" ? " tk1_emmc=1" : "") args
      print "\nLABEL live\n  MENU LABEL Debian 12 Live SD (" version ")"
      print files
      print original
      print "\nLABEL rescue\n  MENU LABEL Live SD - diagnostic shell before run-init"
      print files
      print original " break=bottom"
      if (recovery) printf "\n%s", recovery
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
if [[ $target == eMMC ]]; then
  part=$(find_app)
  [[ $part =~ ^/dev/mmcblk[0-9]+p1$ ]] || stop "expected one internal eMMC with partition 1"
  uuid=$(blkid -p -s UUID -o value "$part")
  [[ $uuid =~ ^[0-9a-f-]{36}$ && $uuid != "$live" ]] || stop "invalid APP UUID"
  check_emmc
else
  uuid=$(cat /proc/sys/kernel/random/uuid)
fi
updated=$(make_menu "$uuid") || stop "invalid Live SD menu"
while read -r file; do
  [[ $file =~ ^/boot/(stock/|tk1-[abcde]/)?(zImage|initrd.img|tegra124-jetson-tk1.dtb)$ &&
     -s $card$file ]] || stop "missing or unexpected boot file $file"
done < <(awk '$1=="LINUX" || $1=="INITRD" || $1=="FDT" {print $2}' <<<"$updated")
used=$(df -B1 --output=used / | tail -n 1)
if [[ $target == SATA ]]; then
  disk=$(find_sata)
  [[ $disk =~ ^/dev/sd[a-z]+$ && -b $disk ]] || stop "expected exactly one native SATA disk"
  sys=/sys/block/${disk##*/}
  identity=$(readlink -f "$sys/device")
  bytes=$(blockdev --getsize64 "$disk")
  part=${disk}1
  check_sata
  (( bytes > used + 1024*1024*1024 )) || stop "need space for Live data and at least 1 GiB spare"
  echo "Target disk (all partitions will be erased)"
  lsblk -d -o NAME,SIZE,MODEL,SERIAL "$disk"
  echo "Live filesystem uses $used bytes. SATA capacity is $bytes bytes."
  [[ ${1:-} != --check ]] || exit 0
  echo "Stop databases, containers and other writers before copying. Back up the entire target."
  echo "The SSD gets a new fstab for root, SD BOOT and optional swap. Other mounts are not copied."
  printf 'Type ERASE-SATA %s to erase this disk: ' "$disk"
  read -r answer && [[ $answer == "ERASE-SATA $disk" ]] || stop "cancelled"
fi

work=$(mktemp -d /run/tk1-install.XXXXXXXX)
src=$work/source
volume=$work/target
dst=$volume
mkdir "$src" "$volume"
cleanup() {
  if mountpoint -q "$volume"; then umount "$volume" || true; fi
  if mountpoint -q "$src"; then umount "$src" || true; fi
  rmdir "$volume" "$src" "$work" 2>/dev/null || true
}
trap cleanup EXIT
# A non-recursive bind omits BOOT, other mounts and the destination itself.
mount --bind / "$src"
check_live
if [[ $target == SATA ]]; then
  check_sata
  parted -s "$disk" mklabel gpt mkpart rootfs ext4 1MiB 100%
  partprobe "$disk"
  udevadm settle
  check_sata
  [[ -b $part && $(cat "$sys/${part##*/}/partition") == 1 &&
     $(blockdev --getsize64 "$part") -gt $((bytes - 4*1024*1024)) ]] ||
    stop "kernel did not load the new partition"
  # Use features understood by both the NVIDIA 3.10 and mainline kernels.
  mkfs.ext4 -F -m 0 -O ^64bit,^metadata_csum_seed,^metadata_csum,^orphan_file -L rootfs -U "$uuid" "$part"
  mount -t ext4 "$part" "$dst"
  [[ $(findmnt -rn -M "$dst" -o SOURCE) == "$part" ]] || stop "wrong destination mount"
else
  check_emmc
  e2fsck -fn "$part"
  mount -t ext4 -o ro,noload,nosuid,nodev,noexec "$part" "$volume"
  [[ ! -e $volume/tk1-debian && ! -L $volume/tk1-debian ]] || stop "/tk1-debian already exists on APP"
  # Bookworm reads /usr from the outer fstab before local-bottom runs.
  if [[ -f $volume/etc/fstab ]] && grep -Eq '^[[:space:]]*[^#[:space:]]+[[:space:]]+/usr[[:space:]]' "$volume/etc/fstab"; then
    stop "APP has a separate /usr mount"
  fi
  (( $(df -B1 --output=avail "$volume" | tail -1) > used + 1024*1024*1024 )) ||
    stop "need space for Live data and at least 1 GiB spare on APP"
  umount "$volume"
  echo "Target: $part (APP), new directory /tk1-debian. No formatting or swap. Keep SD for boot."
  [[ ${1:-} != --check ]] || exit 0
  echo "Back up APP and stop other writers. The SD menu will default to eMMC."
  printf 'Type INSTALL-EMMC %s to continue: ' "$part"
  read -r answer && [[ $answer == "INSTALL-EMMC $part" ]] || stop "cancelled"
  check_live
  check_emmc
  mount -t ext4 -o nosuid,nodev,noexec "$part" "$volume"
  [[ $(findmnt -rn -M "$volume" -o SOURCE) == "$part" ]] || stop "wrong APP mount"
  dst=$(mktemp -d "$volume/.tk1-install.XXXXXXXX")
fi
echo "Copying Live SD to $part..."
copy_root() {
  rsync -aHAXx --numeric-ids --exclude=/swapfile --exclude='/tmp/*' \
    --exclude='/run/*' --exclude='/boot/uboot/*' "$@" "$src/" "$dst/"
}
copy_root --info=progress2 || [[ $? == 24 ]]
copy_root --delete
cmp /boot/tk1-build-id "$dst/boot/tk1-build-id"
test -s "$dst/usr/lib/systemd/systemd"
units=$dst/etc/systemd/system
rm -f "$dst/etc/tk1-live-uuid" "$dst/usr/local/sbin/tk1-install-to-sata" \
  "$dst/usr/local/sbin/tk1-install-to-emmc" "$dst/usr/local/bin/tk1-install" \
  "$dst/home/debian/Desktop/tk1-install.desktop" "$units/multi-user.target.wants/tk1-grow-rootfs.service" \
  "$units/tk1-grow-rootfs.service" "$dst/usr/local/sbin/tk1-grow-rootfs"
echo "$uuid" > "$dst/etc/tk1-${target,,}-uuid"
boot_uuid=$(blkid -p -s UUID -o value "$boot")
cat > "$dst/etc/fstab" <<EOF
UUID=$uuid / ext4 defaults,noatime 0 1
UUID=$boot_uuid /boot/uboot ext2 defaults,noatime,nofail,x-systemd.device-timeout=5s 0 2
EOF
if [[ $target == eMMC ]]; then
  mv -nT "$dst" "$volume/tk1-debian"
  [[ ! -e $dst ]] || stop "APP destination already exists"
else
  rm -f "$units/swap.target" "$units/tk1-setup-swap.service"
  if [[ -r /proc/swaps ]] && (( $(df -k --output=avail "$dst" | tail -1) >= 6*1024*1024 )); then
    echo "Preparing a 4 GiB swapfile on SATA..."
    dd if=/dev/zero of="$dst/swapfile" bs=1M count=4096 conv=fsync status=none
    mkswap "$dst/swapfile"
    echo '/swapfile none swap sw,nofail 0 0' >> "$dst/etc/fstab"
    echo 'vm.swappiness=10' > "$dst/etc/sysctl.d/90-jetson-tk1-swap.conf"
  else
    echo "Skipping swapfile (requires kernel swap support and 6 GiB free)"
  fi
fi
sync -f "$volume"
umount "$volume"
e2fsck -fn "$part"
check_live
if [[ $target == eMMC ]]; then check_emmc; else check_sata; fi
[[ $(blkid -p -s UUID -o value "$part") == "$uuid" ]] || stop "target UUID mismatch"
[[ $(make_menu "$uuid") == "$updated" ]] || stop "boot menu changed"
for path in "$menu" "$alternate"; do
  tmp=$(mktemp "$path.XXXXXX")
  printf '%s\n' "$updated" > "$tmp"
  chmod 0644 "$tmp"
  sync -f "$card"
  mv -fT "$tmp" "$path"
  sync -f "$card"
done
echo "Installed on $part. Leave SD inserted. $target boots by default, with Live SD fallback."

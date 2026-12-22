#!/usr/bin/env bash
set -Eeuo pipefail

if (( EUID != 0 )); then
  echo "build-image.sh must run as root" >&2
  exit 1
fi

rootfs=$(readlink -f "${1:?usage: build-image.sh ROOTFS VARIANT ZIMAGE DTB KERNEL_VERSION OUTPUT}")
variant=${2:?}
zimage=$(readlink -f "${3:?}")
dtb=$(readlink -f "${4:?}")
kernel_version=${5:?}
output=$(readlink -m "${6:?}")
rootfs_size_mib=${ROOTFS_SIZE_MIB:-14336}
boot_size_mib=${BOOT_SIZE_MIB:-512}
[[ "$rootfs_size_mib" =~ ^[0-9]+$ ]] || { echo "ROOTFS_SIZE_MIB must be numeric" >&2; exit 1; }
[[ "$boot_size_mib" =~ ^[0-9]+$ ]] || { echo "BOOT_SIZE_MIB must be numeric" >&2; exit 1; }
(( rootfs_size_mib >= 14336 )) || { echo "ROOTFS_SIZE_MIB must be at least 14336" >&2; exit 1; }
(( boot_size_mib >= 64 )) || { echo "BOOT_SIZE_MIB must be at least 64" >&2; exit 1; }
base="jetson-tk1-${variant}-debian12"
pxe_local_rootfs_url='http://${serverip}:8080/'"$base-rootfs.ext4.xz"
pxe_github_rootfs_url=${PXE_GITHUB_ROOTFS_URL:-}
if [[ -n "$pxe_github_rootfs_url" ]] &&
   [[ ! "$pxe_github_rootfs_url" =~ ^https://github\.com/[^[:space:]]+$ ]]; then
  echo "PXE_GITHUB_ROOTFS_URL must be an HTTPS github.com URL without spaces" >&2
  exit 1
fi
work=$(mktemp -d)
boot_mount="$work/boot-mount"
root_mount="$work/root-mount"
pxe_root="$work/pxe"
pxe_payload="$pxe_root/$base"

cleanup() {
  mountpoint -q "$boot_mount" && umount "$boot_mount" || true
  mountpoint -q "$root_mount" && umount "$root_mount" || true
  rm -rf "$work"
}
trap cleanup EXIT

mkdir -p "$output" "$boot_mount" "$root_mount" \
  "$work/boot/boot/extlinux" "$work/boot/extlinux" \
  "$pxe_root/pxelinux.cfg" "$pxe_payload"
required_mib=$(du -sm "$rootfs" | awk '{print $1}')
if (( required_mib + 256 > rootfs_size_mib )); then
  echo "rootfs needs ${required_mib} MiB; ROOTFS_SIZE_MIB=${rootfs_size_mib} is too small" >&2
  exit 1
fi

install -m 0644 "$zimage" "$work/boot/boot/zImage"
install -m 0644 "$dtb" "$work/boot/boot/tegra124-jetson-tk1.dtb"
install -m 0644 "$rootfs/boot/initrd.img-$kernel_version" "$work/boot/boot/initrd.img"
# Pair the SD card with this rootfs. Keep versioned sources on the SSD so an
# initramfs rebuild can publish a complete kernel, initrd and DTB together.
cat /proc/sys/kernel/random/uuid > "$work/boot/boot/tk1-build-id"
install -m 0644 "$work/boot/boot/tk1-build-id" "$rootfs/boot/tk1-build-id"
cat /proc/sys/kernel/random/uuid > "$rootfs/boot/tk1-data-uuid"
install -m 0644 "$zimage" "$rootfs/boot/vmlinuz-$kernel_version"
install -Dm0644 "$dtb" "$rootfs/boot/dtbs/$kernel_version/tegra124-jetson-tk1.dtb"
install -Dm0755 "$(dirname "$0")/tk1-sync-boot.sh" "$rootfs/usr/local/sbin/tk1-sync-boot"
install -d "$rootfs/etc/initramfs/post-update.d"
ln -sfn /usr/local/sbin/tk1-sync-boot "$rootfs/etc/initramfs/post-update.d/tk1-sync-boot"

if [[ "$variant" == nvidia ]]; then
  kernel_args='console=ttyS0,115200n8 console=tty1 no_console_suspend=1 lp0_vec=2064@0xf46ff000 mem=2015M@2048M memtype=255 ddr_die=2048M@2048M section=256M pmuboard=0x0177:0x0000:0x02:0x43:0x00 tsec=32M@3913M otf_key=c75e5bb91eb3bd947560357b64422f85 usbcore.old_scheme_first=1 core_edp_mv=1150 core_edp_ma=4000 tegraid=40.1.1.0.0 debug_uartport=lsport,3 power_supply=Adapter audio_codec=rt5640 modem_id=0 android.kerneltype=normal fbcon=map:1 commchip_id=0 usb_port_owner_info=0 lane_owner_info=6 emc_max_dvfs=0 touch_id=0@0 board_info=0x0177:0x0000:0x02:0x43:0x00 net.ifnames=0 root=/dev/sda1 rootwait rw'
else
  kernel_args='console=ttyS0,115200n8 console=tty0 root=/dev/sda1 rootwait rw'
fi

append_stock_entry() {
  [[ $variant == nvidia ]] || return 0
  cat >> "$1" <<EOF

LABEL stock
  MENU LABEL NVIDIA stock L4T - recovery
  LINUX /boot/stock/zImage
  INITRD /boot/stock/initrd.img
  FDT /boot/stock/tegra124-jetson-tk1.dtb
  APPEND $2
EOF
}
if [[ $variant == nvidia ]]; then
  stock=$(cat "$rootfs/boot/tk1-stock-release")
  test -d "$rootfs/lib/modules/$stock"
  install -Dm0644 "$rootfs/boot/zImage-stock" "$work/boot/boot/stock/zImage"
  install -m0644 "$rootfs/boot/initrd.img-$stock" "$work/boot/boot/stock/initrd.img"
  install -m0644 "$dtb" "$work/boot/boot/stock/tegra124-jetson-tk1.dtb"
fi
cat > "$work/boot/boot/extlinux/extlinux.conf" <<EOF
DEFAULT primary
TIMEOUT 30
MENU TITLE Jetson TK1 ${variant}

LABEL primary
  MENU LABEL Debian 12 (${variant}, ${kernel_version})
  LINUX /boot/zImage
  INITRD /boot/initrd.img
  FDT /boot/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args}
EOF
append_stock_entry "$work/boot/boot/extlinux/extlinux.conf" "$kernel_args"
cp "$work/boot/boot/extlinux/extlinux.conf" "$work/boot/extlinux/extlinux.conf"

install -m 0644 "$zimage" "$pxe_payload/zImage"
install -m 0644 "$dtb" "$pxe_payload/tegra124-jetson-tk1.dtb"
install -m 0644 "$rootfs/boot/initrd.img-$kernel_version" "$pxe_payload/initrd.img"
cat > "$pxe_root/pxe" <<'EOF'
U-Boot PXE bootstrap placeholder
EOF

boot_image="$work/boot.ext2"
root_image="$work/rootfs.ext4"
truncate -s "${boot_size_mib}M" "$boot_image"
mkfs.ext2 -F -L BOOT -m 0 "$boot_image"
mount -o loop "$boot_image" "$boot_mount"
cp -a "$work/boot/." "$boot_mount/"
sync
umount "$boot_mount"

truncate -s "${rootfs_size_mib}M" "$root_image"
root_features=()
if [[ $variant == nvidia ]]; then
  # The L4T 3.10 kernel predates these ext4 features.
  root_features=(-O ^64bit,^metadata_csum_seed,^metadata_csum,^orphan_file)
fi
mkfs.ext4 -F "${root_features[@]}" -L rootfs -m 0 "$root_image"
mount -o loop "$root_image" "$root_mount"
rsync -aHAX --numeric-ids "$rootfs/" "$root_mount/"
sync
umount "$root_mount"
e2fsck -fn "$boot_image"
e2fsck -fn "$root_image"

boot_disk_size_mib=$((1 + boot_size_mib + 1))
boot_disk_image="$work/$base-boot-sd.img"
truncate -s "${boot_disk_size_mib}M" "$boot_disk_image"
parted -s "$boot_disk_image" mklabel msdos
parted -s "$boot_disk_image" mkpart primary ext2 1MiB "$((1 + boot_size_mib))MiB"
parted -s "$boot_disk_image" set 1 boot on
dd if="$boot_image" of="$boot_disk_image" bs=1M seek=1 conv=notrunc status=none
parted -s "$boot_disk_image" unit MiB print

manifest="$work/manifest.txt"
cat > "$manifest" <<EOF
board=tegra124-jetson-tk1
variant=$variant
debian=12-bookworm-armhf
kernel=$kernel_version
rootfs_size_mib=$rootfs_size_mib
boot_size_mib=$boot_size_mib
root_device=/dev/sda1
live_sd_size_mib=$((1 + boot_size_mib + rootfs_size_mib))
live_sd_root_label=TK1LIVE
live_sd_swap=disabled
source_revision=${GITHUB_SHA:-local}
build_run=${GITHUB_RUN_ID:-local}
EOF

cp "$manifest" "$work/boot/manifest.txt"
cp "$manifest" "$pxe_payload/manifest.txt"
xz -T0 -3 -c "$root_image" > "$output/$base-rootfs.ext4.xz"
rootfs_sha256=$(sha256sum "$output/$base-rootfs.ext4.xz" | awk '{print $1}')
rootfs_min_sectors=$((rootfs_size_mib * 2048))
# Only the installer card gets a USB menu entry. Keep both U-Boot lookup paths
# identical and bind installation to this build's compressed rootfs.
installer_image="$work/installer.ext2"
cp "$boot_image" "$installer_image"
mount -o loop "$installer_image" "$boot_mount"
menu="$boot_mount/boot/extlinux/extlinux.conf"
sed -i -e 's/^TIMEOUT .*/TIMEOUT 100/' -e 's/^MENU TITLE .*/& - USB installer/' "$menu"
# Keep installer and diagnostic choices in their usual positions.
sed -i '/^LABEL stock$/,$d' "$menu"
cat >> "$menu" <<EOF

LABEL install-usb
  MENU LABEL INSTALL from USB - ERASE SATA SSD
  LINUX /boot/zImage
  INITRD /boot/initrd.img
  FDT /boot/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args} tk1_usb=$variant tk1_sha=$rootfs_sha256 tk1_sectors=$rootfs_min_sectors

LABEL rescue
  MENU LABEL Rescue shell
  LINUX /boot/zImage
  INITRD /boot/initrd.img
  FDT /boot/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args} break=premount
EOF
append_stock_entry "$menu" "$kernel_args"
cp "$menu" "$boot_mount/extlinux/extlinux.conf"
umount "$boot_mount"
e2fsck -fn "$installer_image"
for path in /boot/extlinux/extlinux.conf /extlinux/extlinux.conf; do
  normal=$(debugfs -R "cat $path" "$boot_image")
  installer=$(debugfs -R "cat $path" "$installer_image")
  grep -Fx 'DEFAULT primary' <<<"$normal" >/dev/null
  grep -Fx 'DEFAULT primary' <<<"$installer" >/dev/null
  [[ "$normal" != *tk1_usb=* ]]
  grep -F "tk1_usb=$variant tk1_sha=$rootfs_sha256 tk1_sectors=$rootfs_min_sectors" \
    <<<"$installer" >/dev/null
done
installer_disk="$work/$base-installer-sd.img"
cp "$boot_disk_image" "$installer_disk"
dd if="$installer_image" of="$installer_disk" bs=1M seek=1 conv=notrunc status=none
xz -T0 -3 -c "$installer_disk" > "$output/$base-installer-sd.img.xz"

# Reuse the installer partition only after packaging the USB-only image.
# Keep the original kernel and initrd available for both recovery entries.
mount -o loop "$installer_image" "$boot_mount"
sed -i 's/ - USB installer$/ - SD recovery/' "$menu"
cat > "$work/sd-entry" <<EOF
LABEL install-sd
  MENU LABEL INSTALL from SD - ERASE SATA SSD
  LINUX /boot/zImage
  INITRD /boot/initrd.img
  FDT /boot/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args} tk1_sd=$variant tk1_sha=$rootfs_sha256 tk1_sectors=$rootfs_min_sectors

EOF
awk -v file="$work/sd-entry" '/^LABEL install-usb/ {while ((getline line < file) > 0) print line} {print}' \
  "$menu" > "$work/full-menu"
cp "$work/full-menu" "$menu"
cp "$menu" "$boot_mount/extlinux/extlinux.conf"
umount "$boot_mount"
e2fsck -fn "$installer_image"
for path in /boot/extlinux/extlinux.conf /extlinux/extlinux.conf; do
  full_menu=$(debugfs -R "cat $path" "$installer_image")
  grep -Fx 'DEFAULT primary' <<<"$full_menu" >/dev/null
  grep -Fx 'LABEL install-usb' <<<"$full_menu" >/dev/null
  grep -F "tk1_sd=$variant tk1_sha=$rootfs_sha256 tk1_sectors=$rootfs_min_sectors" \
    <<<"$full_menu" >/dev/null
done

payload="$work/recovery"
mkdir "$payload"
cp "$manifest" "$payload/manifest.txt"
cp "$output/$base-rootfs.ext4.xz" "$payload/rootfs.ext4.xz"
printf '%s  rootfs.ext4.xz\n' "$rootfs_sha256" > "$payload/SHA256SUMS"
payload_mib=$(du -sm --apparent-size "$payload" | cut -f1)
recovery_mib=$((payload_mib + payload_mib / 20 + 64))
recovery="$work/recovery.ext4"
truncate -s "${recovery_mib}M" "$recovery"
# L4T 3.10 cannot read several newer ext4 features.
mkfs.ext4 -q -O ^64bit,^metadata_csum_seed,^metadata_csum,^orphan_file -T largefile -m 0 \
  -L TK1RECOVERY -U "$(cat "$rootfs/boot/tk1-build-id")" -d "$payload" "$recovery"
e2fsck -fn "$recovery"
mount -o loop,ro,noload "$recovery" "$root_mount"
(cd "$root_mount" && sha256sum -c SHA256SUMS)
umount "$root_mount"

full_disk="$work/$base-installer-full-sd.img"
start_mib=$((1 + boot_size_mib))
cp "$boot_disk_image" "$full_disk"
truncate -s "$((start_mib + recovery_mib))M" "$full_disk"
parted -s "$full_disk" mkpart primary ext4 "${start_mib}MiB" 100%
dd if="$installer_image" of="$full_disk" bs=1M seek=1 conv=notrunc status=none
dd if="$recovery" of="$full_disk" bs=1M seek="$start_mib" conv=notrunc status=none
parted -ms "$full_disk" unit s print | grep -F "2:$((start_mib * 2048))s:" >/dev/null
xz -T0 -1 -c "$full_disk" > "$output/$base-installer-full-sd.img.xz"

printf '%s  %s\n' "$rootfs_sha256" "$base-rootfs.ext4.xz" > \
  "$pxe_payload/rootfs.sha256"

cat > "$pxe_root/pxelinux.cfg/default" <<EOF
DEFAULT jetson-tk1
PROMPT 1
TIMEOUT 100
MENU TITLE Jetson TK1 ${variant} PXE

LABEL jetson-tk1
  MENU LABEL Boot Debian 12 from existing SATA /dev/sda1
  KERNEL ${base}/zImage
  INITRD ${base}/initrd.img
  FDT ${base}/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args}

EOF

if [[ -n "$pxe_github_rootfs_url" ]]; then
  cat >> "$pxe_root/pxelinux.cfg/default" <<EOF
LABEL install-rootfs-github
  MENU LABEL INSTALL rootfs from GitHub HTTPS (DESTRUCTIVE)
  KERNEL ${base}/zImage
  INITRD ${base}/initrd.img
  FDT ${base}/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args} tk1_installer=1 tk1_installer_url=${pxe_github_rootfs_url} tk1_installer_sha256=${rootfs_sha256} tk1_installer_min_sectors=${rootfs_min_sectors}

EOF
fi

cat >> "$pxe_root/pxelinux.cfg/default" <<EOF
LABEL install-rootfs-local
  MENU LABEL INSTALL rootfs from local HTTP (DESTRUCTIVE)
  KERNEL ${base}/zImage
  INITRD ${base}/initrd.img
  FDT ${base}/tegra124-jetson-tk1.dtb
  APPEND ${kernel_args} tk1_installer=1 tk1_installer_url=${pxe_local_rootfs_url} tk1_installer_sha256=${rootfs_sha256} tk1_installer_min_sectors=${rootfs_min_sectors}
EOF

cat > "$pxe_root/README-PXE.txt" <<EOF
Extract this archive directly into the TFTP root.
Configure DHCP to advertise this server for TFTP and pxe as the boot file.
U-Boot pxe get will then load pxelinux.cfg/default.
Local installer URL: ${pxe_local_rootfs_url}
GitHub installer URL: ${pxe_github_rootfs_url:-not included in this build}
For local HTTP, copy ${base}-rootfs.ext4.xz into this directory and expose it
on TCP port 8080. GitHub HTTPS needs a public Release plus Internet and DNS.
Each included installer entry verifies SHA256 and interactively writes
/dev/sda1. The
default entry only boots an existing rootfs.
EOF
tar -C "$work/boot" -cJf "$output/$base-boot-files.tar.xz" .
tar -C "$pxe_root" -cJf "$output/$base-pxe.tar.xz" .
xz -T0 -3 -c "$boot_disk_image" > "$output/$base-boot-sd.img.xz"
xz -T0 -3 -c "$boot_image" > "$output/$base-boot.ext2.xz"
# All SATA artifacts are sealed. Reuse the temporary ext4 image for Live.
source "$(dirname "$0")/build-live-sd.sh"
build_live_sd
cp "$manifest" "$output/$base-manifest.txt"
(cd "$output" && sha256sum \
  "$base-boot-files.tar.xz" \
  "$base-pxe.tar.xz" \
  "$base-boot-sd.img.xz" \
  "$base-live-sd.img.xz" \
  "$base-installer-sd.img.xz" \
  "$base-installer-full-sd.img.xz" \
  "$base-boot.ext2.xz" \
  "$base-rootfs.ext4.xz" \
  "$base-manifest.txt" > SHA256SUMS)

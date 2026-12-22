#!/usr/bin/env bash
set -Eeuo pipefail

if (( EUID != 0 )); then
  echo "finalize-rootfs.sh must run as root" >&2
  exit 1
fi

rootfs=$(readlink -f "${1:?usage: finalize-rootfs.sh ROOTFS KERNEL_VERSION}")
kernel_version=${2:?usage: finalize-rootfs.sh ROOTFS KERNEL_VERSION}
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

test -d "$rootfs/lib/modules/$kernel_version"
# Resolve absolute symlinks inside the image (especially L4T's /lib).
chroot "$rootfs" /bin/bash -ec '
  test -x /sbin/init
  test -x /home/debian/.xinitrc
  /bin/sh -n /home/debian/.xinitrc
  id -nG debian | grep -qw video
  for tool in startx startxfce4 ssh-keygen lsusb lspci smartctl hdparm fdisk lsscsi; do
    command -v "$tool" >/dev/null
  done
'
kernel_config="$rootfs/boot/config-$kernel_version"
if [[ ! -s "$kernel_config" ]]; then
  echo "missing kernel configuration required by initramfs-tools: $kernel_config" >&2
  exit 1
fi
grep -qx 'CONFIG_BLK_DEV_INITRD=y' "$kernel_config" || {
  echo "$kernel_config does not enable CONFIG_BLK_DEV_INITRD" >&2
  exit 1
}
# Bookworm's udev initramfs hook searches this directory unconditionally, but
# a minimal rootfs without systemd-networkd does not create it.
bash "$script_dir/run-in-rootfs.sh" "$rootfs" \
  install -d -m 0755 /lib/systemd/network
if ! bash "$script_dir/run-in-rootfs.sh" "$rootfs" \
  update-initramfs -v -c -k "$kernel_version"; then
  echo "update-initramfs failed; udev path diagnostics:" >&2
  bash "$script_dir/run-in-rootfs.sh" "$rootfs" /bin/bash -c '
    for path in \
      /bin /lib /bin/udevadm /usr/bin/udevadm \
      /lib/systemd/systemd-udevd /etc/udev/udev.conf \
      /lib/udev/ata_id /lib/udev/scsi_id /sbin/blkid \
      /lib/udev/rules.d/55-dm.rules \
      /lib/udev/rules.d/60-persistent-storage-dm.rules \
      /lib/udev/rules.d/95-dm-notify.rules; do
      ls -ld "$path" 2>&1 || true
      if [ -L "$path" ]; then
        readlink "$path" 2>&1 || true
      fi
    done
    ls -ld /lib/klibc-*.so 2>&1 || true
    /bin/udevadm --version 2>&1 || true
    ldd /bin/udevadm 2>&1 || true
  ' >&2 || true
  exit 1
fi
bash "$script_dir/run-in-rootfs.sh" "$rootfs" /bin/bash -c \
  'entries=$(lsinitramfs "$1") || exit 1
   for tool in tk1-disks fdisk; do
     grep -Eq "(^|/)s?bin/$tool$" <<<"$entries" || exit 1
   done
   grep -Fxq "scripts/panic/tk1-storage" <<<"$entries" || exit 1
   grep -Fxq "scripts/local-bottom/tk1-emmc-root" <<<"$entries" || exit 1
   for installer in tk1-network-installer tk1-usb-installer; do
     grep -Fx "scripts/init-premount/$installer" <<<"$entries" >/dev/null || exit 1
   done' \
  _ "/boot/initrd.img-$kernel_version"

rm -f "$rootfs/usr/bin/qemu-arm-static"
rm -f "$rootfs/etc/ssh/ssh_host_"*
rm -f "$rootfs/etc/resolv.conf"
ln -s ../run/systemd/resolve/stub-resolv.conf "$rootfs/etc/resolv.conf"
: > "$rootfs/etc/machine-id"
rm -f "$rootfs/var/lib/dbus/machine-id"
rm -rf "$rootfs/var/lib/apt/lists/"* "$rootfs/var/cache/apt/archives/"*.deb

test -s "$rootfs/boot/initrd.img-$kernel_version"
test -x "$rootfs/usr/bin/docker"

#!/usr/bin/env bash
# Sourced by build-image.sh after packaging the SATA images.
build_live_sd() {
  local root_uuid boot_uuid live_args live_boot header menu start size path
  root_uuid=$(cat /proc/sys/kernel/random/uuid)
  boot_uuid=$(cat /proc/sys/kernel/random/uuid)
  start=$((1 + boot_size_mib))
  size=$((start + rootfs_size_mib))

  # A SATA image from this build can be connected at the same time.
  e2fsck -fp "$root_image" || [[ $? == 1 ]]
  tune2fs -U "$root_uuid" -L TK1LIVE "$root_image"
  mount -o loop "$root_image" "$root_mount"
  # Avoid the forced-password-change PAM path on the Live SD first login.
  # The user can set a new password from the shell with `passwd`.
  chroot "$root_mount" chage -d 1 debian
  [[ $(awk -F: '$1 == "debian" { print $3 }' "$root_mount/etc/shadow") == 1 ]]
  printf '%s\n' "$root_uuid" > "$root_mount/etc/tk1-live-uuid"
  cat > "$root_mount/etc/fstab" <<EOF
UUID=$root_uuid / ext4 defaults,noatime 0 1
UUID=$boot_uuid /boot/uboot ext2 defaults,noatime,nofail,x-systemd.device-timeout=5s 0 2
EOF
  local units="$root_mount/etc/systemd/system"
  # No password expiry on Live. Require local opt-in for remote access.
  systemctl --root="$root_mount" disable ssh.service ssh.socket
  # Live boots offline. Keep DHCP active when a cable is connected later.
  systemctl --root="$root_mount" disable systemd-networkd-wait-online.service
  rm -f "$units/multi-user.target.wants/tk1-setup-swap.service" \
    "$units/multi-user.target.wants/tk1-boot-menu.service" \
    "$units/timers.target.wants/tk1-finalize-sd.timer" \
    "$root_mount/usr/local/sbin/tk1-setup-swap" \
    "$root_mount/etc/sysctl.d/90-jetson-tk1-swap.conf"
  ln -sfn /dev/null "$units/tk1-setup-swap.service"
  ln -sfn /dev/null "$units/swap.target"
  install -m 0755 "$(dirname "$0")/tk1-grow-live.sh" "$root_mount/usr/local/sbin/tk1-grow-rootfs"
  install -m 0755 "$(dirname "$0")/tk1-install-to-sata.sh" "$root_mount/usr/local/sbin/tk1-install-to-sata"
  install -m 0755 "$(dirname "$0")/tk1-install-to-sata.sh" "$root_mount/usr/local/sbin/tk1-install-to-emmc"
  install -Dm0755 "$(dirname "$0")/tk1-install.sh" "$root_mount/usr/local/bin/tk1-install"
  local home="$root_mount/home/debian"
  install -d "$home/Desktop" "$home/.config"
  echo 'XDG_DESKTOP_DIR="$HOME/Desktop"' > "$home/.config/user-dirs.dirs"
  cat > "$home/Desktop/tk1-install.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Install to SATA or eMMC
Name[pl]=Instalacja na SATA lub eMMC
Icon=drive-harddisk
Exec=xfce4-terminal --hold --execute /usr/local/bin/tk1-install
Terminal=false
DESKTOP
  chmod 0755 "$home/Desktop/tk1-install.desktop"
  chown --reference="$home" "$home/Desktop" "$home/Desktop/tk1-install.desktop" \
    "$home/.config" "$home/.config/user-dirs.dirs"
  bash -n "$root_mount/usr/local/sbin/tk1-install-to-sata"
  bash -n "$root_mount/usr/local/bin/tk1-install"
  test -x "$home/Desktop/tk1-install.desktop"
  test -x "$root_mount/usr/bin/xfce4-terminal"
  sed -i 's|^Description=.*|Description=Expand the Jetson TK1 Live SD root filesystem|' \
    "$units/tk1-grow-rootfs.service"
  test ! -e "$root_mount/swapfile"
  test -x "$root_mount/usr/bin/growpart"
  umount "$root_mount"
  e2fsck -fn "$root_image"

  live_args="${kernel_args/root=\/dev\/sda1/root=UUID=$root_uuid} tk1_live=1 noresume systemd.gpt_auto=0"
  menu="$work/boot/boot/extlinux/extlinux.conf"
  cat > "$menu" <<EOF
DEFAULT live
TIMEOUT 100
MENU TITLE Jetson TK1 $variant - Live SD

LABEL live
  MENU LABEL Debian 12 Live SD ($kernel_version)
  LINUX /boot/zImage
  INITRD /boot/initrd.img
  FDT /boot/tegra124-jetson-tk1.dtb
  APPEND $live_args

LABEL rescue
  MENU LABEL Live SD - diagnostic shell before run-init
  LINUX /boot/zImage
  INITRD /boot/initrd.img
  FDT /boot/tegra124-jetson-tk1.dtb
  APPEND $live_args break=bottom
EOF
  append_stock_entry "$menu" "$live_args"
  cp "$menu" "$work/boot/extlinux/extlinux.conf"
  sed -i "s|^root_device=.*|root_device=UUID=$root_uuid|" "$work/boot/manifest.txt"
  live_boot="$work/live.ext2"
  truncate -s "${boot_size_mib}M" "$live_boot"
  mkfs.ext2 -F -m 0 -L BOOT -U "$boot_uuid" -d "$work/boot" "$live_boot"
  e2fsck -fn "$live_boot"
  for path in /boot/extlinux/extlinux.conf /extlinux/extlinux.conf; do
    cmp "$menu" <(debugfs -R "cat $path" "$live_boot")
  done
  grep -Fq "root=UUID=$root_uuid " "$menu"
  ! grep -Eq '/dev/sda|tk1_(sd|usb)=' "$menu" || return 1

  # Stream the three regions, avoiding a second 14 GiB working copy.
  header="$work/live-mbr"
  truncate -s "${size}M" "$header"
  parted -s "$header" mklabel msdos mkpart primary ext2 1MiB "${start}MiB" \
    set 1 boot on mkpart primary ext4 "${start}MiB" 100%
  parted -ms "$header" unit s print | grep -F "2:$((start * 2048))s:$((size * 2048 - 1))s:" >/dev/null
  truncate -s 1M "$header"
  cat "$header" "$live_boot" "$root_image" | xz -T0 -3 -c > "$output/$base-live-sd.img.xz"
}

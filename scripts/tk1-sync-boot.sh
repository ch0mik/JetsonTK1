#!/usr/bin/env bash
# Called by initramfs-tools with VERSION INITRD, or by tk1-boot-menu.service.
set -Eeuo pipefail

skip() {
  echo "tk1-sync-boot: $*" >&2
  if [[ ${strict:-0} == 1 ]]; then exit 1; fi
  exit 0
}

strict=0
case ${1:-} in --keep-recovery|--remove-recovery) strict=1 ;; esac
card=/boot/uboot
boot=$card/boot
menu=$boot/extlinux/extlinux.conf
alternate=$card/extlinux/extlinux.conf
device=$(findmnt -rn -M "$card" -o SOURCE) || skip "BOOT is not mounted"
[[ $device =~ ^/dev/(mmcblk[0-9]+)p[0-9]+$ ]] || skip "BOOT is not on MMC"
[[ $(cat "/sys/block/${BASH_REMATCH[1]}/device/type") == SD ]] || skip "not an SD card"
[[ -s /boot/tk1-build-id ]] && cmp -s /boot/tk1-build-id "$boot/tk1-build-id" ||
  skip "SD card and rootfs are from different builds"

exec 9>/run/tk1-sync-boot.lock
flock 9
cmp -s "$menu" "$alternate" || skip "extlinux menus differ, inspect both before updating"
default_entry=$(awk '$1=="DEFAULT" {print $2}' "$menu")
case "$default_entry" in
  primary) ;;
  live) [[ -f /etc/tk1-live-uuid || -f /etc/tk1-sata-uuid ]] || skip "unexpected Live default" ;;
  *) skip "custom default entry" ;;
esac
for dir in "$boot" "$boot/extlinux" "$card/extlinux"; do
  [[ ! -L "$dir" ]] || skip "unexpected link in boot path"
done

expected_root=/dev/sda1
entry=primary
previous=previous
if [[ -f /etc/tk1-live-uuid ]]; then
  expected_root="UUID=$(cat /etc/tk1-live-uuid)"
  [[ $(findmnt -rn -M / -o SOURCE) == "${device%p1}p2" ]] || skip "Live root and BOOT must share one SD"
  if grep -qx 'LABEL live' "$menu"; then
    entry=live
    previous=previous-live
  fi
elif [[ -f /etc/tk1-sata-uuid ]]; then
  expected_root="UUID=$(cat /etc/tk1-sata-uuid)"
elif [[ -f /etc/tk1-emmc-uuid ]]; then
  expected_root="UUID=$(cat /etc/tk1-emmc-uuid)"
fi
awk -v label="$entry" -v root="root=$expected_root" '
  /^LABEL / {active=($2==label)}
  active && $1=="APPEND" {for (i=2;i<=NF;i++) if ($i==root) found=1}
  END {exit !found}
' "$menu" || skip "unexpected root for $entry"

publish_menu() (
  [[ $1 == "DEFAULT $default_entry"$'\n'* && $1 == *$'\n'"LABEL $default_entry"$'\n'* &&
     $1 == *"root=$expected_root "* ]]
  local first second
  first=$(mktemp "$menu.XXXXXX")
  second=$(mktemp "$alternate.XXXXXX") || { rm -f "$first"; return 1; }
  trap 'rm -f -- "$first" "$second"' EXIT
  printf '%s\n' "$1" > "$first"
  chmod 0644 "$first"
  cp -p "$first" "$second"
  sync -f "$card"
  mv -fT "$first" "$menu"
  mv -fT "$second" "$alternate"
  sync -f "$card"
  trap - EXIT
)

if [[ $strict == 1 ]]; then
  updated=$(awk -v mode="$1" '
    /^LABEL / {drop=($2=="install-sd" && mode=="--remove-recovery")}
    drop {next}
    /^TIMEOUT / {$0="TIMEOUT 30"}
    /^MENU TITLE / && mode=="--remove-recovery" {sub(/ - SD recovery$/, " - USB installer")}
    {print}
  ' "$menu")
  publish_menu "$updated"
  exit 0
fi

if [[ ${1:-} == --installed ]]; then
  if grep -qx 'LABEL install-usb' "$menu" && grep -qx 'TIMEOUT 100' "$menu"; then
    updated=$(sed 's/^TIMEOUT 100$/TIMEOUT 30/' "$menu")
    publish_menu "$updated"
  fi
  exit 0
fi

version=${1:-$(uname -r)}
[[ $version =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || skip "invalid kernel version"
# update-initramfs -k all may process an older ABI after the newest one.
if [[ $# -ge 2 ]]; then
  primary=$(awk -v label="$entry" '/^LABEL / {p=($2==label)} p && /MENU LABEL Debian 12/ {print $NF}' "$menu")
  primary=${primary%?}
  primary=${primary#(}
  if [[ -n "$primary" ]] && dpkg --compare-versions "$version" lt "$primary"; then
    skip "keeping newer primary kernel $primary"
  fi
fi
kernel=/boot/vmlinuz-$version
initrd=/boot/initrd.img-$version
dtb=tegra124-jetson-tk1.dtb
tree=/boot/dtbs/$version/$dtb
for candidate in "/usr/lib/linux-image-$version/"{nvidia/,}"$dtb"; do
  [[ -s "$tree" ]] || tree=$candidate
done
[[ -s $kernel && -s $initrd && -s $tree && -d /lib/modules/$version ]] ||
  skip "missing kernel, initramfs, DTB or modules for $version"
# U-Boot on TK1 expects an ARM zImage and a flattened device tree.
[[ $(od -An -tx1 -j36 -N4 "$kernel" | tr -d ' ') == 18286f01 ]] || skip "invalid ARM zImage"
[[ $(od -An -tx1 -N4 "$tree" | tr -d ' ') == d00dfeed ]] || skip "invalid DTB"

current=$(awk -v label="$entry" '/^LABEL / {p=($2==label)} p && $1=="LINUX" {print $2}' "$menu")
[[ $current =~ ^/boot/(tk1-[abcde]/)?zImage$ ]] || skip "unknown kernel path"
active=$card${current%/*}
if cmp -s "$kernel" "$active/zImage" && cmp -s "$initrd" "$active/initrd.img" &&
   cmp -s "$tree" "$active/$dtb"; then
  exit 0
fi

# SATA and Live can each reference a current and previous kernel.
target=
for slot in tk1-a tk1-b tk1-c tk1-d tk1-e; do
  if ! grep -Fq "/boot/$slot/" "$menu"; then
    target=$boot/$slot
    break
  fi
done
[[ -n ${target:-} && ! -L $target ]] || skip "no unused boot directory"
mkdir -p "$target"
install -m 0644 "$kernel" "$target/zImage"
install -m 0644 "$initrd" "$target/initrd.img"
install -m 0644 "$tree" "$target/$dtb"
cmp "$kernel" "$target/zImage"
cmp "$initrd" "$target/initrd.img"
cmp "$tree" "$target/$dtb"

updated=$(awk -v slot="$slot" -v version="$version" -v label="$entry" -v backup="$previous" '
  /^LABEL / {entry=$2}
  entry==backup {next}
  entry==label {
    old=$0
    sub(/^LABEL .*/, "LABEL " backup, old)
    sub(/MENU LABEL /, "MENU LABEL Previous - ", old)
    if (NF) previous=previous old "\n"
    else next
    if ($1=="MENU" && $2=="LABEL")
      $0="  MENU LABEL Debian 12 " (label=="live" ? "Live SD " : ($5=="SATA" || $5=="eMMC" ? $5 " " : "")) "(" version ")"
  }
  # Live diagnostics must follow the Live kernel, even after SATA migration.
  entry==label || (label=="live" && entry=="rescue") {
    if ($1=="LINUX" || $1=="INITRD" || $1=="FDT")
      sub(/\/boot\/(tk1-[abcde]\/)?/, "/boot/" slot "/")
  }
  {print}
  END {print ""; printf "%s", previous}
' "$menu")
publish_menu "$updated"
echo "tk1-sync-boot: published $version in $slot"

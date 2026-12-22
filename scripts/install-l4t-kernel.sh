#!/usr/bin/env bash
set -Eeuo pipefail
scripts=$(cd "$(dirname "$0")" && pwd)
stock=${1:?expected stock kernel release}
version=$(cat kernel-out/kernel-release)
[[ $version == 3.10.40-tk1-custom && $stock == 3.10.40-g* ]]
test -d "rootfs/lib/modules/$stock"
test -s kernel-out/zImage-stock
install -m 0644 "kernel-out/config-$version" rootfs/boot/
cp -a --no-preserve=ownership "kernel-out/$version" rootfs/lib/modules/
depmod -b rootfs "$version"
# Keep the BSP ABI independent from the rebuilt kernel and its modules.
bash "$scripts/run-in-rootfs.sh" rootfs update-initramfs -c -k "$stock"
test -s "rootfs/boot/initrd.img-$stock"
echo "$stock" > rootfs/boot/tk1-stock-release
install -m 0644 kernel-out/zImage-stock rootfs/boot/zImage-stock

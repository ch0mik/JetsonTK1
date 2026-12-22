#!/usr/bin/env bash
# Run from the build directory, after installing the R21.8 BSP.
set -Eeuo pipefail
scripts=$(cd "$(dirname "$0")" && pwd)
out=$PWD/kernel-out
stock=${1:?expected stock kernel release}
jobs=${2:-$(nproc)}
[[ $stock == 3.10.40-* && $(uname -m) == x86_64 ]]
mkdir -p "$out"
work=$(mktemp -d "$out/l4t.XXXXXXXX")
cd "$work"
fetch() {
  curl -fsSL --retry 4 --connect-timeout 30 "$1" -o "$2"
  echo "$3  $2" | sha256sum --check --strict
}
fetch https://developer.download.nvidia.com/embedded/L4T/r21_Release_v8.0/sources/r21.8.0-sources.tbz2 \
  sources.tbz2 3aa93deffbeef9de225550c0b5b67c0457d448e00bf45426b507859e7be887be
tar -xOf sources.tbz2 kernel_src.tbz2 | tar -xj
# The vendor kernel uses GCC 4 headers and old ARM assembler conventions.
# Keep its cross compiler and MPFR dependency private to this build.
fetch https://mirrors.edge.kernel.org/pub/tools/crosstool/files/bin/x86_64/4.9.4/x86_64-gcc-4.9.4-nolibc-arm-linux-gnueabi.tar.xz \
  gcc.tar.xz df4bbafb808f6d55dbcb983904193a54a90825153a355e74717fff9a30161630
fetch https://archive.debian.org/debian/pool/main/m/mpfr4/libmpfr4_3.1.5-1_amd64.deb \
  mpfr.deb 95730a4709b898ffaf677f9b3ab6f6ebef5a96866589a8cf5f775448b3413a98
tar -xf gcc.tar.xz
dpkg-deb -x mpfr.deb mpfr
export LD_LIBRARY_PATH="$work/mpfr/usr/lib/x86_64-linux-gnu"
export ARCH=arm LOCALVERSION= CROSS_COMPILE="$work/gcc-4.9.4-nolibc/arm-linux-gnueabi/bin/arm-linux-gnueabi-"
cd kernel
# Tell the ARM assembler that Tegra's PMC can issue Secure Monitor Calls.
sed -i '/"[[:blank:]]\+smc[[:space:]]*#0/i\  ".arch_extension sec\\n"' drivers/platform/tegra/pmc.c
cp "$out/../rootfs/boot/config-$stock" .config
grep -qx 'CONFIG_ARCH_TEGRA=y' .config || {
  echo "Missing full NVIDIA header configuration for $stock" >&2
  exit 1
}
fragments=("$scripts/config/hamradio.fragment" "$scripts/config/l4t-containers.fragment")
for fragment in "${fragments[@]}"; do
  while IFS='=' read -r option mode; do
    [[ $option == CONFIG_* ]] || continue
    grep -Fxq "$option=y" .config && continue
    sed -i "/^$option=/d; /^# $option is not set/d" .config
    echo "$option=$mode" >> .config
  done < "$fragment"
done
scripts/config --set-str LOCALVERSION -tk1-custom --disable LOCALVERSION_AUTO
make HOSTCFLAGS=-fcommon olddefconfig
bash "$scripts/check-kernel-fragment.sh" .config "${fragments[@]}"
make -j"$jobs" HOSTCFLAGS=-fcommon zImage modules
version=$(cat include/config/kernel.release)
[[ $version == 3.10.40-tk1-custom ]]
make HOSTCFLAGS=-fcommon INSTALL_MOD_PATH="$work/stage" modules_install
modules="$work/stage/lib/modules/$version"
rm -f "$modules/build" "$modules/source"
for module in ax25 netrom rose mkiss 6pack bpqether pps-ldisc; do
  find "$modules" -name "$module.ko" -print | grep . >/dev/null
done
install -m 0644 arch/arm/boot/zImage "$out/zImage"
install -m 0644 .config "$out/config-$version"
mv "$modules" "$out/$version"
echo "$version" > "$out/kernel-release"

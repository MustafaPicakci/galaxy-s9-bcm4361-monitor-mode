#!/usr/bin/env bash
# Build dhdmon.ko (patched bcmdhd as an out-of-tree style module) for the
# Kali NetHunter LineageOS 20 kernel of the Galaxy S9 (starlte, SM-G960F).
#
# Requirements: git, make, gcc, bc, bison, flex, libssl-dev and an aarch64 cross
# compiler (Debian/Ubuntu: gcc-aarch64-linux-gnu; tested with GCC 13.3).
#
# Usage: ./build.sh [workdir]      result: <workdir>/kernel/drivers/net/wireless/bcmdhd_101_16/dhdmon.ko
set -euo pipefail

KERNEL_REPO=https://github.com/V0lk3n/nethunter_kernel_samsung_exynos9810.git
KERNEL_COMMIT=6a9461f9460c          # must match the running kernel: vermagic 4.9.118-g6a9461f9460c
DEFCONFIG=exynos9810-starlte_defconfig
DRIVER=drivers/net/wireless/bcmdhd_101_16

HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${1:-$HERE/work}
export ARCH=arm64
export CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}

mkdir -p "$WORK"
if [ ! -d "$WORK/kernel/.git" ]; then
	git clone "$KERNEL_REPO" "$WORK/kernel"
fi
cd "$WORK/kernel"
git checkout -q "$KERNEL_COMMIT"
git checkout -q -- "$DRIVER"
git apply "$HERE/patches/bcmdhd-monitor-mode.patch"

# keep the release string identical to the phone's kernel (no "-dirty" suffix)
echo "-g$KERNEL_COMMIT" > .scmversion

make "$DEFCONFIG"
scripts/config --module CONFIG_BCM4361
make olddefconfig
make -j"$(nproc)" modules_prepare
make -j"$(nproc)" M="$DRIVER" modules

KO="$WORK/kernel/$DRIVER/dhdmon.ko"
echo
echo "built: $KO"
strings "$KO" | grep '^vermagic='
echo "check it against the phone:  adb shell uname -r   (must print 4.9.118-g$KERNEL_COMMIT)"

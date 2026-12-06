#!/bin/bash
set -Eeuo pipefail

# Build U-Boot inside the arm64 chroot created by build_kernel_env.sh.
: "${1:?Usage: $0 <u-boot-defconfig>}"

rm -rf work
mkdir -p work
cd work

git clone --depth 1 https://github.com/rockchip-linux/rkbin

DDR=$(find rkbin/bin/rk35 -maxdepth 1 -name 'rk3588_ddr_lp4_2112MHz_lp5_2400MHz_v*.bin' -print -quit)
BL31=$(find rkbin/bin/rk35 -maxdepth 1 -name 'rk3588_bl31*.elf' -print -quit)
if [[ -z "$DDR" || -z "$BL31" ]]; then
    echo "ERROR: Could not find the RK3588 DDR or BL31 firmware in rkbin" >&2
    exit 1
fi
export ROCKCHIP_TPL="$PWD/$DDR"
export BL31="$PWD/$BL31"

git clone --depth 1 https://gitlab.com/u-boot/u-boot.git -b v2025.07
cd u-boot

if [[ ! -f "configs/$1" ]]; then
    echo "ERROR: U-Boot defconfig '$1' not found in configs/" >&2
    exit 1
fi

printf '\nCONFIG_SYS_SOC="rk3588"\n' >> "configs/$1"
sed -i 's/#ifndef CONFIG_XPL_BUILD/#ifndef CONFIG_XPL_BUILD\n\n #define BOOT_TARGETS    "nvme scsi"\n\n/' include/configs/rockchip-common.h

# Configure explicitly; the previous `make clean <defconfig>` hid failures
# and did not reliably leave a configured tree for the build.
make clean
make "$1"
make -j"$(nproc)"

artifact="$PWD/u-boot-rockchip.bin"
if [[ ! -s "$artifact" ]]; then
    echo "ERROR: U-Boot build completed without producing $artifact" >&2
    exit 1
fi

# systemd-nspawn runs this script in the arm64 rootfs. Copy the artifact to
# the rootfs root, where build_kernel_env.sh collects it after the container exits.
# Use cp directly rather than install -D; the destination directory is / and
# already exists inside the container.
cp -- "$artifact" /u-boot-rockchip.bin
if [[ ! -s /u-boot-rockchip.bin ]]; then
    echo "ERROR: Failed to stage U-Boot artifact at /u-boot-rockchip.bin" >&2
    exit 1
fi

echo "U-Boot artifact staged at /u-boot-rockchip.bin"
echo "dd if=u-boot-rockchip.bin of=/dev/sdX seek=1 bs=32k conv=fsync"

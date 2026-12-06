#!/bin/bash
set -Eeuo pipefail

suite=resolute
Uri="http://ports.ubuntu.com/ubuntu-ports"

start_time=$(date)
sudo rm -f log?

# Orange Pi 5: build kernel, Mesa, rootfs and disk image.
sudo ./build_kernel_env.sh orangepi-5-rk3588s_defconfig "$Uri" "$suite" kernel
test -s overlay/u-boot-rockchip.bin || {
    echo "ERROR: Orange Pi 5 U-Boot artifact is missing" >&2
    exit 1
}
sudo ./mesa-build-env.sh arm64 "$1" "$Uri" "$suite"
sudo ./rootfs-bootstrap.sh arm64 "$Uri" "$suite"
sudo ./disk_image.sh arm64 orangepi-5 rk3588s-orangepi-5
sudo mv overlay/u-boot-rockchip.bin overlay/orangepi-5-u-boot-rockchip.bin

# Orange Pi 5 Plus: build its board-specific U-Boot before assembling image.
sudo ./build_kernel_env.sh orangepi-5-plus-rk3588_defconfig "$Uri" "$suite" u-boot
test -s overlay/u-boot-rockchip.bin || {
    echo "ERROR: Orange Pi 5 Plus U-Boot artifact is missing" >&2
    exit 1
}
sudo ./disk_image.sh arm64 orangepi-5-plus rk3588-orangepi-5-plus
sudo mv overlay/u-boot-rockchip.bin overlay/orangepi-5-PLUS-u-boot-rockchip.bin

echo "$start_time"
date

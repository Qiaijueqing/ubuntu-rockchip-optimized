#!/bin/bash
set -Eeuo pipefail

# Install host-side tools needed to create and run the arm64 build rootfs.
sudo apt-get update
sudo apt-get -y install systemd-container debootstrap

rm -rf arm64
mkdir -p arm64
aarch_root=arm64
mem_size=$(free --giga | awk '/^Mem:/ {print $2}')
if [[ "$mem_size" -gt 13 ]]; then
    sudo mount -t tmpfs -o size=10G tmpfs "$aarch_root"
fi

suite=$3
Uri=$2

debootstrap --arch=arm64 "$suite" "$aarch_root" "$Uri"

export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export LC_ALL=C
export LC_CTYPE=C
export LANGUAGE=C
export LANG=C

# Set up DNS and apt sources in the arm64 rootfs.
printf '127.0.0.1 localhost\n127.0.0.1 ubuntu-desktop\n' > "$aarch_root/etc/hosts"
printf 'nameserver 8.8.8.8\nnameserver 8.8.4.4\n' > "$aarch_root/etc/resolv.conf"
rm -f "$aarch_root/etc/hostname"
echo "ubuntu-desktop" > "$aarch_root/etc/hostname"
{
    echo "Types: deb"
    echo "URIs: $Uri"
    echo "Suites: $suite $suite-updates $suite-backports"
    echo "Components: main universe restricted multiverse"
    echo "Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg"
    echo
    echo "Types: deb"
    echo "URIs: $Uri"
    echo "Suites: $suite-security"
    echo "Components: main universe restricted multiverse"
    echo "Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg"
} > "$aarch_root/etc/apt/sources.list.d/ubuntu.sources"
rm -f "$aarch_root/etc/apt/sources.list"

systemd-nspawn -D "$aarch_root" --resolv-conf=replace-host --as-pid2 apt-get clean
systemd-nspawn -D "$aarch_root" --resolv-conf=replace-host --as-pid2 apt-get update
systemd-nspawn -D "$aarch_root" --resolv-conf=replace-host --as-pid2 apt-get -y upgrade
systemd-nspawn -D "$aarch_root" --resolv-conf=replace-host --as-pid2 apt-get -y dist-upgrade
systemd-nspawn -D "$aarch_root" --resolv-conf=replace-host --as-pid2 apt-get -y install \
    build-essential gcc-aarch64-linux-gnu bison debootstrap libssl-dev kmod cpio xz-utils fakeroot flex rsync \
    device-tree-compiler zstd python3 python3-setuptools python3-pyelftools python3-libfdt wget \
    python-is-python3 fdisk bc debhelper swig libfdt-dev libpython3-dev libelf-dev libgnutls28-dev libdw-dev \
    git ncurses-dev

# Verify tools required by das-u-boot.sh before entering the chroot build.
systemd-nspawn -D "$aarch_root" --resolv-conf=replace-host --as-pid2 git --version

# Build U-Boot in the chroot. setuptools is installed above because pylibfdt's
# build step imports it (without it U-Boot fails with ModuleNotFoundError).
cp das-u-boot.sh "$aarch_root/"
chmod +x "$aarch_root/das-u-boot.sh"
systemd-nspawn -D "$aarch_root" \
    --resolv-conf=replace-host \
    --as-pid2 \
    --setenv=DEBIAN_FRONTEND=noninteractive \
    --setenv=DEBCONF_NONINTERACTIVE_SEEN=true \
    /bin/bash -c "./das-u-boot.sh '$1'"

if [[ ! -s "$aarch_root/u-boot-rockchip.bin" ]]; then
    echo "ERROR: U-Boot build did not stage $aarch_root/u-boot-rockchip.bin" >&2
    exit 1
fi
mkdir -p overlay
cp "$aarch_root/u-boot-rockchip.bin" overlay/u-boot-rockchip.bin

if [[ "${4:-}" == "kernel" ]]; then
    cp build-kernel.sh "$aarch_root/"
    cp overlay/my-add.txt "$aarch_root/"
    chmod +x "$aarch_root/build-kernel.sh"

    systemd-nspawn -D "$aarch_root" \
        --resolv-conf=replace-host \
        --as-pid2 \
        --setenv=DEBIAN_FRONTEND=noninteractive \
        --setenv=DEBCONF_NONINTERACTIVE_SEEN=true \
        /bin/bash -c "./build-kernel.sh kernel"

    mkdir -p kernel
    cp "$aarch_root"/*.deb kernel/
    cp "$aarch_root/2-config.txt" overlay/
fi

if [[ "$mem_size" -gt 13 ]]; then
    sudo umount "$aarch_root"
fi

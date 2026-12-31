#!/usr/bin/env bash
# Uji build kernel Poco X3 NFC (surya) untuk porting xdroidOSS vanilla.
# Kernel: surya-aosp/kernel_xiaomi_surya cabang lineage-22.2 (4.14),
# defconfig surya_defconfig (dari TARGET_KERNEL_CONFIG BoardConfig surya),
# clang r383902 sesuai build.config.common kernel tersebut.
set -euo pipefail

echo "== runner: $(uname -m), $(nproc) core =="
sudo apt-get update -qq
sudo apt-get install -y -qq bc bison flex libssl-dev libelf-dev \
  gcc-aarch64-linux-gnu gcc-arm-linux-gnueabi cpio kmod >/dev/null

mkdir -p work && cd work
echo "== clone kernel (dangkal) =="
git clone -q --depth 1 -b lineage-22.2 \
  https://github.com/surya-aosp/kernel_xiaomi_surya kernel
ls kernel/arch/arm64/configs/surya_defconfig

echo "== unduh clang r383902 prebuilt resmi Android =="
curl -sL -o clang.tar.gz \
  "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/tags/android-11.0.0_r48/clang-r383902.tar.gz"
mkdir -p clang && tar -xzf clang.tar.gz -C clang
export PATH="$PWD/clang/bin:$PATH"
clang --version | head -1

cd kernel
export ARCH=arm64 SUBARCH=arm64
MAKE_ARGS="O=out ARCH=arm64 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm \
OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip \
CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi- \
CLANG_TRIPLE=aarch64-linux-gnu-"

echo "== defconfig =="
make $MAKE_ARGS surya_defconfig
scripts/config --file out/.config --disable DEBUG_INFO
make $MAKE_ARGS olddefconfig
echo "== build Image.gz =="
time make $MAKE_ARGS -j"$(nproc)" Image.gz > ../build.log 2>&1 || { grep -iE "error:|fatal|undefined" ../build.log | grep -v "Broken pipe" | head -40; tail -40 ../build.log; exit 1; }
tail -5 ../build.log
echo "== build dtbs =="
make $MAKE_ARGS -j"$(nproc)" dtbs > ../dtbs.log 2>&1 || { echo "dtbs gagal:"; grep -iE "error|fatal" ../dtbs.log | head -20; tail -20 ../dtbs.log; }

echo "== hasil =="
ls -la out/arch/arm64/boot/
mkdir -p ../artifact
cp out/arch/arm64/boot/Image.gz ../artifact/
find out/arch/arm64/boot/dts -name '*.dtb' -exec cp {} ../artifact/ \; || true
cp out/.config ../artifact/kernel.config
cd ../artifact
sha256sum Image.gz > SHA256SUMS.txt
ls -la
cat SHA256SUMS.txt

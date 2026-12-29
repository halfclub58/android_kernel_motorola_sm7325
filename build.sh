#!/usr/bin/env bash
set -euo pipefail

KERNEL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$KERNEL_DIR"

OUT_DIR="$KERNEL_DIR/out"
TOOLCHAIN_DIR="$KERNEL_DIR/toolchains"
CLANG_VERSION="${CLANG_VERSION:-clang-r596125}"
CLANG_DIR="$TOOLCHAIN_DIR/$CLANG_VERSION"
CLANG_URL="${CLANG_URL:-https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/mirror-goog-main-prebuilts/${CLANG_VERSION}.tar.gz}"
AK3_DIR="$KERNEL_DIR/AnyKernel3"

BAKASU_REPO="https://github.com/Baka-SU/BakaSU.git"
BAKASU_SHA="4ccbfff022d30158990098e915066f10dc273534"
BAKASU_DIR="$KERNEL_DIR/BakaSU"

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-halfclub58}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-github-actions}"

echo "=== 0. BakaSU Setup (pinned ${BAKASU_SHA}) ==="
if [ ! -d "$BAKASU_DIR/.git" ]; then
  rm -rf "$BAKASU_DIR"
  git clone --branch main "$BAKASU_REPO" "$BAKASU_DIR"
fi
if [ -f "$BAKASU_DIR/.git/shallow" ]; then
  git -C "$BAKASU_DIR" fetch --unshallow
fi
git -C "$BAKASU_DIR" fetch origin --tags
git -C "$BAKASU_DIR" checkout --detach "$BAKASU_SHA"

ACTUAL_BAKASU_SHA="$(git -C "$BAKASU_DIR" rev-parse HEAD)"
if [ "$ACTUAL_BAKASU_SHA" != "$BAKASU_SHA" ]; then
  echo "ERROR: BakaSU HEAD ($ACTUAL_BAKASU_SHA) != pinned SHA ($BAKASU_SHA)"
  exit 1
fi
ln -sfn ../BakaSU/kernel "$KERNEL_DIR/drivers/kernelsu"

BAKASU_COUNT="$(git -C "$BAKASU_DIR" rev-list --count HEAD)"
BAKASU_VERSION="$((30000 + BAKASU_COUNT + 700))"
BAKASU_TAG="$(git -C "$BAKASU_DIR" describe --abbrev=0 --tags 2>/dev/null || echo v1.0.0)"
KSU_UAPI_VER="$(grep -E 'KERNEL_SU_UAPI_VERSION\s*=' "$BAKASU_DIR/kernel/include/uapi/supercall.h" | head -n 1 || true)"
SUSFS_VER="$(grep -E '^#define SUSFS_VERSION' "$KERNEL_DIR/include/linux/susfs.h" | head -n 1 || true)"
echo "BakaSU HEAD: $ACTUAL_BAKASU_SHA"
echo "BakaSU tag: $BAKASU_TAG | commit count: $BAKASU_COUNT | KSU_VERSION: $BAKASU_VERSION"
echo "BakaSU UAPI: ${KSU_UAPI_VER:-unknown}"
echo "SUSFS version: ${SUSFS_VER:-unknown}"

if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: Kernel git tree is dirty before build!"
  git status --short
  exit 1
fi
echo "Kernel git tree is clean."

echo "=== 1. Toolchain Setup (AOSP ${CLANG_VERSION}) ==="
mkdir -p "$TOOLCHAIN_DIR"

if [ ! -x "$CLANG_DIR/bin/clang" ]; then
  echo "Downloading AOSP ${CLANG_VERSION} from ${CLANG_URL}..."
  rm -rf "$CLANG_DIR"
  mkdir -p "$CLANG_DIR"
  (
    cd "$CLANG_DIR"
    curl -fL --retry 3 --retry-delay 5 -o "${CLANG_VERSION}.tar.gz" "$CLANG_URL"
    tar xf "${CLANG_VERSION}.tar.gz"
    rm -f "${CLANG_VERSION}.tar.gz"
  )
fi

export PATH="$CLANG_DIR/bin:$PATH"
export LD_LIBRARY_PATH="$CLANG_DIR/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

echo "clang --version:"
clang --version | head -n 2
echo "ld.lld --version:"
ld.lld --version | head -n 2

THREADS="$(nproc --all)"
MAKE_ARGS=(
  "O=$OUT_DIR"
  "ARCH=arm64"
  "LLVM=1"
  "LLVM_IAS=1"
  "CC=clang"
  "LD=ld.lld"
  "CLANG_TRIPLE=aarch64-linux-gnu-"
  "TARGET_BOARD_PLATFORM=lahaina"
  "DTC_EXT=$(command -v dtc)"
)

echo "=== 2. Generating Defconfig (exact kernel.mk merge order + BakaSU/SUSFS) ==="
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

# 1) Base defconfig -> olddefconfig
cp "$KERNEL_DIR/arch/arm64/configs/vendor/lahaina-qgki_defconfig" "$OUT_DIR/.config"
make "${MAKE_ARGS[@]}" olddefconfig

# 2) Fragment 1: vendor/lineage_moto-lahaina.config -> olddefconfig
(
  cd "$OUT_DIR"
  "$KERNEL_DIR/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" "$OUT_DIR/.config" \
    "$KERNEL_DIR/arch/arm64/configs/vendor/lineage_moto-lahaina.config"
)
make "${MAKE_ARGS[@]}" olddefconfig

# 3) Fragment 2: vendor/lineage_tundra.config -> olddefconfig
(
  cd "$OUT_DIR"
  "$KERNEL_DIR/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" "$OUT_DIR/.config" \
    "$KERNEL_DIR/arch/arm64/configs/vendor/lineage_tundra.config"
)
make "${MAKE_ARGS[@]}" olddefconfig

# 4) Fragment 3: vendor/lineage_tundra_bakasu_susfs.config -> olddefconfig
(
  cd "$OUT_DIR"
  "$KERNEL_DIR/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" "$OUT_DIR/.config" \
    "$KERNEL_DIR/arch/arm64/configs/vendor/lineage_tundra_bakasu_susfs.config"
)
make "${MAKE_ARGS[@]}" olddefconfig

# 5) Fragment 4: vendor/lineage_tundra_bakasu_nh.config -> olddefconfig
(
  cd "$OUT_DIR"
  "$KERNEL_DIR/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" "$OUT_DIR/.config" \
    "$KERNEL_DIR/arch/arm64/configs/vendor/lineage_tundra_bakasu_nh.config"
)
make "${MAKE_ARGS[@]}" olddefconfig

cp -f "$OUT_DIR/.config" "$OUT_DIR/effective.config"

echo "=== Effective Config Summary ==="
for sym in \
  CONFIG_LOCALVERSION \
  CONFIG_MODULES \
  CONFIG_MODVERSIONS \
  CONFIG_LTO_CLANG \
  CONFIG_THINLTO \
  CONFIG_CFI_CLANG \
  CONFIG_KPROBES \
  CONFIG_BPF_JIT \
  CONFIG_HZ_250 \
  CONFIG_PRODUCT_TUNDRA \
  CONFIG_RBS_FOD_MMI \
  CONFIG_QCA_CLD_WLAN \
  CONFIG_PSTORE_RAM \
  CONFIG_PSTORE_BLK \
  CONFIG_KSU \
  CONFIG_KSU_SUSFS \
  CONFIG_KSU_MANUAL_HOOK \
  CONFIG_KSU_TRACEPOINT_HOOK \
  CONFIG_KSU_MULTI_MANAGER_SUPPORT \
  CONFIG_CFG80211_WEXT \
  CONFIG_MAC80211_MESH \
  CONFIG_ATH9K_HTC \
  CONFIG_CARL9170 \
  CONFIG_RT2X00 \
  CONFIG_RT2800USB \
  CONFIG_RT2800USB_RT55XX \
  CONFIG_RT2800USB_RT53XX \
  CONFIG_RT2800USB_RT3573 \
  CONFIG_RT2800USB_UNKNOWN \
  CONFIG_MT7601U \
  CONFIG_RTL8187 \
  CONFIG_RTL8192CU \
  CONFIG_RTL8XXXU \
  CONFIG_RTL8XXXU_UNTESTED \
  CONFIG_ZD1211RW \
  CONFIG_USB_CONFIGFS \
  CONFIG_USB_CONFIGFS_F_UVC \
  CONFIG_USB_F_UVC \
  CONFIG_USB_G_WEBCAM \
  CONFIG_USB_CONFIGFS_F_HID \
  CONFIG_USB_CONFIGFS_ACM \
  CONFIG_USB_CONFIGFS_MASS_STORAGE \
  CONFIG_USB_CONFIGFS_OBEX \
  CONFIG_USB_CONFIGFS_ECM \
  CONFIG_USB_CONFIGFS_ECM_SUBSET \
  CONFIG_USB_CONFIGFS_RNDIS \
  CONFIG_USB_CONFIGFS_EEM \
  CONFIG_USB_ACM \
  CONFIG_USB_SERIAL \
  CONFIG_USB_SERIAL_CH341 \
  CONFIG_USB_SERIAL_CP210X \
  CONFIG_USB_SERIAL_FTDI_SIO \
  CONFIG_USB_SERIAL_PL2303 \
  CONFIG_USB_RTL8152 \
  CONFIG_USB_NET_AX8817X \
  CONFIG_USB_NET_AX88179_178A \
  CONFIG_USB_NET_RNDIS_HOST \
  CONFIG_MEDIA_SUPPORT \
  CONFIG_VIDEO_DEV \
  CONFIG_IP_NF_TARGET_TTL \
  CONFIG_BT_RFCOMM \
  CONFIG_BT_HIDP \
  CONFIG_BT_BNEP \
  CONFIG_BT_BNEP_MC_FILTER \
  CONFIG_BT_BNEP_PROTO_FILTER \
  CONFIG_BT_HCIBTUSB \
  CONFIG_BT_HCIBTUSB_BCM \
  CONFIG_BT_HCIBTUSB_RTL \
  CONFIG_BT_HCIUART \
  CONFIG_BT_HCIUART_H4 \
  CONFIG_BT_HCIVHCI \
  CONFIG_CIFS \
  CONFIG_NFS_FS \
  CONFIG_TMPFS_POSIX_ACL \
  CONFIG_NLS_UTF8 \
  CONFIG_SYSVIPC
do
  grep -E "^(# )?${sym}(=| )" "$OUT_DIR/.config" || echo "${sym}: absent"
done
echo "=== Effective CONFIG_KSU_SUSFS* Options ==="
grep -E '^(# )?CONFIG_KSU_SUSFS' "$OUT_DIR/.config" || true

# Hard config assertions
for req in \
  'CONFIG_KSU=y' \
  'CONFIG_KSU_SUSFS=y' \
  'CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y' \
  'CONFIG_LOCALVERSION="-moto-halfclub58"' \
  'CONFIG_QCA_CLD_WLAN=y' \
  'CONFIG_ATH9K_HTC=y' \
  'CONFIG_CARL9170=y' \
  'CONFIG_RT2800USB_RT55XX=y' \
  'CONFIG_MT7601U=y' \
  'CONFIG_MT76_CORE=y' \
  'CONFIG_MT76_USB=y' \
  'CONFIG_MT76_CONNAC_LIB=y' \
  'CONFIG_MT7921_COMMON=y' \
  'CONFIG_MT7921U=y' \
  'CONFIG_RTL8187=y' \
  'CONFIG_RTL8192CU=y' \
  'CONFIG_RTL8XXXU=y' \
  'CONFIG_RTW88=y' \
  'CONFIG_RTW88_CORE=y' \
  'CONFIG_RTW88_USB=y' \
  'CONFIG_RTW88_8812AU=y' \
  'CONFIG_RTW88_8814AU=y' \
  'CONFIG_RTW88_8821AU=y' \
  'CONFIG_RTW88_8821CU=y' \
  'CONFIG_RTW88_8822BU=y' \
  'CONFIG_RTW88_8822CU=y' \
  'CONFIG_RTW88_8723DU=y' \
  'CONFIG_ZD1211RW=y' \
  'CONFIG_CFG80211_WEXT=y' \
  '# CONFIG_MAC80211_MESH is not set' \
  'CONFIG_USB_CONFIGFS_F_UVC=y' \
  'CONFIG_USB_F_UVC=y' \
  'CONFIG_USB_G_WEBCAM=m' \
  'CONFIG_MEDIA_SUPPORT=y' \
  'CONFIG_VIDEO_DEV=y' \
  'CONFIG_USB_CONFIGFS_F_HID=y' \
  'CONFIG_SYSVIPC=y' \
  'CONFIG_CFI_CLANG=y' \
  'CONFIG_CFI_CLANG_SHADOW=y' \
  'CONFIG_PSTORE=y' \
  'CONFIG_PSTORE_CONSOLE=y' \
  'CONFIG_PSTORE_PMSG=y' \
  'CONFIG_PSTORE_RAM=y' \
  'CONFIG_NLMON=y' \
  'CONFIG_USB_RTL8150=y' \
  'CONFIG_USB_NET_AQC111=y' \
  'CONFIG_USB_NET_CDC_MBIM=y' \
  'CONFIG_USB_MON=y' \
  'CONFIG_VIDEOBUF2_DMA_SG=y' \
  'CONFIG_EXTRA_FIRMWARE=""'
do
  if ! grep -qxF "$req" "$OUT_DIR/.config"; then
    echo "ERROR: Required config missing: $req"
    exit 1
  fi
done
for forbid in CONFIG_KSU_MANUAL_HOOK=y CONFIG_KSU_TRACEPOINT_HOOK=y CONFIG_QCA_CLD_WLAN=m CONFIG_MAC80211_MESH=y CONFIG_CFI_PERMISSIVE=y CONFIG_PSTORE_FTRACE=y CONFIG_CAN=y CONFIG_CAN=m; do
  if grep -qxF "$forbid" "$OUT_DIR/.config"; then
    echo "ERROR: Forbidden config enabled: $forbid"
    exit 1
  fi
done
if ! grep -qxF 'CONFIG_FEATURE_FRAME_INJECTION_SUPPORT := y' "$KERNEL_DIR/drivers/staging/qcacld-3.0/configs/default_defconfig"; then
  echo "ERROR: qcacld CONFIG_FEATURE_FRAME_INJECTION_SUPPORT := y missing in default_defconfig"
  exit 1
fi
echo "Config assertions passed."

echo "=== 3. Building Image + Modules (-j${THREADS}) ==="
make "${MAKE_ARGS[@]}" -j"$THREADS" Image 2>&1 | tee "$OUT_DIR/build.log"
make "${MAKE_ARGS[@]}" -j"$THREADS" modules 2>&1 | tee -a "$OUT_DIR/build.log"

echo "=== 4. Staging Modules (modules_install) ==="
MOD_STAGE="$OUT_DIR/modules_stage"
rm -rf "$MOD_STAGE"
make "${MAKE_ARGS[@]}" -j"$THREADS" modules_install INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$MOD_STAGE" 2>&1 | tee -a "$OUT_DIR/build.log"

KREL="$(make -s "${MAKE_ARGS[@]}" kernelrelease)"
echo "Kernel release: $KREL"
if [[ "$KREL" == *"-dirty"* ]]; then
  echo "ERROR: Kernel release contains -dirty suffix: $KREL"
  exit 1
fi

IMAGE_PATH="$OUT_DIR/arch/arm64/boot/Image"
if [ ! -f "$IMAGE_PATH" ]; then
  echo "ERROR: Image not found at $IMAGE_PATH"
  exit 1
fi

IMAGE_VER="$(strings "$IMAGE_PATH" | grep -m1 -E '^Linux version [0-9]+\.[0-9]+' || true)"
echo "Image version string: $IMAGE_VER"
if ! echo "$IMAGE_VER" | grep -q "Linux version ${KREL} "; then
  echo "ERROR: Image Linux version does not match kernelrelease ($KREL)"
  exit 1
fi

if strings "$IMAGE_PATH" | grep -q '/data/adb/ksud'; then
  echo "BakaSU marker '/data/adb/ksud' found in Image."
else
  echo "ERROR: BakaSU marker '/data/adb/ksud' NOT found in Image!"
  exit 1
fi

MOD_DIR="$MOD_STAGE/lib/modules/$KREL"
if [ ! -d "$MOD_DIR" ]; then
  echo "ERROR: Staged module directory not found: $MOD_DIR"
  exit 1
fi

# Check duplicate .ko basenames (matching kernel.mk:541-547)
DUP_MODS="$(find "$MOD_DIR" -type f -name '*.ko' -printf '%f\n' | sort | uniq -d)"
if [ -n "$DUP_MODS" ]; then
  echo "ERROR: Duplicate module basenames found:"
  echo "$DUP_MODS"
  exit 1
fi

echo "=== 5. Packaging AnyKernel3 (osm0sis/AnyKernel3) ==="
rm -rf "$AK3_DIR"
git clone --depth=1 https://github.com/osm0sis/AnyKernel3.git "$AK3_DIR"
echo "AnyKernel3 HEAD: $(git -C "$AK3_DIR" rev-parse --short HEAD)"

cp -f "$KERNEL_DIR/anykernel/anykernel.sh" "$AK3_DIR/anykernel.sh"
chmod 755 "$AK3_DIR/anykernel.sh"
cp -f "$IMAGE_PATH" "$AK3_DIR/Image"

AK_MOD_DIR="$AK3_DIR/modules/vendor/lib/modules"
AK_META_DIR="$AK3_DIR/vendor_modules_meta"
AK_RAMDISK_MOD_DIR="$AK3_DIR/vendor_ramdisk_modules"
rm -rf "$AK3_DIR/modules/system"
mkdir -p "$AK_MOD_DIR" "$AK_META_DIR" "$AK_RAMDISK_MOD_DIR"

# Copy all built .ko modules into modules/vendor/lib/modules/ (for artifact inspection;
# do.modules=0 in anykernel.sh keeps stock /vendor/lib/modules/*.ko untouched).
find "$MOD_DIR" -type f -name '*.ko' -exec cp -f {} "$AK_MOD_DIR/" \;

# Verify zero missing modules against modules.load and modules.load.recovery
echo "=== Verifying modules.load & modules.load.recovery ==="
MISSING=0
: > "$AK_META_DIR/modules.load"
while IFS= read -r mod || [ -n "$mod" ]; do
  [ -z "$mod" ] && continue
  if [ ! -f "$AK_MOD_DIR/$mod" ]; then
    echo "MISSING (modules.load): $mod"
    MISSING=$((MISSING + 1))
  else
    basename "$mod" .ko >> "$AK_META_DIR/modules.load"
  fi
done < "$KERNEL_DIR/anykernel/modules.load"

: > "$AK_RAMDISK_MOD_DIR/modules.load.recovery"
while IFS= read -r mod || [ -n "$mod" ]; do
  [ -z "$mod" ] && continue
  if [ ! -f "$AK_MOD_DIR/$mod" ]; then
    echo "MISSING (modules.load.recovery): $mod"
    MISSING=$((MISSING + 1))
  else
    cp -f "$AK_MOD_DIR/$mod" "$AK_RAMDISK_MOD_DIR/$mod"
    basename "$mod" .ko >> "$AK_RAMDISK_MOD_DIR/modules.load.recovery"
  fi
done < "$KERNEL_DIR/anykernel/modules.load.recovery"

if [ "$MISSING" -gt 0 ]; then
  echo "ERROR: $MISSING required modules are missing!"
  exit 1
fi

# Generate exact depmod metadata separately for /vendor/lib/modules/ and vendor_boot /lib/modules/
echo "=== Running depmod checks (matching kernel.mk) ==="
DEPMOD_VENDOR="$OUT_DIR/depmod_vendor"
DEPMOD_RAMDISK="$OUT_DIR/depmod_ramdisk"
rm -rf "$DEPMOD_VENDOR" "$DEPMOD_RAMDISK"
mkdir -p "$DEPMOD_VENDOR/lib/modules/0.0/vendor/lib/modules"
mkdir -p "$DEPMOD_RAMDISK/lib/modules/0.0/lib/modules"

cp -f "$AK_MOD_DIR/"*.ko "$DEPMOD_VENDOR/lib/modules/0.0/vendor/lib/modules/"
depmod -ae -F "$OUT_DIR/System.map" -b "$DEPMOD_VENDOR" 0.0 2>"$OUT_DIR/depmod_vendor.stderr"
cat "$OUT_DIR/depmod_vendor.stderr" >&2
if grep -q "needs unknown symbol" "$OUT_DIR/depmod_vendor.stderr"; then
  echo "ERROR: vendor kernel module(s) need unknown symbol(s)"
  exit 1
fi
sed -e 's/\(.*modules.*\):/\/\1:/g' -e 's/ \([^ ]*modules[^ ]*\)/ \/\1/g' \
  "$DEPMOD_VENDOR/lib/modules/0.0/modules.dep" > "$AK_META_DIR/modules.dep"
cp -f "$DEPMOD_VENDOR/lib/modules/0.0/modules.alias" "$AK_META_DIR/modules.alias"
cp -f "$DEPMOD_VENDOR/lib/modules/0.0/modules.softdep" "$AK_META_DIR/modules.softdep"

cp -f "$AK_RAMDISK_MOD_DIR/"*.ko "$DEPMOD_RAMDISK/lib/modules/0.0/lib/modules/"
depmod -ae -F "$OUT_DIR/System.map" -b "$DEPMOD_RAMDISK" 0.0 2>"$OUT_DIR/depmod_ramdisk.stderr"
cat "$OUT_DIR/depmod_ramdisk.stderr" >&2
if grep -q "needs unknown symbol" "$OUT_DIR/depmod_ramdisk.stderr"; then
  echo "ERROR: vendor_boot ramdisk kernel module(s) need unknown symbol(s)"
  exit 1
fi
sed -e 's/\(.*modules.*\):/\/\1:/g' -e 's/ \([^ ]*modules[^ ]*\)/ \/\1/g' \
  "$DEPMOD_RAMDISK/lib/modules/0.0/modules.dep" > "$AK_RAMDISK_MOD_DIR/modules.dep"
cp -f "$DEPMOD_RAMDISK/lib/modules/0.0/modules.alias" "$AK_RAMDISK_MOD_DIR/modules.alias"
cp -f "$DEPMOD_RAMDISK/lib/modules/0.0/modules.softdep" "$AK_RAMDISK_MOD_DIR/modules.softdep"

# Verify separate modules.dep prefixes
if grep -qE '^/lib/modules/' "$AK_META_DIR/modules.dep"; then
  echo "ERROR: vendor_modules_meta/modules.dep contains non-/vendor prefix!"
  exit 1
fi
if grep -qE '/vendor/lib/modules/' "$AK_RAMDISK_MOD_DIR/modules.dep"; then
  echo "ERROR: vendor_ramdisk_modules/modules.dep contains /vendor/ prefix!"
  exit 1
fi

TOTAL_KO="$(find "$AK_MOD_DIR" -maxdepth 1 -name '*.ko' | wc -l)"
RAMDISK_KO="$(find "$AK_RAMDISK_MOD_DIR" -maxdepth 1 -name '*.ko' | wc -l)"
UNIQUE_LOAD="$(sort -u "$AK_META_DIR/modules.load" | wc -l)"
UNIQUE_RECO="$(sort -u "$AK_RAMDISK_MOD_DIR/modules.load.recovery" | wc -l)"
echo "Total .ko in modules/vendor/lib/modules/: $TOTAL_KO"
echo "Total .ko in vendor_ramdisk_modules/: $RAMDISK_KO"
echo "Unique entries in modules.load: $UNIQUE_LOAD (lines: $(wc -l < "$AK_META_DIR/modules.load"))"
echo "Unique entries in modules.load.recovery: $UNIQUE_RECO (lines: $(wc -l < "$AK_RAMDISK_MOD_DIR/modules.load.recovery"))"

echo "=== Sample modules.dep (vendor) ==="
head -n 5 "$AK_META_DIR/modules.dep"
echo "=== Sample modules.dep (vendor_boot ramdisk) ==="
head -n 5 "$AK_RAMDISK_MOD_DIR/modules.dep"

# Verify vermagic on explicit sample modules (avoid find | head Broken pipe)
for SAMPLE_KO in "$AK_RAMDISK_MOD_DIR/msm_drm.ko" "$AK_MOD_DIR/rbs_fod_mmi.ko" "$AK_MOD_DIR/g_webcam.ko"; do
  [ -f "$SAMPLE_KO" ] || continue
  VERMAGIC="$(modinfo -F vermagic "$SAMPLE_KO")"
  echo "Sample vermagic ($(basename "$SAMPLE_KO")): $VERMAGIC"
  if [[ "$VERMAGIC" != "${KREL} "* ]]; then
    echo "ERROR: vermagic ($VERMAGIC) does not start with $KREL"
    exit 1
  fi
done

BUILD_TS="$(date +%Y%m%d-%H%M)"
SHORT_SHA="$(git rev-parse --short=8 HEAD)"
ZIP_NAME="tundra-los24-bakasu-nh-v4-${BUILD_TS}-${SHORT_SHA}.zip"
ZIP_PATH="$OUT_DIR/$ZIP_NAME"

(
  cd "$AK3_DIR"
  rm -rf .git README.md
  zip -r9 -q "$ZIP_PATH" .
)

echo "=== 6. Post-Build Zip Verification ==="
unzip -t "$ZIP_PATH" >/dev/null
echo "unzip -t passed."

ZIP_LIST="$(unzip -Z1 "$ZIP_PATH")"

if ! echo "$ZIP_LIST" | grep -qx "META-INF/com/google/android/update-binary"; then
  echo "ERROR: Exact META-INF/com/google/android/update-binary not found in zip!"
  exit 1
fi
echo "update-binary check passed."

if echo "$ZIP_LIST" | grep -qE "(^dtbo\.img$|/dtbo\.img$|^dtb$|^dtb\.img$)"; then
  echo "ERROR: Unexpected dtbo.img or root dtb found in zip!"
  exit 1
fi
echo "Zero dtbo.img and zero root dtb check passed."

if echo "$ZIP_LIST" | grep -qE "(^|/)modules\.blocklist$"; then
  echo "ERROR: Unexpected modules.blocklist found in zip!"
  exit 1
fi
echo "Zero modules.blocklist check passed."

if grep -qx "wlan" "$AK_META_DIR/modules.load" || grep -qE '/wlan\.ko(:| |$)' "$AK_META_DIR/modules.dep"; then
  echo "ERROR: Built-in wlan unexpectedly appeared in vendor_modules_meta/modules.load or modules.dep!"
  exit 1
fi
echo "Built-in wlan absence check passed."

if [ "$TOTAL_KO" -ne 104 ]; then
  echo "ERROR: Expected 104 vendor modules (only wlan.ko built-in; g_webcam.ko kept as =m), got $TOTAL_KO"
  exit 1
fi
if [ "$UNIQUE_LOAD" -ne 97 ]; then
  echo "ERROR: Expected 97 unique entries in modules.load, got $UNIQUE_LOAD"
  exit 1
fi
if [ "$UNIQUE_RECO" -ne 17 ] || [ "$RAMDISK_KO" -ne 17 ]; then
  echo "ERROR: Expected 17 recovery modules, got list=$UNIQUE_RECO ko=$RAMDISK_KO"
  exit 1
fi

echo "=== preinit/runner.elf check ==="
ls -la "$OUT_DIR/drivers/kernelsu/preinit/runner.elf" "$BAKASU_DIR/kernel/preinit/runner.elf" 2>/dev/null || \
  find "$OUT_DIR/drivers/kernelsu" -maxdepth 3 -name '*runner*' 2>/dev/null || echo "runner.elf not found"

IMAGE_BYTES="$(stat -c%s "$IMAGE_PATH")"
BOOT_PART_BYTES=100663296
RAMDISK_BYTES=20034356
MIN_HEADROOM_BYTES=10485760
HEADROOM_BYTES=$((BOOT_PART_BYTES - IMAGE_BYTES - RAMDISK_BYTES))
echo "Image size: $IMAGE_BYTES bytes ($(du -h "$IMAGE_PATH" | cut -f1))"
echo "Boot partition headroom: $HEADROOM_BYTES bytes (part=$BOOT_PART_BYTES - image=$IMAGE_BYTES - ramdisk=$RAMDISK_BYTES; min=$MIN_HEADROOM_BYTES)"
if [ "$HEADROOM_BYTES" -lt "$MIN_HEADROOM_BYTES" ]; then
  echo "ERROR: Insufficient boot partition headroom ($HEADROOM_BYTES < $MIN_HEADROOM_BYTES)!"
  exit 1
fi
echo "Flashable zip ready: $ZIP_PATH"

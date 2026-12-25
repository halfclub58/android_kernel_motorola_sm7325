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

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-halfclub58}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-github-actions}"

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

echo "=== 2. Generating Defconfig (exact kernel.mk merge order) ==="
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
  CONFIG_PSTORE_BLK
do
  grep -E "^(# )?${sym}(=| )" "$OUT_DIR/.config" || echo "${sym}: absent"
done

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

# Copy all built .ko modules into modules/vendor/lib/modules/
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

# Verify vermagic on sample modules
for SAMPLE_KO in "$AK_MOD_DIR/qca_cld3_wlan.ko" "$AK_RAMDISK_MOD_DIR/msm_drm.ko" "$(find "$AK_MOD_DIR" -maxdepth 1 -name '*.ko' | head -n 1)"; do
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
ZIP_NAME="tundra-los24-bootfix-v2-${BUILD_TS}-${SHORT_SHA}.zip"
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

if [ "$UNIQUE_LOAD" -ne 97 ]; then
  echo "ERROR: Expected 97 unique entries in modules.load, got $UNIQUE_LOAD"
  exit 1
fi
if [ "$UNIQUE_RECO" -ne 17 ] || [ "$RAMDISK_KO" -ne 17 ]; then
  echo "ERROR: Expected 17 recovery modules, got list=$UNIQUE_RECO ko=$RAMDISK_KO"
  exit 1
fi

echo "Image size: $(stat -c%s "$IMAGE_PATH") bytes ($(du -h "$IMAGE_PATH" | cut -f1))"
echo "Flashable zip ready: $ZIP_PATH"

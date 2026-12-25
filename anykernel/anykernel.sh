### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## tundra (Motorola Edge 30 Fusion): LineageOS 24.0 + BakaSU + SUSFS v2.4.0 + NH + uvc-new

### AnyKernel setup
# global properties
properties() { '
kernel.string=tundra-los24-bakasu-nh-v1
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=tundra
device.name2=MotorolaEdge30Fusion
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties


### AnyKernel install
BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

# 0. Pre-flight checks BEFORE flashing boot_a / vendor_boot_a
if [ ! -d "$AKHOME/vendor_ramdisk_modules" ]; then
  abort "Package is missing vendor_ramdisk_modules. Aborting...";
fi;
for meta in modules.alias modules.dep modules.softdep modules.load.recovery; do
  if [ ! -f "$AKHOME/vendor_ramdisk_modules/$meta" ]; then
    abort "Missing $meta in vendor_ramdisk_modules. Aborting...";
  fi;
done;
if [ ! -d "$AKHOME/vendor_modules_meta" ]; then
  abort "Package is missing vendor_modules_meta. Aborting...";
fi;
for meta in modules.alias modules.dep modules.softdep modules.load; do
  if [ ! -f "$AKHOME/vendor_modules_meta/$meta" ]; then
    abort "Missing $meta in vendor_modules_meta. Aborting...";
  fi;
done;

if [ -d /postinstall/tmp ]; then
  VENDOR_ROOT=/postinstall/vendor;
else
  VENDOR_ROOT=/vendor;
fi;

# Dynamically resolve active /vendor block device and dm-X sysfs name
vendor_blk="$(awk -v r="$VENDOR_ROOT" '$2 == r { print $1; exit }' /proc/mounts 2>/dev/null)";
if [ -z "$vendor_blk" ]; then
  slot_suffix="$(getprop ro.boot.slot_suffix 2>/dev/null)";
  if [ -n "$slot_suffix" ] && [ -e "/dev/block/mapper/vendor${slot_suffix}" ]; then
    vendor_blk="/dev/block/mapper/vendor${slot_suffix}";
  elif [ -e "/dev/block/mapper/vendor" ]; then
    vendor_blk="/dev/block/mapper/vendor";
  fi;
fi;
vendor_real="";
dm_name="";
vendor_sysfs="";
if [ -n "$vendor_blk" ]; then
  vendor_real="$(readlink -f "$vendor_blk" 2>/dev/null)";
  [ -z "$vendor_real" ] && vendor_real="$vendor_blk";
  dm_name="$(basename "$vendor_real")";
  vendor_sysfs="/sys/fs/ext4/$dm_name/reserved_clusters";
fi;

ui_print "- Pre-flight probe on $VENDOR_ROOT...";
if [ -d "$VENDOR_ROOT" ]; then
  df -Pk "$VENDOR_ROOT" 2>/dev/null | while IFS= read -r line; do
    ui_print "  $line";
  done;
else
  ui_print "  WARN: $VENDOR_ROOT directory not present";
fi;
if [ -n "$vendor_blk" ]; then
  vendor_ro="$(blockdev --getro "$vendor_blk" 2>&1)";
  if [ -r "$vendor_sysfs" ]; then
    vendor_res="$(cat "$vendor_sysfs" 2>&1)";
  else
    vendor_res="n/a";
  fi;
  ui_print "  blk=$vendor_blk real=$vendor_real dm=$dm_name ro=$vendor_ro reserved_clusters=$vendor_res";
else
  ui_print "  WARN: Could not resolve /vendor block device";
fi;

# 1. boot: flash uncompressed Image only (NO dtbo.img, NO replacement dtb)
split_boot;

flash_boot;
## end boot install

# 2. vendor_boot (header v3): update ONLY the 17 first-stage .ko modules and
#    metadata inside ramdisk.cpio:/lib/modules/, leaving stock dtb and
#    modules.blocklist completely untouched.
rm -f "$AKHOME/Image";

BLOCK=vendor_boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;
NO_MAGISK_CHECK=1;

reset_ak;

dump_boot;

if [ ! -d "$RAMDISK/lib/modules" ]; then
  abort "vendor_boot ramdisk is missing /lib/modules. Aborting...";
fi;

ui_print "- Updating 17 first-stage modules in vendor_boot ramdisk...";
for ko in "$AKHOME/vendor_ramdisk_modules/"*.ko; do
  if [ -f "$ko" ]; then
    base="$(basename "$ko")";
    cp -f "$ko" "$RAMDISK/lib/modules/$base" || abort "Failed to copy $base";
    chown 0:0 "$RAMDISK/lib/modules/$base";
    chmod 644 "$RAMDISK/lib/modules/$base";
  fi;
done;
for meta in modules.alias modules.dep modules.softdep modules.load.recovery; do
  cp -f "$AKHOME/vendor_ramdisk_modules/$meta" "$RAMDISK/lib/modules/$meta" || abort "Failed to copy $meta";
  chown 0:0 "$RAMDISK/lib/modules/$meta";
  chmod 644 "$RAMDISK/lib/modules/$meta";
done;

write_boot;
## end vendor_boot install

# 3. Safe in-place sync of $VENDOR_ROOT/lib/modules metadata ONLY
#    (do.modules=0 so we never overwrite 105 .ko files on tight journal-less
#    877M ext4 /vendor; stock modules.blocklist stays untouched).
#    Non-fatal: never abort after boot/vendor_boot have already been flashed.
ui_print "- Syncing metadata in $VENDOR_ROOT/lib/modules (in-place, non-fatal)...";
VENDOR_REMOUNTED_RW=0;
VENDOR_WE_MOUNTED=0;
VENDOR_READY=0;

if [ -n "$vendor_blk" ]; then
  setrw_out="$(blockdev --setrw "$vendor_blk" 2>&1)";
  setrw_rc=$?;
  [ "$setrw_rc" -ne 0 ] && ui_print "- WARNING: blockdev --setrw $vendor_blk rc=$setrw_rc: $setrw_out";
  if [ "$vendor_real" != "$vendor_blk" ] && [ -n "$vendor_real" ]; then
    setrw_out="$(blockdev --setrw "$vendor_real" 2>&1)";
    setrw_rc=$?;
    [ "$setrw_rc" -ne 0 ] && ui_print "- WARNING: blockdev --setrw $vendor_real rc=$setrw_rc: $setrw_out";
  fi;
fi;

if awk -v r="$VENDOR_ROOT" '$2 == r { found=1 } END { exit !found }' /proc/mounts 2>/dev/null; then
  if mount -o rw,remount "$VENDOR_ROOT" 2>&1 | while IFS= read -r line; do ui_print "  mount: $line"; done; then
    :
  fi;
  VENDOR_OPTS="$(awk -v r="$VENDOR_ROOT" '$2 == r { print $4; exit }' /proc/mounts 2>/dev/null)";
  case ",$VENDOR_OPTS," in
    *,rw,*)
      VENDOR_REMOUNTED_RW=1;
      VENDOR_READY=1;
      ;;
    *)
      ui_print "- WARNING: $VENDOR_ROOT is not rw after remount (opts=$VENDOR_OPTS); skipping metadata sync.";
      ;;
  esac;
elif [ -n "$vendor_blk" ]; then
  mkdir -p "$VENDOR_ROOT" 2>/dev/null;
  if mount -o rw "$vendor_blk" "$VENDOR_ROOT" 2>&1 | while IFS= read -r line; do ui_print "  mount: $line"; done; then
    :
  fi;
  if awk -v r="$VENDOR_ROOT" '$2 == r { found=1 } END { exit !found }' /proc/mounts 2>/dev/null; then
    VENDOR_WE_MOUNTED=1;
    VENDOR_READY=1;
  else
    ui_print "- WARNING: Failed to mount $vendor_blk at $VENDOR_ROOT rw; skipping metadata sync.";
  fi;
else
  ui_print "- WARNING: $VENDOR_ROOT is unmounted and no vendor block device found; skipping metadata sync.";
fi;

if [ "$VENDOR_READY" = 1 ]; then
  if [ ! -d "$VENDOR_ROOT/lib/modules" ]; then
    ui_print "- WARNING: Missing $VENDOR_ROOT/lib/modules; skipping metadata sync.";
  else
    ORIG_RESERVED="";
    RESERVED_OK=1;
    if [ -n "$vendor_sysfs" ] && [ -e "$vendor_sysfs" ]; then
      ORIG_RESERVED="$(cat "$vendor_sysfs" 2>/dev/null)";
      if [ -n "$ORIG_RESERVED" ] && [ "$ORIG_RESERVED" != "0" ]; then
        if echo 0 > "$vendor_sysfs" 2>/dev/null && [ "$(cat "$vendor_sysfs" 2>/dev/null)" = "0" ]; then
          ui_print "  Temporarily set $vendor_sysfs: $ORIG_RESERVED -> 0 (verified)";
        else
          ui_print "- WARNING: $vendor_sysfs stayed non-zero after write 0 (was $ORIG_RESERVED); skipping metadata sync.";
          ORIG_RESERVED="";
          RESERVED_OK=0;
        fi;
      else
        ORIG_RESERVED="";
      fi;
    fi;

    if [ "$RESERVED_OK" = 1 ]; then
    for meta in modules.alias modules.dep modules.softdep modules.load; do
      src="$AKHOME/vendor_modules_meta/$meta";
      target="$VENDOR_ROOT/lib/modules/$meta";
      if [ ! -f "$target" ]; then
        ui_print "- WARNING: $target does not exist (skipping to consume zero extra inodes).";
        continue;
      fi;

      src_bytes="$(wc -c < "$src" 2>/dev/null)";
      [ -z "$src_bytes" ] && src_bytes=0;
      src_kb=$(((src_bytes + 1023) / 1024));

      dst_bytes="$(wc -c < "$target" 2>/dev/null)";
      [ -z "$dst_bytes" ] && dst_bytes=0;
      dst_kb=$(((dst_bytes + 1023) / 1024));

      avail_kb="$(df -Pk "$VENDOR_ROOT" 2>/dev/null | awk 'NR==2 { print $4 }')";
      case "$avail_kb" in
        ''|*[!0-9]*) avail_kb=0 ;;
      esac;

      budget_kb=$((avail_kb + dst_kb));
      need_kb=$((src_kb + 64));
      if [ "$budget_kb" -gt "$need_kb" ]; then
        if cat "$src" > "$target" 2>/dev/null; then
          ui_print "  Updated $meta in-place (${dst_bytes}B -> ${src_bytes}B, avail=${avail_kb}KB)";
        else
          ui_print "- WARNING: In-place write failed for $meta (skipping, non-fatal).";
        fi;
      else
        ui_print "- WARNING: Insufficient space for $meta (avail=${avail_kb}KB + dst=${dst_kb}KB <= src=${src_kb}KB + 64KB; skipping).";
      fi;
    done;
    fi;

    sync;
    if [ -n "$ORIG_RESERVED" ] && [ -e "$vendor_sysfs" ]; then
      echo "$ORIG_RESERVED" > "$vendor_sysfs" 2>/dev/null && \
        ui_print "  Restored $vendor_sysfs -> $ORIG_RESERVED";
    fi;
  fi;
fi;

if [ "$VENDOR_WE_MOUNTED" = 1 ]; then
  sync;
  umount "$VENDOR_ROOT" 2>/dev/null || ui_print "- WARNING: Failed to unmount $VENDOR_ROOT cleanly.";
elif [ "$VENDOR_REMOUNTED_RW" = 1 ]; then
  sync;
  mount -o ro,remount "$VENDOR_ROOT" 2>/dev/null || ui_print "- WARNING: Failed to remount $VENDOR_ROOT ro cleanly.";
fi;

### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## tundra (Motorola Edge 30 Fusion): LineageOS 24.0 + BakaSU + SUSFS v2.4.0

### AnyKernel setup
# global properties
properties() { '
kernel.string=tundra-los24-bakasu-susfs-v1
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

VENDOR_DEV="";
VENDOR_DEV_BASE="";
VENDOR_SYSFS="";
ui_print "- Pre-flight check on $VENDOR_ROOT...";
if [ -d "$VENDOR_ROOT" ]; then
  df -k "$VENDOR_ROOT" 2>/dev/null | while IFS= read -r line; do
    ui_print "  $line";
  done;
  VENDOR_DEV="$(awk -v m="$VENDOR_ROOT" '$2 == m { print $1; exit }' /proc/mounts 2>/dev/null)";
  if [ -n "$VENDOR_DEV" ]; then
    VENDOR_REAL="$(readlink -f "$VENDOR_DEV" 2>/dev/null)";
    [ -z "$VENDOR_REAL" ] && VENDOR_REAL="$VENDOR_DEV";
    VENDOR_DEV_BASE="$(basename "$VENDOR_REAL")";
    VENDOR_SYSFS="/sys/fs/ext4/$VENDOR_DEV_BASE/reserved_clusters";
    VENDOR_RO="$(blockdev --getro "$VENDOR_DEV" 2>/dev/null || echo unknown)";
    if [ -r "$VENDOR_SYSFS" ]; then
      VENDOR_RES="$(cat "$VENDOR_SYSFS" 2>/dev/null || echo unknown)";
    else
      VENDOR_RES="n/a";
    fi;
    ui_print "  dev=$VENDOR_DEV ($VENDOR_DEV_BASE) ro=$VENDOR_RO reserved_clusters=$VENDOR_RES";
  else
    ui_print "  WARN: $VENDOR_ROOT not found in /proc/mounts";
  fi;
else
  ui_print "  WARN: $VENDOR_ROOT directory not present";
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

# 3. Best-effort in-place sync of /vendor/lib/modules metadata ONLY
#    (do.modules=0 so we never overwrite 105 .ko files on tight journal-less
#    ext4 /vendor; stock modules.blocklist stays untouched).
#    Never abort after boot/vendor_boot have already been flashed.
if [ ! -d "$VENDOR_ROOT/lib/modules" ]; then
  ui_print "- WARN: Missing $VENDOR_ROOT/lib/modules; skipping metadata sync.";
else
  ui_print "- Syncing metadata in $VENDOR_ROOT/lib/modules (in-place, non-fatal)...";
  VENDOR_RW=0;
  VENDOR_OK=1;
  if [ -d /dev/block/mapper ]; then
    for slot in "" _a _b; do
      blockdev --setrw "/dev/block/mapper/vendor$slot" 2>/dev/null;
    done;
  fi;
  if [ -n "$VENDOR_DEV" ]; then
    blockdev --setrw "$VENDOR_DEV" 2>/dev/null;
  fi;
  if [ ! -d /postinstall/tmp ] && [ -n "$VENDOR_DEV" ]; then
    if mount -o rw,remount -t auto "$VENDOR_ROOT" 2>/dev/null; then
      VENDOR_RW=1;
    else
      ui_print "  WARN: Failed to remount $VENDOR_ROOT rw; skipping metadata sync.";
      VENDOR_OK=0;
    fi;
  fi;

  if [ "$VENDOR_OK" = 1 ]; then
    ORIG_RESERVED="";
    if [ -n "$VENDOR_SYSFS" ] && [ -w "$VENDOR_SYSFS" ]; then
      ORIG_RESERVED="$(cat "$VENDOR_SYSFS" 2>/dev/null)";
      if [ -n "$ORIG_RESERVED" ] && [ "$ORIG_RESERVED" != "0" ]; then
        if echo 0 > "$VENDOR_SYSFS" 2>/dev/null; then
          ui_print "  Temporarily lowered reserved_clusters ($ORIG_RESERVED -> 0)";
        else
          ORIG_RESERVED="";
        fi;
      else
        ORIG_RESERVED="";
      fi;
    fi;

    for meta in modules.alias modules.dep modules.softdep modules.load; do
      src="$AKHOME/vendor_modules_meta/$meta";
      target="$VENDOR_ROOT/lib/modules/$meta";
      src_size="$(wc -c < "$src" 2>/dev/null)";
      [ -z "$src_size" ] && src_size=0;
      free_kb="$(df -k "$VENDOR_ROOT" 2>/dev/null | awk 'NR==2 { print $4 }')";
      case "$free_kb" in
        ''|*[!0-9]*) free_bytes=0 ;;
        *) free_bytes=$((free_kb * 1024)) ;;
      esac;

      if [ -f "$target" ]; then
        dst_size="$(wc -c < "$target" 2>/dev/null)";
        [ -z "$dst_size" ] && dst_size=0;
        delta=$((src_size - dst_size));
        if [ "$delta" -le 0 ] || [ $((delta + 65536)) -le "$free_bytes" ]; then
          if cat "$src" > "$target" 2>/dev/null; then
            chown 0:0 "$target";
            chmod 644 "$target";
            ui_print "  Updated $meta in-place (${dst_size}B -> ${src_size}B)";
          else
            ui_print "  WARN: In-place write failed for $meta (skipping, non-fatal)";
          fi;
        else
          ui_print "  WARN: Insufficient space for $meta (need +${delta}B, free ${free_bytes}B; skipping)";
        fi;
      else
        ui_print "  WARN: $target does not exist (skipping to avoid creating new inode on tight /vendor)";
      fi;
    done;

    if [ -n "$ORIG_RESERVED" ] && [ -w "$VENDOR_SYSFS" ]; then
      echo "$ORIG_RESERVED" > "$VENDOR_SYSFS" 2>/dev/null;
      ui_print "  Restored reserved_clusters -> $ORIG_RESERVED";
    fi;
  fi;

  if [ "$VENDOR_RW" = 1 ]; then
    mount -o ro,remount -t auto "$VENDOR_ROOT" 2>/dev/null;
  fi;
fi;

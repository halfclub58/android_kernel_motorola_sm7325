### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## tundra (Motorola Edge 30 Fusion): LineageOS 24.0 pure stock modular bootfix

### AnyKernel setup
# global properties
properties() { '
kernel.string=tundra-los24-bootfix-v2
do.devicecheck=1
do.modules=1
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
# 1. boot: flash uncompressed Image only (NO dtbo.img, NO replacement dtb)
BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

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
if [ ! -d "$AKHOME/vendor_ramdisk_modules" ]; then
  abort "Package is missing vendor_ramdisk_modules. Aborting...";
fi;

ui_print "- Updating 17 first-stage modules in vendor_boot ramdisk...";
for ko in "$AKHOME/vendor_ramdisk_modules/"*.ko; do
  if [ -f "$ko" ]; then
    cp -f "$ko" "$RAMDISK/lib/modules/$(basename "$ko")" || abort "Failed to copy $(basename "$ko")";
    chown 0:0 "$RAMDISK/lib/modules/$(basename "$ko")";
    chmod 644 "$RAMDISK/lib/modules/$(basename "$ko")";
  fi;
done;
for meta in modules.alias modules.dep modules.softdep modules.load.recovery; do
  if [ ! -f "$AKHOME/vendor_ramdisk_modules/$meta" ]; then
    abort "Missing $meta in vendor_ramdisk_modules. Aborting...";
  fi;
  cp -f "$AKHOME/vendor_ramdisk_modules/$meta" "$RAMDISK/lib/modules/$meta" || abort "Failed to copy $meta";
  chown 0:0 "$RAMDISK/lib/modules/$meta";
  chmod 644 "$RAMDISK/lib/modules/$meta";
done;

write_boot;
## end vendor_boot install

# 3. Sync /vendor/lib/modules metadata (modules.{alias,dep,softdep,load}).
#    do_modules() in update-binary copies ONLY *.ko files when do.modules=1
#    and do.systemless=0, so metadata must be updated explicitly here while
#    leaving stock modules.blocklist untouched.
if [ ! -d "$AKHOME/vendor_modules_meta" ]; then
  abort "Package is missing vendor_modules_meta. Aborting...";
fi;

if [ -d /postinstall/tmp ]; then
  VENDOR_ROOT=/postinstall/vendor;
else
  VENDOR_ROOT=/vendor;
fi;

if [ ! -d "$VENDOR_ROOT/lib/modules" ]; then
  abort "Missing $VENDOR_ROOT/lib/modules. Aborting...";
fi;

ui_print "- Updating metadata in $VENDOR_ROOT/lib/modules...";
VENDOR_RW=0;
if [ -d /dev/block/mapper ]; then
  for slot in "" _a _b; do
    blockdev --setrw "/dev/block/mapper/vendor$slot" 2>/dev/null;
  done;
fi;
if [ ! -d /postinstall/tmp ] && mount | grep -q " $VENDOR_ROOT "; then
  mount -o rw,remount -t auto "$VENDOR_ROOT" || abort "Failed to remount $VENDOR_ROOT rw. Aborting...";
  VENDOR_RW=1;
fi;

for meta in modules.alias modules.dep modules.softdep modules.load; do
  if [ ! -f "$AKHOME/vendor_modules_meta/$meta" ]; then
    abort "Missing $meta in vendor_modules_meta. Aborting...";
  fi;
  target="$VENDOR_ROOT/lib/modules/$meta";
  need_chcon=0;
  [ ! -e "$target" ] && need_chcon=1;
  cp -f "$AKHOME/vendor_modules_meta/$meta" "$target" || abort "Failed to copy $meta to $target";
  chown 0:0 "$target";
  chmod 644 "$target";
  if [ "$need_chcon" = 1 ] && [ -x /system/bin/chcon ]; then
    /system/bin/chcon "u:object_r:vendor_file:s0" "$target";
  fi;
done;

if [ "$VENDOR_RW" = 1 ]; then
  mount -o ro,remount -t auto "$VENDOR_ROOT" 2>/dev/null;
fi;

#!/system/bin/sh
# tundra (LineageOS 24.0 / bakasu-nh-v3) — Unified NetHunter Userspace Fixes
# Replaces the separate apply-nh-fixes.sh + PC-side run.bat launcher.
# Run once directly on-device inside NetHunter terminal or Android root shell:
#   su -c 'sh /path/to/nh-fix.sh'
# Safe to re-run (idempotent). Does NOT touch webcam_module or /vendor.

set -u

CHROOT="/data/local/nhsystem/kali-arm64"
BACKUP_DIR="/data/adb/nh-extras"
SERVICE_DIR="/data/adb/service.d"
LIB_DIR="$CHROOT/usr/local/lib"
LDCONF="$CHROOT/etc/ld.so.conf.d/00-local-libusb.conf"
MKUSBMON="$CHROOT/usr/local/sbin/mkusbmon"

log()  { printf '[nh-fix] %s\n' "$*"; }
warn() { printf '[nh-fix] WARN: %s\n' "$*"; }

# Ensure running as root (works from Termux, NetHunter terminal, or adb shell)
if [ "$(id -u)" -ne 0 ]; then
  echo "[nh-fix] ERROR: Must be run as root: su -c 'sh $0'"
  exit 1
fi

echo "============================================"
echo " tundra LOS 24.0 NetHunter Fixes (nh-fix.sh)"
echo "============================================"
mkdir -p "$BACKUP_DIR" "$SERVICE_DIR"

HAS_CHROOT=0
if [ -d "$CHROOT" ]; then
  HAS_CHROOT=1
else
  warn "Kali chroot not found at $CHROOT; chroot-only steps will be skipped."
fi

restore_libusb_conf() {
  mkdir -p "$CHROOT/etc/ld.so.conf.d"
  if [ -f "$BACKUP_DIR/00-local-libusb.conf" ]; then
    cp -a "$BACKUP_DIR/00-local-libusb.conf" "$LDCONF"
  elif [ ! -f "$LDCONF" ] || ! grep -qx '/usr/local/lib' "$LDCONF" 2>/dev/null; then
    printf '/usr/local/lib\n' > "$LDCONF"
  fi
}

echo ""
echo "[1/3] Plain lsusb / libusb (--disable-udev) backup & auto-restore"
if [ "$HAS_CHROOT" -eq 1 ]; then
  if [ -e "$LIB_DIR/libusb-1.0.so.0" ]; then
    log "Found $LIB_DIR/libusb-1.0.so.0 — backing up to $BACKUP_DIR"
    cp -a "$LIB_DIR"/libusb-1.0* "$BACKUP_DIR/" 2>/dev/null || warn "Could not copy all libusb-1.0* files to $BACKUP_DIR"
    restore_libusb_conf
    cp -a "$LDCONF" "$BACKUP_DIR/00-local-libusb.conf"
    chroot "$CHROOT" /sbin/ldconfig 2>/dev/null || warn "ldconfig returned non-zero"
    log "PASS: Backed up --disable-udev libusb and refreshed ldconfig"
  elif [ -e "$BACKUP_DIR/libusb-1.0.so.0" ]; then
    log "Restoring libusb-1.0* from $BACKUP_DIR into $LIB_DIR"
    mkdir -p "$LIB_DIR"
    cp -a "$BACKUP_DIR"/libusb-1.0* "$LIB_DIR/"
    restore_libusb_conf
    chroot "$CHROOT" /sbin/ldconfig 2>/dev/null || warn "ldconfig returned non-zero"
    log "PASS: Restored --disable-udev libusb into chroot"
  else
    warn "No --disable-udev libusb-1.0.so.0 found in chroot or $BACKUP_DIR."
    cat <<'BUILD_HINT'
  To fix plain `lsusb` inside Kali (one-time build, leaves /usr/lib/aarch64-linux-gnu/ untouched):
    su -c 'chroot /data/local/nhsystem/kali-arm64 /usr/bin/env -i HOME=/root TERM=xterm-256color PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin sh -c "
      apt-get update && apt-get install -y build-essential pkg-config curl xz-utils &&
      cd /tmp && rm -rf libusb-1.0.30* &&
      curl -fLO https://github.com/libusb/libusb/releases/download/v1.0.30/libusb-1.0.30.tar.bz2 &&
      tar -xf libusb-1.0.30.tar.bz2 && cd libusb-1.0.30 &&
      ./configure --prefix=/usr/local --disable-udev &&
      make -j\$(nproc) && make install &&
      echo /usr/local/lib > /etc/ld.so.conf.d/00-local-libusb.conf &&
      ldconfig && cd / && rm -rf /tmp/libusb-1.0.30*
    "'
  Then re-run nh-fix.sh to back it up to /data/adb/nh-extras/ and enable auto-restore.
BUILD_HINT
  fi
fi

cat > "$SERVICE_DIR/98-restore-kali-libusb.sh" <<'EOF_LIBUSB'
#!/system/bin/sh
# Auto-restore --disable-udev libusb into Kali chroot after boot / chroot reinstall
CHROOT="/data/local/nhsystem/kali-arm64"
BACKUP_DIR="/data/adb/nh-extras"
LIB_DIR="$CHROOT/usr/local/lib"
LDCONF="$CHROOT/etc/ld.so.conf.d/00-local-libusb.conf"

i=0
while [ "$i" -lt 60 ]; do
  [ "$(getprop sys.boot_completed)" = "1" ] && [ -d "$BACKUP_DIR" ] && [ -d "$CHROOT" ] && break
  sleep 1
  i=$((i + 1))
done

[ -d "$CHROOT" ] && [ -e "$BACKUP_DIR/libusb-1.0.so.0" ] || exit 0
if [ ! -e "$LIB_DIR/libusb-1.0.so.0" ]; then
  mkdir -p "$LIB_DIR" "$CHROOT/etc/ld.so.conf.d"
  cp -a "$BACKUP_DIR"/libusb-1.0* "$LIB_DIR/"
  if [ -f "$BACKUP_DIR/00-local-libusb.conf" ]; then
    cp -a "$BACKUP_DIR/00-local-libusb.conf" "$LDCONF"
  else
    printf '/usr/local/lib\n' > "$LDCONF"
  fi
  chroot "$CHROOT" /sbin/ldconfig 2>/dev/null || true
fi
EOF_LIBUSB
chmod 755 "$SERVICE_DIR/98-restore-kali-libusb.sh"
log "PASS: Installed $SERVICE_DIR/98-restore-kali-libusb.sh (755)"

echo ""
echo "[2/3] NetHunter binderfs --make-rprivate guard"
cat > "$SERVICE_DIR/99-fix-nh-binderfs.sh" <<'EOF_BINDER'
#!/system/bin/sh
# Idempotently ensure bootkali_init mounts binderfs with --make-rprivate
LOG="/data/local/tmp/nh-binderfs-fix.log"

log_b() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG"; }

if [ "${NH_FIX_NOW:-0}" != "1" ]; then
  i=0
  while [ "$i" -lt 60 ]; do
    [ "$(getprop sys.boot_completed)" = "1" ] && [ -d /data/data/com.offsec.nethunter ] && break
    sleep 1
    i=$((i + 1))
  done
fi

found=0
patched=0
for f in \
  /data/data/com.offsec.nethunter/files/scripts/bootkali_init \
  /data/data/com.offsec.nhterm/files/usr/bin/bootkali_init \
  /system/bin/bootkali_init \
  /system/xbin/bootkali_init \
  /data/adb/modules/*/system/*bin/bootkali_init; do
  [ -f "$f" ] || continue
  found=$((found + 1))
  if ! grep -q 'binderfs' "$f" 2>/dev/null; then
    log_b "SKIP: $f has no binderfs line"
    continue
  fi
  if grep -q 'binderfs.*--make-rprivate' "$f" 2>/dev/null || grep -q 'mount --make-rprivate.*binderfs' "$f" 2>/dev/null; then
    log_b "OK: $f already uses --make-rprivate"
    continue
  fi
  case "$f" in
    /system/*)
      log_b "SKIP: $f is on /system (read-only); overlay via module if needed"
      continue
      ;;
  esac
  if grep -qE '^[[:space:]]*mount[[:space:]]+-t[[:space:]]+binder[[:space:]].*binderfs' "$f"; then
    tmp="${f}.nh_tmp.$$"
    if awk '
      /^[ \t]*mount[ \t]+-t[ \t]+binder[ \t].*binderfs/ && $0 !~ /--make-rprivate/ {
        print $0
        print "        mount --make-rprivate \"$mnt/dev/binderfs\" 2>/dev/null || mount --make-rprivate /data/local/nhsystem/kali-arm64/dev/binderfs 2>/dev/null || true"
        next
      }
      { print }
    ' "$f" > "$tmp" && sh -n "$tmp" 2>/dev/null; then
      cp -p "$f" "${f}.bak" 2>/dev/null || true
      cat "$tmp" > "$f"
      rm -f "$tmp"
      log_b "PATCHED: $f (backup at ${f}.bak)"
      patched=$((patched + 1))
    else
      rm -f "$tmp"
      log_b "WARN: Skipped $f (syntax check failed; file untouched)"
    fi
  else
    log_b "SKIP: $f has unrecognized binderfs mount format; left untouched"
  fi
done

if [ "$found" -eq 0 ]; then
  log_b "WARN: No bootkali_init found in standard paths"
else
  log_b "DONE: found=$found patched=$patched"
fi
EOF_BINDER
chmod 755 "$SERVICE_DIR/99-fix-nh-binderfs.sh"
log "PASS: Installed $SERVICE_DIR/99-fix-nh-binderfs.sh (755)"
NH_FIX_NOW=1 sh "$SERVICE_DIR/99-fix-nh-binderfs.sh"
if [ -f /data/local/tmp/nh-binderfs-fix.log ]; then
  tail -n 10 /data/local/tmp/nh-binderfs-fix.log
fi

echo ""
echo "[3/3] Optional /dev/usbmon* helper (mkusbmon)"
if [ "$HAS_CHROOT" -eq 1 ]; then
  mkdir -p "$CHROOT/usr/local/sbin"
  cat > "$MKUSBMON" <<'EOF_USBMON'
#!/bin/sh
# Create /dev/usbmon* device nodes from /sys/class/usbmon/usbmon*/dev
# Run as root inside Kali (or Android) before using tcpdump/tshark on usbmonX
set -u
count=0
for d in /sys/class/usbmon/usbmon*; do
  [ -r "$d/dev" ] || continue
  name="$(basename "$d")"
  IFS=: read -r maj min < "$d/dev"
  if [ ! -e "/dev/$name" ]; then
    mknod -m 660 "/dev/$name" c "$maj" "$min" && echo "Created /dev/$name ($maj:$min)"
    count=$((count + 1))
  else
    echo "Exists  /dev/$name ($maj:$min)"
  fi
done
echo "Done (created $count node(s))."
EOF_USBMON
  chmod 755 "$MKUSBMON"
  log "PASS: Installed $MKUSBMON (755)"
else
  warn "Skipped mkusbmon install (no Kali chroot)."
fi

echo ""
echo "============================================"
echo " COMPLETE — Review any WARN lines above."
echo "============================================"

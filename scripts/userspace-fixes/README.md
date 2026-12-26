# tundra-los24-bakasu-nh-v2 — Userspace Companion Fixes

These scripts fix three **userspace** items on Motorola Edge 30 Fusion (`tundra`) without modifying the kernel or `/vendor`:

1. **Plain `lsusb` inside Kali chroot (`libusb` `--disable-udev`):**
   - Kali's `libusb-1.0-0` (`2:1.0.30-1`) uses the `udev` backend, and `/run/udev` does not exist in the Android chroot, so plain `lsusb` prints nothing (`lsusb -t` already works).
   - `apply-nh-fixes.sh` backs up any `/usr/local/lib/libusb-1.0*` build to `/data/adb/nh-extras/`, restores it if missing after a chroot reinstall, and installs `/data/adb/service.d/98-restore-kali-libusb.sh`.
   - If not built yet, it prints the exact one-time command to compile `libusb-1.0.30` with `--disable-udev` into `/usr/local/lib` (leaving `/usr/lib/aarch64-linux-gnu/` untouched).
2. **NetHunter `binderfs` / app-crash guard:**
   - Installs `/data/adb/service.d/99-fix-nh-binderfs.sh`, which locates `bootkali_init` across standard NetHunter/module paths and idempotently adds `mount --make-rprivate` for `binderfs` after unlock (logs and skips unrecognized formats without corrupting files).
3. **`/dev/usbmon*` helper (`mkusbmon`):**
   - Installs `/usr/local/sbin/mkusbmon` inside Kali so `tcpdump`/`tshark` can create `/dev/usbmon*` nodes from `/sys/class/usbmon/usbmon*/dev` on demand.

## Where to Run Each File

### Windows PC (with ADB / `scrcpy`)
1. Extract `tundra-nh-userspace-fixes.zip`.
2. Connect the phone via USB or wireless ADB (`adb connect <ip:port>`) with root (`su`) granted to shell.
3. Double-click **`run.bat`** (or run it from Command Prompt / PowerShell).
   - Auto-detects `adb` in `PATH` or falls back to `C:\Users\Monu\Downloads\scrcpy-win64-v5.2\scrcpy-win64-v5.2\adb.exe`.

### Directly on Phone (Termux / Android root shell, no PC)
1. Copy `apply-nh-fixes.sh` to `/data/local/tmp/`.
2. Run:
   ```sh
   su -c 'sh /data/local/tmp/apply-nh-fixes.sh'
   ```
   (Optional cleanup afterward: `rm -f /data/local/tmp/apply-nh-fixes.sh`.)

### Creating `/dev/usbmon*` nodes inside Kali (optional)
Run inside the Kali chroot as root before capturing USB traffic:
```sh
/usr/local/sbin/mkusbmon
```

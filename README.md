# Motorola Edge 30 Fusion (`tundra`) — LineageOS 24.0 Kernel (`bakasu-nh-v3`)

Custom NetHunter + BakaSU + SUSFS + USB Webcam kernel for Motorola Edge 30 Fusion (`tundra`, SM7325 / `lahaina`) on LineageOS 24.0. Built from official LineageOS 24.0 modular kernel sources with strict Clang CFI and full vendor module kABI preservation (`0 / 1,938` vendor-imported `Module.symvers` CRC mismatches).

## Overview / Device

| Field | Value |
| :--- | :--- |
| **Device** | Motorola Edge 30 Fusion (`tundra`, SM7325 / `lahaina`) |
| **ROM** | LineageOS 24.0 |
| **Kernel** | `5.4.302-moto-halfclub58-gb86c31ae7af7` |
| **Compiler** | AOSP `clang-r596125` (`clang 22.0.2`, `LLD 22.0.2`, `LLVM=1 LLVM_IAS=1`, ThinLTO) |
| **Root / Stealth** | BakaSU `v1.0.0` (`4ccbfff`) + SUSFS `v2.4.0` |
| **CFI / Hardening** | Strict `CONFIG_CFI_CLANG=y`, `CONFIG_CFI_CLANG_SHADOW=y`, `# CONFIG_CFI_PERMISSIVE is not set` |
| **Vendor kABI** | `0 / 1,938` vendor-imported `Module.symvers` CRC mismatches vs `nh-v2` (`51931497035`) and prior `nh-v3` (`51953447760`) |
| **Boot Layout** | AnyKernel3 (`do.modules=0`, preserves stock `dtb` and `modules.blocklist`; `104` vendor + `17` ramdisk `.ko`) |
| **CI Build** | GitHub Actions run [`52002707637`](https://github.com/halfclub58/android_kernel_motorola_sm7325/actions/runs/52002707637) |
| **Latest Release** | [`v3`](https://github.com/halfclub58/android_kernel_motorola_sm7325/releases/tag/v3) |

---

## How Root & Stealth Were Achieved

- **BakaSU `v1.0.0` (`4ccbfff`):** Cloned at the pinned SHA during CI into a `.gitignore`d directory (`BakaSU/` + `drivers/kernelsu` symlink) so `Kbuild` reads real git metadata without appending `-dirty` to `uname -r`.
- **SUSFS `v2.4.0` Inline Hooks:** Applied from `NonGKI_Kernel_Build_2nd` (`5.4` backport, with `fs/proc/fd.c` adapted to preserve `ino:` and `can_umount()` / `path_umount()` backported in `fs/namespace.c` + `fs/internal.h`). `CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y` is enabled with native BakaSU SUSFS hooks (`MANUAL_HOOK` / `TRACEPOINT_HOOK` disabled).
- **Strict CFI & Vendor kABI Preserved:**
  - Keeps `CONFIG_CFI_CLANG=y`, `CONFIG_CFI_CLANG_SHADOW=y`, `# CONFIG_CFI_PERMISSIVE is not set`, `CONFIG_MODULES=y`, and `CONFIG_MODVERSIONS=y`.
  - `CONFIG_SYSVIPC=y` is guarded by `ANDROID_KABI_RESERVE` (slots 6–8 in `include/linux/sched.h`) so `struct task_struct` offsets stay intact for stock vendor modules.
  - `CONFIG_MAC80211_MESH` is disabled (`1654384e0`) to eliminate vendor-imported `Module.symvers` CRC shifts, keeping **`0 / 1,938`** mismatches across all stock vendor `.ko` imports.

---

## How NetHunter Was Enabled

- **Internal Wi-Fi (`wlan0` — QCA6490):**
  - Built in-tree (`CONFIG_QCA_CLD_WLAN=y`) so the updated driver ships inside `Image` without fighting the tight journal-less `877M` `/vendor` ext4 partition (no `wlan.ko` written to `/vendor`).
  - Backported pure DP packet injection adapted for `QCA6490` (`c23f7107e`), monitor-mode teardown/race fixes (`ea4b0e513`, `0957821bb`), `phy_ch_width` → `nl80211_chan_width` enum conversion (`66752b708`), and the `qcacmn` `mon_lock` leak fix (`276f02530`, upstream `73174f708`).
- **External USB Wi-Fi Adapters (`wlan1`):**
  - Built in-tree (`=y`) in `arch/arm64/configs/vendor/lineage_tundra_bakasu_nh.config`: `ATH9K_HTC` (Atheros AR9271), `RT2800USB` + `RT2800USB_RT55XX` / `RT53XX` / `RT3573` / `UNKNOWN` (Ralink RT5572), `CARL9170`, `MT7601U`, `RTL8187`, `RTL8192CU`, `RTL8XXXU` (+ `UNTESTED`), and `ZD1211RW`.
  - Tested working with monitor mode and packet injection (`iwconfig`, `airmon-ng`, `airodump-ng`, `aireplay-ng --test`).
- **Strict-CFI WEXT Compatibility (`349de88c0`):**
  - Added exact-signature `iw_handler` forwarding wrappers (`29` in `net/wireless/wext-compat.c`, `1` in `drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_wext.c`) and removed unsafe `(iw_handler)` casts so `CONFIG_CFG80211_WEXT=y` works under strict `CONFIG_CFI_CLANG=y` without kernel panics.
- **USB, Capture, BT & Filesystems:**
  - USB Gadget: `CONFIG_USB_CONFIGFS_F_HID=y`, `CONFIG_USB_CONFIGFS_MASS_STORAGE=y`, `CONFIG_USB_CONFIGFS_ACM=y`, `CONFIG_USB_CONFIGFS_OBEX=y`, `CONFIG_USB_CONFIGFS_ECM=y`, `CONFIG_USB_CONFIGFS_ECM_SUBSET=y`, `CONFIG_USB_CONFIGFS_RNDIS=y`, `CONFIG_USB_CONFIGFS_EEM=y`.
  - USB-Serial & USB-Ethernet: `USB_ACM`, `USB_SERIAL` (`CH341`, `CP210X`, `FTDI_SIO`, `PL2303`), `USB_RTL8150`, `USB_RTL8152`, `USB_NET_AX8817X`, `USB_NET_AX88179_178A`, `USB_NET_AQC111`, `USB_NET_CDC_MBIM`, `USB_NET_RNDIS_HOST`.
  - Diagnostics & Capture: `CONFIG_PSTORE_RAM=y` (ramoops crash logging), `CONFIG_NLMON=y`, `CONFIG_USB_MON=y`, `CONFIG_IP_NF_TARGET_TTL=y`.
  - Bluetooth & FS: `BT_RFCOMM`, `BT_HIDP`, `BT_BNEP`, `BT_HCIBTUSB` (`BCM`/`RTL`), `BT_HCIUART` (`H4`), `BT_HCIVHCI`, `CIFS`, `NFS_FS`, `TMPFS_POSIX_ACL`, `NLS_UTF8`, `SYSVIPC`.
- **On-Device Userspace Fixes ([`scripts/userspace-fixes/nh-fix.sh`](scripts/userspace-fixes/nh-fix.sh)):**
  - Replaces the old separate `apply-nh-fixes.sh` + PC-side `run.bat` launcher with a single idempotent on-device script (`su -c 'sh /path/to/nh-fix.sh'`).
  - Handles `--disable-udev` `libusb` backup/auto-restore (`98-restore-kali-libusb.sh`) for plain `lsusb` inside Kali chroot, the `bootkali_init` `binderfs --make-rprivate` guard (`99-fix-nh-binderfs.sh`), and installs the `mkusbmon` helper for creating `/dev/usbmon*` nodes.
- **AnyKernel3 `/vendor` Safety:**
  - Runs with `do.modules=0`, dynamically detects the active `/vendor` block device, temporarily drops `reserved_clusters` to `0` before in-place metadata updates (`cat >`), leaves stock `modules.blocklist` and `dtb` untouched, and never copies the `104` `.ko` files onto tight journal-less `/vendor`.
- **Firmware Note:** `CONFIG_EXTRA_FIRMWARE=""` — external adapter firmware (e.g. `htc_9271-1.4.0.fw`, `rt2870.bin`) is loaded via Magic Mount `wirelessFirmware`.

---

## How USB Webcam Was Enabled & Fixed

### Kernel Side (`uvc-new` + `v4l2-dev.c`)
- **Driver Import (`356506100` → `a2a19f3be`):** Imported `uvc-new` from `android16-6.12` into `drivers/usb/gadget/function/uvc-new/` (`CONFIG_USB_CONFIGFS_F_UVC=y`, `CONFIG_USB_F_UVC=y`, `CONFIG_VIDEOBUF2_DMA_SG=y`), preserved the stock `f_uvc_opts` layout so `g_webcam.ko` (`CONFIG_USB_G_WEBCAM=m`) stays compatible (`74d183087`), and fixed Linux `5.4` API/header compatibility (`VFL_TYPE_GRABBER`, `uvc_fmts.h`, inlined `simplify_fraction`).
- **Root-Cause Crash Fix (`b86c31ae7`):** Fixed the `vdev->fops == NULL` NULL-pointer dereference in `v4l2_ioctl+0x1c/0xb4` (reading `unlocked_ioctl` at `+0x20` when `fops` at `+0x1a8` was cleared `43.6 ms` after `uvc_function_bind()`):
  - **`drivers/usb/gadget/function/uvc-new/` (`uvc.h`, `f_uvc.c`, `uvc_v4l2.c`):** Added `atomic_t open_count`, `struct delayed_work free_work`, and `struct completion vdev_released` to `struct uvc_device`. `uvc_v4l2_open()` / `uvc_v4l2_release()` track `open_count` with no post-decrement dereference of `uvc`; `uvc_free()` defers `kfree(uvc)` via `free_work` until `open_count == 0` and `vdev_released` has completed (without blocking `uvc_function_unbind()`); `uvc_register_video()` waits up to `1000 ms` on `vdev_released` (returning `-EBUSY` instead of live-`memset()`ing an active `uvc->vdev`).
  - **`drivers/media/v4l2-core/v4l2-dev.c`:** Added `!vdev || !video_is_registered(vdev) || !vdev->fops` checks before dereferencing `vdev->fops` in `v4l2_ioctl()`, `v4l2_read()`, `v4l2_write()`, `v4l2_poll()`, `v4l2_get_unmapped_area()`, `v4l2_mmap()`, and `v4l2_open()`, plus `!vdev` / `vdev->fops` guards in `v4l2_release()` while preserving `video_put(vdev)`. All modified functions are `static`, keeping `12 / 12` `v4l2-dev.c` `EXPORT_SYMBOL` CRCs identical.

### Userspace Side (`webcam-module.zip`, `id=webcam_module`)
Standalone, cleanly reversible BakaSU / KernelSU module (contains **no** NetHunter files and writes nothing outside `/data/adb/modules/webcam_module/`):
- `post-fs-data.sh`: runs `resetprop ro.usb.uvc.enabled true` before `zygote`, `system_server`, `vendor.usbgadget-hal`, `Settings`, and `DeviceAsWebcam` start (LineageOS 24.0 `tundra` already ships `DeviceAsWebcam`, `UsbGadget` UVC support, `init.qcom.usb.rc`, and SELinux rules — it only omits `ro.usb.uvc.enabled=true`).
- `service.sh`: waits for `sys.boot_completed=1`, runs `stop vendor.mot.camera.desktop-hal-2-0`, and whitelists `com.android.DeviceAsWebcam` from Doze via `dumpsys deviceidle whitelist +com.android.DeviceAsWebcam`.
- `customize.sh`: dynamically patches the active `/system/lib64/libjni_deviceAsWebcam.so` at flash time by locating `android::webcam::Encoder::i420ToJpeg`, verifying the exact `0xa94bae8d` instruction (`8d ae 4b a9` LE), swapping the 2 bytes to `0xa94bb68b` (`8b b6 4b a9` LE) to fix the `Cb`/`Cr` plane swap, verifying post-patch bytes and file size, and saving into `$MODPATH/system/lib64/libjni_deviceAsWebcam.so` (aborts cleanly on mismatch).
- Verified at `1280x720` and `1920x1080` with accurate colors, zoom (`1.0x` / `2.0x`), and rotation (`SCREEN_ORIENTATION_USER`, follows Auto-rotate). Disabling or removing the module and rebooting reverts all changes (`vendor.mot.camera.desktop-hal-2-0` and stock `libjni_deviceAsWebcam.so`).

---

## Clean-Flash Installation Order

1. Flash **LineageOS 24.0** for `tundra`.
2. Flash **`tundra-los24-bakasu-nh-v3-20261226-2038-b86c31ae.zip`** (published on the [`v3` release](https://github.com/halfclub58/android_kernel_motorola_sm7325/releases/tag/v3) as `tundra-los24-bakasu-nh-v3.zip`).
3. *(Optional)* Flash **`webcam-module.zip`** in BakaSU / KernelSU for native USB Webcam + color fix.
4. *(Optional)* Run **`su -c 'sh /path/to/nh-fix.sh'`** once inside the NetHunter terminal or an Android root shell for NetHunter userspace fixes.

---

## Known Limitations

- **Multi-camera lens switching** (ultrawide / macro) requires an RRO overriding `DeviceAsWebcam`'s empty `physical_camera_mapping.json`.
- **Flash / torch toggle** is not implemented in AOSP `DeviceAsWebcam`.
- **Repeat UVC toggle (`errno:2`):** Toggling out of UVC mode can strip `uvc.0` descriptors, requiring a reboot before starting another webcam session.
